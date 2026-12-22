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
   (closed-p :initform nil
             :accessor execution-service-closed-p)
   (lock :initform (make-lock :name "execution-service")
         :reader %execution-service-lock))
  (:documentation "Backend registry, router, and fail-closed security enforcement point."))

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
            (make-execution-usage-ledger)))))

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
      (execution-usage-ledger-reserve ledger backend-id)
      (let* ((raw-result
               (handler-case (execute started request)
                 (error (condition)
                   (ignore-errors
                     (execution-usage-ledger-record
                      ledger backend-id nil
                      :principal-id principal-id
                      :agent-id agent-id
                      :execution-id (execution-request-id request)))
                   (error condition))))
             (record-usage (execution-result-usage raw-result :include-execution nil)))
        (multiple-value-bind (updated-backend-usage sequence)
            (execution-usage-ledger-record
             ledger backend-id record-usage
             :principal-id principal-id
             :agent-id agent-id
             :execution-id (or (execution-result-execution-id raw-result)
                               (execution-request-id request)))
          (declare (ignore updated-backend-usage))
          (let ((ledger-usage (execution-result-usage raw-result :include-execution t)))
            (copy-execution-result
             raw-result
             :metadata
             (append (list :execution-backend-id backend-id
                           :execution-usage ledger-usage
                           :execution-usage-sequence sequence)
                     (copy-tree (execution-result-metadata raw-result))))))))))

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
