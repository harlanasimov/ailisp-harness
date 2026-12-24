(in-package #:ailh-control)

;;; Structured error-code reference

(defun %error-code-entry (code family category description condition-types
                          &key retryable-p cli-exit-code)
  (list :code code
        :family family
        :category category
        :description description
        :condition-types (copy-list condition-types)
        :retryable-p (not (null retryable-p))
        :cli-exit-code cli-exit-code))

(defparameter +control-error-code-reference+
  (list
   (%error-code-entry
    :invalid-request :control :client
    "Malformed request envelope, method, params, or invalid arguments."
    '("INVALID-CONTROL-REQUEST" "INVALID-CONTROL-MESSAGE")
    :cli-exit-code 2)
   (%error-code-entry
    :unsupported-version :control :protocol
    "Request declares an unsupported control protocol version."
    '("UNSUPPORTED-CONTROL-VERSION")
    :cli-exit-code 2)
   (%error-code-entry
    :unauthorized :control :auth
    "Local control auth token is missing or invalid."
    '("UNAUTHORIZED-CONTROL-REQUEST"))
   (%error-code-entry
    :unknown-method :control :protocol
    "Requested control method is not supported by the host."
    '("UNKNOWN-CONTROL-METHOD")
    :cli-exit-code 2)
   (%error-code-entry
    :invalid-cursor :control :protocol
    "Follow cursor is malformed or ahead of the event stream."
    '("INVALID-CONTROL-CURSOR"))
   (%error-code-entry
    :resync-required :control :protocol
    "Follow cursor predates retained events; request a fresh snapshot."
    '("CONTROL-RESYNC-REQUIRED"))
   (%error-code-entry
    :unknown-approval :control :not-found
    "Approval request id is unknown."
    '("UNKNOWN-APPROVAL-REQUEST")
    :cli-exit-code 3)
   (%error-code-entry
    :approval-already-decided :control :conflict
    "Approval request has already been resolved."
    '("APPROVAL-ALREADY-DECIDED"))
   (%error-code-entry
    :unknown-question :control :not-found
    "Question request id is unknown."
    '("UNKNOWN-QUESTION-REQUEST")
    :cli-exit-code 3)
   (%error-code-entry
    :question-already-answered :control :conflict
    "Question request has already been answered."
    '("QUESTION-ALREADY-ANSWERED"))
   (%error-code-entry
    :timeout :control :timeout
    "Host wait operation exceeded its timeout."
    '("CONTROL-WAIT-TIMEOUT")
    :retryable-p t)
   (%error-code-entry
    :agent-busy :control :conflict
    "Target control agent already has an active run."
    '("CONTROL-AGENT-BUSY" "AGENT-ALREADY-RUNNING")
    :retryable-p t)
   (%error-code-entry
    :transport-unavailable :control :transport
    "Optional control transport could not be started."
    '("CONTROL-TRANSPORT-UNAVAILABLE"))
   (%error-code-entry
    :transport-error :control :transport
    "Control client transport is closed or could not connect/read/write."
    '("CONTROL-CLIENT-TRANSPORT-ERROR"))
   (%error-code-entry
    :invalid-response-id :control :protocol
    "Control client received a response whose id did not match the request."
    '("CONTROL-CLIENT-ERROR"))
   (%error-code-entry
    :no-host :control :not-found
    "No default control host is installed."
    '("CONTROL-HOST-MISSING")
    :cli-exit-code 3)
   (%error-code-entry
    :not-found :control :not-found
    "Requested session, agent, kernel, or store entry was not found."
    '("UNKNOWN-SESSION" "UNKNOWN-CONTROL-ENTRY")
    :cli-exit-code 3)
   (%error-code-entry
    :composition-incompatible :control :conflict
    "Session recorded plugin composition is incompatible with current host composition."
    '("SESSION-PLUGIN-COMPOSITION-INCOMPATIBLE"))
   (%error-code-entry
    :failed :control :runtime
    "A harness domain error occurred while handling the request."
    '("HARNESS-ERROR"))
   (%error-code-entry
    :internal-error :control :runtime
    "Unexpected internal error while handling the request."
    '("ERROR"))
   ;; Canonical LLM provider error kinds exposed for diagnostics consumers.
   (%error-code-entry
    :timeout :provider :timeout
    "Provider request timed out."
    '("PROVIDER-TIMEOUT-ERROR")
    :retryable-p t)
   (%error-code-entry
    :rate-limit :provider :rate-limit
    "Provider rate limit was exceeded; retry-after may be present."
    '("PROVIDER-RATE-LIMIT-ERROR")
    :retryable-p t)
   (%error-code-entry
    :transient :provider :transient
    "Provider transient/5xx failure."
    '("PROVIDER-TRANSIENT-ERROR")
    :retryable-p t)
   (%error-code-entry
    :authentication :provider :auth
    "Provider authentication or authorization failed."
    '("PROVIDER-AUTHENTICATION-ERROR" "CREDENTIAL-NOT-FOUND"))
   (%error-code-entry
    :invalid-request :provider :client
    "Provider rejected the request as invalid."
    '("PROVIDER-INVALID-REQUEST-ERROR"))
   (%error-code-entry
    :no-eligible-target :provider :client
    "No model route target satisfies feature requirements or is available."
    '("PROVIDER-INVALID-REQUEST-ERROR"))
   (%error-code-entry
    :context-overflow :provider :client
    "Provider reported request context overflow."
    '("PROVIDER-CONTEXT-OVERFLOW-ERROR"))
   (%error-code-entry
    :response :provider :response
    "Provider returned a malformed or unexpected response."
    '("PROVIDER-RESPONSE-ERROR"))
   (%error-code-entry
    :unexpected :provider :runtime
    "Provider adapter encountered an unexpected failure."
    '("PROVIDER-UNEXPECTED-ERROR"))
   (%error-code-entry
    :generic :provider :runtime
    "Generic provider error without a more specific kind."
    '("PROVIDER-ERROR")))
  "Documented control and provider error-code reference.")

(defun control-error-code-reference ()
  "Return a fresh copy of the structured control/provider error-code reference."
  (copy-tree +control-error-code-reference+))

(defun control-error-code-find (code)
  "Return the documented entry for CODE, or NIL."
  (find code +control-error-code-reference+
        :key (lambda (entry) (getf entry :code))
        :test #'eq))
