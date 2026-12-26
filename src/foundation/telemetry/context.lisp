(in-package #:ailh-telemetry)

(defparameter +telemetry-fnv-offset+ #xcbf29ce484222325)
(defparameter +telemetry-fnv-prime+ #x100000001b3)
(defparameter +telemetry-64-bit-mask+ #xffffffffffffffff)

(defvar *telemetry-context* nil
  "Dynamically bindable current telemetry correlation context.")

(defun %invalid (reason)
  (error 'invalid-telemetry-record :reason reason))

(defun %non-empty-string-p (value)
  (and (stringp value) (plusp (length value))))

(defun %metadata-p (value)
  (or (null value)
      (and (listp value)
           (handler-case (progn (length value) t)
             (type-error () nil))
           (evenp (length value))
           (or (null value) (keywordp (first value))))))

(defun %fnv64 (text &optional (seed +telemetry-fnv-offset+))
  (let ((hash (logand +telemetry-64-bit-mask+ seed)))
    (loop for character across text
          do (setf hash (logand +telemetry-64-bit-mask+
                                (logxor hash (char-code character))))
             (setf hash (logand +telemetry-64-bit-mask+
                                (* hash +telemetry-fnv-prime+))))
    hash))

(defun %hex (value width)
  (let* ((text (format nil "~X" value))
         (trimmed (if (> (length text) width)
                      (subseq text (- (length text) width))
                      text)))
    (concatenate 'string
                 (make-string (max 0 (- width (length trimmed)))
                              :initial-element #\0)
                 trimmed)))

(defun make-trace-id (&optional seed)
  "Return a 32-hex-character trace id derived from SEED (or current time)."
  (let ((text (if seed
                  (princ-to-string seed)
                  (format nil "trace|~D|~D|~A" (platform-universal-time)
                          (round (* 1000000 (platform-now)))
                          (gensym "TRACE")))))
    (concatenate 'string
                 (%hex (%fnv64 (format nil "trace|~A|0" text)) 16)
                 (%hex (%fnv64 (format nil "trace|~A|1" text)) 16))))

(defun make-span-id (&optional seed)
  "Return a 16-hex-character span id derived from SEED (or current time)."
  (let* ((text (if seed
                   (princ-to-string seed)
                   (format nil "span|~D|~D|~A" (platform-universal-time)
                           (round (* 1000000 (platform-now)))
                           (gensym "SPAN"))))
         (value (%fnv64 text)))
    (if (zerop value)
        "0000000000000001"
        (%hex value 16))))

(defclass telemetry-context ()
  ((trace-id :initarg :trace-id :initform nil :reader telemetry-context-trace-id)
   (span-id :initarg :span-id :initform nil :reader telemetry-context-span-id)
   (parent-span-id :initarg :parent-span-id :initform nil
                   :reader telemetry-context-parent-span-id)
   (correlation-id :initarg :correlation-id :initform nil
                   :reader telemetry-context-correlation-id)
   (session-id :initarg :session-id :initform nil :reader telemetry-context-session-id)
   (agent-id :initarg :agent-id :initform nil :reader telemetry-context-agent-id)
   (run-id :initarg :run-id :initform nil :reader telemetry-context-run-id)
   (task-id :initarg :task-id :initform nil :reader telemetry-context-task-id)
   (runtime-id :initarg :runtime-id :initform nil :reader telemetry-context-runtime-id)
   (request-id :initarg :request-id :initform nil :reader telemetry-context-request-id)
   (metadata :initarg :metadata :initform nil :reader telemetry-context-metadata))
  (:documentation "Correlation context propagated across runtime, gateway, tools, and sessions."))

(defmethod initialize-instance :after ((context telemetry-context) &key)
  (let ((trace-id (or (telemetry-context-trace-id context)
                      (make-trace-id)))
        (span-id (or (telemetry-context-span-id context)
                     (make-span-id)))
        (parent (telemetry-context-parent-span-id context))
        (metadata (telemetry-context-metadata context)))
    (unless (%non-empty-string-p trace-id)
      (%invalid "Telemetry trace id must be a non-empty string."))
    (unless (%non-empty-string-p span-id)
      (%invalid "Telemetry span id must be a non-empty string."))
    (unless (or (null parent) (%non-empty-string-p parent))
      (%invalid "Telemetry parent span id must be NIL or a non-empty string."))
    (dolist (slot '(correlation-id session-id agent-id run-id task-id
                    runtime-id request-id))
      (let ((value (slot-value context slot)))
        (unless (or (null value) (%non-empty-string-p value))
          (%invalid (format nil "Telemetry ~A must be NIL or a non-empty string."
                            slot)))))
    (unless (%metadata-p metadata)
      (%invalid "Telemetry metadata must be NIL or a property list."))
    (setf (slot-value context 'trace-id) trace-id
          (slot-value context 'span-id) span-id
          (slot-value context 'parent-span-id) parent
          (slot-value context 'metadata) (copy-tree metadata))))

(defun make-telemetry-context (&key trace-id span-id parent-span-id correlation-id
                                    session-id agent-id run-id task-id runtime-id
                                    request-id metadata)
  "Create a validated telemetry correlation context."
  (make-instance 'telemetry-context
                 :trace-id trace-id
                 :span-id span-id
                 :parent-span-id parent-span-id
                 :correlation-id correlation-id
                 :session-id session-id
                 :agent-id agent-id
                 :run-id run-id
                 :task-id task-id
                 :runtime-id runtime-id
                 :request-id request-id
                 :metadata metadata))

(defun telemetry-context-child (context &key span-id parent-span-id metadata
                                              request-id trace-id correlation-id
                                              session-id agent-id run-id task-id
                                              runtime-id)
  "Create a child context preserving trace/correlation identity and linking parent spans.

Optional identity keys override inherited values; omitted keys preserve the parent."
  (check-type context telemetry-context)
  (make-telemetry-context
   :trace-id (or trace-id (telemetry-context-trace-id context))
   :span-id (or span-id (make-span-id (list :child (telemetry-context-trace-id context)
                                            (telemetry-context-span-id context)
                                            metadata request-id (gensym "SPAN"))))
   :parent-span-id (or parent-span-id (telemetry-context-span-id context))
   :correlation-id (or correlation-id (telemetry-context-correlation-id context))
   :session-id (or session-id (telemetry-context-session-id context))
   :agent-id (or agent-id (telemetry-context-agent-id context))
   :run-id (or run-id (telemetry-context-run-id context))
   :task-id (or task-id (telemetry-context-task-id context))
   :runtime-id (or runtime-id (telemetry-context-runtime-id context))
   :request-id (or request-id (telemetry-context-request-id context))
   :metadata (append (copy-tree (telemetry-context-metadata context))
                     (copy-tree metadata))))

(defun telemetry-context-data (context)
  "Return a safe plist representation of CONTEXT."
  (when context
    (check-type context telemetry-context)
    (list :trace-id (telemetry-context-trace-id context)
          :span-id (telemetry-context-span-id context)
          :parent-span-id (telemetry-context-parent-span-id context)
          :correlation-id (telemetry-context-correlation-id context)
          :session-id (telemetry-context-session-id context)
          :agent-id (telemetry-context-agent-id context)
          :run-id (telemetry-context-run-id context)
          :task-id (telemetry-context-task-id context)
          :runtime-id (telemetry-context-runtime-id context)
          :request-id (telemetry-context-request-id context)
          :metadata (copy-tree (telemetry-context-metadata context)))))

(defun current-telemetry-context ()
  "Return the dynamically bound telemetry context, or NIL."
  *telemetry-context*)

(defmacro with-telemetry-context ((context) &body body)
  "Evaluate BODY with CONTEXT bound as the current telemetry context."
  `(let ((*telemetry-context* ,context))
     ,@body))
