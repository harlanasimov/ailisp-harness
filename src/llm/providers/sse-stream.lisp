(in-package #:ailh-llm-providers)

(defclass sse-http-stream (llm-stream)
  ((provider :initarg :provider
             :reader %sse-stream-provider)
   (http-stream :initarg :http-stream
                :reader %sse-stream-http-stream)
   (request :initarg :request
            :reader %sse-stream-request)
   (secret :initarg :secret
           :initform nil
           :accessor %sse-stream-secret)
   (pending :initform nil
            :accessor %sse-stream-pending)
   (closed-p :initform nil
             :accessor %sse-stream-closed-p)
   (cancelled-p :initform nil
                :accessor %sse-stream-cancelled-p)
   (terminal-p :initform nil
               :accessor %sse-stream-terminal-p)
   (transport-closed-p :initform nil
                       :accessor %sse-stream-transport-closed-p))
  (:documentation "Base SSE-backed stream with cooperative cancellation and safe redaction."))

(defgeneric %sse-dispatch-event (stream event-name data)
  (:documentation "Translate one SSE event into a list of stream events."))

(defgeneric %sse-handle-eof (stream)
  (:documentation "Handle end-of-stream for STREAM and return pending events."))

(defmethod %sse-handle-eof ((stream sse-http-stream))
  (%sse-close-http stream)
  (%provider-transient-response (%sse-stream-provider stream)
                                "SSE stream ended before a terminal event."
                                :code :incomplete-stream
                                :secret (%sse-stream-secret stream)))

(defmethod initialize-instance :after ((stream sse-http-stream) &key)
  (let ((provider (%sse-stream-provider stream))
        (request (%sse-stream-request stream)))
    (unless (stream-request-id stream)
      (setf (stream-request-id stream) (completion-request-id request)))
    (%sse-stream-enqueue
     stream
     (list (make-stream-start
            :provider-id (provider-id provider)
            :model (completion-request-model request)
            :request-id (completion-request-id request))))))

(defun %sse-stream-enqueue (stream events)
  (dolist (event events)
    (setf (%sse-stream-pending stream)
          (append (%sse-stream-pending stream) (list event))))
  events)

(defun %sse-stream-mark-terminal (stream)
  (setf (%sse-stream-terminal-p stream) t))

(defun %sse-close-http (stream)
  (unless (%sse-stream-transport-closed-p stream)
    (setf (%sse-stream-transport-closed-p stream) t)
    (let ((http-stream (%sse-stream-http-stream stream)))
      (when http-stream
        (ailh-kernel:with-cleanup-errors-ignored
       (http-stream-close http-stream)))))
  nil)

(defun %sse-fail (stream message &key code transient)
  (let* ((secret (%sse-stream-secret stream))
         (provider (%sse-stream-provider stream)))
    (%emit-provider-diagnostic
     provider :warn "Provider stream error"
     :data (list :provider-id (provider-id provider)
                 :code code
                 :message (%sanitize-provider-text message secret)))
    (%sse-close-http stream)
    (if transient
        (%provider-transient-response (%sse-stream-provider stream) message
                                      :code code :secret secret)
        (%provider-unexpected-response (%sse-stream-provider stream) message
                                       :code code :secret secret))))

(defun %sse-decode-json (stream data)
  (handler-case
      (json-decode data)
    (json-error (condition)
      (%sse-fail stream
                 (format nil "Malformed SSE JSON payload: ~A" (json-error-message condition))
                 :code :malformed-stream))))

(defun %sse-read-line (stream)
  (handler-case
      (http-stream-next-line (%sse-stream-http-stream stream))
    (llm-stream-cancelled (condition)
      (%sse-close-http stream)
      (error condition))
    (http-transport-error (condition)
      (%sse-close-http stream)
      (%signal-mapped-provider-condition (%sse-stream-provider stream)
                                         condition
                                         (%sse-stream-secret stream)))
    (provider-error (condition)
      (%sse-close-http stream)
      (error condition))
    (error (condition)
      (%sse-close-http stream)
      (error condition))))

(defun %sse-parse-field-line (line)
  (let ((colon (position #\: line)))
    (if colon
        (let ((field (subseq line 0 colon))
              (value (subseq line (1+ colon))))
          (when (and (plusp (length value)) (char= (char value 0) #\Space))
            (setf value (subseq value 1)))
          (values field value))
        (values line ""))))

(defun %sse-read-event (stream)
  (let ((event-name nil)
        (data-lines '()))
    (loop
      (let ((line (%sse-read-line stream)))
        (cond
          ((null line)
           (if data-lines
               (return (values event-name
                               (format nil "~{~A~^~%~}" (nreverse data-lines))))
               (return (values nil nil))))
          ((zerop (length line))
           (if data-lines
               (return (values event-name
                               (format nil "~{~A~^~%~}" (nreverse data-lines))))
               (setf event-name nil)))
          ((char= (char line 0) #\:)
           nil)
          (t
           (multiple-value-bind (field value)
               (%sse-parse-field-line line)
             (cond
               ((string= field "event")
                (setf event-name value))
               ((string= field "data")
                (push value data-lines))
               (t nil)))))))))

(defmethod llm-stream-next ((stream sse-http-stream))
  (when (%sse-stream-closed-p stream)
    (return-from llm-stream-next nil))
  (when (%sse-stream-cancelled-p stream)
    (error 'llm-stream-cancelled
           :provider-id (provider-id (%sse-stream-provider stream))
           :reason "Stream was cancelled."))
  (loop
    (when (%sse-stream-pending stream)
      (return (pop (%sse-stream-pending stream))))
    (when (%sse-stream-terminal-p stream)
      (%sse-close-http stream)
      (return nil))
    (multiple-value-bind (event-name data)
        (%sse-read-event stream)
      (when (null data)
        (let ((eof-events (%sse-handle-eof stream)))
          (%sse-stream-enqueue stream eof-events)
          (when (%sse-stream-pending stream)
            (return (pop (%sse-stream-pending stream))))
          (return nil)))
      (handler-case
          (progn
            (%sse-stream-enqueue stream (%sse-dispatch-event stream event-name data))
            (when (%sse-stream-terminal-p stream)
              (%sse-close-http stream)))
        (llm-stream-cancelled (condition)
          (%sse-close-http stream)
          (error condition))
        (provider-error (condition)
          (%sse-close-http stream)
          (error condition))
        (error (condition)
          (%sse-close-http stream)
          (error condition))))))

(defmethod llm-stream-close ((stream sse-http-stream))
  (unless (%sse-stream-closed-p stream)
    (setf (%sse-stream-closed-p stream) t)
    (%sse-close-http stream)
    (setf (%sse-stream-pending stream) nil
          (%sse-stream-secret stream) nil))
  nil)

(defmethod llm-stream-cancel ((stream sse-http-stream))
  (unless (%sse-stream-closed-p stream)
    (setf (%sse-stream-cancelled-p stream) t)
    (let ((http-stream (%sse-stream-http-stream stream)))
      (when http-stream
        (ailh-kernel:with-cleanup-errors-ignored
       (http-stream-cancel http-stream))))
    (%sse-close-http stream)
    (setf (%sse-stream-secret stream) nil))
  nil)
