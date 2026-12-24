(in-package #:ailh-execution-adapters)

;;; Protected advanced-execution core plugin and execution backend providers

(defparameter +execution-advanced-service-contract-version+ "1.0"
  "Contract version for the :EXECUTION advanced execution service.")

(defparameter +execution-backend-provider-service-contract-version+ "1.0"
  "Contract version shared by execution backend provider services.")

(defconstant +runtime-capability-bridge-context-key+
  :ailh-plugin/capability-bridge
  "Optional context hook installed by the host for capability plugin bridges.")

(defun %execution-adapter-plugin-resolve-service (context service-id)
  (let* ((kernel (current-kernel))
         (registry (and kernel (kernel-service-registry kernel))))
    (unless registry
      (error 'execution-error
             :reason (format nil "Execution plugin requires kernel service registry to resolve ~S."
                             service-id)))
    (handler-case
        (service-registry-resolve registry service-id :context context)
      (error (condition)
        (error 'execution-error
               :reason (format nil "Could not resolve required execution service ~S: ~A"
                               service-id condition))))))

(defun %execution-adapter-plugin-bridge-capability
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

;;; Advanced execution core plugin

(defclass execution-core-plugin (plugin)
  ((execution :initarg :execution :initform nil
              :accessor execution-core-plugin-execution)
   (execution-service :initarg :execution-service :initform nil
                      :accessor execution-core-plugin-execution-service)
   (security-manager :initarg :security-manager :initform nil
                     :accessor execution-core-plugin-security-manager)
   (terminal-config :initarg :terminal-config :initform nil
                    :accessor execution-core-plugin-terminal-config)
   (run-code-config :initarg :run-code-config :initform nil
                    :accessor execution-core-plugin-run-code-config)
   (worktree-config :initarg :worktree-config :initform nil
                    :accessor execution-core-plugin-worktree-config))
  (:documentation "Protected core plugin providing the :EXECUTION advanced
execution service over the injected :EXECUTION-SERVICE and :SECURITY-MANAGER.

The plugin constructs the advanced terminal/browser/computer-worktree facade
with backend auto-registration disabled so execution backend provider plugins
remain the only path that registers backends; it bridges the legacy runtime
:EXECUTION capability and closes adapter resources on stop."))

(defmethod plugin-config-spec ((plugin execution-core-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :workspace-root
                          :type '(or null string)
                          :default nil)
        (make-config-spec :workspace-directory
                          :type '(or null string)
                          :default nil)))

(defun make-execution-core-plugin
    (&key (id :core/execution) (version +ailisp-harness-version+)
          (workspace-root nil workspace-root-supplied-p)
          (workspace-directory nil workspace-directory-supplied-p)
          (execution nil)
          terminal-config run-code-config worktree-config)
  "Create the protected built-in advanced execution core plugin."
  (when (and terminal-config (not (typep terminal-config 'terminal-config)))
    (error 'execution-error
           :reason (format nil "Execution plugin terminal config must be NIL or a TERMINAL-CONFIG, got ~S."
                           terminal-config)))
  (when (and run-code-config (not (typep run-code-config 'run-code-config)))
    (error 'execution-error
           :reason (format nil "Execution plugin run-code config must be NIL or a RUN-CODE-CONFIG, got ~S."
                           run-code-config)))
  (when (and worktree-config (not (typep worktree-config 'worktree-config)))
    (error 'execution-error
           :reason (format nil "Execution plugin worktree config must be NIL or a WORKTREE-CONFIG, got ~S."
                           worktree-config)))
  (make-instance 'execution-core-plugin
                 :id id
                 :name "Core execution plugin"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :trusted-p t
                 :permissions '(:execution)
                 :execution execution
                 :terminal-config terminal-config
                 :run-code-config run-code-config
                 :worktree-config worktree-config
                 :depends-on '(:core/security-manager :core/execution-service)
                 :service-contracts
                 (list (list :id :execution
                             :version +execution-advanced-service-contract-version+))
                 :required-service-injections
                 (list (list :id :execution-service :contract-version "1.0")
                       (list :id :security-manager :contract-version "1.0"))
                 :config
                 (append
                  (when workspace-root-supplied-p
                    (list :workspace-root workspace-root))
                  (when workspace-directory-supplied-p
                    (list :workspace-directory workspace-directory)))))

(defmethod plugin-initialize ((plugin execution-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defun %execution-core-plugin-adapter (context key type)
  (let ((value (context-get context key nil)))
    (and (typep value type) value)))

(defmethod plugin-start ((plugin execution-core-plugin) context)
  (let* ((service
           (or (execution-core-plugin-execution-service plugin)
               (%execution-adapter-plugin-resolve-service
                context :execution-service)))
         (security-manager
           (or (execution-core-plugin-security-manager plugin)
               (%execution-adapter-plugin-resolve-service
                context :security-manager))))
    (unless (typep service 'execution-service)
      (error 'execution-error
             :reason (format nil "Advanced execution plugin requires an EXECUTION-SERVICE, got ~S."
                             service)))
    (unless (typep security-manager 'security-manager)
      (error 'execution-error
             :reason (format nil "Advanced execution plugin requires a SECURITY-MANAGER, got ~S."
                             security-manager)))
    (let* ((profile-root (plugin-config-value plugin :workspace-root))
           (profile-directory
             (plugin-config-value plugin :workspace-directory))
           (workspace-root
             (or (and profile-root (uiop:ensure-directory-pathname profile-root))
                 (uiop:getcwd)))
           (workspace-directory
             (or (and profile-directory
                      (uiop:ensure-directory-pathname profile-directory))
                 workspace-root))
           (browser-adapter
             (%execution-core-plugin-adapter context :browser-adapter
                                             'browser-adapter))
           (computer-use-adapter
             (%execution-core-plugin-adapter context :computer-use-adapter
                                             'computer-use-adapter))
           (execution
             (or (execution-core-plugin-execution plugin)
                 (make-advanced-execution
                  :workspace-root workspace-root
                  :workspace-directory workspace-directory
                  :terminal-config (or (execution-core-plugin-terminal-config plugin)
                                       (make-terminal-config))
                  :run-code-config (or (execution-core-plugin-run-code-config plugin)
                                       (make-run-code-config))
                  :worktree-config (or (execution-core-plugin-worktree-config plugin)
                                       (make-worktree-config))
                  :browser-adapter browser-adapter
                  :computer-use-adapter computer-use-adapter
                  :execution-service service
                  :security-manager security-manager
                  :register-backends nil
                  :close-execution-service-p nil))))
      (setf (execution-core-plugin-execution plugin) execution
            (execution-core-plugin-execution-service plugin) service
            (execution-core-plugin-security-manager plugin) security-manager)
      (%execution-adapter-plugin-bridge-capability
       plugin context :execution execution
       +execution-advanced-service-contract-version+)
      (plugin-provide-service :execution
                              :value execution
                              :scope :singleton
                              :contract-version
                              +execution-advanced-service-contract-version+)
      (diagnostics-emit context :info
                        (format nil "Execution core plugin ~S started."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :execution
                                    :execution-service-name
                                    (execution-service-name service)
                                    :security-manager
                                    (security-manager-name security-manager)
                                    :backend-count
                                    (length (execution-service-backends service))
                                    :workspace-root (namestring workspace-root)
                                    :workspace-directory
                                    (namestring workspace-directory)))
      plugin)))

(defmethod plugin-stop ((plugin execution-core-plugin) context)
  (let ((execution (execution-core-plugin-execution plugin)))
    (when execution
      (handler-case
          (advanced-execution-close execution)
        (error (condition)
          (diagnostics-emit
           context :warn
           (format nil "Execution core plugin ~S failed to close advanced execution: ~A"
                   (plugin-id plugin) condition)
           :data (list :plugin-id (plugin-id plugin)
                       :service-id :execution))))
      (diagnostics-emit context :info
                        (format nil "Execution core plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :execution)))
    (setf (execution-core-plugin-execution plugin) nil
          (execution-core-plugin-execution-service plugin) nil
          (execution-core-plugin-security-manager plugin) nil)
    plugin))

(defmethod plugin-dispose ((plugin execution-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-health ((plugin execution-core-plugin) context)
  (declare (ignore context))
  (let ((execution (execution-core-plugin-execution plugin)))
    (if (and execution
             (not (getf (advanced-execution-report execution) :closed-p)))
        :healthy
        :degraded)))

;;; Execution backend provider plugins

(defclass execution-backend-provider-plugin (plugin)
  ((service-contract-id :initarg :service-contract-id
                        :reader execution-backend-plugin-service-contract-id)
   (backend :initarg :backend :initform nil
            :accessor execution-backend-plugin-backend)
   (execution-service :initform nil
                      :accessor execution-backend-plugin-execution-service)
   (previous-backend :initform nil
                     :accessor execution-backend-plugin-previous-backend)
   (registered-p :initform nil
                 :accessor execution-backend-plugin-registered-p))
  (:documentation "Base protected execution backend provider plugin.

Subclasses build one EXECUTION-BACKEND, register it with the injected
:EXECUTION-SERVICE, publish the backend under their backend service contract,
and restore or unregister the backend when stopped or rolled back."))

(defgeneric %execution-backend-plugin-build (plugin context)
  (:documentation "Build the execution backend for PLUGIN."))

(defmethod plugin-initialize ((plugin execution-backend-provider-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-start ((plugin execution-backend-provider-plugin) context)
  (let* ((service
           (%execution-adapter-plugin-resolve-service context :execution-service))
         (backend
           (or (execution-backend-plugin-backend plugin)
               (%execution-backend-plugin-build plugin context))))
    (unless (typep service 'execution-service)
      (error 'execution-error
             :reason (format nil "Backend provider ~S requires an EXECUTION-SERVICE, got ~S."
                             (plugin-id plugin) service)))
    (when (execution-service-closed-p service)
      (error 'execution-error
             :reason (format nil "Backend provider ~S cannot register into a closed execution service."
                             (plugin-id plugin))))
    (unless (typep backend 'execution-backend)
      (error 'invalid-execution-backend
             :reason (format nil "Backend provider ~S must build an EXECUTION-BACKEND, got ~S."
                             (plugin-id plugin) backend)))
    (let* ((backend-id (execution-backend-id backend))
           (previous (execution-service-find-backend service backend-id)))
      (execution-service-register-backend service backend :replace t)
      (setf (execution-backend-plugin-backend plugin) backend
            (execution-backend-plugin-execution-service plugin) service
            (execution-backend-plugin-previous-backend plugin) previous
            (execution-backend-plugin-registered-p plugin) t)
      (plugin-register-effect
       (lambda ()
         (when (eq (execution-service-find-backend service backend-id) backend)
           (if previous
               (execution-service-register-backend service previous :replace t)
               (execution-service-unregister-backend service backend-id))))
       :description (format nil "restore execution backend ~S" backend-id))
      (plugin-provide-service
       (execution-backend-plugin-service-contract-id plugin)
       :value backend
       :scope :singleton
       :contract-version
       +execution-backend-provider-service-contract-version+)
      (diagnostics-emit context :info
                        (format nil "Execution backend provider ~S started."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id
                                    (execution-backend-plugin-service-contract-id
                                     plugin)
                                    :backend-id backend-id
                                    :backend-type (type-of backend)
                                    :replaced-existing-p
                                    (not (null previous))))
      plugin)))

(defmethod plugin-stop ((plugin execution-backend-provider-plugin) context)
  (let ((backend (execution-backend-plugin-backend plugin)))
    (when backend
      (diagnostics-emit context :info
                        (format nil "Execution backend provider ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id
                                    (execution-backend-plugin-service-contract-id
                                     plugin)
                                    :backend-id
                                    (execution-backend-id backend))))
    (setf (execution-backend-plugin-backend plugin) nil
          (execution-backend-plugin-execution-service plugin) nil
          (execution-backend-plugin-previous-backend plugin) nil
          (execution-backend-plugin-registered-p plugin) nil)
    plugin))

(defmethod plugin-dispose ((plugin execution-backend-provider-plugin) context)
  (declare (ignore context))
  (setf (execution-backend-plugin-backend plugin) nil
        (execution-backend-plugin-execution-service plugin) nil
        (execution-backend-plugin-previous-backend plugin) nil
        (execution-backend-plugin-registered-p plugin) nil)
  plugin)

(defmethod plugin-health ((plugin execution-backend-provider-plugin) context)
  (declare (ignore context))
  (let ((backend (execution-backend-plugin-backend plugin))
        (service (execution-backend-plugin-execution-service plugin)))
    (if (and backend
             service
             (not (execution-service-closed-p service))
             (eq (execution-service-find-backend
                  service (execution-backend-id backend))
                 backend))
        :healthy
        :degraded)))

(defclass local-process-backend-provider-plugin (execution-backend-provider-plugin)
  ()
  (:documentation "Protected local-process execution backend provider plugin."))

(defclass terminal-backend-provider-plugin (execution-backend-provider-plugin)
  ()
  (:documentation "Protected terminal execution backend provider plugin."))

(defclass browser-backend-provider-plugin (execution-backend-provider-plugin)
  ()
  (:documentation "Protected browser execution backend provider plugin."))

(defclass computer-backend-provider-plugin (execution-backend-provider-plugin)
  ()
  (:documentation "Protected computer-use execution backend provider plugin."))

(defclass worktree-backend-provider-plugin (execution-backend-provider-plugin)
  ()
  (:documentation "Protected worktree execution backend provider plugin."))

(defmethod %execution-backend-plugin-build
    ((plugin local-process-backend-provider-plugin) context)
  (declare (ignore plugin context))
  (make-local-process-execution-backend))

(defmethod %execution-backend-plugin-build
    ((plugin terminal-backend-provider-plugin) context)
  (declare (ignore plugin context))
  (make-terminal-execution-backend))

(defmethod %execution-backend-plugin-build
    ((plugin browser-backend-provider-plugin) context)
  (declare (ignore plugin context))
  (make-browser-execution-backend))

(defmethod %execution-backend-plugin-build
    ((plugin computer-backend-provider-plugin) context)
  (declare (ignore plugin context))
  (make-computer-execution-backend))

(defmethod %execution-backend-plugin-build
    ((plugin worktree-backend-provider-plugin) context)
  (declare (ignore plugin context))
  (make-worktree-execution-backend))

(defun %make-execution-backend-provider-plugin
    (class id name contract-id version)
  (make-instance class
                 :id id
                 :name name
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :trusted-p t
                 :permissions '(:execution)
                 :service-contract-id contract-id
                 :service-contracts
                 (list (list :id contract-id
                             :version
                             +execution-backend-provider-service-contract-version+))
                 :required-service-injections
                 (list (list :id :execution-service :contract-version "1.0"))))

(defun make-execution-local-process-backend-plugin
    (&key (id :provider/execution-local-process)
          (version +ailisp-harness-version+))
  "Create the protected local-process execution backend provider plugin."
  (%make-execution-backend-provider-plugin
   'local-process-backend-provider-plugin
   id "Local-process execution backend provider plugin"
   :execution-backend-local-process version))

(defun make-execution-terminal-backend-plugin
    (&key (id :provider/execution-terminal)
          (version +ailisp-harness-version+))
  "Create the protected terminal execution backend provider plugin."
  (%make-execution-backend-provider-plugin
   'terminal-backend-provider-plugin
   id "Terminal execution backend provider plugin"
   :execution-backend-terminal version))

(defun make-execution-browser-backend-plugin
    (&key (id :provider/execution-browser)
          (version +ailisp-harness-version+))
  "Create the protected browser execution backend provider plugin."
  (%make-execution-backend-provider-plugin
   'browser-backend-provider-plugin
   id "Browser execution backend provider plugin"
   :execution-backend-browser version))

(defun make-execution-computer-backend-plugin
    (&key (id :provider/execution-computer)
          (version +ailisp-harness-version+))
  "Create the protected computer-use execution backend provider plugin."
  (%make-execution-backend-provider-plugin
   'computer-backend-provider-plugin
   id "Computer-use execution backend provider plugin"
   :execution-backend-computer version))

(defun make-execution-worktree-backend-plugin
    (&key (id :provider/execution-worktree)
          (version +ailisp-harness-version+))
  "Create the protected worktree execution backend provider plugin."
  (%make-execution-backend-provider-plugin
   'worktree-backend-provider-plugin
   id "Worktree execution backend provider plugin"
   :execution-backend-worktree version))
