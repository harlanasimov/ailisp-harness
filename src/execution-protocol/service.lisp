(in-package #:lisp-harness.execution-protocol)

(defclass <execution-service> ()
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
   (usage-ledger :initarg :usage-ledger
                 :initform nil
                 :accessor execution-service-usage-ledger)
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
  (:documentation "Backend registry, router, and fail-closed security enforcement point."))

(defun %execution-request-capability-id (request)
  (let ((token (execution-request-capability-token request)))
    (if (typep token '<capability>)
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
  (check-type service <execution-service>)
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
  (check-type service <execution-service>)
  (let* ((cap-id (if (typep capability-id '<capability>)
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

(defun %execution-limit-resource-key (key)
  (case key
    (:max-output-bytes :output-bytes)
    (:max-wall-clock-time :wall-clock-time)
    (:max-cpu-time :cpu-time)
    (:max-memory-bytes :memory-bytes)
    (:max-disk-bytes :disk-bytes)
    (:max-network-bytes :network-bytes)
    (:max-process-count :process-count)
    (:max-artifacts :artifacts)
    (:max-turns :turns)
    (:max-tool-calls :tool-calls)
    (:max-tokens :tokens)
    (:max-executions :executions)
    (otherwise key)))

(defun %execution-effective-resource-limits (profile request)
  (let ((result '()))
    (loop for (key value) on (and profile (execution-profile-resource-limits profile))
          by #'cddr
          do (setf (getf result (%execution-limit-resource-key key)) value))
    (loop for (key value) on (execution-request-resource-limits request)
          by #'cddr
          do (setf (getf result (%execution-limit-resource-key key)) value))
    result))

(defun %execution-enforce-resource-limits (profile request usage backend-id)
  (let ((limits (%execution-effective-resource-limits profile request)))
    (loop for (resource limit) on limits by #'cddr
          for used = (getf usage resource :missing)
          when (and (realp used) (> used limit))
            do (error 'resource-limit-exceeded
                      :backend-id backend-id
                      :resource resource
                      :limit limit
                      :used used
                      :reason (format nil "Execution resource ~S exceeded limit ~A."
                                      resource limit)))))

(defmethod initialize-instance :after ((service <execution-service>) &key)
  (unless (%non-empty-string-p (execution-service-name service))
    (%execution-invalid-backend "Execution service name must be a non-empty string."))
  (let ((profile (execution-service-default-profile service)))
    (unless (or (null profile) (typep profile '<execution-profile>))
      (%execution-invalid-backend
       "Execution service default profile must be NIL or an <EXECUTION-PROFILE>.")))
  (let ((manager (execution-service-security-manager service)))
    (unless (or (null manager) (typep manager '<security-manager>))
      (%execution-invalid-backend
       "Execution service security manager must be NIL or a <SECURITY-MANAGER>."))
    (unless manager
      (setf (execution-service-security-manager service)
            (default-security-manager))))
  (let ((ledger (execution-service-usage-ledger service)))
    (unless (or (null ledger) (typep ledger '<execution-usage-ledger>))
      (%execution-invalid-backend
       "Execution service usage ledger must be NIL or an <EXECUTION-USAGE-LEDGER>."))
    (unless ledger
      (setf (execution-service-usage-ledger service)
            (make-execution-usage-ledger))))
  (%install-execution-service-revocation-listener service))

(defun make-execution-service (&key (name "execution-service") backends default-profile
                                    security-manager usage-ledger)
  "Create an <EXECUTION-SERVICE> with optional initial BACKENDS."
  (when backends
    (unless (listp backends)
      (%execution-invalid-backend "Execution service backends must be a list."))
    (dolist (backend backends)
      (unless (typep backend '<execution-backend>)
        (%execution-invalid-backend
         (format nil "Expected an <EXECUTION-BACKEND>, got ~S." backend)))))
  (make-instance '<execution-service>
                 :name name
                 :backends (copy-list backends)
                 :default-profile default-profile
                 :security-manager security-manager
                 :usage-ledger usage-ledger))

(defun execution-service-register-backend (service backend &key replace)
  "Register BACKEND in SERVICE."
  (check-type service <execution-service>)
  (check-type backend <execution-backend>)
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
  (check-type service <execution-service>)
  (with-lock ((%execution-service-lock service))
    (let ((before (length (%execution-service-backends service))))
      (setf (%execution-service-backends service)
            (remove backend-id (%execution-service-backends service)
                    :key #'execution-backend-id :test #'equal))
      (< (length (%execution-service-backends service)) before))))

(defun execution-service-find-backend (service backend-id)
  "Return BACKEND-ID's backend in SERVICE, or NIL."
  (check-type service <execution-service>)
  (with-lock ((%execution-service-lock service))
    (find backend-id (%execution-service-backends service)
          :key #'execution-backend-id :test #'equal)))

(defun execution-service-backends (service)
  "Return a snapshot list of backends registered in SERVICE."
  (check-type service <execution-service>)
  (with-lock ((%execution-service-lock service))
    (copy-list (%execution-service-backends service))))

(defun select-execution-backend (service request)
  "Select a backend from SERVICE for REQUEST.

When REQUEST specifies :BACKEND-ID, that backend must exist and support the
operation; otherwise the first available backend supporting the operation is used."
  (check-type service <execution-service>)
  (check-type request <execution-request>)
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
  (check-type service <execution-service>)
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

(defun evaluate-execution-security (request &key security-manager)
  "Evaluate REQUEST against SECURITY-MANAGER (defaulting to a fresh default manager).

Returns an allowed <POLICY-DECISION> or signals EXECUTION-SECURITY-DENIED."
  (check-type request <execution-request>)
  (let* ((manager (or security-manager (default-security-manager)))
         (metadata (execution-request-metadata request))
         (principal (execution-request-principal request))
         (action (or (getf metadata :security-action)
                     (execution-request-operation request)))
         (resource (or (getf metadata :security-resource)
                       (execution-request-backend-id request)
                       (execution-request-operation request)))
         (capability-token (execution-request-capability-token request)))
    (when capability-token
      (validate-capability
       manager capability-token principal resource action
       :context (list :session-id (getf metadata :session-id)
                      :task-id (getf metadata :task-id)
                      :agent-id (or (getf metadata :agent-id)
                                    (and principal (security-principal-id principal))))
       :require-registered t))
    (let* ((security-request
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
           (decision (evaluate-policy manager security-request)))
      (setf (execution-request-security-decision request) decision)
      (unless (policy-decision-allowed-p decision)
        (error 'execution-security-denied
               :decision decision
               :reason (or (policy-decision-reason decision)
                           "Security policy denied execution request.")))
      decision)))

(defun execute-with-service (service request &key security-manager)
  "Route REQUEST through SERVICE and execute it on the selected backend.

Profile restrictions and security authorization are enforced fail-closed before
the backend is started or invoked. When REQUEST has no security decision, the
service evaluates it using SECURITY-MANAGER or the service's security manager."
  (check-type service <execution-service>)
  (check-type request <execution-request>)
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
    (let* ((existing (execution-request-security-decision request))
           (manager (or security-manager
                        (execution-service-security-manager service)))
           (effective-decision
             (if (and existing (not (policy-decision-allowed-p existing)))
                 (error 'execution-security-denied
                        :decision existing
                        :reason (or (policy-decision-reason existing)
                                    "Security policy did not allow execution request."))
                 (let ((evaluated (evaluate-execution-security request
                                                               :security-manager manager)))
                   (if existing
                       (let ((combined (combine-policy-decisions
                                        (list existing evaluated))))
                         (setf (execution-request-security-decision request) combined)
                         (unless (policy-decision-allowed-p combined)
                           (error 'execution-security-denied
                                  :decision combined
                                  :reason (or (policy-decision-reason combined)
                                              "Security policy did not allow execution request.")))
                         combined)
                       evaluated)))))
      effective-decision)
    (let* ((backend (select-execution-backend service request))
           (started (ensure-backend-started backend))
           (ledger (execution-service-usage-ledger service))
           (backend-id (execution-backend-id started))
           (metadata (execution-request-metadata request))
           (principal (execution-request-principal request))
           (principal-id (and principal (security-principal-id principal)))
           (agent-id (or (getf metadata :agent-id)
                         (getf metadata :agent)
                         principal-id)))
      (let ((reservation (execution-usage-ledger-reserve
                          ledger backend-id
                          :principal-id principal-id
                          :agent-id agent-id))
            (execution-id (execution-request-id request)))
        (%execution-service-register-active service request started)
        (unwind-protect
             (let* ((raw-result
                      (handler-case (execute started request)
                        (error (condition)
                          (ignore-errors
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
                 (%execution-enforce-resource-limits profile request ledger-usage backend-id)
                 (copy-execution-result
                  raw-result
                  :metadata
                  (append (list :execution-backend-id backend-id
                                :execution-usage ledger-usage
                                :execution-usage-sequence sequence)
                          (copy-tree (execution-result-metadata raw-result))))))
          (%execution-service-unregister-active service execution-id))))))

(defun close-execution-service (service &key (dispose t))
  "Stop (and optionally dispose) all backends and mark SERVICE closed."
  (check-type service <execution-service>)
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

(defparameter +execution-service-context-key+ :lisp-harness.execution-protocol/service
  "Context key under which an installed <EXECUTION-SERVICE> is stored.")

(defun install-execution-service (context service)
  "Install SERVICE in kernel CONTEXT and return SERVICE."
  (check-type context <context>)
  (check-type service <execution-service>)
  (context-set context +execution-service-context-key+ service))

(defun context-execution-service (context &key (create nil) (security-manager nil))
  "Return the <EXECUTION-SERVICE> installed in CONTEXT.

When CREATE is true, install a fresh service if none exists."
  (check-type context <context>)
  (or (context-get context +execution-service-context-key+ nil)
      (when create
        (install-execution-service
         context
         (make-execution-service
          :default-profile (make-default-execution-profile)
          :security-manager security-manager)))))
