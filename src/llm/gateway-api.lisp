(in-package #:ailh-llm)

;;; Public gateway API

(defun gateway-complete (gateway request &key provider-id
                                             (retry-policy nil retry-policy-supplied-p)
                                             (timeout nil timeout-supplied-p)
                                             cancellation-token request-context policy
                                             sleep-function deadline)
  "Complete REQUEST through GATEWAY. Returns (values response request-context)."
  (check-type gateway model-gateway)
  (check-type request completion-request)
  (%gateway-check-open gateway)
  (let* ((provider (%gateway-top-provider gateway provider-id))
         (retry (if retry-policy-supplied-p
                    retry-policy
                    (model-gateway-default-retry-policy gateway)))
         (effective-timeout (if timeout-supplied-p
                                timeout
                                (model-gateway-default-timeout gateway)))
         (context (%gateway-prepare-context gateway provider provider-id request
                                               request-context cancellation-token
                                               deadline nil policy))
         (span (%gateway-start-request-span gateway context "model.request" :complete))
         (operation :complete))
    (handler-case
        (let* ((terminal
                 (lambda (processed-request)
                   (%gateway-invoke-with-retry
                    gateway provider processed-request context operation
                    retry effective-timeout cancellation-token sleep-function)))
               (response
                 (with-telemetry-context
                     ((request-context-telemetry-context context))
                   (%gateway-run-middleware gateway request context terminal))))
          (unless (typep response 'completion-response)
            (error 'provider-response-error
                   :provider-id (provider-id provider)
                   :message (format nil "Gateway received ~S, not a COMPLETION-RESPONSE."
                                    response)))
          (multiple-value-bind (usage usage-source cost)
              (%gateway-account-complete gateway context request response)
            (%gateway-finish-request-span
             gateway context span :ok
             :response response
             :usage usage
             :usage-source usage-source
             :cost cost
             :operation operation))
          (values response context))
      (error (condition)
        (%gateway-record-failure gateway context condition :operation operation)
        (%gateway-finish-request-span
         gateway context span
         (if (typep condition 'model-request-cancelled) :cancelled :error)
         :operation operation)
        (error condition)))))

(defun gateway-stream (gateway request &key provider-id
                                           (retry-policy nil retry-policy-supplied-p)
                                           (timeout nil timeout-supplied-p)
                                           cancellation-token request-context policy
                                           sleep-function deadline stream-v2)
  "Start a streamed REQUEST through GATEWAY. Returns (values stream request-context)."
  (check-type gateway model-gateway)
  (check-type request completion-request)
  (%gateway-check-open gateway)
  (let* ((provider (%gateway-top-provider gateway provider-id))
         (retry (if retry-policy-supplied-p
                    retry-policy
                    (model-gateway-default-retry-policy gateway)))
         (effective-timeout (if timeout-supplied-p
                                timeout
                                (model-gateway-default-timeout gateway)))
         (operation (if stream-v2 :stream-v2 :stream))
         (context (%gateway-prepare-context gateway provider provider-id request
                                               request-context cancellation-token
                                               deadline t policy))
         (span (%gateway-start-request-span gateway context "model.request" operation))
         (stream nil))
    (handler-case
        (let ((terminal
                (lambda (processed-request)
                  (%gateway-invoke-with-retry
                   gateway provider processed-request context operation
                   retry effective-timeout cancellation-token sleep-function))))
          (setf stream
                (with-telemetry-context
                    ((request-context-telemetry-context context))
                  (%gateway-run-middleware gateway request context terminal)))
          (unless (typep stream 'llm-stream)
            (error 'provider-response-error
                   :provider-id (provider-id provider)
                   :message (format nil "Gateway received ~S, not an LLM-STREAM."
                                    stream)))
          (let ((wrapped (%make-gateway-llm-stream
                          gateway request context stream span operation)))
            (values wrapped context)))
      (error (condition)
        (%gateway-record-failure gateway context condition :operation operation)
        (%gateway-finish-request-span
         gateway context span
         (if (typep condition 'model-request-cancelled) :cancelled :error)
         :operation operation)
        (error condition)))))

(defun gateway-stream-v2 (gateway request &rest arguments)
  "Start a streaming protocol v2 request through GATEWAY."
  (apply #'gateway-stream gateway request :stream-v2 t arguments))

(defun gateway-resolve-model (gateway model-reference)
  "Resolve MODEL-REFERENCE to a plist describing provider, model, capability, and route status.

MODEL-REFERENCE may be a plist (:PROVIDER-ID ... :MODEL ...), a provider id
symbol, or a model id string shared by a registered provider."
  (check-type gateway model-gateway)
  (%gateway-check-open gateway)
  (let* ((registry (%gateway-effective-registry gateway))
         (provider-id nil)
         (model nil))
    (cond
      ((and (listp model-reference) (keywordp (first model-reference)))
       (setf provider-id (getf model-reference :provider-id)
             model (getf model-reference :model)))
      ((symbolp model-reference)
       (setf provider-id model-reference))
      ((stringp model-reference)
       (setf model model-reference))
      (t
       (%gateway-invalid
        (format nil "Invalid model reference ~S." model-reference)
        :invalid-request)))
    (let* ((provider (if provider-id
                         (provider-registry-find registry provider-id)
                         (find-if (lambda (candidate)
                                    (or (equal model
                                               (getf (provider-config-summary candidate)
                                                     :model))
                                        (and model
                                             (provider-model-capability
                                              candidate model))))
                                  (provider-registry-providers registry))))
           (resolved-id (or provider-id (and provider (provider-id provider))))
           (effective-model
             (or model
                 (and provider
                      (let ((summary-model
                              (getf (provider-config-summary provider) :model)))
                        (and (stringp summary-model) summary-model)))))
           (capability (and provider
                            (stringp effective-model)
                            (provider-model-capability provider effective-model))))
      (unless provider
        (error 'unknown-provider :provider-id (or provider-id :unknown)))
      (unless (and (stringp effective-model) (plusp (length effective-model)))
        (error 'provider-invalid-request-error
               :provider-id resolved-id
               :kind :invalid-request
               :code :unknown-model
               :message (format nil "Could not resolve a model for provider ~S."
                                resolved-id)))
      (list :provider-id resolved-id
            :provider provider
            :model effective-model
            :capability capability
            :route-p (typep provider 'routing-provider)))))

(defun gateway-health (gateway)
  "Return a safe health/diagnostic plist for GATEWAY."
  (check-type gateway model-gateway)
  (let ((registry (handler-case (%gateway-effective-registry gateway)
                    (error () nil)))
        (collector (%gateway-collector gateway)))
    (list :ok (not (eq (gateway-state gateway) :closed))
          :name (model-gateway-name gateway)
          :state (gateway-state gateway)
          :closed-p (eq (gateway-state gateway) :closed)
          :provider-ids (and registry (provider-registry-ids registry))
          :route-provider-ids
          (and registry
               (loop for provider in (provider-registry-providers registry)
                     when (typep provider 'routing-provider)
                       collect (provider-id provider)))
          :middleware (mapcar (lambda (middleware)
                                (if (typep middleware 'model-middleware)
                                    (list :name (model-middleware-name middleware)
                                          :priority (model-middleware-priority middleware))
                                    (list :name :function :priority 100)))
                              (model-gateway-middleware gateway))
          :telemetry-collector-health (and collector
                                            (telemetry-collector-health collector))
          :stats (model-gateway-stats gateway))))

(defun gateway-close (gateway)
  "Close GATEWAY, rejecting subsequent calls."
  (check-type gateway model-gateway)
  (setf (gateway-state gateway) :closed)
  gateway)

(defun gateway-pricing (gateway provider-id model)
  "Return the resolved MODEL-PRICING for GATEWAY/PROVIDER-ID/MODEL, or NIL."
  (check-type gateway model-gateway)
  (%gateway-resolve-pricing gateway provider-id model))

;;; Context installation helpers

(defun install-model-gateway (context gateway)
  "Install GATEWAY in CONTEXT and return GATEWAY."
  (check-type context context)
  (check-type gateway model-gateway)
  (context-set context +model-gateway-context-key+ gateway))

(defun context-model-gateway (context)
  "Return the model gateway resolved for CONTEXT.

Resolution uses CONTEXT's authoritative service registry when bound and only
falls back to the legacy context key for standalone compatibility contexts.
Signal MODEL-GATEWAY-MISSING when no gateway is available. Use
INSTALL-DEFAULT-MODEL-GATEWAY or INSTALL-MODEL-GATEWAY for standalone helpers."
  (check-type context context)
  (multiple-value-bind (gateway found-p)
      (context-resolve-service context :model-gateway
                               :compatibility-key +model-gateway-context-key+)
    (cond
      ((not found-p) (error 'model-gateway-missing))
      ((typep gateway 'model-gateway) gateway)
      (t
       (error 'model-gateway-error
              :reason (format nil "Context model gateway must be a MODEL-GATEWAY, got ~S."
                              gateway)
              :code :invalid-gateway-config)))))

(defun %gateway-for-context (context)
  (context-model-gateway context))

(defun install-default-model-gateway (context &rest options)
  "Standalone helper creating and installing a default MODEL-GATEWAY in CONTEXT.

OPTIONS are passed to MAKE-MODEL-GATEWAY with :CONTEXT supplied by CONTEXT.
Returns the installed gateway."
  (check-type context context)
  (install-model-gateway
   context
   (apply #'make-model-gateway :context context options)))

;;; Routing provider adapter methods delegate to the gateway route engine

(defmethod provider-complete ((provider routing-provider) request)
  (check-type request completion-request)
  (let* ((registry (%routing-provider-registry provider))
         (gateway (make-model-gateway :provider-registry registry
                                      :middleware nil)))
    (gateway-complete gateway request
                      :provider-id (provider-id provider)
                      :retry-policy nil)))

(defmethod provider-stream ((provider routing-provider) request)
  (check-type request completion-request)
  (let* ((registry (%routing-provider-registry provider))
         (gateway (make-model-gateway :provider-registry registry
                                      :middleware nil)))
    (gateway-stream gateway request
                    :provider-id (provider-id provider)
                    :retry-policy nil)))

(defmethod provider-stream-v2 ((provider routing-provider) request)
  (check-type request completion-request)
  (let* ((registry (%routing-provider-registry provider))
         (gateway (make-model-gateway :provider-registry registry
                                      :middleware nil)))
    (gateway-stream gateway request
                    :provider-id (provider-id provider)
                    :retry-policy nil
                    :stream-v2 t)))
