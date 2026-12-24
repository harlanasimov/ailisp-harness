(in-package #:ailh-execution-core)

;;; Protected execution core plugins: execution service and usage ledger

(defparameter +execution-service-contract-version+ "1.0"
  "Contract version for the :EXECUTION-SERVICE service.")

(defparameter +execution-usage-ledger-service-contract-version+ "1.0"
  "Contract version for the :EXECUTION-USAGE-LEDGER service.")

(defconstant +execution-usage-ledger-context-key+
  :ailh-execution-core/usage-ledger
  "Context key under which the core usage-ledger plugin installs its ledger.")

(defconstant +runtime-capability-bridge-context-key+
  :ailh-plugin/capability-bridge
  "Optional context hook installed by the host for capability plugin bridges.")

(defun %execution-plugin-install-context (context key value description)
  (let ((previous (context-get context key nil))
        (previous-present-p (context-has-p context key)))
    (plugin-register-effect
     (lambda ()
       (if previous-present-p
           (context-set context key previous)
           (when (eq (context-get context key nil) value)
             (context-remove context key))))
     :description description)
    (context-set context key value)))

(defun %execution-plugin-register-runtime-capability
    (plugin context id value contract-version)
  (let ((bridge (context-get context +runtime-capability-bridge-context-key+ nil)))
    (when bridge
      (funcall (getf bridge :register)
               id
               :contract-version contract-version
               :value value
               :owner (plugin-id plugin))
      (plugin-register-effect
       (lambda ()
         (when (getf bridge :unregister)
           (funcall (getf bridge :unregister) id)))
       :description (format nil "unregister ~S runtime capability bridge" id)))))

(defun %execution-plugin-resolve-service (context service-id)
  (let* ((kernel (current-kernel))
         (registry (and kernel (kernel-service-registry kernel))))
    (unless registry
      (error 'invalid-execution-backend
             :reason (format nil "Execution plugin requires kernel service registry to resolve ~S."
                             service-id)))
    (handler-case
        (service-registry-resolve registry service-id :context context)
      (error (condition)
        (error 'invalid-execution-backend
               :reason (format nil "Could not resolve required execution service ~S: ~A"
                               service-id condition))))))

(defun %execution-plugin-optional-service (context service-id)
  (let* ((kernel (current-kernel))
         (registry (and kernel (kernel-service-registry kernel))))
    (when registry
      (handler-case
          (service-registry-resolve registry service-id :context context)
        (error () nil)))))

;;; Execution usage ledger core plugin

(defclass execution-usage-ledger-core-plugin (plugin)
  ((ledger :initarg :ledger :initform nil
           :accessor execution-ledger-plugin-ledger))
  (:documentation "Protected core plugin providing the :EXECUTION-USAGE-LEDGER service.

The plugin validates shared config specs, publishes a bounded
EXECUTION-USAGE-LEDGER in the kernel service registry and context, and restores
the previous context binding on stop/rollback."))

(defmethod plugin-config-spec ((plugin execution-usage-ledger-core-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :limits
                          :type '(or null list)
                          :default nil)
        (make-config-spec :default-limits
                          :type '(or null list)
                          :default nil)
        (make-config-spec :max-records
                          :type 'integer
                          :default 1000)))

(defun make-execution-usage-ledger-core-plugin
    (&key (id :core/execution-usage-ledger)
          (version +ailisp-harness-version+)
          (ledger nil)
          (limits nil limits-supplied-p)
          (default-limits nil default-limits-supplied-p)
          (max-records nil max-records-supplied-p))
  "Create the protected built-in execution usage-ledger core plugin."
  (make-instance 'execution-usage-ledger-core-plugin
                 :id id
                 :name "Core execution usage ledger plugin"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :trusted-p t
                 :permissions '(:execution)
                 :ledger ledger
                 :service-contracts
                 (list (list :id :execution-usage-ledger
                             :version
                             +execution-usage-ledger-service-contract-version+))
                 :config
                 (append
                  (when limits-supplied-p (list :limits limits))
                  (when default-limits-supplied-p
                    (list :default-limits default-limits))
                  (when max-records-supplied-p
                    (list :max-records max-records)))))

(defmethod plugin-initialize ((plugin execution-usage-ledger-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-start ((plugin execution-usage-ledger-core-plugin) context)
  (let* ((ledger
           (or (execution-ledger-plugin-ledger plugin)
               (make-execution-usage-ledger
                :limits (plugin-config-value plugin :limits)
                :default-limits (plugin-config-value plugin :default-limits)
                :max-records (plugin-config-value plugin :max-records)))))
    (unless (typep ledger 'execution-usage-ledger)
      (error 'invalid-execution-backend
             :reason (format nil "Execution usage ledger plugin must provide an EXECUTION-USAGE-LEDGER, got ~S."
                             ledger)))
    (setf (execution-ledger-plugin-ledger plugin) ledger)
    (%execution-plugin-install-context
     context +execution-usage-ledger-context-key+ ledger
     "restore execution usage ledger context binding")
    (plugin-provide-service :execution-usage-ledger
                            :value ledger
                            :scope :singleton
                            :contract-version
                            +execution-usage-ledger-service-contract-version+)
    (diagnostics-emit context :info
                      (format nil "Execution usage ledger core plugin ~S started."
                              (plugin-id plugin))
                      :data (list :plugin-id (plugin-id plugin)
                                  :service-id :execution-usage-ledger
                                  :max-records
                                  (execution-usage-ledger-max-records ledger)))
    plugin))

(defmethod plugin-stop ((plugin execution-usage-ledger-core-plugin) context)
  (let ((ledger (execution-ledger-plugin-ledger plugin)))
    (when ledger
      (when (eq (context-get context +execution-usage-ledger-context-key+ nil)
                ledger)
        (context-remove context +execution-usage-ledger-context-key+))
      (diagnostics-emit context :info
                        (format nil "Execution usage ledger core plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :execution-usage-ledger)))
    (setf (execution-ledger-plugin-ledger plugin) nil)
    plugin))

(defmethod plugin-dispose ((plugin execution-usage-ledger-core-plugin) context)
  (declare (ignore context))
  (setf (execution-ledger-plugin-ledger plugin) nil)
  plugin)

(defmethod plugin-health ((plugin execution-usage-ledger-core-plugin) context)
  (let ((ledger (execution-ledger-plugin-ledger plugin)))
    (if (and ledger
             (context-has-p context +execution-usage-ledger-context-key+)
             (eq (context-get context +execution-usage-ledger-context-key+ nil)
                 ledger))
        :healthy
        :degraded)))

;;; Execution service core plugin

(defclass execution-service-core-plugin (plugin)
  ((service :initarg :service :initform nil
            :accessor execution-service-plugin-service)
   (created-service-p :initform nil
                      :accessor execution-service-plugin-created-p)
   (ledger :initarg :ledger :initform nil
           :accessor execution-service-plugin-ledger)
   (security-manager :initarg :security-manager :initform nil
                     :accessor execution-service-plugin-security-manager))
  (:documentation "Protected core plugin providing the :EXECUTION-SERVICE service.

The plugin requires protected :SECURITY-MANAGER and :EXECUTION-USAGE-LEDGER
services, wires the resolved audit service when present, installs the service
under the compatibility context key, and bridges the legacy runtime
:EXECUTION-SERVICE capability."))

(defmethod plugin-config-spec ((plugin execution-service-core-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :name
                          :type 'string
                          :default "execution-service")
        (make-config-spec :approval-policy
                          :type '(member :ask :never :defer)
                          :default :ask)
        (make-config-spec :approval-timeout
                          :type '(or null (real (0)))
                          :default nil)))

(defun make-execution-service-core-plugin
    (&key (id :core/execution-service)
          (version +ailisp-harness-version+)
          (service nil)
          (name nil name-supplied-p)
          (approval-policy nil approval-policy-supplied-p)
          (approval-timeout nil approval-timeout-supplied-p))
  "Create the protected built-in execution service core plugin."
  (make-instance 'execution-service-core-plugin
                 :id id
                 :name "Core execution service plugin"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :trusted-p t
                 :permissions '(:execution)
                 :service service
                 :service-contracts
                 (list (list :id :execution-service
                             :version +execution-service-contract-version+))
                 :required-service-injections
                 (list (list :id :security-manager
                             :contract-version "1.0")
                       (list :id :execution-usage-ledger
                             :contract-version
                             +execution-usage-ledger-service-contract-version+))
                 :config
                 (append
                  (when name-supplied-p (list :name name))
                  (when approval-policy-supplied-p
                    (list :approval-policy approval-policy))
                  (when approval-timeout-supplied-p
                    (list :approval-timeout approval-timeout)))))

(defmethod plugin-initialize ((plugin execution-service-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defun %execution-service-plugin-audit-sink (context)
  (let ((audit-service
          (%execution-plugin-optional-service context :security-audit)))
    (when (typep audit-service 'security-audit-service)
      (security-audit-service-sink audit-service))))

(defmethod plugin-start ((plugin execution-service-core-plugin) context)
  (let* ((security-manager
           (or (execution-service-plugin-security-manager plugin)
               (%execution-plugin-resolve-service context :security-manager)))
         (ledger
           (or (execution-service-plugin-ledger plugin)
               (%execution-plugin-resolve-service
                context :execution-usage-ledger)))
         (existing
           (let ((value (context-get context +execution-service-context-key+ nil)))
             (and (typep value 'execution-service)
                  (not (execution-service-closed-p value))
                  value))))
    (unless (typep security-manager 'security-manager)
      (error 'invalid-execution-backend
             :reason (format nil "Execution service requires a SECURITY-MANAGER, got ~S."
                             security-manager)))
    (unless (typep ledger 'execution-usage-ledger)
      (error 'invalid-execution-backend
             :reason (format nil "Execution service requires an EXECUTION-USAGE-LEDGER, got ~S."
                             ledger)))
    (let* ((service
             (or (execution-service-plugin-service plugin)
                 existing
                 (make-execution-service
                  :name (plugin-config-value plugin :name)
                  :default-profile (make-default-execution-profile)
                  :security-manager security-manager
                  :usage-ledger ledger
                  :approval-hook (context-get context :approval-hook nil)
                  :approval-policy (plugin-config-value plugin :approval-policy)
                  :approval-timeout (plugin-config-value plugin :approval-timeout)
                  :governance-hooks
                  (context-get context :security-governance-hooks nil)
                  :audit-sink
                  (%execution-service-plugin-audit-sink context))))
           (created-p (not (and existing (eq service existing)))))
      (setf (execution-service-plugin-service plugin) service
            (execution-service-plugin-created-p plugin) created-p
            (execution-service-plugin-ledger plugin) ledger
            (execution-service-plugin-security-manager plugin)
            security-manager)
      (unless (and existing (eq service existing))
        (%execution-plugin-install-context
         context +execution-service-context-key+ service
         "restore execution service context binding"))
      (plugin-provide-service :execution-service
                              :value service
                              :scope :singleton
                              :contract-version
                              +execution-service-contract-version+)
      (%execution-plugin-register-runtime-capability
       plugin context :execution-service service
       +execution-service-contract-version+)
      (diagnostics-emit context :info
                        (format nil "Execution service core plugin ~S started."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :execution-service
                                    :execution-service-name
                                    (execution-service-name service)
                                    :created-p created-p
                                    :security-manager
                                    (security-manager-name security-manager)
                                    :backend-count
                                    (length (execution-service-backends service))
                                    :approval-policy
                                    (execution-service-approval-policy service)))
      plugin)))

(defmethod plugin-stop ((plugin execution-service-core-plugin) context)
  (let ((service (execution-service-plugin-service plugin)))
    (when service
      (when (and (execution-service-plugin-created-p plugin)
                 (not (execution-service-closed-p service)))
        (handler-case
            (close-execution-service service :dispose t)
          (error (condition)
            (diagnostics-emit
             context :warn
             (format nil "Execution service core plugin ~S failed to close service: ~A"
                     (plugin-id plugin) condition)
             :data (list :plugin-id (plugin-id plugin)
                         :service-id :execution-service)))))
      (when (and (execution-service-plugin-created-p plugin)
                 (eq (context-get context +execution-service-context-key+ nil)
                     service))
        (context-remove context +execution-service-context-key+))
      (diagnostics-emit context :info
                        (format nil "Execution service core plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :execution-service))
      (setf (execution-service-plugin-service plugin) nil
            (execution-service-plugin-created-p plugin) nil
            (execution-service-plugin-ledger plugin) nil
            (execution-service-plugin-security-manager plugin) nil))
    plugin))

(defmethod plugin-dispose ((plugin execution-service-core-plugin) context)
  (declare (ignore context))
  (setf (execution-service-plugin-service plugin) nil
        (execution-service-plugin-created-p plugin) nil
        (execution-service-plugin-ledger plugin) nil
        (execution-service-plugin-security-manager plugin) nil)
  plugin)

(defmethod plugin-health ((plugin execution-service-core-plugin) context)
  (let ((service (execution-service-plugin-service plugin)))
    (if (and service
             (not (execution-service-closed-p service))
             (context-has-p context +execution-service-context-key+)
             (eq (context-get context +execution-service-context-key+ nil)
                 service))
        :healthy
        :degraded)))
