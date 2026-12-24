(in-package #:ailh-context)

;;; Context core plugins and artifact service

(defparameter +prompt-registry-service-contract-version+ "1.0"
  "Contract version for the :PROMPT-REGISTRY service.")

(defparameter +workspace-instructions-service-contract-version+ "1.0"
  "Contract version for the :WORKSPACE-INSTRUCTIONS service.")

(defparameter +context-budgets-service-contract-version+ "1.0"
  "Contract version for the :CONTEXT-BUDGETS service.")

(defparameter +context-compaction-service-contract-version+ "1.0"
  "Contract version for the :CONTEXT-COMPACTION and :CONTEXT-SPILL services.")

(defparameter +context-artifacts-service-contract-version+ "1.0"
  "Contract version for the :CONTEXT-ARTIFACTS service.")

(defconstant +runtime-capability-bridge-context-key+
  :ailh-plugin/capability-bridge
  "Optional context hook installed by the host for capability plugin bridges.")

(defconstant +workspace-instructions-context-key+
  :ailh-context/workspace-instructions
  "Context key under which the workspace instruction plugin installs its loader.")

(defconstant +context-budgets-context-key+
  :ailh-context/context-budgets
  "Context key under which the context budget plugin installs its registry.")

(defconstant +context-compaction-context-key+
  :ailh-context/context-compaction
  "Context key under which the compaction plugin installs its policy.")

(defconstant +context-spill-context-key+
  :ailh-context/context-spill
  "Context key under which the compaction plugin installs its spill policy.")

(defconstant +context-artifacts-context-key+
  :ailh-context/context-artifacts
  "Context key under which the context artifact plugin installs its service.")

(defun %context-plugin-install-context-binding (context key value description)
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

(defun %context-plugin-register-runtime-capability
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

(defun %context-plugin-resolve-service (context service-id condition-maker)
  (let* ((kernel (current-kernel))
         (registry (and kernel (kernel-service-registry kernel))))
    (unless registry
      (funcall condition-maker
               (format nil "Plugin requires kernel service registry to resolve ~S."
                       service-id)))
    (handler-case
        (service-registry-resolve registry service-id :context context)
      (error (condition)
        (funcall condition-maker
                 (format nil "Could not resolve required service ~S: ~A"
                         service-id condition))))))

;;; Prompt registry core plugin

(defclass prompt-registry-core-plugin (plugin)
  ((registry :initarg :registry :initform nil
             :accessor prompt-registry-plugin-registry))
  (:documentation "Core plugin providing the scope-aware :PROMPT-REGISTRY service.

The plugin reuses a registry already installed in the host context or creates
one, attaches the kernel root scope for scoped :PROMPT contributions, publishes
the service, and bridges the legacy runtime :PROMPT-REGISTRY capability."))

(defun make-prompt-registry-core-plugin
    (&key (id :core/prompt-registry) (version +ailisp-harness-version+)
          registry)
  "Create the built-in core prompt registry plugin."
  (make-instance 'prompt-registry-core-plugin
                 :id id
                 :name "Core prompt registry plugin"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :registry registry
                 :service-contracts
                 (list (list :id :prompt-registry
                             :version +prompt-registry-service-contract-version+))))

(defmethod plugin-initialize ((plugin prompt-registry-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-start ((plugin prompt-registry-core-plugin) context)
  (let* ((supplied (prompt-registry-plugin-registry plugin))
         (existing (context-get context +prompt-registry-context-key+ nil))
         (registry
           (or supplied
               (cond
                 ((null existing) (make-prompt-section-registry))
                 ((typep existing 'prompt-section-registry) existing)
                 (t (error 'invalid-prompt-registry
                           :reason (format nil "Context prompt registry must be a PROMPT-SECTION-REGISTRY, got ~S."
                                           existing)))))))
    (unless (typep registry 'prompt-section-registry)
      (error 'invalid-prompt-registry
             :reason (format nil "Prompt registry plugin requires a PROMPT-SECTION-REGISTRY, got ~S."
                             registry)))
    (when (null (prompt-registry-scope registry))
      (let* ((kernel (current-kernel))
             (root (and kernel (kernel-root-scope kernel))))
        (when (and root (not (scope-disposed-p root)))
          (prompt-registry-attach-scope registry root)
          (plugin-register-effect
           (lambda ()
             (when (eq (prompt-registry-scope registry) root)
               (setf (%prompt-registry-scope-slot registry) nil)))
           :description "detach prompt registry root scope"))))
    (setf (prompt-registry-plugin-registry plugin) registry)
    (%context-plugin-install-context-binding
     context +prompt-registry-context-key+ registry
     "restore prompt registry context binding")
    (plugin-provide-service :prompt-registry
                            :value registry
                            :scope :singleton
                            :contract-version
                            +prompt-registry-service-contract-version+)
    (%context-plugin-register-runtime-capability
     plugin context :prompt-registry registry
     +prompt-registry-service-contract-version+)
    (diagnostics-emit context :info
                      (format nil "Prompt registry core plugin ~S started."
                              (plugin-id plugin))
                      :data (list :plugin-id (plugin-id plugin)
                                  :service-id :prompt-registry
                                  :section-count
                                  (length (prompt-registry-sections registry))
                                  :scope-attached-p
                                  (not (null (prompt-registry-scope registry)))))
    plugin))

(defmethod plugin-stop ((plugin prompt-registry-core-plugin) context)
  (let ((registry (prompt-registry-plugin-registry plugin)))
    (when registry
      (when (eq (context-get context +prompt-registry-context-key+ nil) registry)
        (context-remove context +prompt-registry-context-key+))
      (diagnostics-emit context :info
                        (format nil "Prompt registry core plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :prompt-registry)))
    (setf (prompt-registry-plugin-registry plugin) nil)
    plugin))

(defmethod plugin-dispose ((plugin prompt-registry-core-plugin) context)
  (declare (ignore context))
  (setf (prompt-registry-plugin-registry plugin) nil)
  plugin)

(defmethod plugin-health ((plugin prompt-registry-core-plugin) context)
  (let ((registry (prompt-registry-plugin-registry plugin)))
    (if (and registry
             (context-has-p context +prompt-registry-context-key+)
             (eq (context-get context +prompt-registry-context-key+ nil) registry))
        :healthy
        :degraded)))

;;; Workspace instructions core plugin

(defclass workspace-instructions-core-plugin (plugin)
  ((loader :initarg :loader :initform nil
           :accessor workspace-instructions-plugin-loader))
  (:documentation "Core plugin providing the :WORKSPACE-INSTRUCTIONS loader service."))

(defmethod plugin-config-spec ((plugin workspace-instructions-core-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :root :type '(or null string) :default nil)
        (make-config-spec :directory :type '(or null string) :default nil)
        (make-config-spec :filenames
                          :type '(and list (not null))
                          :default '("AGENTS.md" "AGENTS.txt" "AGENTS.lisp"))
        (make-config-spec :max-file-bytes :type '(integer 1) :default 16384)
        (make-config-spec :max-total-bytes :type '(integer 1) :default 65536)
        (make-config-spec :role
                          :type '(member :system :developer :user)
                          :default :developer)))

(defun make-workspace-instructions-core-plugin
    (&key (id :core/workspace-instructions)
          (version +ailisp-harness-version+)
          loader
          (root nil root-supplied-p)
          (directory nil directory-supplied-p)
          (filenames nil filenames-supplied-p)
          (max-file-bytes nil max-file-bytes-supplied-p)
          (max-total-bytes nil max-total-bytes-supplied-p)
          (role nil role-supplied-p))
  "Create the built-in core workspace instructions plugin."
  (make-instance 'workspace-instructions-core-plugin
                 :id id
                 :name "Core workspace instructions plugin"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :loader loader
                 :config
                 (list :root (if root-supplied-p root nil)
                       :directory (if directory-supplied-p directory nil)
                       :filenames (if filenames-supplied-p
                                      filenames
                                      '("AGENTS.md" "AGENTS.txt" "AGENTS.lisp"))
                       :max-file-bytes (if max-file-bytes-supplied-p
                                           max-file-bytes 16384)
                       :max-total-bytes (if max-total-bytes-supplied-p
                                            max-total-bytes 65536)
                       :role (if role-supplied-p role :developer))
                 :service-contracts
                 (list (list :id :workspace-instructions
                             :version
                             +workspace-instructions-service-contract-version+))))

(defmethod plugin-initialize ((plugin workspace-instructions-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-start ((plugin workspace-instructions-core-plugin) context)
  (let* ((supplied (workspace-instructions-plugin-loader plugin))
         (root (or (plugin-config-value plugin :root)
                   (namestring (uiop:getcwd))))
         (loader
           (or supplied
               (make-workspace-instruction-loader
                :root root
                :directory (plugin-config-value plugin :directory)
                :filenames (plugin-config-value plugin :filenames)
                :max-file-bytes (plugin-config-value plugin :max-file-bytes)
                :max-total-bytes (plugin-config-value plugin :max-total-bytes)
                :role (plugin-config-value plugin :role)))))
    (unless (typep loader 'workspace-instruction-loader)
      (error 'invalid-workspace-instructions
             :reason (format nil "Workspace plugin requires a WORKSPACE-INSTRUCTION-LOADER, got ~S."
                             loader)))
    (setf (workspace-instructions-plugin-loader plugin) loader)
    (%context-plugin-install-context-binding
     context +workspace-instructions-context-key+ loader
     "restore workspace instruction loader context binding")
    (plugin-provide-service :workspace-instructions
                            :value loader
                            :scope :singleton
                            :contract-version
                            +workspace-instructions-service-contract-version+)
    (diagnostics-emit context :info
                      (format nil "Workspace instructions core plugin ~S started."
                              (plugin-id plugin))
                      :data (list :plugin-id (plugin-id plugin)
                                  :service-id :workspace-instructions
                                  :root (namestring
                                         (workspace-instruction-loader-root loader))
                                  :directory
                                  (namestring
                                   (workspace-instruction-loader-directory loader))
                                  :filenames
                                  (copy-list
                                   (workspace-instruction-loader-filenames loader))))
    plugin))

(defmethod plugin-stop ((plugin workspace-instructions-core-plugin) context)
  (let ((loader (workspace-instructions-plugin-loader plugin)))
    (when loader
      (when (eq (context-get context +workspace-instructions-context-key+ nil)
                loader)
        (context-remove context +workspace-instructions-context-key+))
      (diagnostics-emit context :info
                        (format nil "Workspace instructions core plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :workspace-instructions)))
    (setf (workspace-instructions-plugin-loader plugin) nil)
    plugin))

(defmethod plugin-dispose ((plugin workspace-instructions-core-plugin) context)
  (declare (ignore context))
  (setf (workspace-instructions-plugin-loader plugin) nil)
  plugin)

(defmethod plugin-health ((plugin workspace-instructions-core-plugin) context)
  (let ((loader (workspace-instructions-plugin-loader plugin)))
    (if (and loader
             (context-has-p context +workspace-instructions-context-key+)
             (eq (context-get context +workspace-instructions-context-key+ nil)
                 loader))
        :healthy
        :degraded)))

;;; Context budgets core plugin

(defclass context-budgets-core-plugin (plugin)
  ((registry :initarg :registry :initform nil
             :accessor context-budgets-plugin-registry))
  (:documentation "Core plugin providing the :CONTEXT-BUDGETS registry service."))

(defmethod plugin-config-spec ((plugin context-budgets-core-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :context-window :type '(integer 1) :default 32768)
        (make-config-spec :output-reserve :type '(integer 0) :default 0)
        (make-config-spec :pressure-threshold
                          :type '(real (0) 1)
                          :default 0.75)
        (make-config-spec :critical-threshold
                          :type '(real (0) 1)
                          :default 0.9)))

(defun make-context-budgets-core-plugin
    (&key (id :core/context-budgets)
          (version +ailisp-harness-version+)
          registry
          (context-window nil context-window-supplied-p)
          (output-reserve nil output-reserve-supplied-p)
          (pressure-threshold nil pressure-threshold-supplied-p)
          (critical-threshold nil critical-threshold-supplied-p))
  "Create the built-in core context budgets plugin."
  (make-instance 'context-budgets-core-plugin
                 :id id
                 :name "Core context budgets plugin"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :registry registry
                 :config
                 (list :context-window (if context-window-supplied-p
                                           context-window 32768)
                       :output-reserve (if output-reserve-supplied-p
                                           output-reserve 0)
                       :pressure-threshold
                       (if pressure-threshold-supplied-p
                           pressure-threshold 0.75)
                       :critical-threshold
                       (if critical-threshold-supplied-p
                           critical-threshold 0.9))
                 :service-contracts
                 (list (list :id :context-budgets
                             :version
                             +context-budgets-service-contract-version+))))

(defmethod plugin-initialize ((plugin context-budgets-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-start ((plugin context-budgets-core-plugin) context)
  (let* ((supplied (context-budgets-plugin-registry plugin))
         (registry
           (or supplied
               (make-context-budget-registry
                :default-budget
                (make-context-budget
                 :context-window (plugin-config-value plugin :context-window)
                 :output-reserve (plugin-config-value plugin :output-reserve)
                 :pressure-threshold
                 (plugin-config-value plugin :pressure-threshold)
                 :critical-threshold
                 (plugin-config-value plugin :critical-threshold))))))
    (unless (typep registry 'context-budget-registry)
      (error 'invalid-context-budget
             :reason (format nil "Context budgets plugin requires a CONTEXT-BUDGET-REGISTRY, got ~S."
                             registry)))
    (setf (context-budgets-plugin-registry plugin) registry)
    (%context-plugin-install-context-binding
     context +context-budgets-context-key+ registry
     "restore context budget registry context binding")
    (plugin-provide-service :context-budgets
                            :value registry
                            :scope :singleton
                            :contract-version
                            +context-budgets-service-contract-version+)
    (diagnostics-emit context :info
                      (format nil "Context budgets core plugin ~S started."
                              (plugin-id plugin))
                      :data (list :plugin-id (plugin-id plugin)
                                  :service-id :context-budgets
                                  :entry-count
                                  (length (context-budget-entries registry))))
    plugin))

(defmethod plugin-stop ((plugin context-budgets-core-plugin) context)
  (let ((registry (context-budgets-plugin-registry plugin)))
    (when registry
      (when (eq (context-get context +context-budgets-context-key+ nil)
                registry)
        (context-remove context +context-budgets-context-key+))
      (diagnostics-emit context :info
                        (format nil "Context budgets core plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :context-budgets)))
    (setf (context-budgets-plugin-registry plugin) nil)
    plugin))

(defmethod plugin-dispose ((plugin context-budgets-core-plugin) context)
  (declare (ignore context))
  (setf (context-budgets-plugin-registry plugin) nil)
  plugin)

(defmethod plugin-health ((plugin context-budgets-core-plugin) context)
  (let ((registry (context-budgets-plugin-registry plugin)))
    (if (and registry
             (context-has-p context +context-budgets-context-key+)
             (eq (context-get context +context-budgets-context-key+ nil)
                 registry))
        :healthy
        :degraded)))

;;; Context compaction and spill policy core plugin

(defclass context-compaction-core-plugin (plugin)
  ((compaction-policy :initarg :compaction-policy :initform nil
                      :accessor context-compaction-plugin-policy)
   (spill-policy :initarg :spill-policy :initform nil
                 :accessor context-compaction-plugin-spill-policy))
  (:documentation "Core plugin providing :CONTEXT-COMPACTION and :CONTEXT-SPILL policy services."))

(defmethod plugin-config-spec ((plugin context-compaction-core-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :keep-recent-turns
                          :type '(integer 0) :default 1)
        (make-config-spec :keep-recent-events
                          :type '(integer 0) :default 4)
        (make-config-spec :prune-tool-results-p
                          :type '(member t nil) :default t)
        (make-config-spec :keep-recent-tool-results
                          :type '(integer 0) :default 2)
        (make-config-spec :max-summary-chars
                          :type '(integer 1) :default 4000)
        (make-config-spec :summary-prefix
                          :type 'string :default "[Compacted context]")
        (make-config-spec :spill-max-inline-bytes
                          :type '(integer 1) :default 2048)
        (make-config-spec :spill-preview-bytes
                          :type '(integer 0) :default 256)
        (make-config-spec :spill-enabled-p
                          :type '(member t nil) :default t)))

(defun make-context-compaction-core-plugin
    (&key (id :core/context-compaction)
          (version +ailisp-harness-version+)
          compaction-policy
          spill-policy
          (keep-recent-turns nil keep-recent-turns-supplied-p)
          (keep-recent-events nil keep-recent-events-supplied-p)
          (prune-tool-results-p nil prune-tool-results-p-supplied-p)
          (keep-recent-tool-results nil keep-recent-tool-results-supplied-p)
          (max-summary-chars nil max-summary-chars-supplied-p)
          (summary-prefix nil summary-prefix-supplied-p)
          (spill-max-inline-bytes nil spill-max-inline-bytes-supplied-p)
          (spill-preview-bytes nil spill-preview-bytes-supplied-p)
          (spill-enabled-p nil spill-enabled-p-supplied-p))
  "Create the built-in core context compaction and spill policy plugin."
  (make-instance 'context-compaction-core-plugin
                 :id id
                 :name "Core context compaction plugin"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :compaction-policy compaction-policy
                 :spill-policy spill-policy
                 :config
                 (list :keep-recent-turns
                       (if keep-recent-turns-supplied-p
                           keep-recent-turns 1)
                       :keep-recent-events
                       (if keep-recent-events-supplied-p
                           keep-recent-events 4)
                       :prune-tool-results-p
                       (if prune-tool-results-p-supplied-p
                           prune-tool-results-p t)
                       :keep-recent-tool-results
                       (if keep-recent-tool-results-supplied-p
                           keep-recent-tool-results 2)
                       :max-summary-chars
                       (if max-summary-chars-supplied-p
                           max-summary-chars 4000)
                       :summary-prefix
                       (if summary-prefix-supplied-p
                           summary-prefix "[Compacted context]")
                       :spill-max-inline-bytes
                       (if spill-max-inline-bytes-supplied-p
                           spill-max-inline-bytes 2048)
                       :spill-preview-bytes
                       (if spill-preview-bytes-supplied-p
                           spill-preview-bytes 256)
                       :spill-enabled-p
                       (if spill-enabled-p-supplied-p
                           spill-enabled-p t))
                 :service-contracts
                 (list (list :id :context-compaction
                             :version
                             +context-compaction-service-contract-version+)
                       (list :id :context-spill
                             :version
                             +context-compaction-service-contract-version+))))

(defmethod plugin-initialize ((plugin context-compaction-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-start ((plugin context-compaction-core-plugin) context)
  (let* ((supplied-policy (context-compaction-plugin-policy plugin))
         (supplied-spill (context-compaction-plugin-spill-policy plugin))
         (policy
           (or supplied-policy
               (make-compaction-policy
                :keep-recent-turns
                (plugin-config-value plugin :keep-recent-turns)
                :keep-recent-events
                (plugin-config-value plugin :keep-recent-events)
                :prune-tool-results-p
                (plugin-config-value plugin :prune-tool-results-p)
                :keep-recent-tool-results
                (plugin-config-value plugin :keep-recent-tool-results)
                :max-summary-chars
                (plugin-config-value plugin :max-summary-chars)
                :summary-prefix
                (plugin-config-value plugin :summary-prefix))))
         (spill
           (or supplied-spill
               (make-spill-policy
                :max-inline-bytes
                (plugin-config-value plugin :spill-max-inline-bytes)
                :preview-bytes
                (plugin-config-value plugin :spill-preview-bytes)
                :enabled-p
                (plugin-config-value plugin :spill-enabled-p)))))
    (unless (typep policy 'compaction-policy)
      (error 'invalid-compaction
             :reason (format nil "Compaction plugin requires a COMPACTION-POLICY, got ~S."
                             policy)))
    (unless (typep spill 'spill-policy)
      (error 'invalid-content-store
             :reason (format nil "Compaction plugin requires a SPILL-POLICY, got ~S."
                             spill)))
    (setf (context-compaction-plugin-policy plugin) policy
          (context-compaction-plugin-spill-policy plugin) spill)
    (%context-plugin-install-context-binding
     context +context-compaction-context-key+ policy
     "restore context compaction policy context binding")
    (%context-plugin-install-context-binding
     context +context-spill-context-key+ spill
     "restore context spill policy context binding")
    (plugin-provide-service :context-compaction
                            :value policy
                            :scope :singleton
                            :contract-version
                            +context-compaction-service-contract-version+)
    (plugin-provide-service :context-spill
                            :value spill
                            :scope :singleton
                            :contract-version
                            +context-compaction-service-contract-version+)
    (diagnostics-emit context :info
                      (format nil "Context compaction core plugin ~S started."
                              (plugin-id plugin))
                      :data (list :plugin-id (plugin-id plugin)
                                  :service-ids '(:context-compaction
                                                 :context-spill)
                                  :keep-recent-turns
                                  (compaction-policy-keep-recent-turns policy)
                                  :spill-enabled-p
                                  (spill-policy-enabled-p spill)))
    plugin))

(defmethod plugin-stop ((plugin context-compaction-core-plugin) context)
  (let ((policy (context-compaction-plugin-policy plugin))
        (spill (context-compaction-plugin-spill-policy plugin)))
    (when policy
      (when (eq (context-get context +context-compaction-context-key+ nil) policy)
        (context-remove context +context-compaction-context-key+)))
    (when spill
      (when (eq (context-get context +context-spill-context-key+ nil) spill)
        (context-remove context +context-spill-context-key+)))
    (when (or policy spill)
      (diagnostics-emit context :info
                        (format nil "Context compaction core plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-ids '(:context-compaction
                                                   :context-spill))))
    (setf (context-compaction-plugin-policy plugin) nil
          (context-compaction-plugin-spill-policy plugin) nil)
    plugin))

(defmethod plugin-dispose ((plugin context-compaction-core-plugin) context)
  (declare (ignore context))
  (setf (context-compaction-plugin-policy plugin) nil
        (context-compaction-plugin-spill-policy plugin) nil)
  plugin)

(defmethod plugin-health ((plugin context-compaction-core-plugin) context)
  (let ((policy (context-compaction-plugin-policy plugin))
        (spill (context-compaction-plugin-spill-policy plugin)))
    (if (and policy spill
             (context-has-p context +context-compaction-context-key+)
             (eq (context-get context +context-compaction-context-key+ nil)
                 policy)
             (context-has-p context +context-spill-context-key+)
             (eq (context-get context +context-spill-context-key+ nil)
                 spill))
        :healthy
        :degraded)))

;;; Context artifact service and core plugin

(defclass context-artifact-service ()
  ((content-store :initarg :content-store
                  :reader context-artifact-service-content-store)
   (spill-policy :initarg :spill-policy
                 :reader context-artifact-service-spill-policy))
  (:documentation "Context artifact facade over a CONTENT-STORE and SPILL-POLICY.

It creates artifact records for oversized content and converts artifacts into
protocol artifact events without depending on a concrete content backend."))

(defun make-context-artifact-service (&key content-store
                                           (spill-policy (make-spill-policy)))
  "Create a validated CONTEXT-ARTIFACT-SERVICE."
  (unless (typep content-store 'content-store)
    (error 'invalid-content-store
           :reason (format nil "Context artifact service requires a CONTENT-STORE, got ~S."
                           content-store)))
  (check-type spill-policy spill-policy)
  (make-instance 'context-artifact-service
                 :content-store content-store
                 :spill-policy spill-policy))

(defun context-artifact-service-spill-content
    (service content &key (kind :spill) (media-type "text/plain")
                        policy metadata)
  "Spill CONTENT using SERVICE's store and policy; return (values artifact observation)."
  (check-type service context-artifact-service)
  (spill-content (context-artifact-service-content-store service)
                 content
                 :kind kind
                 :media-type media-type
                 :policy (or policy
                             (context-artifact-service-spill-policy service))
                 :metadata metadata))

(defun context-artifact-service-spill-tool-output
    (service observation &key policy tool-id tool-call-id)
  "Spill oversized tool OBSERVATION using SERVICE; return (values artifact observation)."
  (check-type service context-artifact-service)
  (spill-tool-output (context-artifact-service-content-store service)
                     observation
                     :policy (or policy
                                 (context-artifact-service-spill-policy service))
                     :tool-id tool-id
                     :tool-call-id tool-call-id))

(defun context-artifact-service-artifact-to-event
    (service artifact &key source-sequence turn step metadata)
  "Create an ARTIFACT-EVENT referencing ARTIFACT through SERVICE."
  (check-type service context-artifact-service)
  (artifact-to-event artifact
                     :source-sequence source-sequence
                     :turn turn
                     :step step
                     :metadata metadata))

(defun context-artifact-service-report (service)
  "Return a safe diagnostic plist describing SERVICE."
  (check-type service context-artifact-service)
  (let ((policy (context-artifact-service-spill-policy service)))
    (list :content-store-type
          (type-of (context-artifact-service-content-store service))
          :spill-enabled-p (spill-policy-enabled-p policy)
          :spill-max-inline-bytes (spill-policy-max-inline-bytes policy)
          :spill-preview-bytes (spill-policy-preview-bytes policy))))

(defclass context-artifacts-core-plugin (plugin)
  ((service :initarg :service :initform nil
            :accessor context-artifacts-plugin-service)
   (content-store :initarg :content-store :initform nil
                  :reader context-artifacts-plugin-content-store)
   (spill-policy :initarg :spill-policy :initform nil
                 :reader context-artifacts-plugin-spill-policy))
  (:documentation "Core plugin providing the :CONTEXT-ARTIFACTS service over content and spill services."))

(defun make-context-artifacts-core-plugin
    (&key (id :core/context-artifacts)
          (version +ailisp-harness-version+)
          service content-store spill-policy)
  "Create the built-in core context artifacts plugin."
  (make-instance 'context-artifacts-core-plugin
                 :id id
                 :name "Core context artifacts plugin"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :service service
                 :content-store content-store
                 :spill-policy spill-policy
                 :config nil
                 :required-service-injections
                 '((:id :content-store :contract-version "1.0")
                   (:id :context-spill :contract-version "1.0"))
                 :service-contracts
                 (list (list :id :context-artifacts
                             :version
                             +context-artifacts-service-contract-version+))))

(defmethod plugin-initialize ((plugin context-artifacts-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-start ((plugin context-artifacts-core-plugin) context)
  (let* ((supplied (context-artifacts-plugin-service plugin))
         (service
           (or supplied
               (let ((store
                       (or (context-artifacts-plugin-content-store plugin)
                           (%context-plugin-resolve-service
                            context :content-store
                            (lambda (reason)
                              (error 'invalid-content-store
                                     :reason reason)))))
                     (spill
                       (or (context-artifacts-plugin-spill-policy plugin)
                           (%context-plugin-resolve-service
                            context :context-spill
                            (lambda (reason)
                              (error 'invalid-content-store
                                     :reason reason))))))
                 (make-context-artifact-service
                  :content-store store :spill-policy spill)))))
    (unless (typep service 'context-artifact-service)
      (error 'invalid-content-store
             :reason (format nil "Context artifacts plugin requires a CONTEXT-ARTIFACT-SERVICE, got ~S."
                             service)))
    (setf (context-artifacts-plugin-service plugin) service)
    (%context-plugin-install-context-binding
     context +context-artifacts-context-key+ service
     "restore context artifact service context binding")
    (plugin-provide-service :context-artifacts
                            :value service
                            :scope :singleton
                            :contract-version
                            +context-artifacts-service-contract-version+)
    (diagnostics-emit context :info
                      (format nil "Context artifacts core plugin ~S started."
                              (plugin-id plugin))
                      :data (append (list :plugin-id (plugin-id plugin)
                                          :service-id :context-artifacts)
                                    (context-artifact-service-report service)))
    plugin))

(defmethod plugin-stop ((plugin context-artifacts-core-plugin) context)
  (let ((service (context-artifacts-plugin-service plugin)))
    (when service
      (when (eq (context-get context +context-artifacts-context-key+ nil)
                service)
        (context-remove context +context-artifacts-context-key+))
      (diagnostics-emit context :info
                        (format nil "Context artifacts core plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :context-artifacts)))
    (setf (context-artifacts-plugin-service plugin) nil)
    plugin))

(defmethod plugin-dispose ((plugin context-artifacts-core-plugin) context)
  (declare (ignore context))
  (setf (context-artifacts-plugin-service plugin) nil)
  plugin)

(defmethod plugin-health ((plugin context-artifacts-core-plugin) context)
  (let ((service (context-artifacts-plugin-service plugin)))
    (if (and service
             (context-has-p context +context-artifacts-context-key+)
             (eq (context-get context +context-artifacts-context-key+ nil)
                 service))
        :healthy
        :degraded)))
