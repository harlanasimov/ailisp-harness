(in-package #:ailh-tests)

(in-suite :ailh-llm-resilience)

;;; Task 4: request context, middleware, routing, resilience, access policy

(defclass resilience-provider (fake-provider)
  ((model-capabilities :initarg :model-capabilities
                       :initform nil
                       :accessor resilience-provider-model-capabilities)
   (idempotency-support :initarg :idempotency-support
                        :initform nil
                        :accessor resilience-provider-idempotency-support)
   (summary-model :initarg :summary-model
                  :initform nil
                  :accessor resilience-provider-summary-model)
   (priority :initarg :priority
             :initform 100
             :accessor resilience-provider-priority)
   (base-url :initarg :base-url
             :initform nil
             :accessor resilience-provider-base-url)))

(defmethod provider-model-capabilities ((provider resilience-provider))
  (copy-list (resilience-provider-model-capabilities provider)))

(defmethod provider-model-capability ((provider resilience-provider) model)
  (find model (resilience-provider-model-capabilities provider)
        :key #'model-capability-model
        :test #'string=))

(defmethod ailh-llm:provider-supports-idempotency-p ((provider resilience-provider))
  (not (null (resilience-provider-idempotency-support provider))))

(defmethod provider-config-summary ((provider resilience-provider))
  (let ((capability (first (resilience-provider-model-capabilities provider))))
    (append
     (list :kind :fake
           :provider-id (provider-id provider)
           :model (or (resilience-provider-summary-model provider)
                      (and capability (model-capability-model capability)))
           :priority (resilience-provider-priority provider))
     (when (resilience-provider-base-url provider)
       (list :base-url (resilience-provider-base-url provider))))))

(defun resilience-make-provider (&key (id :resilience)
                                      responses stream-responses
                                      capabilities idempotency-support
                                      summary-model (priority 100) base-url)
  (make-instance 'resilience-provider
                 :id id
                 :responses (copy-list responses)
                 :stream-responses (copy-list stream-responses)
                 :model-capabilities (copy-list capabilities)
                 :idempotency-support idempotency-support
                 :summary-model summary-model
                 :priority priority
                 :base-url base-url))

(defun resilience-context (&rest providers)
  (let ((context (make-context)))
    (install-provider-registry
     context
     (make-provider-registry :providers (copy-list providers)))
    context))

(defun resilience-request (&key (model "m") (content "hello")
                                (metadata nil) (extensions nil) (limits nil)
                                (modalities nil) (response-format :text)
                                (max-tokens nil))
  (make-model-request
   :model model
   :messages (list (make-user-message content))
   :response-format response-format
   :modalities modalities
   :limits limits
   :max-tokens max-tokens
   :metadata metadata
   :extensions extensions))

(test resilience-request-context-propagation
  (let* ((capability (make-model-capability :model "m"))
         (provider (resilience-make-provider
                    :id :resilience-a :responses '("ok")
                    :capabilities (list capability)))
         (context (resilience-context provider))
         (gateway (make-model-gateway
                   :context context
                   :access-policy
                   (ailh-llm:make-provider-access-policy
                    :allowed-providers '(:resilience-a))))
         (request (resilience-request
                   :metadata '(:request-id "req-1"
                               :correlation-id "corr-1"
                               :trace-id "trace-1"
                               :span-id "span-1"
                               :parent-span-id "parent-1"
                               :agent-id :agent-1
                               :run-id :run-1
                               :task-id :task-1
                               :runtime-id :runtime-1
                               :session-id :session-1
                               :idempotency-key "idem-1")
                   :limits '(:timeout 1.0))))
    (is (equal '(:request-validation :access-policy :token-estimate
                 :budget :telemetry)
               (mapcar #'ailh-llm:model-middleware-name
                       (ailh-llm:model-gateway-middleware gateway))))
    (multiple-value-bind (response request-context)
        (gateway-complete gateway request :provider-id :resilience-a)
      (is (typep response 'completion-response))
      (is (string= "req-1" (request-context-id request-context)))
      (is (string= "corr-1"
                   (ailh-llm:request-context-correlation-id request-context)))
      (is (string= "trace-1"
                   (ailh-llm:request-context-trace-id request-context)))
      (is (not (null (ailh-llm:request-context-span-id request-context))))
      (is (string= "span-1"
                   (ailh-llm:request-context-parent-span-id request-context)))
      (is (string= "AGENT-1" (ailh-llm:request-context-agent-id request-context)))
      (is (string= "RUN-1" (ailh-llm:request-context-run-id request-context)))
      (is (string= "TASK-1" (ailh-llm:request-context-task-id request-context)))
      (is (string= "RUNTIME-1"
                   (ailh-llm:request-context-runtime-id request-context)))
      (is (string= "SESSION-1"
                   (ailh-llm:request-context-session-id request-context)))
      (is (string= "idem-1"
                   (ailh-llm:request-context-idempotency-key request-context)))
      (is (not (null (ailh-llm:request-context-deadline request-context))))
      (is (eq :completed
              (ailh-llm:request-context-execution-status request-context)))
      (is (null (ailh-llm:request-context-uncertain-execution-p request-context)))
      (is (plusp (ailh-llm:request-context-estimated-input-tokens request-context)))
      (is (eq :allowed
              (getf (ailh-llm:request-context-access-policy-decision request-context)
                    :decision)))
      (let ((metadata (request-context-metadata request-context)))
        (is (not (null (getf metadata :token-estimate))))
        (is (string= "req-1" (getf metadata :gateway.request-id)))
        (is (string= "RUNTIME-1" (getf metadata :gateway.runtime-id)))
        (is (string= "AGENT-1" (getf metadata :gateway.agent-id))))
      (let ((data (model-request-context-data request-context)))
        (is (string= "req-1" (getf data :request-id)))
        (is (string= "idem-1" (getf data :idempotency-key)))
        (is (eq :completed (getf data :execution-status))))))
  ;; Explicit request-context identity wins over request metadata hints.
  (let* ((provider (resilience-make-provider :id :resilience-a :responses '("ok")))
         (context (resilience-context provider))
         (gateway (make-model-gateway :context context))
         (explicit (make-model-request-context
                    :request-id "explicit-req"
                    :trace-id "explicit-trace"
                    :correlation-id "explicit-corr"
                    :provider-id :resilience-a))
         (request (resilience-request
                   :metadata '(:request-id "ignored-req"
                               :trace-id "ignored-trace"
                               :correlation-id "ignored-corr"))))
    (multiple-value-bind (response request-context)
        (gateway-complete gateway request :provider-id :resilience-a
                          :request-context explicit)
      (is (typep response 'completion-response))
      (is (string= "explicit-req" (request-context-id request-context)))
      (is (string= "explicit-trace"
                   (ailh-llm:request-context-trace-id request-context)))
      (is (string= "explicit-corr"
                   (ailh-llm:request-context-correlation-id request-context))))))

(test resilience-middleware-deterministic-order-and-limits
  (let* ((provider (resilience-make-provider :id :resilience-m :responses '("ok")))
         (context (resilience-context provider))
         (seen '())
         (observer (make-function-middleware
                    (lambda (gateway request request-context next)
                      (declare (ignore gateway))
                      (push (list :priority 35
                                  :estimate
                                  (ailh-llm:request-context-estimated-input-tokens
                                   request-context)
                                  :decision
                                  (getf (ailh-llm:request-context-access-policy-decision
                                         request-context)
                                        :decision))
                            seen)
                      (funcall next request))
                    :name :observer :priority 35))
         (gateway (make-model-gateway
                   :context context
                   :access-policy
                   (ailh-llm:make-provider-access-policy
                    :allowed-providers '(:resilience-m))
                   :middleware (append (ailh-llm:default-model-middleware)
                                       (list observer)))))
    (multiple-value-bind (response request-context)
        (gateway-complete gateway (resilience-request) :provider-id :resilience-m)
      (is (typep response 'completion-response))
      (is (eq :completed
              (ailh-llm:request-context-execution-status request-context))))
    (is (= 1 (length seen)))
    (is (plusp (getf (first seen) :estimate)))
    (is (eq :allowed (getf (first seen) :decision))))
  ;; Deterministic priority ordering for supplied middleware.
  (let* ((provider (resilience-make-provider :id :resilience-order :responses '("ok")))
         (context (resilience-context provider))
         (order '())
         (gateway
           (make-model-gateway
            :context context
            :middleware
            (list (make-function-middleware
                   (lambda (g r c n) (declare (ignore g c)) (push :third order) (funcall n r))
                   :name :third :priority 30)
                  (make-function-middleware
                   (lambda (g r c n) (declare (ignore g c)) (push :first order) (funcall n r))
                   :name :first :priority 10)
                  (make-function-middleware
                   (lambda (g r c n) (declare (ignore g c)) (push :second order) (funcall n r))
                   :name :second :priority 20)))))
    (gateway-complete gateway (resilience-request) :provider-id :resilience-order)
    (is (equal '(:third :second :first) order)))
  ;; Expired request deadline is rejected by validation middleware.
  (let* ((provider (resilience-make-provider :id :resilience-deadline :responses '("late")))
         (context (resilience-context provider))
         (gateway (make-model-gateway :context context))
         (request-context
           (make-model-request-context
            :deadline (make-platform-deadline 0.01)
            :provider-id :resilience-deadline)))
    (platform-sleep 0.02)
    (signals provider-timeout-error
      (gateway-complete gateway (resilience-request)
                        :provider-id :resilience-deadline
                        :request-context request-context))
    (is (null (fake-provider-calls provider))))
  ;; Cancelled requests do not reach the provider.
  (let* ((provider (resilience-make-provider :id :resilience-cancel :responses '("never")))
         (context (resilience-context provider))
         (gateway (make-model-gateway :context context))
         (token (make-cancellation-token)))
    (cancel-cancellation-token token "stop")
    (signals ailh-llm:model-request-cancelled
      (gateway-complete gateway (resilience-request)
                        :provider-id :resilience-cancel
                        :cancellation-token token))
    (is (null (fake-provider-calls provider))))
  ;; Prompt token budget is enforced after token estimation.
  (let* ((provider (resilience-make-provider :id :resilience-budget :responses '("never")))
         (context (resilience-context provider))
         (gateway (make-model-gateway :context context :max-prompt-tokens 1))
         (condition nil))
    (handler-case
        (progn
          (gateway-complete gateway
                            (resilience-request :content "this is a long prompt")
                            :provider-id :resilience-budget)
          (fail "Expected budget error."))
      (model-request-budget-error (error)
        (setf condition error)))
    (is (eq :prompt-tokens
            (ailh-llm:model-request-budget-error-kind condition)))
    (is (null (fake-provider-calls provider)))))

(test resilience-router-alias-strategies-and-constraints
  (let* ((capability-one
           (make-model-capability
            :model "m1" :supports-structured-output-p nil
            :metadata '(:cost 5 :latency 2)))
         (capability-two
           (make-model-capability
            :model "m2" :supports-structured-output-p t
            :metadata '(:cost 1 :latency 5)))
         (priority-provider
           (resilience-make-provider
            :id :priority-p :responses '("priority")
            :capabilities (list capability-one)
            :priority 10))
         (budget-provider
           (resilience-make-provider
            :id :budget-p :responses '("budget")
            :capabilities (list capability-two)
            :priority 20))
         (context (resilience-context priority-provider budget-provider))
         (registry (context-provider-registry context))
         (alias '("fast" (:provider-id :budget-p :model "m2")))
         (priority-router
           (ailh-llm:make-model-router
            :model-registry registry
            :policies (list (ailh-llm:make-routing-policy
                             :name :priority :strategy :priority))))
         (cost-router
           (ailh-llm:make-model-router
            :model-registry registry
            :policies (list (ailh-llm:make-routing-policy
                             :name :cost :strategy :cost))))
         (gateway-priority
           (make-model-gateway :context context :router priority-router
                               :model-aliases alias))
         (gateway-cost
           (make-model-gateway :context context :router cost-router
                               :model-aliases alias)))
    ;; Alias resolves model and provider without an explicit provider id.
    (multiple-value-bind (response request-context)
        (gateway-complete gateway-priority (resilience-request :model "fast"))
      (is (string= "budget"
                   (message-content (completion-response-message response))))
      (is (eq :budget-p (request-context-selected-provider request-context)))
      (is (string= "m2" (request-context-selected-model request-context))))
    (is (= 1 (length (fake-provider-calls budget-provider))))
    (is (null (fake-provider-calls priority-provider)))
    ;; gateway-resolve-model resolves aliases.
    (let ((resolved (gateway-resolve-model gateway-priority "fast")))
      (is (eq :budget-p (getf resolved :provider-id)))
      (is (string= "m2" (getf resolved :model))))
    ;; Priority routing selects the lower priority value.
    (fake-provider-clear-calls priority-provider)
    (fake-provider-clear-calls budget-provider)
    (multiple-value-bind (response request-context)
        (gateway-complete gateway-priority (resilience-request :model "needs-route"))
      (is (string= "priority"
                   (message-content (completion-response-message response))))
      (is (eq :priority-p (request-context-selected-provider request-context))))
    ;; Cost routing selects the cheapest candidate.
    (multiple-value-bind (response request-context)
        (gateway-complete gateway-cost (resilience-request :model "needs-route"))
      (is (string= "budget"
                   (message-content (completion-response-message response))))
      (is (eq :budget-p (request-context-selected-provider request-context))))
    ;; Request-required capabilities filter candidates and prevent downgrade.
    (fake-provider-clear-calls priority-provider)
    (fake-provider-clear-calls budget-provider)
    (multiple-value-bind (response request-context)
        (gateway-complete gateway-cost
                          (resilience-request :model "needs-route"
                                              :response-format :json))
      (is (string= "budget"
                   (message-content (completion-response-message response))))
      (is (eq :budget-p (request-context-selected-provider request-context))))
    (is (null (fake-provider-calls priority-provider)))
    ;; Policy constraints fail when no candidate can satisfy required features.
    (let* ((capability-missing
             (make-model-capability :model "m3" :supports-structured-output-p nil))
           (only-provider
             (resilience-make-provider
              :id :only-p :responses '("never")
              :capabilities (list capability-missing)))
           (single-context (resilience-context only-provider))
           (router (ailh-llm:make-model-router
                    :model-registry (context-provider-registry single-context)
                    :policies
                    (list (ailh-llm:make-routing-policy
                           :name :structured :strategy :priority
                           :constraints '(:required-features (:structured-output))))))
           (single-gateway
             (make-model-gateway :context single-context :router router)))
      (signals ailh-llm:routing-error
        (gateway-complete single-gateway
                          (resilience-request :model "any"
                                              :response-format :json)))
      (is (null (fake-provider-calls only-provider))))
    ;; Direct provider capability validation rejects unsupported features.
    (signals model-capability-error
      (gateway-complete gateway-priority
                        (resilience-request :model "m1" :response-format :json)
                        :provider-id :priority-p))))

(test resilience-circuit-breaker-and-half-open-recovery
  (let* ((now 0)
         (health (ailh-llm:make-provider-health-registry
                  :failure-threshold 2
                  :open-duration 10.0
                  :observation-window 60.0
                  :now-function (lambda () now)))
         (capability (make-model-capability :model "m"))
         (provider (resilience-make-provider
                    :id :circuit :capabilities (list capability)
                    :responses (list (make-provider-error :transient :circuit)
                                     (make-provider-error :transient :circuit)
                                     "recovered")))
         (context (resilience-context provider))
         (gateway (make-model-gateway :context context :health-registry health))
         (request (resilience-request :model "m")))
    (signals provider-transient-error
      (gateway-complete gateway request :provider-id :circuit
                        :retry-policy nil))
    (is (eq :degraded
            (ailh-llm:provider-health-registry-state health :circuit :model "m")))
    (signals provider-transient-error
      (gateway-complete gateway request :provider-id :circuit
                        :retry-policy nil))
    (is (eq :open
            (ailh-llm:provider-health-registry-state health :circuit :model "m")))
    (is (= 2 (length (fake-provider-calls provider))))
    (handler-case
        (progn
          (gateway-complete gateway request :provider-id :circuit
                            :retry-policy nil)
          (fail "Expected circuit-open error."))
      (ailh-llm:provider-circuit-open (condition)
        (is (eq :circuit-open (provider-error-code condition)))))
    (is (= 2 (length (fake-provider-calls provider))))
    (let ((snapshot (getf (gateway-health gateway) :circuit-breaker)))
      (is (not (null snapshot)))
      (is (eq :open
              (getf (first (getf snapshot :entries)) :state))))
    (setf now 11)
    (is (eq :half-open
            (ailh-llm:provider-health-registry-state health :circuit :model "m")))
    (multiple-value-bind (response request-context)
        (gateway-complete gateway request :provider-id :circuit
                          :retry-policy nil)
      (is (string= "recovered"
                   (message-content (completion-response-message response))))
      (is (eq :completed
              (ailh-llm:request-context-execution-status request-context))))
    (is (eq :healthy
            (ailh-llm:provider-health-registry-state health :circuit :model "m")))
    (is (= 3 (length (fake-provider-calls provider))))))

(test resilience-fallback-and-no-silent-capability-downgrade
  (let* ((primary
           (resilience-make-provider
            :id :primary
            :responses (list (make-provider-error :timeout :primary))
            :capabilities (list (make-model-capability
                                 :model "pm" :supports-structured-output-p t))))
         (backup
           (resilience-make-provider
            :id :backup :responses '("backup-ok")
            :capabilities (list (make-model-capability
                                 :model "bm" :supports-structured-output-p t))))
         (context (resilience-context primary backup))
         (registry (context-provider-registry context))
         (route (make-routing-provider
                 :id :route :registry registry
                 :targets (list (make-model-route-target
                                 :provider-id :primary :model "pm")
                                (make-model-route-target
                                 :provider-id :backup :model "bm"))
                 :fallback-on '(:timeout :provider-timeout)))
         (gateway (make-model-gateway :context context))
         (request (resilience-request :model "pm"
                                      :response-format :json)))
    (provider-registry-register registry route)
    (multiple-value-bind (response request-context)
        (gateway-complete gateway request :provider-id :route
                          :retry-policy nil)
      (is (string= "backup-ok"
                   (message-content (completion-response-message response))))
      (is (= 1 (request-context-fallback-count request-context)))
      (is (eq :backup (request-context-selected-provider request-context))))
    (is (string= "bm"
                 (request-model (getf (first (fake-provider-calls backup))
                                      :request)))))
  ;; Fallback must not silently downgrade a required capability.
  (let* ((primary
           (resilience-make-provider
            :id :primary
            :responses (list (make-provider-error :timeout :primary))
            :capabilities (list (make-model-capability
                                 :model "pm" :supports-structured-output-p t))))
         (weak-backup
           (resilience-make-provider
            :id :weak-backup :responses '("never")
            :capabilities (list (make-model-capability
                                 :model "wm" :supports-structured-output-p nil))))
         (context (resilience-context primary weak-backup))
         (registry (context-provider-registry context))
         (route (make-routing-provider
                 :id :route :registry registry
                 :targets (list (make-model-route-target
                                 :provider-id :primary :model "pm")
                                (make-model-route-target
                                 :provider-id :weak-backup :model "wm"))
                 :fallback-on '(:timeout :provider-timeout)))
         (gateway (make-model-gateway :context context))
         (request (resilience-request :model "pm"
                                      :response-format :json)))
    (provider-registry-register registry route)
    (signals model-capability-error
      (gateway-complete gateway request :provider-id :route
                        :retry-policy nil))
    (is (null (fake-provider-calls weak-backup)))))

(test resilience-idempotency-and-uncertain-execution
  ;; Timeout without idempotency key is not retried and is marked uncertain.
  (let* ((provider
           (resilience-make-provider
            :id :retry-unsafe
            :responses (list (make-provider-error :timeout :retry-unsafe) "ok")))
         (context (resilience-context provider))
         (gateway (make-model-gateway :context context))
         (request-context
           (make-model-request-context :provider-id :retry-unsafe))
         (request (resilience-request :model "m")))
    (signals provider-timeout-error
      (gateway-complete gateway request :provider-id :retry-unsafe
                        :retry-policy (make-retry-policy
                                       :max-attempts 3 :base-delay 0.01)
                        :sleep-function (lambda (delay) (declare (ignore delay)))
                        :request-context request-context))
    (is (= 1 (length (fake-provider-calls provider))))
    (is (ailh-llm:request-context-uncertain-execution-p request-context))
    (is (eq :provider-timeout
            (ailh-llm:request-context-uncertain-execution-reason request-context)))
    (is (eq :uncertain
            (ailh-llm:request-context-execution-status request-context))))
  ;; Idempotency key allows bounded retry and clears uncertainty on success.
  (let* ((provider
           (resilience-make-provider
            :id :retry-keyed
            :responses (list (make-provider-error :transport :retry-keyed) "ok")))
         (context (resilience-context provider))
         (gateway (make-model-gateway :context context))
         (request (resilience-request
                   :model "m"
                   :metadata '(:idempotency-key "idemp-1")))
         (sleeps '()))
    (multiple-value-bind (response request-context)
        (gateway-complete gateway request :provider-id :retry-keyed
                          :retry-policy (make-retry-policy
                                         :max-attempts 3 :base-delay 0.01)
                          :sleep-function (lambda (delay) (push delay sleeps)))
      (is (string= "ok"
                   (message-content (completion-response-message response))))
      (is (= 2 (length (fake-provider-calls provider))))
      (is (= 1 (request-context-retry-count request-context)))
      (is (string= "idemp-1"
                   (ailh-llm:request-context-idempotency-key request-context)))
      (is (null (ailh-llm:request-context-uncertain-execution-p request-context)))
      (is (eq :completed
              (ailh-llm:request-context-execution-status request-context))))
    (is (= 1 (length sleeps))))
  ;; Provider idempotency support allows retry without a caller key.
  (let* ((provider
           (resilience-make-provider
            :id :retry-capable :idempotency-support t
            :responses (list (make-provider-error :timeout :retry-capable) "ok")))
         (context (resilience-context provider))
         (gateway (make-model-gateway :context context)))
    (multiple-value-bind (response request-context)
        (gateway-complete gateway (resilience-request :model "m")
                          :provider-id :retry-capable
                          :retry-policy (make-retry-policy
                                         :max-attempts 2 :base-delay 0.01)
                          :sleep-function (lambda (delay) (declare (ignore delay))))
      (is (string= "ok"
                   (message-content (completion-response-message response))))
      (is (= 2 (length (fake-provider-calls provider))))
      (is (= 1 (request-context-retry-count request-context)))))
  ;; Provider timeout bounds a slow provider and remains deterministic offline.
  (let* ((provider
           (resilience-make-provider
            :id :slow
            :responses (list (list :delay 0.5 :content "late"))))
         (context (resilience-context provider))
         (gateway (make-model-gateway :context context))
         (request-context (make-model-request-context :provider-id :slow)))
    (signals provider-timeout-error
      (gateway-complete gateway (resilience-request :model "m")
                        :provider-id :slow
                        :retry-policy nil
                        :timeout 0.05
                        :request-context request-context))
    (is (= 1 (length (fake-provider-calls provider))))
    (is (ailh-llm:request-context-uncertain-execution-p request-context))))

(test resilience-access-policy-redaction-and-cost-accounting
  (let* ((capability (make-model-capability :model "local-m"))
         (allowed-provider
           (resilience-make-provider
            :id :allowed :summary-model "local-m"
            :responses '("allowed-ok")
            :capabilities (list capability)
            :base-url "http://127.0.0.1:9000"))
         (blocked-provider
           (resilience-make-provider
            :id :blocked :summary-model "blocked-m"
            :responses '("never")
            :base-url "https://api.example.com"))
         (local-provider
           (resilience-make-provider
            :id :local :summary-model "local-m"
            :responses '("local-ok")
            :capabilities (list (make-model-capability :model "local-m"))
            :base-url "http://localhost:9000"))
         (context (resilience-context
                   allowed-provider blocked-provider local-provider))
         (policy (ailh-llm:make-provider-access-policy
                  :denied-providers '(:blocked)
                  :denied-models '("denied-model")
                  :allowed-modalities '(:text)
                  :allowed-classifications '(:public)
                  :max-request-cost 5
                  :max-token-budget 20
                  :allow-network-p nil))
         (gateway (make-model-gateway :context context :access-policy policy)))
    ;; Denied provider is rejected by access policy middleware.
    (handler-case
        (progn
          (gateway-complete gateway
                            (resilience-request :model "blocked-m")
                            :provider-id :blocked)
          (fail "Expected access denial."))
      (ailh-llm:provider-access-denied (condition)
        (is (eq :denied-providers
                (ailh-llm:provider-access-denied-rule condition)))))
    (is (null (fake-provider-calls blocked-provider)))
    ;; Denied model.
    (handler-case
        (progn
          (gateway-complete gateway
                            (resilience-request :model "denied-model")
                            :provider-id :local)
          (fail "Expected model denial."))
      (ailh-llm:provider-access-denied (condition)
        (is (eq :denied-models
                (ailh-llm:provider-access-denied-rule condition)))))
    ;; Disallowed output modality.
    (handler-case
        (progn
          (gateway-complete gateway
                            (resilience-request :model "local-m"
                                                :modalities '(:image))
                            :provider-id :local)
          (fail "Expected modality denial."))
      (ailh-llm:provider-access-denied (condition)
        (is (eq :allowed-modalities
                (ailh-llm:provider-access-denied-rule condition)))))
    ;; Classification restriction.
    (handler-case
        (progn
          (gateway-complete gateway
                            (resilience-request
                             :model "local-m"
                             :metadata '(:data-classification :restricted))
                            :provider-id :local)
          (fail "Expected classification denial."))
      (ailh-llm:provider-access-denied (condition)
        (is (eq :allowed-classifications
                (ailh-llm:provider-access-denied-rule condition)))))
    ;; Request cost limit.
    (handler-case
        (progn
          (gateway-complete gateway
                            (resilience-request :model "local-m"
                                                :limits '(:max-cost 10))
                            :provider-id :local)
          (fail "Expected cost denial."))
      (ailh-llm:provider-access-denied (condition)
        (is (eq :max-request-cost
                (ailh-llm:provider-access-denied-rule condition)))))
    ;; Token budget from access policy.
    (handler-case
        (progn
          (gateway-complete gateway
                            (resilience-request :model "local-m"
                                                :max-tokens 50)
                            :provider-id :local)
          (fail "Expected access-policy token budget error."))
      (model-request-budget-error (condition)
        (is (eq :access-policy-tokens
                (ailh-llm:model-request-budget-error-kind condition)))))
    ;; External network denied while loopback provider is permitted.
    (let* ((network-policy (ailh-llm:make-provider-access-policy
                            :allow-network-p nil))
           (network-gateway
             (make-model-gateway :context context :access-policy network-policy)))
      (multiple-value-bind (response request-context)
          (gateway-complete network-gateway
                            (resilience-request :model "local-m")
                            :provider-id :local)
        (is (string= "local-ok"
                     (message-content (completion-response-message response))))
        (is (eq :allowed
                (getf (ailh-llm:request-context-access-policy-decision
                       request-context)
                      :decision))))
      (handler-case
          (progn
            (gateway-complete network-gateway
                              (resilience-request :model "blocked-m")
                              :provider-id :blocked)
            (fail "Expected external-network denial."))
        (ailh-llm:provider-access-denied (condition)
          (is (eq :external-network
                  (ailh-llm:provider-access-denied-rule condition)))))))
  ;; Sensitive redaction helpers.
  (is (string= "api_key=[REDACTED]"
               (ailh-llm:redact-sensitive-text "api_key=sk-secret123")))
  (is (string= "hello [REDACTED] world"
               (ailh-llm:redact-sensitive-text "hello secret-value world"
                                               '("secret-value"))))
  (is (string= "Bearer [REDACTED]"
               (ailh-llm:redact-sensitive-text "Bearer abc123")))
  (let ((redacted (ailh-llm:redact-sensitive-data
                   '(:api-key "sk-123"
                     :authorization "Bearer x"
                     :metadata (:password "p" :prompt "hello")))))
    (is (equal "[REDACTED]" (getf redacted :api-key)))
    (is (equal "[REDACTED]" (getf redacted :authorization)))
    (is (equal "[REDACTED]" (getf (getf redacted :metadata) :password)))
    (is (equal "hello" (getf (getf redacted :metadata) :prompt))))
  ;; Retry diagnostics are redacted.
  (let* ((diagnostics (make-recording-diagnostics))
         (context (make-context))
         (provider
           (resilience-make-provider
            :id :redact
            :responses (list (make-provider-error
                              :transient :redact
                              :message "failed token=sk-secret-value")
                             "ok")))
         (gateway (make-model-gateway :context context))
         (request-context (make-model-request-context
                           :provider-id :redact
                           :idempotency-key "idem-redact")))
    (install-provider-registry
     context (make-provider-registry :providers (list provider)))
    (setf (context-diagnostics-sink context) diagnostics)
    (gateway-complete gateway (resilience-request :model "m")
                      :provider-id :redact
                      :retry-policy (make-retry-policy
                                     :max-attempts 2 :base-delay 0.01)
                      :sleep-function (lambda (delay) (declare (ignore delay)))
                      :request-context request-context)
    (let ((entries (recording-diagnostics-entries diagnostics)))
      (is (not (null entries)))
      (is (notany (lambda (entry)
                    (search "sk-secret-value"
                            (prin1-to-string entry)))
                  entries))
      (is (some (lambda (entry)
                  (search "[REDACTED]" (getf entry :message)))
                entries))))
  ;; Provider vs estimated usage and cost accounting fields.
  (let* ((provider
           (resilience-make-provider
            :id :cost :summary-model "cost-model"
            :responses (list (list :content "cost"
                                   :usage '(:prompt-tokens 1000
                                            :completion-tokens 500
                                            :cached-input-tokens 200
                                            :total-tokens 1500)))))
         (context (resilience-context provider))
         (gateway (make-model-gateway
                   :context context
                   :pricing (make-model-pricing
                             :input-per-million 1.0
                             :output-per-million 2.0))))
    (multiple-value-bind (response request-context)
        (gateway-complete gateway
                          (resilience-request :model "cost-model")
                          :provider-id :cost)
      (is (typep response 'completion-response))
      (is (eq :provider (request-context-usage-source request-context)))
      (let ((cost (request-context-cost request-context)))
        (is (getf cost :available-p))
        (is (getf cost :estimated-p))
        (is (= 1000 (getf cost :prompt-tokens)))
        (is (= 500 (getf cost :completion-tokens)))
        (is (= 200 (getf cost :cached-input-tokens)))
        (is (approx= 0.002 (getf cost :total-cost)))))
    ;; Missing usage is marked estimated and priced as estimated.
    (let* ((estimated-provider
             (resilience-make-provider
              :id :estimated :summary-model "estimated-model"
              :responses '("estimated")))
           (estimated-context (resilience-context estimated-provider))
           (estimated-gateway
             (make-model-gateway
              :context estimated-context
              :pricing (make-model-pricing :input-per-million 1.0
                                           :output-per-million 1.0))))
      (multiple-value-bind (response request-context)
          (gateway-complete estimated-gateway
                            (resilience-request :model "estimated-model")
                            :provider-id :estimated)
        (is (typep response 'completion-response))
        (is (eq :estimated (request-context-usage-source request-context)))
        (is (getf (request-context-cost request-context) :estimated-p))))))
