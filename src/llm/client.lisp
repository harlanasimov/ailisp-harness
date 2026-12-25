(in-package #:ailh-llm)

;;; Context convenience API: every model call routes through MODEL-GATEWAY

(defun %gateway-required (context)
  (check-type context context)
  (%gateway-for-context context))

(defun complete-with-context (context provider-id request &key
                              (retry-policy (make-retry-policy))
                              timeout
                              (sleep-function #'sleep))
  "Resolve PROVIDER-ID from CONTEXT and complete REQUEST through the model gateway.

Applies RETRY-POLICY, per-attempt TIMEOUT, and SLEEP-FUNCTION for backoff
delays. Retries are reported through context diagnostics. Returns the
provider's COMPLETION-RESPONSE after validating its type."
  (check-type context context)
  (check-type request completion-request)
  (gateway-complete (%gateway-required context)
                    request
                    :provider-id provider-id
                    :retry-policy retry-policy
                    :timeout timeout
                    :sleep-function sleep-function))

(defun complete-once-with-context (context provider-id request &key timeout)
  "Resolve PROVIDER-ID from CONTEXT and perform one gateway completion attempt.

This helper performs no retry scheduling; callers such as the agent runtime
own durable attempt boundaries. TIMEOUT bounds the single attempt and provider
errors are normalized like CALL-WITH-RETRY."
  (check-type context context)
  (check-type request completion-request)
  (gateway-complete (%gateway-required context)
                    request
                    :provider-id provider-id
                    :retry-policy nil
                    :timeout timeout))

(defun stream-with-context (context provider-id request &key
                            (retry-policy (make-retry-policy))
                            timeout
                            cancellation-token
                            (sleep-function #'sleep))
  "Resolve PROVIDER-ID from CONTEXT and start a stream through the model gateway.

Applies RETRY-POLICY and TIMEOUT while establishing the stream. When TIMEOUT is
non-NIL, each LLM-STREAM-NEXT call is also bounded by TIMEOUT. Returns an
LLM-STREAM."
  (check-type context context)
  (check-type request completion-request)
  (gateway-stream (%gateway-required context)
                  request
                  :provider-id provider-id
                  :retry-policy retry-policy
                  :timeout timeout
                  :cancellation-token cancellation-token
                  :sleep-function sleep-function))

(defun stream-once-with-context (context provider-id request &key timeout
                                                              cancellation-token)
  "Resolve PROVIDER-ID from CONTEXT and start one gateway stream attempt.

This helper performs no retry scheduling. TIMEOUT bounds stream setup and each
subsequent LLM-STREAM-NEXT call when non-NIL."
  (check-type context context)
  (check-type request completion-request)
  (gateway-stream (%gateway-required context)
                  request
                  :provider-id provider-id
                  :retry-policy nil
                  :timeout timeout
                  :cancellation-token cancellation-token))

(defun stream-v2-once-with-context (context provider-id request &key timeout
                                                                    cancellation-token)
  "Resolve PROVIDER-ID and start one single-attempt v2 gateway stream.

Providers implementing only v1 PROVIDER-STREAM are adapted by the default
PROVIDER-STREAM-V2 protocol adapter. This helper performs no retry scheduling;
TIMEOUT bounds setup and each LLM-STREAM-NEXT call, and CANCELLATION-TOKEN
propagates cooperative cancellation to the stream."
  (check-type context context)
  (check-type request completion-request)
  (gateway-stream-v2 (%gateway-required context)
                     request
                     :provider-id provider-id
                     :retry-policy nil
                     :timeout timeout
                     :cancellation-token cancellation-token))
