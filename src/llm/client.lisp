(in-package #:lisp-harness.llm)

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

(defun complete-with-context (context provider-id request &key
                              (retry-policy (make-retry-policy))
                              timeout
                              (sleep-function #'sleep))
  "Resolve PROVIDER-ID from CONTEXT and complete REQUEST.

Applies RETRY-POLICY, per-attempt TIMEOUT, and SLEEP-FUNCTION for backoff
delays. Retries are reported through context diagnostics. Returns the
provider's <COMPLETION-RESPONSE> after validating its type."
  (check-type context <context>)
  (check-type request <completion-request>)
  (let* ((provider (resolve-provider context provider-id))
         (provider-id (provider-id provider)))
    (call-with-retry
     provider-id
     (lambda ()
       (let ((response (provider-complete provider request)))
         (unless (typep response '<completion-response>)
           (error 'provider-response-error
                  :provider-id provider-id
                  :message (format nil "Provider ~S returned ~S, which is not a <COMPLETION-RESPONSE>."
                                   provider-id response)))
         response))
     :policy retry-policy
     :timeout timeout
     :sleep-function sleep-function
     :on-retry (%retry-diagnostics-callback context provider-id :complete))))

(defun stream-with-context (context provider-id request &key
                            (retry-policy (make-retry-policy))
                            timeout
                            (sleep-function #'sleep))
  "Resolve PROVIDER-ID from CONTEXT and start a stream for REQUEST.

Applies RETRY-POLICY and TIMEOUT while establishing the stream. When TIMEOUT is
non-NIL, each LLM-STREAM-NEXT call is also bounded by TIMEOUT. Returns an
<LLM-STREAM>."
  (check-type context <context>)
  (check-type request <completion-request>)
  (let* ((provider (resolve-provider context provider-id))
         (resolved-id (provider-id provider))
         (stream
           (call-with-retry
            resolved-id
            (lambda ()
              (let ((result (provider-stream provider request)))
                (unless (typep result '<llm-stream>)
                  (error 'provider-response-error
                         :provider-id resolved-id
                         :message (format nil "Provider ~S returned ~S, which is not an <LLM-STREAM>."
                                          resolved-id result)))
                result))
            :policy retry-policy
            :timeout timeout
            :sleep-function sleep-function
            :on-retry (%retry-diagnostics-callback context resolved-id :stream))))
    (if timeout
        (make-instance '<timed-llm-stream>
                       :inner stream
                       :timeout timeout
                       :provider-id resolved-id)
        stream)))
