(in-package #:lisp-harness.llm)

;;; Low-level provider invocation, timeout, and stream guard helpers

(defclass <timed-llm-stream> (<llm-stream>)
  ((inner :initarg :inner
          :reader timed-llm-stream-inner)
   (timeout :initarg :timeout
            :reader timed-llm-stream-timeout)
   (provider-id :initarg :provider-id
                :reader timed-llm-stream-provider-id)))

(defmethod llm-stream-next ((stream <timed-llm-stream>))
  (call-with-timeout (timed-llm-stream-timeout stream)
                     (lambda ()
                       (llm-stream-next (timed-llm-stream-inner stream)))
                     (timed-llm-stream-provider-id stream)))

(defmethod llm-stream-close ((stream <timed-llm-stream>))
  (llm-stream-close (timed-llm-stream-inner stream)))

(defmethod llm-stream-cancel ((stream <timed-llm-stream>))
  (llm-stream-cancel (timed-llm-stream-inner stream)))

(defun %wrap-stream-guards (stream timeout provider-id cancellation-token)
  (let ((wrapped (if timeout
                     (make-instance '<timed-llm-stream>
                                    :inner stream
                                    :timeout timeout
                                    :provider-id provider-id)
                     stream)))
    (if cancellation-token
        (make-cancellable-llm-stream :inner wrapped
                                     :token cancellation-token
                                     :provider-id provider-id)
        wrapped)))

(defun %retry-diagnostics-callback (context provider-id operation)
  (lambda (condition attempt delay)
    (diagnostics-emit
     context
     :warn
     (format nil "Provider ~S ~A attempt ~D failed (~A); retrying after ~,3Fs."
             provider-id operation attempt condition delay)
     :data (list :provider-id provider-id
                 :operation operation
                 :attempt attempt
                 :delay delay
                 :condition condition))))

(defun %call-provider-operation-once (provider-id operation timeout)
  (handler-case
      (call-with-timeout timeout operation provider-id)
    (provider-error (condition)
      (error condition))
    (error (condition)
      (error (make-provider-error
              :unexpected
              provider-id
              :message (format nil "Unexpected error from provider ~S: ~A"
                               provider-id condition)
              :cause condition)))))

