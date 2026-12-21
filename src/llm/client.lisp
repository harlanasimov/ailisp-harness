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

(defun complete-once-with-context (context provider-id request &key timeout)
  "Resolve PROVIDER-ID from CONTEXT and perform one completion attempt.

This helper performs no retry scheduling; callers such as the agent runtime
own durable attempt boundaries. TIMEOUT bounds the single attempt and provider
errors are normalized like CALL-WITH-RETRY."
  (check-type context <context>)
  (check-type request <completion-request>)
  (let* ((provider (resolve-provider context provider-id))
         (resolved-id (provider-id provider)))
    (%call-provider-operation-once
     resolved-id
     (lambda ()
       (let ((response (provider-complete provider request)))
         (unless (typep response '<completion-response>)
           (error 'provider-response-error
                  :provider-id resolved-id
                  :message (format nil "Provider ~S returned ~S, which is not a <COMPLETION-RESPONSE>."
                                   resolved-id response)))
         response))
     timeout)))

(defun stream-with-context (context provider-id request &key
                            (retry-policy (make-retry-policy))
                            timeout
                            cancellation-token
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
    (%wrap-stream-guards stream timeout resolved-id cancellation-token)))

(defun stream-once-with-context (context provider-id request &key timeout
                                                              cancellation-token)
  "Resolve PROVIDER-ID from CONTEXT and start one stream attempt for REQUEST.

This helper performs no retry scheduling. TIMEOUT bounds stream setup and each
subsequent LLM-STREAM-NEXT call when non-NIL."
  (check-type context <context>)
  (check-type request <completion-request>)
  (let* ((provider (resolve-provider context provider-id))
         (resolved-id (provider-id provider))
         (stream
           (%call-provider-operation-once
            resolved-id
            (lambda ()
              (let ((result (provider-stream provider request)))
                (unless (typep result '<llm-stream>)
                  (error 'provider-response-error
                         :provider-id resolved-id
                         :message (format nil "Provider ~S returned ~S, which is not an <LLM-STREAM>."
                                          resolved-id result)))
                result))
            timeout)))
    (%wrap-stream-guards stream timeout resolved-id cancellation-token)))

(defun stream-v2-once-with-context (context provider-id request &key timeout
                                                                    cancellation-token)
  "Resolve PROVIDER-ID and start one single-attempt v2 stream for REQUEST.

Legacy providers are upgraded by the default PROVIDER-STREAM-V2 adapter. This
helper performs no retry scheduling; TIMEOUT bounds setup and each LLM-STREAM-NEXT
call, and CANCELLATION-TOKEN propagates cooperative cancellation to the stream."
  (check-type context <context>)
  (check-type request <completion-request>)
  (let* ((provider (resolve-provider context provider-id))
         (resolved-id (provider-id provider))
         (stream
           (%call-provider-operation-once
            resolved-id
            (lambda ()
              (let ((result (provider-stream-v2 provider request)))
                (unless (typep result '<llm-stream>)
                  (error 'provider-response-error
                         :provider-id resolved-id
                         :code :invalid-stream
                         :message (format nil "Provider ~S returned ~S, which is not an <LLM-STREAM>."
                                          resolved-id result)))
                result))
            timeout)))
    (%wrap-stream-guards stream timeout resolved-id cancellation-token)))
