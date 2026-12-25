(in-package #:ailh-orchestration)

;;; Orchestration scheduler and subagent manager core plugins

(defparameter +orchestration-scheduler-service-contract-version+ "1.0"
  "Contract version for the :ORCHESTRATION-SCHEDULER service.")

(defparameter +subagent-manager-service-contract-version+ "1.0"
  "Contract version for the :SUBAGENT-MANAGER service.")

(defconstant +orchestration-scheduler-context-key+
  :ailh-orchestration/scheduler
  "Context key under which the core scheduler plugin installs its scheduler.")

(defconstant +subagent-manager-context-key+
  :ailh-orchestration/subagent-manager
  "Context key under which the core subagent manager plugin installs its manager.")

(defun %orchestration-plugin-install-context-binding
    (context key value description)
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

(defun %orchestration-plugin-optional-service (context service-id)
  (let* ((kernel (current-kernel))
         (registry (and kernel (kernel-service-registry kernel))))
    (when registry
      (handler-case
          (service-registry-resolve registry service-id :context context)
        (error () nil)))))

(defun %orchestration-plugin-required-service (context service-id type)
  (let ((service (%orchestration-plugin-optional-service context service-id)))
    (unless service
      (error 'invalid-subagent
             :reason (format nil "Subagent manager plugin requires the ~S service."
                             service-id)))
    (when (and type (not (typep service type)))
      (error 'invalid-subagent
             :reason (format nil "Subagent manager plugin requires ~S service to provide ~S, got ~S."
                             service-id type service)))
    service))

(defun %orchestration-plugin-session-backend (context)
  (let ((service
          (%orchestration-plugin-optional-service context
                                                  :session-persistence)))
    (if (typep service 'session-service)
        (session-service-backend service)
        (make-session-backend-for-directory nil))))

(defun %orchestration-plugin-quiesce-subagents (manager)
  (when manager
    (dolist (handle (subagent-manager-list manager))
      (when (member (managed-subagent-status handle)
                    '(:registered :running)
                    :test #'eq)
        (handler-case
            (subagent-cancel handle "Subagent manager plugin stopped.")
          (error () nil))))))

;;; Orchestration scheduler core plugin

(defclass orchestration-scheduler-core-plugin (plugin)
  ((scheduler :initarg :scheduler :initform nil
              :accessor orchestration-scheduler-plugin-scheduler))
  (:documentation "Core plugin providing the :ORCHESTRATION-SCHEDULER service.

The plugin reuses a supplied or context-installed scheduler or creates one from
validated concurrency and policy config, publishes the service, installs the
context binding with scope-owned cleanup, and reports scheduler state in
diagnostics."))

(defmethod plugin-config-spec ((plugin orchestration-scheduler-core-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :max-concurrent
                          :type '(integer 1)
                          :default 1)
        (make-config-spec :policy
                          :type '(member :fifo :priority)
                          :default :fifo)))

(defun make-orchestration-scheduler-core-plugin
    (&key (id :core/orchestration-scheduler)
          (version +ailisp-harness-version+)
          scheduler
          (max-concurrent nil max-concurrent-supplied-p)
          (policy nil policy-supplied-p))
  "Create the built-in core orchestration scheduler plugin."
  (when (and scheduler
             (not (typep scheduler 'orchestration-scheduler)))
    (error 'invalid-orchestration-scheduler
           :reason
           (format nil "Orchestration scheduler plugin requires an ORCHESTRATION-SCHEDULER, got ~S."
                   scheduler)))
  (make-instance 'orchestration-scheduler-core-plugin
                 :id id
                 :name "Core orchestration scheduler plugin"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :scheduler scheduler
                 :config
                 (list :max-concurrent (if max-concurrent-supplied-p
                                           max-concurrent 1)
                       :policy (if policy-supplied-p policy :fifo))
                 :service-contracts
                 (list (list :id :orchestration-scheduler
                             :version
                             +orchestration-scheduler-service-contract-version+))))

(defmethod plugin-initialize ((plugin orchestration-scheduler-core-plugin)
                              context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-start ((plugin orchestration-scheduler-core-plugin) context)
  (let* ((supplied (orchestration-scheduler-plugin-scheduler plugin))
         (existing (context-get context
                                +orchestration-scheduler-context-key+ nil))
         (scheduler
           (or supplied
               (and (typep existing 'orchestration-scheduler) existing)
               (make-orchestration-scheduler
                :max-concurrent
                (plugin-config-value plugin :max-concurrent)
                :policy (plugin-config-value plugin :policy)))))
    (unless (typep scheduler 'orchestration-scheduler)
      (error 'invalid-orchestration-scheduler
             :reason
             (format nil "Orchestration scheduler plugin requires an ORCHESTRATION-SCHEDULER, got ~S."
                     scheduler)))
    (setf (orchestration-scheduler-plugin-scheduler plugin) scheduler)
    (%orchestration-plugin-install-context-binding
     context +orchestration-scheduler-context-key+ scheduler
     "restore orchestration scheduler context binding")
    (plugin-provide-service :orchestration-scheduler
                            :value scheduler
                            :scope :singleton
                            :contract-version
                            +orchestration-scheduler-service-contract-version+)
    (diagnostics-emit context :info
                      (format nil "Orchestration scheduler core plugin ~S started."
                              (plugin-id plugin))
                      :data (list :plugin-id (plugin-id plugin)
                                  :service-id :orchestration-scheduler
                                  :max-concurrent
                                  (scheduler-max-concurrent scheduler)
                                  :policy (scheduler-policy scheduler)
                                  :history-count
                                  (length (scheduler-history scheduler))))
    plugin))

(defmethod plugin-stop ((plugin orchestration-scheduler-core-plugin) context)
  (let ((scheduler (orchestration-scheduler-plugin-scheduler plugin)))
    (when scheduler
      (when (eq (context-get context
                             +orchestration-scheduler-context-key+ nil)
                scheduler)
        (context-remove context +orchestration-scheduler-context-key+))
      (diagnostics-emit context :info
                        (format nil "Orchestration scheduler core plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :orchestration-scheduler)))
    (setf (orchestration-scheduler-plugin-scheduler plugin) nil)
    plugin))

(defmethod plugin-dispose ((plugin orchestration-scheduler-core-plugin) context)
  (declare (ignore context))
  (setf (orchestration-scheduler-plugin-scheduler plugin) nil)
  plugin)

(defmethod plugin-health ((plugin orchestration-scheduler-core-plugin) context)
  (let ((scheduler (orchestration-scheduler-plugin-scheduler plugin)))
    (if (and scheduler
             (typep scheduler 'orchestration-scheduler)
             (context-has-p context
                            +orchestration-scheduler-context-key+)
             (eq (context-get context
                              +orchestration-scheduler-context-key+ nil)
                 scheduler))
        :healthy
        :degraded)))

;;; Subagent manager core plugin

(defclass subagent-manager-core-plugin (plugin)
  ((manager :initarg :manager :initform nil
            :accessor subagent-manager-plugin-manager)
   (agent-loop :initarg :agent-loop :initform nil
               :accessor %subagent-manager-plugin-agent-loop)
   (providers :initarg :providers :initform nil
              :accessor %subagent-manager-plugin-providers)
   (backend :initarg :backend :initform nil
            :accessor %subagent-manager-plugin-backend)
   (created-p :initform nil
              :accessor %subagent-manager-plugin-created-p))
  (:documentation "Core plugin providing the :SUBAGENT-MANAGER service.

The plugin resolves the required :AGENT-LOOP service (or uses a supplied
AGENT-LOOP), reuses a supplied or context-installed SUBAGENT-MANAGER, or creates
one from validated capacity/depth config and the optional session service
backend, publishes the service, installs the context binding with scope-owned
cleanup, and quiesces active managed subagents on stop."))

(defmethod plugin-config-spec ((plugin subagent-manager-core-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :max-active-subagents
                          :type '(integer 1)
                          :default 4)
        (make-config-spec :max-depth
                          :type '(integer 0)
                          :default 2)))

(defun make-subagent-manager-core-plugin
    (&key (id :core/subagent-manager)
          (version +ailisp-harness-version+)
          manager agent-loop providers backend
          (session-directory nil session-directory-supplied-p)
          (max-active-subagents nil max-active-subagents-supplied-p)
          (max-depth nil max-depth-supplied-p))
  "Create the built-in core subagent manager plugin.

When :BACKEND is NIL and :SESSION-DIRECTORY is supplied, the plugin builds a
file session backend for a non-NIL directory or a memory backend for NIL.
Without either, plugin start resolves the optional :SESSION-PERSISTENCE
service or falls back to memory. Plugin start resolves the required
:AGENT-LOOP service unless :AGENT-LOOP is supplied explicitly."
  (when (and manager (not (typep manager 'subagent-manager)))
    (error 'invalid-subagent
           :reason (format nil "Subagent manager plugin requires a SUBAGENT-MANAGER, got ~S."
                           manager)))
  (when (and agent-loop (not (typep agent-loop 'agent-loop)))
    (error 'invalid-subagent
           :reason (format nil "Subagent manager plugin agent loop must be an AGENT-LOOP, got ~S."
                           agent-loop)))
  (when (and providers (not (listp providers)))
    (error 'invalid-subagent
           :reason (format nil "Subagent manager plugin providers must be a list, got ~S."
                           providers)))
  (when (and session-directory
             (not (or (stringp session-directory)
                      (pathnamep session-directory))))
    (error 'invalid-subagent
           :reason (format nil "Subagent manager plugin session directory must be NIL, a string, or a pathname, got ~S."
                           session-directory)))
  (let ((effective-backend
          (or backend
              (when session-directory-supplied-p
                (make-session-backend-for-directory session-directory)))))
    (when (and effective-backend
               (not (typep effective-backend 'session-backend)))
      (error 'invalid-subagent
             :reason (format nil "Subagent manager plugin backend must be a SESSION-BACKEND, got ~S."
                             effective-backend)))
    (make-instance 'subagent-manager-core-plugin
                   :id id
                   :name "Core subagent manager plugin"
                   :version version
                   :runtime-min-version +ailisp-harness-version+
                   :manifest-version 1
                   :manager manager
                   :agent-loop agent-loop
                   :providers providers
                   :backend effective-backend
                   :permissions '(:session-persistence)
                   :required-service-injections
                   '((:id :agent-loop :contract-version "1.0"))
                   :optional-service-injections
                   '((:id :session-persistence :contract-version "1.0"))
                   :config
                   (list :max-active-subagents
                         (if max-active-subagents-supplied-p
                             max-active-subagents 4)
                         :max-depth (if max-depth-supplied-p max-depth 2))
                   :service-contracts
                   (list (list :id :subagent-manager
                               :version
                               +subagent-manager-service-contract-version+)))))

(defmethod plugin-initialize ((plugin subagent-manager-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-start ((plugin subagent-manager-core-plugin) context)
  (let* ((agent-loop
           (or (%subagent-manager-plugin-agent-loop plugin)
               (%orchestration-plugin-required-service
                context :agent-loop 'agent-loop)))
         (supplied (subagent-manager-plugin-manager plugin))
         (existing (context-get context +subagent-manager-context-key+ nil))
         (manager
           (or supplied
               (and (typep existing 'subagent-manager) existing)
               (make-subagent-manager
                :agent-loop agent-loop
                :providers (%subagent-manager-plugin-providers plugin)
                :backend
                (or (%subagent-manager-plugin-backend plugin)
                    (%orchestration-plugin-session-backend context))
                :max-active-subagents
                (plugin-config-value plugin :max-active-subagents)
                :max-depth (plugin-config-value plugin :max-depth)))))
    (unless (typep agent-loop 'agent-loop)
      (error 'invalid-subagent
             :reason (format nil "Subagent manager plugin requires an AGENT-LOOP, got ~S."
                             agent-loop)))
    (unless (typep manager 'subagent-manager)
      (error 'invalid-subagent
             :reason (format nil "Subagent manager plugin requires a SUBAGENT-MANAGER, got ~S."
                             manager)))
    (unless (typep (subagent-manager-agent-loop manager) 'agent-loop)
      (error 'invalid-subagent
             :reason (format nil "Subagent manager requires an AGENT-LOOP, got ~S."
                             (subagent-manager-agent-loop manager))))
    (setf (subagent-manager-plugin-manager plugin) manager
          (%subagent-manager-plugin-created-p plugin) (null existing))
    (%orchestration-plugin-install-context-binding
     context +subagent-manager-context-key+ manager
     "restore subagent manager context binding")
    (plugin-provide-service :subagent-manager
                            :value manager
                            :scope :singleton
                            :contract-version
                            +subagent-manager-service-contract-version+)
    (diagnostics-emit context :info
                      (format nil "Subagent manager core plugin ~S started."
                              (plugin-id plugin))
                      :data (list :plugin-id (plugin-id plugin)
                                  :service-id :subagent-manager
                                  :agent-loop-type (type-of agent-loop)
                                  :max-active-subagents
                                  (subagent-manager-max-active-subagents manager)
                                  :max-depth
                                  (subagent-manager-max-depth manager)
                                  :providers
                                  (mapcar (lambda (id)
                                            (intern (string-upcase
                                                     (symbol-name id))
                                                    :keyword))
                                          (subagent-provider-ids
                                           (subagent-manager-providers manager)))
                                  :active-count
                                  (subagent-manager-active-count manager)))
    plugin))

(defmethod plugin-stop ((plugin subagent-manager-core-plugin) context)
  (let ((manager (subagent-manager-plugin-manager plugin)))
    (when manager
      (%orchestration-plugin-quiesce-subagents manager)
      (when (eq (context-get context +subagent-manager-context-key+ nil)
                manager)
        (context-remove context +subagent-manager-context-key+))
      (diagnostics-emit context :info
                        (format nil "Subagent manager core plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :subagent-manager)))
    (setf (subagent-manager-plugin-manager plugin) nil
          (%subagent-manager-plugin-created-p plugin) nil)
    plugin))

(defmethod plugin-dispose ((plugin subagent-manager-core-plugin) context)
  (declare (ignore context))
  (setf (subagent-manager-plugin-manager plugin) nil
        (%subagent-manager-plugin-agent-loop plugin) nil
        (%subagent-manager-plugin-created-p plugin) nil)
  plugin)

(defmethod plugin-health ((plugin subagent-manager-core-plugin) context)
  (let ((manager (subagent-manager-plugin-manager plugin)))
    (if (and manager
             (typep manager 'subagent-manager)
             (context-has-p context +subagent-manager-context-key+)
             (eq (context-get context +subagent-manager-context-key+ nil)
                 manager))
        :healthy
        :degraded)))
