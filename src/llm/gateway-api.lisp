(in-package #:ailh-llm)

;;; Public gateway API

(defun gateway-complete (gateway request &key provider-id
                                             (retry-policy nil retry-policy-supplied-p)
                                             (timeout nil timeout-supplied-p)
                                             cancellation-token request-context policy
                                             kernel-context
                                             sleep-function deadline)
  "Complete REQUEST through GATEWAY. Returns (values response request-context)."
  (check-type gateway model-gateway)
  (check-type request completion-request)
  (%gateway-check-open gateway)
  (let* ((retry (if retry-policy-supplied-p
                    retry-policy
                    (model-gateway-default-retry-policy gateway)))
         (effective-timeout (if timeout-supplied-p
                                timeout
                                (model-gateway-default-timeout gateway)))
         (target (multiple-value-list
                  (gateway-resolve-request-target
                   gateway request provider-id :policy policy)))
         (provider (first target))
         (request (second target))
         (provider-id (third target))
         (context (%gateway-prepare-context gateway provider provider-id request
                                               request-context cancellation-token
                                               deadline nil policy kernel-context))
         (span (%gateway-start-request-span gateway context "model.request" :complete))
         (operation :complete))
    (handler-case
        (let* ((terminal
                 (lambda (processed-request)
                   (%gateway-invoke-with-retry
                    gateway provider processed-request context operation
                    retry effective-timeout cancellation-token sleep-function)))
               (response
                 (progn
                   (emit-model-event gateway context
                                     +model-request-started-event-type+
                                     :status :started)
                   (call-with-model-request-fiber
                    context
                    (lambda ()
                      (with-telemetry-context
                          ((request-context-telemetry-context context))
                        (%gateway-run-middleware gateway request context terminal)))
                    :name "model-request-complete"))))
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
          (emit-model-event gateway context
                            +model-request-completed-event-type+
                            :status :completed)
          (values response context))
      (error (condition)
        (%gateway-record-failure gateway context condition :operation operation)
        (%gateway-finish-request-span
         gateway context span
         (if (typep condition 'model-request-cancelled) :cancelled :error)
         :operation operation)
        (emit-model-event gateway context
                          +model-request-failed-event-type+
                          :status (if (typep condition 'model-request-cancelled)
                                      :cancelled :failed)
                          :condition condition)
        (error condition)))))

(defun gateway-stream (gateway request &key provider-id
                                           (retry-policy nil retry-policy-supplied-p)
                                           (timeout nil timeout-supplied-p)
                                           cancellation-token request-context policy
                                           kernel-context
                                           sleep-function deadline)
  "Start a streamed REQUEST through GATEWAY. Returns (values stream request-context)."
  (check-type gateway model-gateway)
  (check-type request completion-request)
  (%gateway-check-open gateway)
  (let* ((retry (if retry-policy-supplied-p
                    retry-policy
                    (model-gateway-default-retry-policy gateway)))
         (effective-timeout (if timeout-supplied-p
                                timeout
                                (model-gateway-default-timeout gateway)))
         (operation :stream)
         (target (multiple-value-list
                  (gateway-resolve-request-target
                   gateway request provider-id :policy policy)))
         (provider (first target))
         (request (second target))
         (provider-id (third target))
         (context (%gateway-prepare-context gateway provider provider-id request
                                               request-context cancellation-token
                                               deadline t policy kernel-context))
         (span (%gateway-start-request-span gateway context "model.request" operation))
         (stream nil))
    (handler-case
        (let ((terminal
                (lambda (processed-request)
                  (%gateway-invoke-with-retry
                   gateway provider processed-request context operation
                   retry effective-timeout cancellation-token sleep-function))))
          (emit-model-event gateway context
                            +model-request-started-event-type+
                            :status :started)
          (setf stream
                (call-with-model-request-fiber
                 context
                 (lambda ()
                   (with-telemetry-context
                       ((request-context-telemetry-context context))
                     (%gateway-run-middleware gateway request context terminal)))
                 :name "model-request-stream"))
          (unless (typep stream 'llm-stream)
            (error 'provider-response-error
                   :provider-id (provider-id provider)
                   :message (format nil "Gateway received ~S, not an LLM-STREAM."
                                    stream)))
          (let ((wrapped (%make-gateway-llm-stream
                          gateway request context stream span operation)))
            (emit-model-event gateway context
                              +model-stream-started-event-type+
                              :status :started)
            (values wrapped context)))
      (error (condition)
        (%gateway-record-failure gateway context condition :operation operation)
        (%gateway-finish-request-span
         gateway context span
         (if (typep condition 'model-request-cancelled) :cancelled :error)
         :operation operation)
        (emit-model-event gateway context
                          +model-request-failed-event-type+
                          :status (if (typep condition 'model-request-cancelled)
                                      :cancelled :failed)
                          :condition condition)
        (error condition)))))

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
      ((and (symbolp model-reference)
            (not (gateway-find-provider gateway model-reference))
            (gateway-model-alias gateway model-reference))
       (let ((alias (gateway-model-alias gateway model-reference)))
         (setf provider-id (or (getf alias :provider-id) (getf alias :provider))
               model (getf alias :model))))
      ((symbolp model-reference)
       (setf provider-id model-reference))
      ((stringp model-reference)
       (let ((alias (gateway-model-alias gateway model-reference)))
         (if alias
             (setf provider-id (or (getf alias :provider-id)
                                   (getf alias :provider))
                   model (or (getf alias :model) model-reference))
             (setf model model-reference))))
      (t
       (%gateway-invalid
        (format nil "Invalid model reference ~S." model-reference)
        :invalid-request)))
    (when (and model (null provider-id))
      (let ((alias (gateway-model-alias gateway model)))
        (when alias
          (setf provider-id (or (getf alias :provider-id)
                                (getf alias :provider))
                model (or (getf alias :model) model)))))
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
          :circuit-breaker (gateway-circuit-snapshot gateway)
          :access-policy (let ((policy (model-gateway-access-policy gateway)))
                           (and policy (provider-access-policy-data policy)))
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

(defun model-gateway-complete (gateway request &key context policy)
  "RFC-0006 wrapper around GATEWAY-COMPLETE using CONTEXT and POLICY."
  (gateway-complete gateway request :request-context context :policy policy))

(defun model-gateway-stream (gateway request &key context policy)
  "RFC-0006 wrapper around GATEWAY-STREAM using CONTEXT and POLICY."
  (gateway-stream gateway request :request-context context :policy policy))

(defun model-gateway-resolve-model (gateway model-reference &key context)
  "RFC-0006 wrapper around GATEWAY-RESOLVE-MODEL."
  (declare (ignore context))
  (gateway-resolve-model gateway model-reference))

(defun model-gateway-health (gateway)
  "RFC-0006 wrapper around GATEWAY-HEALTH."
  (gateway-health gateway))

(defun model-gateway-close (gateway)
  "RFC-0006 wrapper around GATEWAY-CLOSE."
  (gateway-close gateway))


;;; Context installation helpers

(defun install-model-gateway (context gateway)
  "Install GATEWAY as CONTEXT's :MODEL-GATEWAY service and return GATEWAY."
  (check-type context context)
  (check-type gateway model-gateway)
  (context-install-service context :model-gateway gateway)
  gateway)

(defun context-model-gateway (context)
  "Return the model gateway resolved for CONTEXT.
Signal MODEL-GATEWAY-MISSING when no gateway is available."
  (check-type context context)
  (multiple-value-bind (gateway found-p)
      (context-resolve-service context :model-gateway)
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
