(in-package #:ailh-execution-core)

(defclass execution-service ()
  ((name :initarg :name
         :initform "execution-service"
         :reader execution-service-name)
   (backends :initarg :backends
             :initform nil
             :accessor %execution-service-backends)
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
  (:documentation "Backend registry, router, and fail-closed security enforcement point.

RFC-0017/RFC-0018 extension seam: identity/tenant/trust inputs and
governance/oversight policies attach through request inputs, capability
tokens, SECURITY-MANAGER policies, governance/approval hooks, and audit sinks
provided to EVALUATE-EXECUTION-SECURITY/EXECUTE-WITH-SERVICE. The service and
its backends only consume the final correlated security decision, obligations,
and execution profile; they never host policy or identity logic themselves."))

(defun %execution-request-capability-id (request)
  (let ((token (execution-request-capability-token request)))
    (if (typep token 'capability)
        (capability-id token)
        token)))

(defun %execution-service-active-summary (entry)
  (list :execution-id (getf entry :execution-id)
        :backend-id (getf entry :backend-id)
        :capability-id (getf entry :capability-id)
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

(defun %execution-service-register-active (service request backend)
  (let ((id (execution-request-id request)))
    (with-lock ((%execution-service-lock service))
      (setf (gethash id (%execution-service-active-executions service))
            (list :execution-id id
                  :request request
                  :backend backend
                  :backend-id (execution-backend-id backend)
                  :capability-id (%execution-request-capability-id request)
                  :started-at (platform-monotonic-seconds)
                  :cancel-requested-p nil))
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
            (setf targets
                  (append targets (list (list id (getf entry :backend)))))))))
    (let (cancelled)
      (dolist (target targets)
        (handler-case
            (progn
              (if terminate
                  (terminate-execution (second target) (first target)
                                       :reason (or reason "capability revoked"))
                  (cancel-execution (second target) (first target)
                                    :reason (or reason "capability revoked")))
              (setf cancelled (append cancelled (list (first target)))))
          (error () nil)))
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

(defmethod initialize-instance :after ((service execution-service) &key)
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

(defun make-execution-service (&key (name "execution-service") backends default-profile
                                    security-manager security-pipeline usage-ledger
                                    approval-hook (approval-policy :ask)
                                    approval-timeout governance-hooks audit-sink)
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
    (make-instance 'execution-service
                   :name name
                   :backends (copy-list backends)
                   :default-profile default-profile
                   :security-manager effective-manager
                   :security-pipeline security-pipeline
                   :usage-ledger usage-ledger
                   :approval-hook approval-hook
                   :approval-policy approval-policy
                   :approval-timeout approval-timeout
                   :governance-hooks governance-hooks
                   :audit-sink audit-sink)))

(defun execution-service-register-backend (service backend &key replace)
  "Register BACKEND in SERVICE."
  (check-type service execution-service)
  (check-type backend execution-backend)
  (with-lock ((%execution-service-lock service))
    (when (execution-service-closed-p service)
      (error 'execution-backend-unavailable
             :reason "Execution service is closed."))
    (let* ((id (execution-backend-id backend))
           (existing (find id (%execution-service-backends service)
                           :key #'execution-backend-id :test #'equal)))
      (when (and existing (not replace))
        (%execution-invalid-backend
         (format nil "Execution backend ~S is already registered." id)))
      (if existing
          (setf (%execution-service-backends service)
                (mapcar (lambda (candidate)
                          (if (equal (execution-backend-id candidate) id)
                              backend
                              candidate))
                        (%execution-service-backends service)))
          (setf (%execution-service-backends service)
                (append (%execution-service-backends service) (list backend)))))
    backend))

(defun execution-service-unregister-backend (service backend-id)
  "Remove BACKEND-ID from SERVICE and return true when removed."
  (check-type service execution-service)
  (with-lock ((%execution-service-lock service))
    (let ((before (length (%execution-service-backends service))))
      (setf (%execution-service-backends service)
            (remove backend-id (%execution-service-backends service)
                    :key #'execution-backend-id :test #'equal))
      (< (length (%execution-service-backends service)) before))))

(defun execution-service-find-backend (service backend-id)
  "Return BACKEND-ID's backend in SERVICE, or NIL."
  (check-type service execution-service)
  (with-lock ((%execution-service-lock service))
    (find backend-id (%execution-service-backends service)
          :key #'execution-backend-id :test #'equal)))

(defun execution-service-backends (service)
  "Return a snapshot list of backends registered in SERVICE."
  (check-type service execution-service)
  (with-lock ((%execution-service-lock service))
    (copy-list (%execution-service-backends service))))

(defun select-execution-backend (service request)
  "Select a backend from SERVICE for REQUEST.

When REQUEST specifies :BACKEND-ID, that backend must exist and support the
operation; otherwise the first available backend supporting the operation is used."
  (check-type service execution-service)
  (check-type request execution-request)
  (let ((operation (execution-request-operation request))
        (requested-id (execution-request-backend-id request)))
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
          backend)
        (or (find-if (lambda (backend)
                       (and (backend-available-p backend)
                            (backend-supports-operation-p backend operation)))
                     (execution-service-backends service))
            (error 'execution-backend-unavailable
                   :reason (format nil "No available backend supports operation ~S."
                                   operation))))))

(defun execution-service-health (service)
  "Return a plist summarizing SERVICE and all backend health entries."
  (check-type service execution-service)
  (let* ((backends (execution-service-backends service))
         (entries (mapcar #'backend-health backends)))
    (list :name (execution-service-name service)
          :closed-p (execution-service-closed-p service)
          :default-profile (let ((profile (execution-service-default-profile service)))
                             (and profile (execution-profile-id profile)))
          :security-manager (let ((manager (execution-service-security-manager service)))
                              (and manager (security-manager-name manager)))
          :usage-ledger (execution-usage-ledger-snapshot
                         (execution-service-usage-ledger service))
          :backends entries
          :backend-count (length entries)
          :healthy-p (and (not (execution-service-closed-p service))
                          (every (lambda (entry) (not (null (getf entry :healthy)))) entries)))))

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

(defun %execution-request-with-decision-constraints (request decision)
  (let* ((decision-timeout (%execution-decision-timeout-constraint decision))
         (request-timeout (execution-request-timeout request))
         (effective-timeout
           (cond
             ((and decision-timeout request-timeout)
              (min decision-timeout request-timeout))
             (decision-timeout decision-timeout)
             (t request-timeout)))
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
            (list :session-id (getf metadata :session-id)
                  :task-id (getf metadata :task-id)
                  :agent-id (or (getf metadata :agent-id)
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

(defun execute-with-service (service request
                             &key security-manager security-pipeline
                                  approval-hook approval-policy
                                  approval-timeout governance-hooks audit-sink)
  "Route REQUEST through SERVICE and execute it on the selected backend.

Profile restrictions and unified security authorization/approval/governance are
enforced fail-closed before the backend is started or invoked. Approval,
governance, and audit settings default to the service configuration. Decision
obligations are normalized into request timeout/resource constraints before
isolation planning and backend execution.

RFC-0017 identity/tenant/trust and RFC-0018 governance/oversight extension
points live in the supplied security protocol/request/hooks, not in this
service or its backends; this function only consumes the correlated decision."
  (check-type service execution-service)
  (check-type request execution-request)
  (when (execution-service-closed-p service)
    (error 'execution-backend-unavailable :reason "Execution service is closed."))
  (let ((profile (or (execution-request-profile request)
                     (execution-service-default-profile service)))
        (operation (execution-request-operation request)))
    (unless (execution-profile-allows-operation-p profile operation)
      (error 'execution-profile-denied
             :profile-id (execution-profile-id profile)
             :operation operation
             :reason "Operation is not permitted by execution profile."))
    (multiple-value-bind (effective-decision security-correlation-id
                          security-result)
        (let ((existing (execution-request-security-decision request))
              (manager (or security-manager
                           (execution-service-security-manager service))))
          (when (and existing (not (policy-decision-allowed-p existing)))
            (error 'execution-security-denied
                   :decision existing
                   :reason (or (policy-decision-reason existing)
                               "Security policy did not allow execution request.")))
          (evaluate-execution-security
           request
           :security-manager manager
           :security-pipeline (or security-pipeline
                                  (execution-service-security-pipeline service))
           :existing-decision existing
           :approval-hook (or approval-hook
                              (execution-service-approval-hook service))
           :approval-policy (or approval-policy
                                (execution-service-approval-policy service))
           :approval-timeout (or approval-timeout
                                 (execution-service-approval-timeout service))
           :governance-hooks (or governance-hooks
                                 (execution-service-governance-hooks service))
           :audit-sink (or audit-sink
                           (execution-service-audit-sink service))))
      (let* ((backend (select-execution-backend service request))
             (started (ensure-backend-started backend))
             (profile-request
               (if (eq profile (execution-request-profile request))
                   request
                   (copy-execution-request request :profile profile)))
             (constrained-request
               (%execution-request-with-decision-constraints
                profile-request effective-decision))
             (limits (execution-effective-resource-limits
                      profile constrained-request))
             (isolation-plan (prepare-execution-isolation
                              started constrained-request limits))
             (backend-request
               (progn
                 (validate-execution-isolation
                  started constrained-request isolation-plan)
                 (execution-request-with-isolation-plan
                  constrained-request isolation-plan
                  :profile profile
                  :security-decision effective-decision)))
             (ledger (execution-service-usage-ledger service))
             (backend-id (execution-backend-id started))
             (metadata (execution-request-metadata request))
             (principal (execution-request-principal request))
             (principal-id (and principal (security-principal-id principal)))
             (agent-id (or (getf metadata :agent-id)
                           (getf metadata :agent)
                           principal-id))
             (security-audit
               (security-audit-record-data
                (security-decision-result-audit-record security-result))))
        (let ((reservation (execution-usage-ledger-reserve
                            ledger backend-id
                            :principal-id principal-id
                            :agent-id agent-id))
              (execution-id (execution-request-id request)))
          (%execution-service-register-active service request started)
          (unwind-protect
               (let* ((raw-result
                        (handler-case (execute started backend-request)
                          (error (condition)
                            (ailh-kernel:with-best-effort-value (nil)
                              (execution-usage-ledger-commit
                               ledger reservation :usage '(:executions 1)
                               :execution-id execution-id))
                            (error condition))))
                      (ledger-usage (execution-result-usage raw-result
                                                            :include-execution t)))
                 (multiple-value-bind (updated-backend-usage sequence)
                     (execution-usage-ledger-commit
                      ledger reservation :usage ledger-usage
                      :execution-id (or (execution-result-execution-id raw-result)
                                        execution-id))
                   (declare (ignore updated-backend-usage))
                   (execution-enforce-resource-limits
                    ledger-usage limits backend-id)
                   (copy-execution-result
                    raw-result
                    :metadata
                    (append (list :execution-backend-id backend-id
                                  :execution-usage ledger-usage
                                  :execution-usage-sequence sequence
                                  :execution-isolation-level
                                  (execution-isolation-plan-isolation-level
                                   isolation-plan)
                                  :execution-isolation
                                  (execution-isolation-plan-data isolation-plan)
                                  :security-correlation-id
                                  security-correlation-id
                                  :security-audit security-audit)
                            (copy-tree (execution-result-metadata raw-result))))))
            (%execution-service-unregister-active service execution-id)))))))

(defun close-execution-service (service &key (dispose t))
  "Stop (and optionally dispose) all backends and mark SERVICE closed."
  (check-type service execution-service)
  (let ((backends (execution-service-backends service)))
    (dolist (backend backends)
      (handler-case
          (if dispose
              (dispose-backend backend)
              (stop-backend backend))
        (error () nil)))
    (%remove-execution-service-revocation-listener service)
    (with-lock ((%execution-service-lock service))
      (setf (execution-service-closed-p service) t))
    service))

(defun install-execution-service (context service)
  "Install SERVICE as CONTEXT's :EXECUTION-SERVICE service and return SERVICE."
  (check-type context context)
  (check-type service execution-service)
  (context-install-service context :execution-service service)
  service)

(defun context-execution-service (context)
  "Return the EXECUTION-SERVICE resolved for CONTEXT, or NIL when absent."
  (check-type context context)
  (multiple-value-bind (service found-p)
      (context-resolve-service context :execution-service)
    (and found-p service)))
