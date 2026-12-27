(in-package #:ailh-execution-core)

;;; Protected execution core plugins: execution service and usage ledger

(defparameter +execution-service-contract-version+ "1.0"
  "Contract version for the :EXECUTION-SERVICE service.")

(defparameter +execution-usage-ledger-service-contract-version+ "1.0"
  "Contract version for the :EXECUTION-USAGE-LEDGER service.")

(defun %execution-plugin-resolve-service (context service-id)
  (handler-case
      (plugin-resolve-service service-id :context context)
    (error (condition)
      (error 'invalid-execution-backend
             :reason (format nil "Could not resolve required execution service ~S: ~A"
                             service-id condition)))))

;;; Execution usage ledger core plugin

(defclass execution-usage-ledger-core-plugin (plugin)
  ((ledger :initarg :ledger :initform nil
           :accessor execution-ledger-plugin-ledger))
  (:documentation "Protected core plugin providing the :EXECUTION-USAGE-LEDGER service.

The plugin validates shared config specs and publishes a bounded
EXECUTION-USAGE-LEDGER in the kernel service registry with scope-owned cleanup
on stop/rollback."))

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
             (eq (context-resolve-service context :execution-usage-ledger) ledger))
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
                     :accessor execution-service-plugin-security-manager)
   (security-pipeline :initarg :security-pipeline :initform nil
                      :accessor execution-service-plugin-security-pipeline)
   (approval-hook :initarg :approval-hook :initform nil
                  :accessor execution-service-plugin-approval-hook)
   (governance-hooks :initarg :governance-hooks :initform nil
                     :accessor execution-service-plugin-governance-hooks))
  (:documentation "Protected core plugin providing the :EXECUTION-SERVICE service.

The plugin requires protected :SECURITY-MANAGER, :SECURITY-PIPELINE, and
:EXECUTION-USAGE-LEDGER services, injects the resolved security pipeline
service and explicitly configured approval/governance overrides when present,
and publishes the service through the kernel contract with scope-owned cleanup."))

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
          (approval-timeout nil approval-timeout-supplied-p)
          approval-hook governance-hooks)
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
                 :approval-hook (normalize-security-approval-hook approval-hook)
                 :governance-hooks
                 (normalize-security-governance-hooks (or governance-hooks '()))
                 :service-contracts
                 (list (list :id :execution-service
                             :version +execution-service-contract-version+))
                 :required-service-injections
                 (list (list :id :security-manager
                             :contract-version "1.0")
                       (list :id :security-pipeline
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

(defmethod plugin-start ((plugin execution-service-core-plugin) context)
  (let* ((security-manager
           (or (execution-service-plugin-security-manager plugin)
               (%execution-plugin-resolve-service context :security-manager)))
         (security-pipeline
           (or (execution-service-plugin-security-pipeline plugin)
               (%execution-plugin-resolve-service context :security-pipeline)))
         (ledger
           (or (execution-service-plugin-ledger plugin)
               (%execution-plugin-resolve-service
                context :execution-usage-ledger))))

    (unless (typep security-manager 'security-manager)
      (error 'invalid-execution-backend
             :reason (format nil "Execution service requires a SECURITY-MANAGER, got ~S."
                             security-manager)))
    (unless (typep security-pipeline 'security-pipeline-service)
      (error 'invalid-execution-backend
             :reason (format nil "Execution service requires a SECURITY-PIPELINE-SERVICE, got ~S."
                             security-pipeline)))
    (unless (eq security-manager
                (security-pipeline-service-security-manager security-pipeline))
      (error 'invalid-execution-backend
             :reason "Execution service security manager must match the security pipeline service manager."))
    (unless (typep ledger 'execution-usage-ledger)
      (error 'invalid-execution-backend
             :reason (format nil "Execution service requires an EXECUTION-USAGE-LEDGER, got ~S."
                             ledger)))
    (let* ((service
             (or (execution-service-plugin-service plugin)
                 (make-execution-service
                  :name (plugin-config-value plugin :name)
                  :default-profile (make-default-execution-profile)
                  :security-manager security-manager
                  :security-pipeline security-pipeline
                  :usage-ledger ledger
                  :approval-hook
                  (execution-service-plugin-approval-hook plugin)
                  :approval-policy (plugin-config-value plugin :approval-policy)
                  :approval-timeout (plugin-config-value plugin :approval-timeout)
                  :governance-hooks
                  (execution-service-plugin-governance-hooks plugin))))
           (created-p (null (execution-service-plugin-service plugin))))
      (when (null (execution-service-security-pipeline service))
        (setf (execution-service-security-pipeline service) security-pipeline))
      (when (null (execution-service-security-manager service))
        (setf (execution-service-security-manager service) security-manager))
      (setf (execution-service-plugin-service plugin) service
            (execution-service-plugin-created-p plugin) created-p
            (execution-service-plugin-ledger plugin) ledger
            (execution-service-plugin-security-manager plugin)
            security-manager
            (execution-service-plugin-security-pipeline plugin)
            security-pipeline)
      (when created-p
        (plugin-register-resource
         (lambda ()
           (when (not (execution-service-closed-p service))
             (handler-case
                 (close-execution-service service :dispose t)
               (error (condition)
                 (diagnostics-emit
                  context :warn
                  (format nil "Execution service core plugin ~S failed to close service: ~A"
                          (plugin-id plugin) condition)
                  :data (list :plugin-id (plugin-id plugin)
                              :service-id :execution-service))))))
         :description "close execution service"))
      (plugin-provide-service :execution-service
                              :value service
                              :scope :singleton
                              :contract-version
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
      (diagnostics-emit context :info
                        (format nil "Execution service core plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :execution-service))
      (setf (execution-service-plugin-service plugin) nil
            (execution-service-plugin-created-p plugin) nil
            (execution-service-plugin-ledger plugin) nil
            (execution-service-plugin-security-manager plugin) nil
            (execution-service-plugin-security-pipeline plugin) nil))
    plugin))

(defmethod plugin-dispose ((plugin execution-service-core-plugin) context)
  (declare (ignore context))
  (setf (execution-service-plugin-service plugin) nil
        (execution-service-plugin-created-p plugin) nil
        (execution-service-plugin-ledger plugin) nil
        (execution-service-plugin-security-manager plugin) nil
        (execution-service-plugin-security-pipeline plugin) nil)
  plugin)

(defmethod plugin-health ((plugin execution-service-core-plugin) context)
  (let ((service (execution-service-plugin-service plugin)))
    (if (and service
             (not (execution-service-closed-p service))
             (eq (context-resolve-service context :execution-service) service))
        :healthy
        :degraded)))
