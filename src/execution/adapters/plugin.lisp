(in-package #:ailh-execution-adapters)

;;; Protected advanced-execution core plugin and execution backend providers

(defparameter +execution-advanced-service-contract-version+ "1.0"
  "Contract version for the :EXECUTION advanced execution service.")

(defparameter +execution-backend-provider-service-contract-version+ "1.0"
  "Contract version shared by execution backend provider services.")

(defparameter +execution-adapter-service-contract-version+ "1.0"
  "Contract version shared by optional browser and computer-use adapter services.")

(defun %execution-adapter-plugin-optional-service (context service-id)
  (handler-case
      (context-resolve-service context service-id)
    (error () nil)))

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
                    :accessor execution-core-plugin-worktree-config)
   (browser-adapter :initarg :browser-adapter :initform nil
                    :accessor execution-core-plugin-browser-adapter)
   (computer-use-adapter :initarg :computer-use-adapter :initform nil
                         :accessor execution-core-plugin-computer-use-adapter))
  (:documentation "Protected core plugin providing the :EXECUTION advanced
execution service over the injected :EXECUTION-SERVICE and :SECURITY-MANAGER.

The plugin constructs the advanced terminal/browser/computer-worktree facade
with backend auto-registration disabled so execution backend provider plugins
remain the only path that registers backends. Browser and computer-use
adapters may be injected explicitly at construction time or resolved from the
optional :BROWSER-ADAPTER and :COMPUTER-USE-ADAPTER services; absent adapters
fall back to disabled adapters. It publishes the service and closes adapter
resources on stop."))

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
          terminal-config run-code-config worktree-config
          browser-adapter computer-use-adapter)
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
  (when (and browser-adapter (not (typep browser-adapter 'browser-adapter)))
    (error 'execution-error
           :reason (format nil "Execution plugin browser adapter must be NIL or a BROWSER-ADAPTER, got ~S."
                           browser-adapter)))
  (when (and computer-use-adapter
             (not (typep computer-use-adapter 'computer-use-adapter)))
    (error 'execution-error
           :reason (format nil "Execution plugin computer-use adapter must be NIL or a COMPUTER-USE-ADAPTER, got ~S."
                           computer-use-adapter)))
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
                 :browser-adapter browser-adapter
                 :computer-use-adapter computer-use-adapter
                 :depends-on '(:core/security-manager :core/execution-service)
                 :service-contracts
                 (list (list :id :execution
                             :version +execution-advanced-service-contract-version+))
                 :required-service-injections
                 (list (list :id :execution-service :contract-version "1.0")
                       (list :id :security-manager :contract-version "1.0"))
                 :optional-service-injections
                 (list (list :id :browser-adapter
                             :contract-version
                             +execution-adapter-service-contract-version+)
                       (list :id :computer-use-adapter
                             :contract-version
                             +execution-adapter-service-contract-version+))
                 :config
                 (append
                  (when workspace-root-supplied-p
                    (list :workspace-root workspace-root))
                  (when workspace-directory-supplied-p
                    (list :workspace-directory workspace-directory)))))

(defmethod plugin-initialize ((plugin execution-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defun %execution-core-plugin-adapter (plugin context key type)
  (let ((value (or (ecase key
                     (:browser-adapter
                      (execution-core-plugin-browser-adapter plugin))
                     (:computer-use-adapter
                      (execution-core-plugin-computer-use-adapter plugin)))
                   (%execution-adapter-plugin-optional-service context key))))
    (unless (or (null value) (typep value type))
      (error 'execution-error
             :reason (format nil "Execution plugin ~S must resolve a ~S adapter, got ~S."
                             key type value)))
    value))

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
             (%execution-core-plugin-adapter plugin context :browser-adapter
                                             'browser-adapter))
           (computer-use-adapter
             (%execution-core-plugin-adapter plugin context :computer-use-adapter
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
      (plugin-register-resource
       (lambda ()
         (handler-case
             (advanced-execution-close execution)
           (error (condition)
             (diagnostics-emit
              context :warn
              (format nil "Execution core plugin ~S failed to close advanced execution: ~A"
                      (plugin-id plugin) condition)
              :data (list :plugin-id (plugin-id plugin)
                          :service-id :execution)))))
       :description "close advanced execution")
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
      (plugin-register-resource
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

;;; Optional execution adapter provider plugins

(defun %validate-execution-adapter-option (adapter type label)
  (when (and adapter (not (typep adapter type)))
    (error 'execution-error
           :reason (format nil "Execution adapter provider ~A must be NIL or a ~S, got ~S."
                           label type adapter))))

(defclass execution-adapter-provider-plugin (plugin)
  ((service-contract-id :initarg :service-contract-id
                        :reader execution-adapter-plugin-service-contract-id)
   (adapter :initarg :adapter :initform nil
            :accessor execution-adapter-plugin-adapter)
   (active-p :initform nil
             :accessor execution-adapter-plugin-active-p))
  (:documentation "Base protected execution adapter provider plugin.

Subclasses publish one browser or computer-use adapter under their adapter
service contract. Explicitly supplied adapters override the built-in disabled
default adapter so host integrations can inject real adapters without context
keys."))

(defgeneric %execution-adapter-plugin-build (plugin)
  (:documentation "Build the default adapter for PLUGIN."))

(defgeneric %execution-adapter-plugin-validate (plugin adapter)
  (:documentation "Validate ADAPTER for PLUGIN or signal an EXECUTION-ERROR."))

(defgeneric %execution-adapter-plugin-description (plugin adapter)
  (:documentation "Return a plist describing ADAPTER for PLUGIN diagnostics."))

(defmethod plugin-initialize ((plugin execution-adapter-provider-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-start ((plugin execution-adapter-provider-plugin) context)
  (let* ((contract-id (execution-adapter-plugin-service-contract-id plugin))
         (adapter (or (execution-adapter-plugin-adapter plugin)
                      (%execution-adapter-plugin-build plugin))))
    (%execution-adapter-plugin-validate plugin adapter)
    (setf (execution-adapter-plugin-adapter plugin) adapter)
    (plugin-provide-service contract-id
                            :value adapter
                            :scope :singleton
                            :contract-version
                            +execution-adapter-service-contract-version+)
    (setf (execution-adapter-plugin-active-p plugin) t)
    (diagnostics-emit context :info
                      (format nil "Execution adapter provider ~S started."
                              (plugin-id plugin))
                      :data (append (list :plugin-id (plugin-id plugin)
                                          :service-id contract-id
                                          :adapter-type (type-of adapter))
                                    (%execution-adapter-plugin-description
                                     plugin adapter)))
    plugin))

(defmethod plugin-stop ((plugin execution-adapter-provider-plugin) context)
  (when (execution-adapter-plugin-active-p plugin)
    (diagnostics-emit context :info
                      (format nil "Execution adapter provider ~S stopped."
                              (plugin-id plugin))
                      :data (list :plugin-id (plugin-id plugin)
                                  :service-id
                                  (execution-adapter-plugin-service-contract-id
                                   plugin)))
    (setf (execution-adapter-plugin-active-p plugin) nil))
  plugin)

(defmethod plugin-dispose ((plugin execution-adapter-provider-plugin) context)
  (declare (ignore context))
  (setf (execution-adapter-plugin-active-p plugin) nil
        (execution-adapter-plugin-adapter plugin) nil)
  plugin)

(defmethod plugin-health ((plugin execution-adapter-provider-plugin) context)
  (let ((adapter (execution-adapter-plugin-adapter plugin)))
    (if (and (execution-adapter-plugin-active-p plugin)
             adapter
             (eq (%execution-adapter-plugin-optional-service
                  context
                  (execution-adapter-plugin-service-contract-id plugin))
                 adapter))
        :healthy
        :degraded)))

(defclass browser-adapter-provider-plugin (execution-adapter-provider-plugin)
  ()
  (:documentation "Protected optional browser adapter provider plugin."))

(defclass computer-use-adapter-provider-plugin (execution-adapter-provider-plugin)
  ()
  (:documentation "Protected optional computer-use adapter provider plugin."))

(defmethod %execution-adapter-plugin-build
    ((plugin browser-adapter-provider-plugin))
  (declare (ignore plugin))
  (make-disabled-browser-adapter))

(defmethod %execution-adapter-plugin-build
    ((plugin computer-use-adapter-provider-plugin))
  (declare (ignore plugin))
  (make-disabled-computer-use-adapter))

(defmethod %execution-adapter-plugin-validate
    ((plugin browser-adapter-provider-plugin) adapter)
  (declare (ignore plugin))
  (unless (typep adapter 'browser-adapter)
    (error 'execution-error
           :reason (format nil "Browser adapter provider must publish a BROWSER-ADAPTER, got ~S."
                           adapter)))
  adapter)

(defmethod %execution-adapter-plugin-validate
    ((plugin computer-use-adapter-provider-plugin) adapter)
  (declare (ignore plugin))
  (unless (typep adapter 'computer-use-adapter)
    (error 'execution-error
           :reason (format nil "Computer-use adapter provider must publish a COMPUTER-USE-ADAPTER, got ~S."
                           adapter)))
  adapter)

(defmethod %execution-adapter-plugin-description
    ((plugin browser-adapter-provider-plugin) adapter)
  (declare (ignore plugin))
  (list :adapter-name (browser-adapter-name adapter)
        :available-p (browser-adapter-available-p adapter)))

(defmethod %execution-adapter-plugin-description
    ((plugin computer-use-adapter-provider-plugin) adapter)
  (declare (ignore plugin))
  (list :adapter-name (computer-use-adapter-name adapter)
        :available-p (computer-use-adapter-available-p adapter)))

(defun %make-execution-adapter-provider-plugin
    (class id name contract-id version &key adapter)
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
                             +execution-adapter-service-contract-version+))
                 :adapter adapter))

(defun make-browser-adapter-provider-plugin
    (&key (id :provider/browser-adapter)
          (version +ailisp-harness-version+)
          adapter)
  "Create the protected optional browser adapter provider plugin."
  (%validate-execution-adapter-option adapter 'browser-adapter "browser adapter")
  (%make-execution-adapter-provider-plugin
   'browser-adapter-provider-plugin
   id "Browser adapter provider plugin" :browser-adapter version
   :adapter adapter))

(defun make-computer-use-adapter-provider-plugin
    (&key (id :provider/computer-use-adapter)
          (version +ailisp-harness-version+)
          adapter)
  "Create the protected optional computer-use adapter provider plugin."
  (%validate-execution-adapter-option adapter 'computer-use-adapter
                                      "computer-use adapter")
  (%make-execution-adapter-provider-plugin
   'computer-use-adapter-provider-plugin
   id "Computer-use adapter provider plugin" :computer-use-adapter version
   :adapter adapter))
