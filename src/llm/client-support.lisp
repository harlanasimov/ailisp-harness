(in-package #:ailh-llm)

;;; Low-level provider invocation, timeout, and stream guard helpers

(defclass timed-llm-stream (llm-stream)
  ((inner :initarg :inner
          :reader timed-llm-stream-inner)
   (timeout :initarg :timeout
            :reader timed-llm-stream-timeout)
   (provider-id :initarg :provider-id
                :reader timed-llm-stream-provider-id)))

(defmethod llm-stream-next ((stream timed-llm-stream))
  (call-with-timeout (timed-llm-stream-timeout stream)
                     (lambda ()
                       (llm-stream-next (timed-llm-stream-inner stream)))
                     (timed-llm-stream-provider-id stream)))

(defmethod llm-stream-close ((stream timed-llm-stream))
  (llm-stream-close (timed-llm-stream-inner stream)))

(defmethod llm-stream-cancel ((stream timed-llm-stream))
  (llm-stream-cancel (timed-llm-stream-inner stream)))

(defun %wrap-stream-guards (stream timeout provider-id cancellation-token)
  (let ((wrapped (if timeout
                     (make-instance 'timed-llm-stream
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
     (redact-sensitive-text
      (format nil "Provider ~S ~A attempt ~D failed (~A); retrying after ~,3Fs."
              provider-id operation attempt condition delay))
     :data (redact-sensitive-data
            (list :provider-id provider-id
                  :operation operation
                  :attempt attempt
                  :delay delay
                  :condition (redact-sensitive-text
                              (handler-case (format nil "~A" condition)
                                (error ()
                                  (prin1-to-string (type-of condition))))))))))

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


(defun %llm-request-token-cancelled-p (token)
  (and token
       (handler-case
           (not (null (llm-cancellation-requested-p token)))
         (error ()
           (and (typep token 'cancellation-token)
                (cancellation-token-cancelled-p token))))))

(defun %check-model-request-cancelled (context &optional (token nil token-supplied-p))
  (let ((effective-token (if token-supplied-p
                             token
                             (request-context-cancellation-token context))))
    (when (%llm-request-token-cancelled-p effective-token)
      (error (make-condition
              'model-request-cancelled
              :provider-id (request-context-provider-id context)
              :code :cancelled
              :message "Model request was cancelled.")))))

(defun call-with-model-request-fiber (request-context function &key name)
  "Execute FUNCTION in a managed Kernel Fiber bound to REQUEST-CONTEXT.

The Fiber inherits REQUEST-CONTEXT's Kernel Context, cancellation token, and
Telemetry Context. Returns FUNCTION's values and re-signals its failure
conditions. When no Kernel Context is attached or threading is unavailable,
FUNCTION executes directly inside the request Telemetry Context."
  (check-type request-context model-request-context)
  (check-type function function)
  (let* ((kernel-context (request-context-kernel-context request-context))
         (token (request-context-cancellation-token request-context))
         (telemetry (request-context-telemetry-context request-context)))
    (flet ((invoke ()
             (if telemetry
                 (with-telemetry-context (telemetry)
                   (funcall function))
                 (funcall function))))
      (if (or (null kernel-context)
              (not (platform-threading-supported-p)))
          (invoke)
          (let* ((kernel (context-kernel kernel-context))
                 (supervisor (and kernel (kernel-fiber-supervisor kernel)))
                 (fiber-token (and token
                                   (typep token 'cancellation-token)
                                   (make-cancellation-token :parent token)))
                 (values nil)
                 (fiber
                   (make-fiber
                    :name (or name "model-request")
                    :supervisor supervisor
                    :context kernel-context
                    :cancellation-token fiber-token
                    :metadata (list :request-id (request-context-id request-context)
                                    :trace-id (request-context-trace-id request-context))
                    :function (lambda ()
                                (setf values (multiple-value-list (invoke)))))))
            (fiber-start fiber)
            (handler-case
                (progn
                  (fiber-join fiber :signal-errors t)
                  (values-list values))
              (fiber-cancelled (condition)
                (error (make-condition
                        'model-request-cancelled
                        :provider-id (request-context-provider-id request-context)
                        :code :cancelled
                        :message (or (fiber-cancelled-reason condition)
                                     "Model request was cancelled."))))))))))
