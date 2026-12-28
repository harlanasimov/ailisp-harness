(in-package #:ailh-llm)

;;; Model gateway middleware chain

(defgeneric process-model-request (middleware gateway request context next)
  (:documentation "Process REQUEST in CONTEXT through MIDDLEWARE, invoking NEXT for the next stage.

NEXT is a function accepting the (possibly transformed) request and returning
the terminal result (a completion response or stream). Middleware must not
execute tools."))

(defclass model-middleware ()
  ((name :initarg :name :initform "middleware" :reader model-middleware-name)
   (priority :initarg :priority :initform 100 :reader model-middleware-priority))
  (:documentation "Base class for deterministic model gateway middleware."))

(defmethod initialize-instance :after ((middleware model-middleware) &key)
  (unless (and (symbolp (model-middleware-name middleware))
               (model-middleware-name middleware))
    (error 'model-gateway-error
           :reason "Middleware name must be a non-nil symbol."
           :code :invalid-gateway-config))
  (unless (integerp (model-middleware-priority middleware))
    (error 'model-gateway-error
           :reason "Middleware priority must be an integer."
           :code :invalid-gateway-config)))

(defclass function-model-middleware (model-middleware)
  ((function :initarg :function :reader function-model-middleware-function))
  (:documentation "Adapter for function middleware (GATEWAY REQUEST CONTEXT NEXT)."))

(defun make-function-middleware (function &key (name "function-middleware") (priority 100))
  "Wrap FUNCTION as validated gateway middleware."
  (unless (functionp function)
    (error 'model-gateway-error
           :reason "Middleware function must be a function."
           :code :invalid-gateway-config))
  (make-instance 'function-model-middleware
                 :name name
                 :priority priority
                 :function function))

(defmethod process-model-request ((middleware model-middleware)
                                  gateway request context next)
  (declare (ignore middleware gateway context))
  (funcall next request))

(defmethod process-model-request ((middleware function-model-middleware)
                                  gateway request context next)
  (funcall (function-model-middleware-function middleware)
           gateway request context next))

(defclass request-validation-middleware (model-middleware)
  ()
  (:documentation "Validates request deadline state before provider invocation."))

(defun make-request-validation-middleware (&key (priority 10))
  "Create model gateway middleware validating requests."
  (make-instance 'request-validation-middleware
                 :name :request-validation
                 :priority priority))

(defmethod process-model-request ((middleware request-validation-middleware)
                                  gateway request context next)
  (declare (ignore middleware gateway))
  (let ((deadline (request-context-deadline context))
        (provider-id (or (request-context-provider-id context)
                         :unknown-provider)))
    ;; Cancellation is enforced by stream guards/provider calls so that
    ;; stream creation remains compatible with pre-cancelled tokens.
    (when (and deadline (deadline-expired-p deadline))
      (error 'provider-timeout-error
             :provider-id provider-id
             :code :timeout
             :message "Model request deadline expired before dispatch.")))
  (funcall next request))

(defclass access-policy-middleware (model-middleware)
  ((policy :initarg :policy :initform nil :reader access-policy-middleware-policy))
  (:documentation "Enforces provider access policy rules against model requests."))

(defun make-provider-access-policy-middleware (&key policy (priority 20))
  "Create model gateway middleware enforcing a PROVIDER-ACCESS-POLICY."
  (when (and policy (not (typep policy 'provider-access-policy)))
    (error 'model-gateway-error
           :reason "Access policy middleware :POLICY must be NIL or a PROVIDER-ACCESS-POLICY."
           :code :invalid-access-policy))
  (make-instance 'access-policy-middleware
                 :name :access-policy
                 :priority priority
                 :policy policy))

(defun make-access-policy-middleware (&key policy (priority 20))
  "Alias constructor for access-policy middleware."
  (make-provider-access-policy-middleware :policy policy :priority priority))

(defun %middleware-find-provider (gateway provider-id)
  (let* ((registry (or (model-gateway-provider-registry gateway)
                       (let ((context (model-gateway-context gateway)))
                         (and context (context-provider-registry context))))))
    (and registry provider-id
         (handler-case (provider-registry-find registry provider-id)
           (error () nil)))))

(defmethod process-model-request ((middleware access-policy-middleware)
                                  gateway request context next)
  (let* ((policy (or (access-policy-middleware-policy middleware)
                     (model-gateway-access-policy gateway)))
         (provider-id (request-context-provider-id context))
         (provider (%middleware-find-provider gateway provider-id)))
    (when (and policy
               (not (and provider (typep provider 'routing-provider))))
      (handler-case
          (progn
            (enforce-provider-access-policy policy request
                                            :provider provider
                                            :provider-id provider-id
                                            :model (completion-request-model request))
            (setf (request-context-access-policy-decision context)
                  (list :decision :allowed
                        :provider-id provider-id
                        :model (completion-request-model request))))
        (provider-access-denied (condition)
          (setf (request-context-access-policy-decision context)
                (list :decision :denied
                      :provider-id provider-id
                      :model (completion-request-model request)
                      :rule (provider-access-denied-rule condition)
                      :code (provider-error-code condition)))
          (error condition))
        (model-request-budget-error (condition)
          (setf (request-context-access-policy-decision context)
                (list :decision :denied
                      :provider-id provider-id
                      :model (completion-request-model request)
                      :rule :max-token-budget
                      :code (model-request-budget-error-kind condition)))
          (error condition))))
    (unless (request-context-estimated-input-tokens context)
      (setf (request-context-estimated-input-tokens context)
            (estimate-request-input-tokens request))))
  (funcall next request))

(defclass token-estimate-middleware (model-middleware)
  ()
  (:documentation "Records deterministic prompt/output token estimates on request context metadata."))

(defun make-token-estimate-middleware (&key (priority 30))
  "Create model gateway middleware estimating request tokens."
  (make-instance 'token-estimate-middleware
                 :name :token-estimate
                 :priority priority))

(defmethod process-model-request ((middleware token-estimate-middleware)
                                  gateway request context next)
  (declare (ignore middleware gateway))
  (let* ((input (estimate-request-input-tokens request))
         (max-output (or (completion-request-max-tokens request)
                         (getf (completion-request-limits request) :max-output-tokens)))
         (output (or max-output 0)))
    (setf (request-context-estimated-input-tokens context) input
          (request-context-metadata context)
          (append (list :token-estimate (list :input-tokens input
                                              :max-output-tokens max-output
                                              :total-estimate (+ input output)))
                  (request-context-metadata context))))
  (funcall next request))

(defclass budget-middleware (model-middleware)
  ()
  (:documentation "Rejects requests exceeding configured prompt/cumulative token budgets."))

(defun make-budget-middleware (&key (priority 40))
  "Create a model gateway middleware enforcing a token/cost budget."
  (make-instance 'budget-middleware
                 :name :budget
                 :priority priority))

(defmethod process-model-request ((middleware budget-middleware)
                                  gateway request context next)
  (declare (ignore middleware))
  (let ((provider-id (or (request-context-provider-id context) :unknown-provider))
        (prompt-limit (model-gateway-max-prompt-tokens gateway))
        (total-limit (model-gateway-max-total-tokens gateway)))
    (when prompt-limit
      (let ((estimate (or (request-context-estimated-input-tokens context)
                          (estimate-request-input-tokens request))))
        (when (> estimate prompt-limit)
          (error 'model-request-budget-error
                 :provider-id provider-id
                 :kind :invalid-request
                 :code :budget-exceeded
                 :message (format nil "Estimated prompt tokens ~D exceed limit ~D."
                                  estimate prompt-limit)
                 :budget-kind :prompt-tokens
                 :limit prompt-limit
                 :observed estimate))))
    (when total-limit
      (let ((observed (getf (model-gateway-stats gateway) :total-tokens)))
        (when (>= observed total-limit)
          (error 'model-request-budget-error
                 :provider-id provider-id
                 :kind :invalid-request
                 :code :budget-exceeded
                 :message (format nil "Cumulative gateway total tokens ~D reached limit ~D."
                                  observed total-limit)
                 :budget-kind :total-tokens
                 :limit total-limit
                 :observed observed)))))
  (funcall next request))

(defclass telemetry-middleware (model-middleware)
  ()
  (:documentation "Annotates request context metadata with correlation attributes."))

(defun make-telemetry-middleware (&key (priority 50))
  "Create a model gateway middleware recording telemetry."
  (make-instance 'telemetry-middleware
                 :name :telemetry
                 :priority priority))

(defmethod process-model-request ((middleware telemetry-middleware)
                                  gateway request context next)
  (declare (ignore middleware gateway))
  (setf (request-context-metadata context)
        (append (list :gateway.trace-id (request-context-trace-id context)
                      :gateway.span-id (request-context-span-id context)
                      :gateway.correlation-id (request-context-correlation-id context)
                      :gateway.request-id (request-context-id context)
                      :gateway.agent-id (request-context-agent-id context)
                      :gateway.run-id (request-context-run-id context)
                      :gateway.task-id (request-context-task-id context)
                      :gateway.runtime-id (request-context-runtime-id context))
                (request-context-metadata context)))
  (funcall next request))

(defun default-model-middleware ()
  "Return the default middleware chain in deterministic priority order.

The chain runs request validation, access policy, token estimation, budget
enforcement, and telemetry annotation in that order."
  (list (make-request-validation-middleware)
        (make-provider-access-policy-middleware)
        (make-token-estimate-middleware)
        (make-budget-middleware)
        (make-telemetry-middleware)))

;;; Gateway construction and middleware normalization

(defparameter +gateway-timeout-sentinel+ (gensym "NO-TIMEOUT-OVERRIDE"))

(defun %positive-optional-integer (value description)
  (unless (or (null value) (and (integerp value) (plusp value)))
    (error 'model-gateway-error
           :reason (format nil "~A must be NIL or a positive integer, got ~S."
                           description value)
           :code :invalid-gateway-config))
  value)

(defun %middleware-sort-key (middleware)
  (cond
    ((typep middleware 'model-middleware) (model-middleware-priority middleware))
    (t 100)))

(defun %normalize-gateway-middleware (middleware)
  (let ((items (or middleware (default-model-middleware))))
    (unless (and (listp items)
                 (every (lambda (item)
                          (or (typep item 'model-middleware)
                              (functionp item)))
                        items))
      (error 'model-gateway-error
             :reason "Gateway middleware must be a list of MODEL-MIDDLEWARE instances or functions."
             :code :invalid-gateway-config))
    (stable-sort
     (mapcar (lambda (item)
               (if (typep item 'model-middleware)
                   item
                   (make-function-middleware item)))
             items)
     #'< :key #'%middleware-sort-key)))

(defun make-model-gateway (&key (name "model-gateway")
                                context provider-registry middleware configuration
                                pricing telemetry-collector default-retry-policy
                                default-timeout max-prompt-tokens max-total-tokens
                                router access-policy provider-access-policy
                                health-registry circuit-breaker model-aliases)
  "Create a validated MODEL-GATEWAY."
  (unless (%gateway-id-string-p name)
    (error 'model-gateway-error
           :reason "Gateway name must be a non-empty single-line string."
           :code :invalid-gateway-config))
  (when (and context (not (typep context 'context)))
    (error 'model-gateway-error
           :reason "Gateway :CONTEXT must be NIL or a CONTEXT."
           :code :invalid-gateway-config))
  (when (and provider-registry (not (typep provider-registry 'provider-registry)))
    (error 'model-gateway-error
           :reason "Gateway :PROVIDER-REGISTRY must be NIL or a PROVIDER-REGISTRY."
           :code :invalid-gateway-config))
  (when (and default-retry-policy (not (typep default-retry-policy 'retry-policy)))
    (error 'model-gateway-error
           :reason "Gateway :DEFAULT-RETRY-POLICY must be NIL or a RETRY-POLICY."
           :code :invalid-gateway-config))
  (when (and default-timeout (not (and (realp default-timeout) (plusp default-timeout))))
    (error 'model-gateway-error
           :reason "Gateway :DEFAULT-TIMEOUT must be NIL or a positive real."
           :code :invalid-gateway-config))
  (when (and telemetry-collector
             (not (typep telemetry-collector 'telemetry-collector)))
    (error 'model-gateway-error
           :reason "Gateway :TELEMETRY-COLLECTOR must be NIL or a TELEMETRY-COLLECTOR."
           :code :invalid-gateway-config))
  (when (and router (not (typep router 'model-router)))
    (error 'model-gateway-error
           :reason "Gateway :ROUTER must be NIL or a MODEL-ROUTER."
           :code :invalid-gateway-config))
  (let ((effective-policy (or access-policy provider-access-policy)))
    (when (and effective-policy (not (typep effective-policy 'provider-access-policy)))
      (error 'model-gateway-error
             :reason "Gateway :ACCESS-POLICY must be NIL or a PROVIDER-ACCESS-POLICY."
             :code :invalid-gateway-config)))
  (when (and health-registry (not (typep health-registry 'provider-health-registry)))
    (error 'model-gateway-error
           :reason "Gateway :HEALTH-REGISTRY must be NIL or a PROVIDER-HEALTH-REGISTRY."
           :code :invalid-gateway-config))
  (when (and circuit-breaker
             (not (or (typep circuit-breaker 'provider-health-registry)
                      (listp circuit-breaker))))
    (error 'model-gateway-error
           :reason "Gateway :CIRCUIT-BREAKER must be NIL, a PROVIDER-HEALTH-REGISTRY, or a plist."
           :code :invalid-gateway-config))
  (when (and model-aliases
             (not (and (listp model-aliases) (evenp (length model-aliases)))))
    (error 'model-gateway-error
           :reason "Gateway :MODEL-ALIASES must be NIL or a plist/alist."
           :code :invalid-gateway-config))
  (when (and pricing
             (not (or (typep pricing 'model-pricing)
                      (functionp pricing)
                      (and (listp pricing)
                           (handler-case (progn (length pricing) t)
                             (type-error () nil))
                           (or (and (evenp (length pricing))
                                    (or (null pricing)
                                        (keywordp (first pricing))))
                               (every (lambda (entry)
                                        (and (consp entry)
                                             (consp (cdr entry))
                                             (or (symbolp (car entry))
                                                 (stringp (car entry))
                                                 (consp (car entry)))))
                                      pricing))))))
    (error 'model-gateway-error
           :reason "Gateway :PRICING must be NIL, a MODEL-PRICING, a function, a pricing plist, or an alist."
           :code :invalid-gateway-config))
  (let* ((effective-health
           (or health-registry
               (cond
                 ((null circuit-breaker) nil)
                 ((typep circuit-breaker 'provider-health-registry) circuit-breaker)
                 ((listp circuit-breaker)
                  (apply #'make-provider-health-registry circuit-breaker)))))
         (gateway
           (make-instance 'model-gateway
                          :name name
                          :context context
                          :provider-registry provider-registry
                          :middleware (%normalize-gateway-middleware middleware)
                          :configuration (copy-tree configuration)
                          :pricing pricing
                          :telemetry-collector telemetry-collector
                          :default-retry-policy default-retry-policy
                          :default-timeout default-timeout
                          :max-prompt-tokens (%positive-optional-integer
                                              max-prompt-tokens "Gateway max-prompt-tokens")
                          :max-total-tokens (%positive-optional-integer
                                             max-total-tokens "Gateway max-total-tokens")
                          :router router
                          :access-policy (or access-policy provider-access-policy)
                          :health-registry effective-health
                          :model-aliases (copy-tree model-aliases))))
    (when router
      (when (and effective-health (null (router-health-registry router)))
        (setf (slot-value router 'health-registry) effective-health))
      (when (and provider-registry (null (router-model-registry router)))
        (setf (slot-value router 'model-registry) provider-registry)))
    gateway))

(defgeneric model-gateway-for-context (gateway context provider-registry)
  (:documentation "Return a model gateway bound to CONTEXT and PROVIDER-REGISTRY.

The gateway preserves GATEWAY's name, middleware, configuration, pricing,
telemetry collector, retry/timeout settings, and token limits. Custom gateway
implementations may specialize this generic to preserve their behavior."))

(defmethod model-gateway-for-context ((gateway model-gateway)
                                      context provider-registry)
  (make-model-gateway
   :name (model-gateway-name gateway)
   :context context
   :provider-registry provider-registry
   :middleware (model-gateway-middleware gateway)
   :configuration (model-gateway-configuration gateway)
   :pricing (model-gateway-pricing gateway)
   :telemetry-collector (model-gateway-telemetry-collector gateway)
   :default-retry-policy (model-gateway-default-retry-policy gateway)
   :default-timeout (model-gateway-default-timeout gateway)
   :max-prompt-tokens (model-gateway-max-prompt-tokens gateway)
   :max-total-tokens (model-gateway-max-total-tokens gateway)
   :router (model-gateway-router gateway)
   :access-policy (model-gateway-access-policy gateway)
   :health-registry (model-gateway-health-registry gateway)
   :model-aliases (model-gateway-model-aliases gateway)))
