(in-package #:ailh-execution-core)

(defclass execution-service ()
  ((name :initarg :name
         :initform "execution-service"
         :reader execution-service-name)
   (backend-registry :initarg :backend-registry
                     :initform nil
                     :accessor execution-service-backend-registry)
   (profiles :initform (make-hash-table :test #'equal)
             :reader %execution-service-profiles)
   (profile-order :initform nil
                  :accessor %execution-service-profile-order)
   (default-profile :initarg :default-profile
                    :initform nil
                    :accessor execution-service-default-profile)
   (security-manager :initarg :security-manager
                     :initform nil
                     :accessor execution-service-security-manager)
   (security-pipeline :initarg :security-pipeline
                      :initform nil
                      :accessor execution-service-security-pipeline)
   (usage-ledger :initarg :usage-ledger
                 :initform nil
                 :accessor execution-service-usage-ledger)
   (approval-hook :initarg :approval-hook
                  :initform nil
                  :accessor execution-service-approval-hook)
   (approval-policy :initarg :approval-policy
                    :initform :ask
                    :accessor execution-service-approval-policy)
   (approval-timeout :initarg :approval-timeout
                     :initform nil
                     :accessor execution-service-approval-timeout)
   (governance-hooks :initarg :governance-hooks
                     :initform nil
                     :accessor execution-service-governance-hooks)
   (audit-sink :initarg :audit-sink
               :initform nil
               :accessor execution-service-audit-sink)
   (event-bus :initarg :event-bus
              :initform nil
              :accessor execution-service-event-bus)
   (effect-pipeline :initarg :effect-pipeline
                    :initform nil
                    :accessor execution-service-effect-pipeline)
   (isolation-provider :initarg :isolation-provider
                       :initform nil
                       :accessor execution-service-isolation-provider)
   (idempotency-max-records :initarg :idempotency-max-records
                            :initform 1000
                            :reader execution-service-idempotency-max-records)
   (idempotency-results :initform (make-hash-table :test #'equal)
                        :reader %execution-service-idempotency-results)
   (idempotency-order :initform nil
                      :accessor %execution-service-idempotency-order)
   (sessions :initform (make-hash-table :test #'equal)
             :reader %execution-service-sessions)
   (session-order :initform nil
                  :accessor %execution-service-session-order)
   (active-executions :initform (make-hash-table :test #'equal)
                      :reader %execution-service-active-executions)
   (active-order :initform nil
                 :accessor %execution-service-active-order)
   (revocation-listener :initform nil
                        :accessor %execution-service-revocation-listener)
   (closed-p :initform nil
             :accessor execution-service-closed-p)
   (lock :initform (make-lock :name "execution-service")
         :reader %execution-service-lock))
  (:documentation "Execution Service: authorization enforcement point, backend router, session lifecycle manager, and isolation-session coordinator.

Backends are held in the separate EXECUTION-BACKEND-REGISTRY. Callers submit
validated EXECUTION-REQUESTs directly via EXECUTION-SERVICE-SUBMIT or through
the protected :EXECUTION/SUBMIT Effect handler; the service authorizes via the
RFC-0023 security pipeline, resolves the Execution Profile, selects a backend
fail-closed (never downgrading isolation), creates and verifies an
ISOLATION-SESSION, enforces quotas/resource limits/idempotency, emits lifecycle
events, and returns a bounded EXECUTION-RESULT.

RFC-0023/RFC-0024 extension seam: identity/tenant/trust inputs and
governance/oversight policies attach through request inputs, capability
tokens, SECURITY-MANAGER policies, governance/approval hooks, and audit sinks.
The service and its backends only consume the final correlated security
decision, obligations, and execution profile; they never host policy or
identity logic themselves."))

;;; Registries and session lookup

(defun %execution-service-session-register (service session)
  (with-lock ((%execution-service-lock service))
    (setf (gethash (execution-session-id session)
                   (%execution-service-sessions service))
          session)
    (unless (member (execution-session-id session)
                    (%execution-service-session-order service)
                    :test #'equal)
      (setf (%execution-service-session-order service)
            (append (%execution-service-session-order service)
                    (list (execution-session-id session))))))
  session)

(defun %execution-service-bounded-sessions (service)
  (let ((max-records (execution-service-idempotency-max-records service)))
    (when (and (integerp max-records) (plusp max-records))
      (with-lock ((%execution-service-lock service))
        (let ((order (%execution-service-session-order service)))
          (when (> (length order) max-records)
            (let ((drop (subseq order 0 (- (length order) max-records))))
              (dolist (id drop)
                (remhash id (%execution-service-sessions service)))
              (setf (%execution-service-session-order service)
                    (subseq order (- (length order) max-records))))))))))

(defun execution-service-session (service execution-id)
  "Return SESSION for EXECUTION-ID, or NIL."
  (check-type service execution-service)
  (with-lock ((%execution-service-lock service))
    (or (let ((entry (gethash execution-id
                             (%execution-service-active-executions service))))
          (and entry (getf entry :session)))
        (gethash execution-id (%execution-service-sessions service)))))

(defun execution-service-sessions (service)
  "Return a snapshot list of execution sessions known to SERVICE."
  (check-type service execution-service)
  (with-lock ((%execution-service-lock service))
    (loop for id in (copy-list (%execution-service-session-order service))
          for session = (gethash id (%execution-service-sessions service))
          when session collect session)))

;;; Profiles

(defun execution-service-find-profile (service profile-id)
  "Return PROFILE-ID's registered Execution Profile in SERVICE, or NIL."
  (check-type service execution-service)
  (with-lock ((%execution-service-lock service))
    (gethash profile-id (%execution-service-profiles service))))

(defun execution-service-profiles (service)
  "Return a snapshot list of Execution Profiles registered in SERVICE."
  (check-type service execution-service)
  (with-lock ((%execution-service-lock service))
    (loop for id in (copy-list (%execution-service-profile-order service))
          for profile = (gethash id (%execution-service-profiles service))
          when profile collect profile)))

(defun %execution-service-register-profile (service profile &key replace)
  (check-type service execution-service)
  (check-type profile execution-profile)
  (let ((id (execution-profile-id profile)))
    (with-lock ((%execution-service-lock service))
      (let ((existing (gethash id (%execution-service-profiles service))))
        (when (and existing (not replace))
          (%execution-invalid-profile
           (format nil "Execution profile ~S is already registered." id)))
        (setf (gethash id (%execution-service-profiles service)) profile)
        (unless (member id (%execution-service-profile-order service) :test #'equal)
          (setf (%execution-service-profile-order service)
                (append (%execution-service-profile-order service) (list id))))))
    profile))

(defun execution-service-register-profile (service profile &key replace)
  "Register PROFILE in SERVICE and return PROFILE."
  (%execution-service-register-profile service profile :replace replace))

(defun execution-service-unregister-profile (service profile-id)
  "Remove PROFILE-ID from SERVICE and return true when removed."
  (check-type service execution-service)
  (with-lock ((%execution-service-lock service))
    (let ((existing (gethash profile-id (%execution-service-profiles service))))
      (when existing
        (remhash profile-id (%execution-service-profiles service))
        (setf (%execution-service-profile-order service)
              (remove profile-id (%execution-service-profile-order service)
                      :test #'equal)))
      (not (null existing)))))

;;; Active execution snapshots

(defun %execution-request-capability-id (request)
  (let ((token (execution-request-capability-token request)))
    (if (typep token 'capability)
        (capability-id token)
        token)))

(defun %execution-service-active-summary (entry)
  (list :execution-id (getf entry :execution-id)
        :backend-id (getf entry :backend-id)
        :capability-id (getf entry :capability-id)
        :session-id (let ((session (getf entry :session)))
                      (and session (execution-session-id session)))
        :isolation-session-id
        (let ((isolation (getf entry :isolation-session)))
          (and isolation (isolation-session-id isolation)))
        :started-at (getf entry :started-at)
        :cancel-requested-p (and (getf entry :cancel-requested-p) t)))

(defun execution-service-active-executions (service)
  "Return a snapshot list of currently active execution summaries."
  (check-type service execution-service)
  (with-lock ((%execution-service-lock service))
    (mapcar (lambda (id)
              (%execution-service-active-summary
               (gethash id (%execution-service-active-executions service))))
            (copy-list (%execution-service-active-order service)))))

(defun %execution-service-register-active (service request backend
                                           &key session isolation-session)
  (let ((id (execution-request-id request)))
    (with-lock ((%execution-service-lock service))
      (setf (gethash id (%execution-service-active-executions service))
            (list :execution-id id
                  :request request
                  :backend backend
                  :backend-id (execution-backend-id backend)
                  :capability-id (%execution-request-capability-id request)
                  :session session
                  :isolation-session isolation-session
                  :started-at (platform-monotonic-seconds)
                  :cancel-requested-p nil
                  :terminate-requested-p nil))
      (unless (member id (%execution-service-active-order service) :test #'equal)
        (setf (%execution-service-active-order service)
              (append (%execution-service-active-order service) (list id)))))
    id))

(defun %execution-service-unregister-active (service execution-id)
  (with-lock ((%execution-service-lock service))
    (remhash execution-id (%execution-service-active-executions service))
    (setf (%execution-service-active-order service)
          (remove execution-id (%execution-service-active-order service)
                  :test #'equal))))

(defun %execution-service-active-entry (service execution-id)
  (with-lock ((%execution-service-lock service))
    (gethash execution-id (%execution-service-active-executions service))))

(defun execution-service-cancel-capability (service capability-id
                                                     &key reason (terminate nil))
  "Cancel/terminate active executions authorized by CAPABILITY-ID.

Returns the list of execution ids for which backend cancellation was invoked
without error. Backend cancellation failures are isolated per execution."
  (check-type service execution-service)
  (let* ((cap-id (if (typep capability-id 'capability)
                     (capability-id capability-id)
                     capability-id))
         (targets '()))
    (with-lock ((%execution-service-lock service))
      (dolist (id (copy-list (%execution-service-active-order service)))
        (let ((entry (gethash id (%execution-service-active-executions service))))
          (when (and entry
                     (equal cap-id (getf entry :capability-id)))
            (setf (getf (gethash id (%execution-service-active-executions service))
                        :cancel-requested-p)
                  t)
            (when terminate
              (setf (getf (gethash id (%execution-service-active-executions service))
                          :terminate-requested-p)
                    t))
            (setf targets
                  (append targets (list (list id (getf entry :backend)
                                              (getf entry :request)))))))))
    (let (cancelled)
      (dolist (target targets)
        (let ((execution-id (first target))
              (backend (second target))
              (request (third target)))
          (handler-case
              (progn
                (let ((token (and request
                                  (execution-request-cancellation-token request))))
                  (when (typep token 'ailh-platform:cancellation-token)
                    (cancel-cancellation-token
                     token (or reason "capability revoked"))))
                (if terminate
                    (execution-backend-terminate backend execution-id
                                                :reason (or reason "capability revoked"))
                    (execution-backend-cancel backend execution-id
                                             :reason (or reason "capability revoked")))
                (setf cancelled (append cancelled (list execution-id))))
            (error () nil))))
      cancelled)))

(defun %execution-service-on-capability-revocation (service capability policy reason)
  (when (member policy '(:cancel-active :terminate-active) :test #'eq)
    (execution-service-cancel-capability
     service (capability-id capability)
     :reason reason
     :terminate (eq policy :terminate-active))))

(defun %install-execution-service-revocation-listener (service)
  (let* ((manager (execution-service-security-manager service))
         (listener
           (lambda (capability policy reason)
             (%execution-service-on-capability-revocation
              service capability policy reason))))
    (when manager
      (register-capability-revocation-listener manager listener))
    (setf (%execution-service-revocation-listener service)
          (and manager (cons manager listener)))))

(defun %remove-execution-service-revocation-listener (service)
  (let ((entry (%execution-service-revocation-listener service)))
    (when entry
      (unregister-capability-revocation-listener (car entry) (cdr entry))))
  (setf (%execution-service-revocation-listener service) nil))

;;; Construction and validation

(defmethod initialize-instance :after ((service execution-service) &key backends)
  (unless (%non-empty-string-p (execution-service-name service))
    (%execution-invalid-backend "Execution service name must be a non-empty string."))
  (let ((profile (execution-service-default-profile service)))
    (unless (or (null profile) (typep profile 'execution-profile))
      (%execution-invalid-backend
       "Execution service default profile must be NIL or an EXECUTION-PROFILE.")))
  (let ((manager (execution-service-security-manager service)))
    (cond
      ((null manager)
       (error 'security-manager-missing))
      ((not (typep manager 'security-manager))
       (%execution-invalid-backend
        (format nil "Execution service security manager must be a SECURITY-MANAGER, got ~S."
                manager)))))
  (let ((ledger (execution-service-usage-ledger service)))
    (unless (or (null ledger) (typep ledger 'execution-usage-ledger))
      (%execution-invalid-backend
       "Execution service usage ledger must be NIL or an EXECUTION-USAGE-LEDGER."))
    (unless ledger
      (setf (execution-service-usage-ledger service)
            (make-execution-usage-ledger))))
  (let ((approval-policy (execution-service-approval-policy service))
        (approval-timeout (execution-service-approval-timeout service)))
    (unless (member approval-policy '(:ask :never :defer) :test #'eq)
      (%execution-invalid-backend
       (format nil "Execution service approval policy must be :ASK, :NEVER, or :DEFER, got ~S."
               approval-policy)))
    (unless (or (null approval-timeout)
                (and (realp approval-timeout) (plusp approval-timeout)))
      (%execution-invalid-backend
       "Execution service approval timeout must be NIL or a positive real.")))
  (let ((max-records (execution-service-idempotency-max-records service)))
    (unless (and (integerp max-records) (plusp max-records))
      (%execution-invalid-backend
       "Execution service idempotency-max-records must be a positive integer.")))
  (let ((registry (execution-service-backend-registry service)))
    (cond
      ((null registry)
       (setf (execution-service-backend-registry service)
             (make-execution-backend-registry
              :backends (copy-list backends))))
      ((not (typep registry 'execution-backend-registry))
       (%execution-invalid-backend
        "Execution service backend registry must be NIL or an EXECUTION-BACKEND-REGISTRY."))
      (backends
       (dolist (backend backends)
         (execution-backend-registry-register
          registry backend :replace nil)))))
  (let ((event-bus (execution-service-event-bus service))
        (effect-pipeline (execution-service-effect-pipeline service)))
    (when (and event-bus (not (typep event-bus 'event-bus)))
      (%execution-invalid-backend
       "Execution service event-bus must be NIL or an EVENT-BUS."))
    (when (and effect-pipeline (not (typep effect-pipeline 'effect-pipeline)))
      (%execution-invalid-backend
       "Execution service effect-pipeline must be NIL or an EFFECT-PIPELINE.")))
  (let ((provider (execution-service-isolation-provider service)))
    (when (and provider (not (typep provider 'isolation-provider)))
      (%execution-invalid-backend
       "Execution service isolation-provider must be NIL or an ISOLATION-PROVIDER.")))
  ;; Built-in profiles are always available; an explicit default wins.
  (dolist (profile (list (make-default-execution-profile)
                         (make-trusted-internal-execution-profile)
                         (make-restricted-shell-execution-profile)
                         (make-browser-sandbox-execution-profile)
                         (make-container-sandbox-execution-profile)
                         (make-remote-worker-execution-profile)))
    (unless (execution-service-find-profile service (execution-profile-id profile))
      (%execution-service-register-profile service profile)))
  (let ((default (execution-service-default-profile service)))
    (when default
      (%execution-service-register-profile service default :replace t)))
  (setf (execution-service-approval-hook service)
        (normalize-security-approval-hook
         (execution-service-approval-hook service))
        (execution-service-governance-hooks service)
        (normalize-security-governance-hooks
         (or (execution-service-governance-hooks service) '())))
  (when (and (execution-service-audit-sink service)
             (not (or (functionp (execution-service-audit-sink service))
                      (and (symbolp (execution-service-audit-sink service))
                           (fboundp (execution-service-audit-sink service))))))
    (%execution-invalid-backend
     "Execution service audit sink must be NIL, a function, or an fbound symbol."))
  (%install-execution-service-revocation-listener service))

(defun make-execution-service (&key (name "execution-service") backends
                                    backend-registry default-profile
                                    security-manager security-pipeline usage-ledger
                                    approval-hook (approval-policy :ask)
                                    approval-timeout governance-hooks audit-sink
                                    event-bus effect-pipeline isolation-provider
                                    (idempotency-max-records 1000))
  "Create an EXECUTION-SERVICE with explicit SECURITY-MANAGER or SECURITY-PIPELINE.

Signals SECURITY-MANAGER-MISSING when neither a manager nor a pipeline service
can supply one."
  (when (and security-pipeline
             (not (typep security-pipeline 'security-pipeline-service)))
    (%execution-invalid-backend
     (format nil "Execution service security pipeline must be NIL or a SECURITY-PIPELINE-SERVICE, got ~S."
             security-pipeline)))
  (let ((effective-manager
          (or security-manager
              (and security-pipeline
                   (security-pipeline-service-security-manager security-pipeline)))))
    (when (and security-manager security-pipeline
               (not (eq security-manager
                        (security-pipeline-service-security-manager
                         security-pipeline))))
      (%execution-invalid-backend
       "Execution service security manager must match the security pipeline service manager."))
    (when backends
      (unless (listp backends)
        (%execution-invalid-backend "Execution service backends must be a list."))
      (dolist (backend backends)
        (unless (typep backend 'execution-backend)
          (%execution-invalid-backend
           (format nil "Expected an EXECUTION-BACKEND, got ~S." backend)))))
    (when backend-registry
      (unless (typep backend-registry 'execution-backend-registry)
        (%execution-invalid-backend
         "Execution service backend-registry must be NIL or an EXECUTION-BACKEND-REGISTRY.")))
    (make-instance 'execution-service
                   :name name
                   :backends (copy-list backends)
                   :backend-registry backend-registry
                   :default-profile default-profile
                   :security-manager effective-manager
                   :security-pipeline security-pipeline
                   :usage-ledger usage-ledger
                   :approval-hook approval-hook
                   :approval-policy approval-policy
                   :approval-timeout approval-timeout
                   :governance-hooks governance-hooks
                   :audit-sink audit-sink
                   :event-bus event-bus
                   :effect-pipeline effect-pipeline
                   :isolation-provider isolation-provider
                   :idempotency-max-records idempotency-max-records)))

;;; Backend registry delegation

(defun execution-service-register-backend (service backend &key replace)
  "Register BACKEND in SERVICE's registry."
  (check-type service execution-service)
  (check-type backend execution-backend)
  (when (execution-service-closed-p service)
    (error 'execution-backend-unavailable
           :reason "Execution service is closed."))
  (execution-backend-registry-register
   (execution-service-backend-registry service) backend :replace replace))

(defun execution-service-unregister-backend (service backend-id)
  "Remove BACKEND-ID from SERVICE and return true when removed."
  (check-type service execution-service)
  (execution-backend-registry-unregister
   (execution-service-backend-registry service) backend-id))

(defun execution-service-find-backend (service backend-id)
  "Return BACKEND-ID's backend in SERVICE, or NIL."
  (check-type service execution-service)
  (execution-backend-registry-find
   (execution-service-backend-registry service) backend-id))

(defun execution-service-backends (service)
  "Return a snapshot list of backends registered in SERVICE."
  (check-type service execution-service)
  (execution-backend-registry-backends
   (execution-service-backend-registry service)))

(defun select-execution-backend (service request)
  "Select a backend from SERVICE for REQUEST fail-closed.

When REQUEST specifies :BACKEND-ID, that backend must exist, support the
operation, be available, and meet the required isolation level. Otherwise the
first available backend that supports the operation and required isolation
level is selected. A backend that would lower the required isolation level is
never selected; isolated selection failure signals EXECUTION-ISOLATION-UNSUPPORTED."
  (check-type service execution-service)
  (check-type request execution-request)
  (let* ((operation (execution-request-operation request))
         (requested-id (execution-request-backend-id request))
         (profile (or (execution-request-profile request)
                      (and (execution-request-profile-id request)
                           (execution-service-find-profile
                            service (execution-request-profile-id request)))
                      (execution-service-default-profile service)))
         (required (execution-required-isolation-level profile request)))
    (if requested-id
        (let ((backend (execution-service-find-backend service requested-id)))
          (unless backend
            (error 'execution-backend-unavailable
                   :backend-id requested-id
                   :reason "Requested execution backend is not registered."))
          (unless (backend-supports-operation-p backend operation)
            (error 'unsupported-execution-operation
                   :operation operation
                   :backend-id requested-id
                   :reason "Requested backend does not support the operation."))
          (unless (backend-available-p backend)
            (error 'execution-backend-unavailable
                   :backend-id requested-id
                   :reason "Requested backend is not available."))
          (when (and required
                     (not (backend-supports-isolation-level-p backend required)))
            (error 'execution-isolation-unsupported
                   :backend-id requested-id
                   :required-level required
                   :backend-level (backend-declared-isolation-level backend)
                   :reason (format nil "Requested backend ~S declares isolation ~S below required ~S."
                                   requested-id
                                   (backend-declared-isolation-level backend)
                                   required)))
          backend)
        (let* ((operation-candidates
                 (remove-if-not
                  (lambda (backend)
                    (and (backend-available-p backend)
                         (backend-supports-operation-p backend operation)))
                  (execution-service-backends service)))
               (selected
                 (find-if (lambda (backend)
                            (or (null required)
                                (backend-supports-isolation-level-p backend required)))
                          operation-candidates)))
          (cond
            (selected selected)
            (operation-candidates
             (error 'execution-isolation-unsupported
                    :backend-id nil
                    :required-level required
                    :backend-level (backend-declared-isolation-level
                                    (first operation-candidates))
                    :reason (format nil "No available backend supports operation ~S at required isolation level ~S."
                                    operation required)))
            (t
             (error 'execution-backend-unavailable
                    :reason (format nil "No available backend supports operation ~S."
                                    operation))))))))

;;; Health and security decision helpers

(defgeneric execution-service-health (service)
  (:documentation "Return a plist summarizing SERVICE, its backends, profiles, and sessions."))

(defmethod execution-service-health ((service execution-service))
  (let* ((registry (execution-service-backend-registry service))
         (entries (mapcar #'backend-health
                          (execution-service-backends service)))
         (profiles (mapcar #'execution-profile-id
                           (execution-service-profiles service))))
    (list :name (execution-service-name service)
          :closed-p (execution-service-closed-p service)
          :default-profile (let ((profile (execution-service-default-profile service)))
                             (and profile (execution-profile-id profile)))
          :profiles profiles
          :security-manager (let ((manager (execution-service-security-manager service)))
                              (and manager (security-manager-name manager)))
          :usage-ledger (execution-usage-ledger-snapshot
                         (execution-service-usage-ledger service))
          :backends entries
          :backend-count (length entries)
          :backend-registry
          (and registry (execution-backend-registry-data registry))
          :active-executions (length (execution-service-active-executions service))
          :session-count (length (execution-service-sessions service))
          :isolation-provider
          (let ((provider (execution-service-isolation-provider service)))
            (and provider (isolation-provider-capabilities provider)))
          :healthy-p (and (not (execution-service-closed-p service))
                          (every (lambda (entry) (not (null (getf entry :healthy))))
                                 entries)))))

(defun %execution-decision-timeout-constraint (decision)
  (let ((result nil))
    (dolist (key '(:timeout :timeout-seconds :max-timeout :max-wall-clock-time))
      (let ((value (policy-decision-constraint decision key)))
        (when (and (realp value) (plusp value))
          (setf result (if result (min result value) value)))))
    result))

(defun %execution-merge-resource-limit (limits key value)
  (let ((existing (getf limits key)))
    (setf (getf limits key)
          (if (and (realp existing) (< existing value))
              existing
              value))
    limits))

(defparameter +execution-decision-resource-keys+
  '(:max-output-bytes :max-wall-clock-time :max-cpu-time :max-memory-bytes
    :max-disk-bytes :max-network-bytes :max-process-count
    :max-file-descriptors :max-open-files :max-artifacts :max-turns
    :max-tool-calls :max-tokens :max-executions))

(defun %execution-decision-resource-limits (decision request-limits)
  (let ((limits (copy-tree request-limits)))
    (dolist (key +execution-decision-resource-keys+)
      (let ((value (policy-decision-constraint decision key)))
        (when (and (realp value) (plusp value))
          (setf limits (%execution-merge-resource-limit limits key value)))))
    (let ((output-limit (policy-decision-constraint decision :output-limit-bytes)))
      (when (and (realp output-limit) (plusp output-limit))
        (setf limits (%execution-merge-resource-limit
                      limits :max-output-bytes output-limit))))
    (let ((nested (policy-decision-constraint decision :resource-limits)))
      (when (and (listp nested)
                 (handler-case (progn (length nested) t)
                   (type-error () nil)))
        (loop for (key value) on nested by #'cddr
              when (and (member key +execution-decision-resource-keys+ :test #'eq)
                        (realp value)
                        (plusp value))
                do (setf limits
                         (%execution-merge-resource-limit limits key value)))))
    limits))

(defun %execution-request-deadline-seconds (request)
  "Return the remaining seconds represented by REQUEST's deadline, or NIL."
  (let ((deadline (execution-request-deadline request)))
    (cond
      ((null deadline) nil)
      ((typep deadline 'ailh-platform:deadline)
       (deadline-remaining deadline))
      ((realp deadline) deadline)
      (t nil))))

(defun %execution-request-with-decision-constraints (request decision)
  (let* ((decision-timeout (%execution-decision-timeout-constraint decision))
         (request-timeout (execution-request-timeout request))
         (deadline-seconds (%execution-request-deadline-seconds request))
         (effective-timeout
           (reduce (lambda (left right)
                     (cond ((null left) right)
                           ((null right) left)
                           (t (min left right))))
                   (list request-timeout decision-timeout deadline-seconds)
                   :initial-value nil))
         (request-limits (execution-request-resource-limits request))
         (effective-limits
           (%execution-decision-resource-limits decision request-limits)))
    (if (and (eql effective-timeout request-timeout)
             (equal effective-limits request-limits))
        request
        (copy-execution-request request
                                :timeout effective-timeout
                                :resource-limits effective-limits))))

(defun evaluate-execution-security (request &key security-manager security-pipeline
                                             existing-decision
                                             approval-hook approval-policy
                                             approval-timeout governance-hooks
                                             audit-sink)
  "Evaluate REQUEST through the unified security decision pipeline.

Returns an allowed POLICY-DECISION plus the audit correlation id and
SECURITY-DECISION-RESULT as secondary values, or signals
EXECUTION-SECURITY-DENIED. Capability validation conditions propagate unchanged."
  (check-type request execution-request)
  (let* ((manager (or security-manager
                      (and security-pipeline
                           (security-pipeline-service-security-manager
                            security-pipeline))
                      (error 'security-manager-missing)))
         (metadata (execution-request-metadata request))
         (principal (execution-request-principal request))
         (action (or (getf metadata :security-action)
                     (execution-request-operation request)))
         (resource (or (getf metadata :security-resource)
                       (execution-request-backend-id request)
                       (execution-request-operation request)))
         (capability-token (execution-request-capability-token request))
         (security-request
           (make-security-request
            :principal principal
            :action action
            :resource resource
            :context (execution-request-context request)
            :tool-id (execution-request-tool-id request)
            :permission (getf metadata :permission)
            :sandbox-policy (getf metadata :sandbox-policy)
            :risk-level (getf metadata :risk-level)
            :requires-approval-p (and (getf metadata :requires-approval-p) t)
            :metadata (getf metadata :security-context)))
         (pipeline
           (apply #'security-decision-pipeline-for-context
                  (execution-request-context request)
                  :security-manager manager
                  :security-pipeline security-pipeline
                  (append
                   (when approval-hook
                     (list :approval-hook approval-hook))
                   (when approval-policy
                     (list :approval-policy approval-policy))
                   (when approval-timeout
                     (list :approval-timeout approval-timeout))
                   (when governance-hooks
                     (list :governance-hooks governance-hooks))
                   (when audit-sink
                     (list :audit-sink audit-sink)))))
         (result
           (authorize-security-request
            pipeline security-request
            :capability-token capability-token
            :capability-context
            (list :session-id (or (getf metadata :session-id)
                                  (execution-request-task-id request))
                  :task-id (or (execution-request-task-id request)
                               (getf metadata :task-id))
                  :agent-id (or (execution-request-agent-id request)
                                (getf metadata :agent-id)
                                (and principal (security-principal-id principal))))
            :existing-decision existing-decision))
         (decision (security-decision-result-decision result)))
    (setf (execution-request-security-decision request) decision)
    (unless (policy-decision-allowed-p decision)
      (error 'execution-security-denied
             :decision decision
             :reason (or (policy-decision-reason decision)
                         "Security policy denied execution request.")))
    (values decision
            (security-decision-result-correlation-id result)
            result)))

;;; Events and lifecycle helpers

(defun %execution-service-emit (service type data)
  (let ((bus (execution-service-event-bus service)))
    (when bus
      (handler-case
          (dispatch-event
           bus
           (make-runtime-event type :data data :source :execution-service)
           :mode :emit)
        (error () nil))))
  nil)

(defun %execution-event-data (request session profile backend
                              &key isolation-session isolation-provider
                                   security-correlation-id outcome reason
                                   error-code error-message extra)
  (append
   (list :execution-id (execution-request-id request)
         :request-id (execution-request-id request)
         :session-id (and session (execution-session-id session))
         :backend-id (and backend (execution-backend-id backend))
         :profile-id (and profile (execution-profile-id profile))
         :profile-version (and profile (execution-profile-version profile))
         :isolation-session-id (and isolation-session
                                    (isolation-session-id isolation-session))
         :isolation-provider-id
         (or (and isolation-session
                  (isolation-session-provider-id isolation-session))
             (and isolation-provider
                  (isolation-provider-id isolation-provider)))
         :isolation-level (and isolation-session
                               (isolation-session-level isolation-session))
         :principal-id (let ((principal (execution-request-principal request)))
                         (and principal (security-principal-id principal)))
         :agent-id (execution-request-agent-id request)
         :task-id (execution-request-task-id request)
         :run-id (execution-request-run-id request)
         :capability-id (%execution-request-capability-id request)
         :state (and session (execution-session-state session))
         :status outcome
         :outcome outcome
         :reason reason
         :error-code error-code
         :error-message error-message
         :correlation-id (or security-correlation-id
                             (getf (execution-request-metadata request)
                                   :correlation-id))
         :metadata (copy-tree (execution-request-metadata request)))
   (copy-tree extra)))

(defun %execution-service-error-result (request backend-id status error-code reason
                                        &key started-at)
  (let ((now (platform-monotonic-seconds)))
    (make-execution-result
     :execution-id (execution-request-id request)
     :backend-id backend-id
     :status status
     :error-code error-code
     :error-message reason
     :started-at (or started-at now)
     :completed-at now
     :duration (and started-at (max 0 (- now started-at))))))

(defun %execution-service-final-state-for-status (status)
  (case status
    (:completed :completed)
    (:failed :failed)
    (:cancelled :cancelled)
    (:timed-out :timed-out)
    (:indeterminate :indeterminate)
    (:rejected :failed)
    (otherwise :failed)))

(defun %execution-service-final-event-for-status (status)
  (case status
    (:completed :execution/completed)
    (:failed :execution/failed)
    (:cancelled :execution/cancelled)
    (:timed-out :execution/timed-out)
    (:indeterminate :execution/indeterminate)
    (:rejected :execution/failed)
    (otherwise :execution/failed)))

(defun %execution-service-transition-session (session new-state &key reason)
  (when (and session (not (execution-session-terminal-p session)))
    (if (execution-state-transition-allowed-p
         (execution-session-state session) new-state)
        (transition-execution-state session new-state :reason reason)
        (transition-execution-state session new-state :reason reason)))
  session)

(defun %execution-service-provider-for (service backend)
  (or (execution-service-isolation-provider service)
      (make-local-isolation-provider :id :backend-declared :backend backend)))

(defun %execution-service-release-isolation (provider isolation-session)
  (when (and provider isolation-session
             (not (isolation-session-released-p isolation-session)))
    (handler-case
        (isolation-provider-release provider isolation-session)
      (error () (setf (isolation-session-state isolation-session) :failed)))))

(defun %execution-service-idempotency-lookup (service key)
  (when key
    (with-lock ((%execution-service-lock service))
      (gethash key (%execution-service-idempotency-results service)))))

(defun %execution-service-idempotency-store (service key result)
  (when key
    (let ((max-records (execution-service-idempotency-max-records service)))
      (with-lock ((%execution-service-lock service))
        (setf (gethash key (%execution-service-idempotency-results service))
              result)
        (unless (member key (%execution-service-idempotency-order service)
                        :test #'equal)
          (setf (%execution-service-idempotency-order service)
                (append (%execution-service-idempotency-order service)
                        (list key))))
        (when (and (integerp max-records) (plusp max-records)
                   (> (length (%execution-service-idempotency-order service))
                      max-records))
          (let* ((order (%execution-service-idempotency-order service))
                 (drop (subseq order 0 (- (length order) max-records))))
            (dolist (id drop)
              (remhash id (%execution-service-idempotency-results service)))
            (setf (%execution-service-idempotency-order service)
                  (subseq order (- (length order) max-records))))))))
  result)
