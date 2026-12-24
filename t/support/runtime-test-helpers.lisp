(in-package #:ailh-tests)

(defun m19-repo-root ()
  (asdf:system-source-directory "ailh"))

(defun m19-mock-script ()
  (namestring (merge-pathnames "t/support/mock-integration-server.lisp"
                               (m19-repo-root))))

(defun m19-sbcl-command ()
  (let* ((argv (first sb-ext:*posix-argv*))
         (probe (and argv (probe-file argv))))
    (if probe
        (namestring (truename probe))
        (error "SBCL executable not found in *POSIX-ARGV*."))))

(defun m19-environment (&key (mode "mcp") (behavior ""))
  (append (list (cons :lang "C")
                (cons :mock_mode mode)
                (cons :mock_behavior behavior)
                (cons :path "/usr/bin:/bin"))
          (let ((home (sb-ext:posix-getenv "HOME")))
            (when home (list (cons :home home))))
          (let ((sbcl-home (sb-ext:posix-getenv "SBCL_HOME")))
            (when sbcl-home (list (cons :sbcl_home sbcl-home))))))

(defun m19-write-text (path text)
  (ensure-directories-exist path)
  (with-open-file (stream path
                          :direction :output
                          :if-exists :supersede
                          :if-does-not-exist :create
                          :external-format :utf-8)
    (write-string text stream))
  path)

(defun m19-cli-run (arguments &key input profile)
  (let ((output (make-string-output-stream))
        (error-output (make-string-output-stream)))
    (let ((code (ailh-cli:run-cli
                 arguments
                 :input (or input (make-string-input-stream ""))
                 :output output
                 :error-output error-output
                 :profile profile)))
      (values code
              (get-output-stream-string output)
              (get-output-stream-string error-output)))))

(defun m19-write-profile (pathname plist)
  (with-open-file (stream pathname :direction :output
                                   :if-exists :supersede
                                   :if-does-not-exist :create
                                   :external-format :utf-8)
    (with-standard-io-syntax
      (let ((*print-readably* t)
            (*print-pretty* nil)
            (*package* (find-package '#:keyword)))
        (prin1 plist stream)
        (terpri stream))))
  pathname)

(defun m19-mcp-config-plist (&key (id "mock") (behavior "") (timeout 5)
                                  (allow-tools '("echo" "add"))
                                  (deny-tools '("write"))
                                  (loading-policy :eager))
  (list :id id
        :transport :stdio
        :command (m19-sbcl-command)
        :arguments (list "--script" (m19-mock-script))
        :environment (m19-environment :mode "mcp" :behavior behavior)
        :working-directory (namestring (m19-repo-root))
        :timeout timeout
        :allow-tools allow-tools
        :deny-tools deny-tools
        :tool-loading-policy loading-policy))

(defun m19-lsp-config-plist (&key (id "mocklsp") workspace (behavior "") (timeout 5))
  (list :id id
        :command (m19-sbcl-command)
        :arguments (list "--script" (m19-mock-script))
        :environment (m19-environment :mode "lsp" :behavior behavior)
        :working-directory (namestring (m19-repo-root))
        :workspace-roots (list (namestring workspace))
        :timeout timeout))

(defun m19-provider-context (provider)
  (let ((context (make-context)))
    (install-provider-registry
     context
     (make-provider-registry :providers (list provider)))
    context))

(defun m19-tool-call-response (calls)
  (list :content "" :tool-calls calls))

;;; Test-only runtime fixture composition
;;;
;;; Production MAKE-RUNTIME resolves every capability from plugin-provided
;;; kernel services. Tests that exercise runtime behavior directly use this
;;; helper to build an equivalent in-memory service registry without
;;; reintroducing direct construction into production code.

(defvar *test-legacy-runtime-config-options*
  (make-hash-table :test #'eq)
  "Test-only captured legacy runtime config options for fixture assembly.")

(defparameter +test-legacy-runtime-config-keys+
  '(:bundles :disabled-bundles :context :web :mcp-servers :lsp-servers
    :skill-directories :workflow-directories
    :context-window :context-window-explicit-p :output-reserve
    :pressure-threshold :critical-threshold :keep-recent-turns
    :keep-recent-events :prune-tool-results-p :keep-recent-tool-results
    :max-summary-chars :spill-max-inline-bytes :spill-preview-bytes
    :spill-enabled-p :spill-enabled :prune-tool-results))

(defun %test-plist-key-present-p (plist key)
  (not (null (member key plist :test #'eq))))

(defun %test-runtime-arg (options key &optional default)
  (let ((tail (member key options :test #'eq)))
    (if tail (cadr tail) default)))

(defun %test-runtime-key-present-p (options key)
  (not (null (member key options :test #'eq))))

(defun %test-legacy-options-for (config)
  (gethash config *test-legacy-runtime-config-options*))

(defun %test-remove-legacy-keys (plist)
  (let ((core '())
        (legacy '()))
    (loop for (key value) on plist by #'cddr
          do (if (member key +test-legacy-runtime-config-keys+ :test #'eq)
                 (setf legacy (append legacy (list key value)))
                 (setf core (append core (list key value)))))
    (values core legacy)))

(defun runtime-config-from-profile-plist (plist &key (base-directory (uiop:getcwd))
                                                (id "default") (source "profile"))
  "Test wrapper capturing legacy runtime sections for fixture assembly."
  (multiple-value-bind (core legacy) (%test-remove-legacy-keys plist)
    (let ((config (ailh-runtime:runtime-config-from-profile-plist
                   core :base-directory base-directory :id id :source source)))
      (when legacy
        (setf (gethash config *test-legacy-runtime-config-options*) legacy))
      config)))

(defun make-runtime-config (&rest args)
  "Test wrapper capturing legacy runtime options for fixture assembly."
  (multiple-value-bind (core legacy) (%test-remove-legacy-keys args)
    (let ((config (apply #'ailh-runtime:make-runtime-config core)))
      (when legacy
        (setf (gethash config *test-legacy-runtime-config-options*) legacy))
      config)))

(defun %test-web-config-from-legacy (web)
  (cond
    ((null web) (make-web-config))
    ((typep web 'web-config) web)
    ((listp web)
     (let ((args '()))
       (loop for (key value) on web by #'cddr
             for target = (if (eq key :enabled) :enabled-p key)
             do (setf args (append args (list target value))))
       (apply #'make-web-config args)))
    (t (error "Unsupported legacy web config ~S." web))))

(defun %test-context-legacy-value (legacy context key default &optional alternate-key)
  (cond
    ((and context (member key context :test #'eq)) (getf context key))
    ((and alternate-key context (member alternate-key context :test #'eq))
     (getf context alternate-key))
    ((member key legacy :test #'eq) (getf legacy key))
    ((and alternate-key (member alternate-key legacy :test #'eq))
     (getf legacy alternate-key))
    (t default)))

(defun %test-runtime-fixture-registry (context config options)
  (let* ((legacy (%test-legacy-options-for config))
         (legacy-context (getf legacy :context))
         (enabled-bundles
           (let* ((raw (if (or (%test-plist-key-present-p legacy :bundles)
                               (%test-plist-key-present-p legacy :disabled-bundles))
                           (getf legacy :bundles
                                 '(:builtin-tools :workspace-instructions
                                   :orchestration :mcp :lsp))
                           '(:builtin-tools :workspace-instructions
                             :orchestration :mcp :lsp)))
                  (disabled (or (getf legacy :disabled-bundles) '())))
             (loop for bundle in raw
                   when (member bundle '(:builtin-tools :workspace-instructions
                                         :orchestration :mcp :lsp)
                                :test #'eq)
                     unless (member bundle disabled :test #'eq)
                       collect bundle)))
         (builtins-p (member :builtin-tools enabled-bundles :test #'eq))
         (workspace-instructions-p
           (member :workspace-instructions enabled-bundles :test #'eq))
         (orchestration-p (member :orchestration enabled-bundles :test #'eq))
         (mcp-p (member :mcp enabled-bundles :test #'eq))
         (lsp-p (member :lsp enabled-bundles :test #'eq))
         (artifact-directory
           (or (and legacy-context
                    (getf legacy-context :artifact-directory))
               (runtime-config-artifact-directory config)))
         (prompt-registry (make-prompt-section-registry))
         (instruction-loader
           (when (and workspace-instructions-p
                      (runtime-config-instruction-filenames config))
             (make-workspace-instruction-loader
              :root (runtime-config-workspace-root config)
              :directory (runtime-config-workspace-directory config)
              :filenames (copy-list
                          (runtime-config-instruction-filenames config))
              :max-file-bytes
              (runtime-config-instruction-max-file-bytes config)
              :max-total-bytes
              (runtime-config-instruction-max-total-bytes config)
              :role :developer)))
         (content-store
           (if artifact-directory
               (make-file-content-store
                :directory (if (pathnamep artifact-directory)
                               artifact-directory
                               (uiop:ensure-directory-pathname artifact-directory)))
               (make-memory-content-store)))
         (attachment-store
           (or (%test-runtime-arg options :attachment-store)
               (make-attachment-store
                :directory (runtime-config-attachment-directory config)
                :max-files (runtime-config-attachment-max-files config)
                :max-image-bytes (runtime-config-attachment-max-image-bytes config)
                :max-file-bytes (runtime-config-attachment-max-file-bytes config)
                :max-total-bytes (runtime-config-attachment-max-total-bytes config))))
         (security-manager
           (or (%test-runtime-arg options :security-manager)
               (default-security-manager)))
         (execution-service
           (%test-runtime-arg options :execution-service))
         (execution
           (or (%test-runtime-arg options :execution)
               (make-advanced-execution
                :workspace-root (runtime-config-workspace-root config)
                :workspace-directory (runtime-config-workspace-directory config)
                :terminal-config (runtime-config-terminal config)
                :run-code-config (runtime-config-run-code config)
                :worktree-config (runtime-config-worktrees config)
                :browser-adapter (%test-runtime-arg options :browser-adapter)
                :computer-use-adapter
                (%test-runtime-arg options :computer-use-adapter)
                :execution-service execution-service
                :security-manager
                (unless (%test-runtime-arg options :execution)
                  security-manager))))
         (execution-service
           (or execution-service
               (advanced-execution-execution-service execution)))
         (security-manager
           (or security-manager
               (advanced-execution-security-manager execution)
               (default-security-manager)))
         (budget-registry
           (make-context-budget-registry
            :default-budget
            (or (%test-runtime-arg options :context-budget)
                (make-context-budget
                 :context-window
                 (%test-context-legacy-value legacy legacy-context :context-window 32768)
                 :output-reserve
                 (%test-context-legacy-value legacy legacy-context :output-reserve 0)
                 :pressure-threshold
                 (%test-context-legacy-value legacy legacy-context :pressure-threshold 0.75)
                 :critical-threshold
                 (%test-context-legacy-value legacy legacy-context :critical-threshold 0.9)))))
         (compaction-policy
           (or (%test-runtime-arg options :compaction-policy)
               (make-compaction-policy
                :keep-recent-turns
                (%test-context-legacy-value legacy legacy-context :keep-recent-turns 1)
                :keep-recent-events
                (%test-context-legacy-value legacy legacy-context :keep-recent-events 4)
                :prune-tool-results-p
                (%test-context-legacy-value legacy legacy-context :prune-tool-results-p t :prune-tool-results)
                :keep-recent-tool-results
                (%test-context-legacy-value legacy legacy-context :keep-recent-tool-results 2)
                :max-summary-chars
                (%test-context-legacy-value legacy legacy-context :max-summary-chars 4000))))
         (spill-policy
           (or (%test-runtime-arg options :spill-policy)
               (make-spill-policy
                :max-inline-bytes
                (%test-context-legacy-value legacy legacy-context :spill-max-inline-bytes 2048)
                :preview-bytes
                (%test-context-legacy-value legacy legacy-context :spill-preview-bytes 256)
                :enabled-p
                (%test-context-legacy-value legacy legacy-context :spill-enabled-p t :spill-enabled))))
         (tool-registry (make-tool-registry))
         (tool-executor
           (make-tool-executor
            :approval-hook (%test-runtime-arg options :approval-hook)
            :question-hook (%test-runtime-arg options :question-hook)
            :approval-policy (runtime-config-approval-policy config)
            :security-manager security-manager
            :execution-service execution-service
            :sandbox-policy
            (make-sandbox-policy
             :mode (runtime-config-sandbox-mode config)
             :workspace-roots (list (runtime-config-workspace-root config))
             :additional-roots
             (copy-list (runtime-config-additional-roots config))
             :allow-network-p (runtime-config-allow-network-p config))))
         (web-config
           (if (%test-runtime-key-present-p options :web-config)
               (%test-runtime-arg options :web-config)
               (if (%test-plist-key-present-p legacy :web)
                   (%test-web-config-from-legacy (getf legacy :web))
                   (make-web-config))))
         (builtin-service nil)
         (start-managers (%test-runtime-arg options :start-managers t))
         (model-gateway (make-model-gateway
                         :name "runtime-model-gateway"
                         :context context))
         (agent-manager
           (or (%test-runtime-arg options :agent-manager)
               (let ((existing
                       (context-get
                        context
                        ailh-agent-lifecycle:+agent-manager-context-key+
                        nil)))
                 (and (typep existing 'ailh-agent-lifecycle:agent-manager)
                      existing))
               (let ((registry
                       (context-get
                        context
                        ailh-agent-lifecycle:+agent-registry-context-key+
                        nil))
                     (loop-object
                       (context-get
                        context
                        ailh-agent:+agent-loop-context-key+
                        nil)))
                 (make-agent-manager
                  :registry (and (typep registry 'ailh-agent-lifecycle:agent-registry)
                                 registry)
                  :agent-loop loop-object
                  :runtime-id (runtime-config-id config)
                  :persistence-service
                  (%test-runtime-arg options :persistence-service)))))
         (skill-directories (getf legacy :skill-directories))
         (workflow-directories (getf legacy :workflow-directories))
         (skill-layers
           (let ((layers (ailh-runtime:runtime-plugin-skill-layers config)))
             (loop for directory in skill-directories
                   for index from 0
                   for path = (if (pathnamep directory)
                                  (uiop:ensure-directory-pathname directory)
                                  (uiop:ensure-directory-pathname directory))
                   when (uiop:directory-exists-p path)
                     do (setf layers
                              (append layers
                                      (list (make-skill-layer
                                             :name (if (zerop index)
                                                       :profile
                                                       (intern (format nil "PROFILE-~D"
                                                                       (1+ index))
                                                               :keyword))
                                             :directory path
                                             :priority (+ 40 index))))))
             layers))
         (skill-catalog
           (or (when orchestration-p
                 (ailh-skills:context-skill-catalog context))
               (when orchestration-p
                 (make-skill-catalog :layers skill-layers))))
         (workflow-registry
           (or (when orchestration-p
                 (let ((existing
                         (context-get
                          context
                          ailh-workflow:+workflow-registry-context-key+
                          nil)))
                   (and (typep existing 'ailh-workflow:workflow-registry) existing)))
               (when orchestration-p
                 (ailh-product-adapter:load-workflow-registry
                  (append (ailh-runtime:runtime-plugin-workflow-directories config)
                          (loop for directory in workflow-directories
                                for path = (if (pathnamep directory)
                                               (uiop:ensure-directory-pathname directory)
                                               (uiop:ensure-directory-pathname directory))
                                when (uiop:directory-exists-p path)
                                  collect path))))))
         (subagent-manager
           (or (when orchestration-p
                 (let ((existing
                         (context-get
                          context
                          ailh-orchestration:+subagent-manager-context-key+
                          nil)))
                   (and (typep existing 'ailh-orchestration:subagent-manager)
                        existing)))
               (when orchestration-p
                 (make-subagent-manager
                  :backend
                  (ailh-runtime:runtime-plugin-subagent-session-backend config)
                  :max-active-subagents
                  (runtime-config-subagent-max-active config)
                  :max-depth (runtime-config-subagent-max-depth config)))))
         (orchestration-runtime
           (when orchestration-p
             (or (ailh-product-adapter:context-orchestration-runtime context)
                 (ailh-product-adapter:make-orchestration-runtime
                  :context context
                  :tool-registry tool-registry
                  :tool-executor tool-executor
                  :skill-catalog skill-catalog
                  :workflow-registry workflow-registry
                  :subagent-manager subagent-manager))))
         (mcp-servers (getf legacy :mcp-servers))
         (lsp-servers (getf legacy :lsp-servers))
         (mcp-manager
           (or (when mcp-p
                 (let ((existing
                         (context-get context
                                      ailh-integrations:+mcp-manager-context-key+
                                      nil)))
                   (and (typep existing 'ailh-integrations:mcp-manager)
                        (or (null mcp-servers)
                            (ailh-integrations:mcp-manager-matches-configs-p
                             existing mcp-servers))
                        existing)))
               (when (and mcp-p mcp-servers)
                 (let ((manager (make-mcp-manager
                             :servers mcp-servers
                             :http-transport (%test-runtime-arg options :mcp-http-transport)
                             :prompt-registry prompt-registry
                             :sampling-handler
                             (or (%test-runtime-arg options :mcp-sampling-handler)
                                 (ailh-runtime:make-runtime-mcp-sampling-handler
                                  context
                                  :provider-id
                                  (%test-runtime-arg options :mcp-sampling-provider)
                                  :model
                                  (%test-runtime-arg options :mcp-sampling-model))))))
                   (when start-managers
                     (mcp-manager-start manager
                                        :registry tool-registry
                                        :executor tool-executor))
                   manager))))
         (lsp-manager
           (or (when lsp-p
                 (let ((existing
                         (context-get context
                                      ailh-integrations:+lsp-manager-context-key+
                                      nil)))
                   (and (typep existing 'ailh-integrations:lsp-manager)
                        (or (null lsp-servers)
                            (ailh-integrations:lsp-manager-matches-configs-p
                             existing lsp-servers))
                        existing)))
               (when (and lsp-p lsp-servers)
                 (let ((manager (make-lsp-manager :servers lsp-servers)))
                   (when start-managers
                     (lsp-manager-start manager
                                        :registry tool-registry
                                        :executor tool-executor))
                   manager))))
         (registry (make-service-registry)))
    (when orchestration-runtime
      (ailh-product-adapter:orchestration-register-tools
       orchestration-runtime tool-registry tool-executor))
    (when builtins-p
      (register-builtin-tools
       tool-registry tool-executor
       :workspace-root (runtime-config-workspace-root config)
       :workspace-directory (runtime-config-workspace-directory config)
       :additional-roots (runtime-config-additional-roots config)
       :content-store content-store
       :attachment-store attachment-store
       :execution-runtime execution
       :web-config web-config
       :web-transport (%test-runtime-arg options :web-transport)
       :web-search-function (%test-runtime-arg options :web-search-function))
      (setf builtin-service
            (make-builtin-tools-service
             :workspace-root (runtime-config-workspace-root config)
             :workspace-directory (runtime-config-workspace-directory config)
             :additional-roots (runtime-config-additional-roots config)
             :content-store content-store
             :attachment-store attachment-store
             :execution-runtime execution
             :web-config web-config
             :tool-ids (builtin-tool-ids)
             :registered-p t)))
    (flet ((register (id value)
             (service-registry-register registry id :value value)))
      (register :prompt-registry prompt-registry)
      (when instruction-loader
        (register :workspace-instructions instruction-loader))
      (register :content-store content-store)
      (register :attachment-store attachment-store)
      (register :security-manager security-manager)
      (register :execution-service execution-service)
      (register :execution execution)
      (register :context-budgets budget-registry)
      (register :context-compaction compaction-policy)
      (register :context-spill spill-policy)
      (register :tool-registry tool-registry)
      (register :tool-executor tool-executor)
      (when builtin-service (register :builtin-tools builtin-service))
      (when orchestration-runtime
        (register :orchestration-runtime orchestration-runtime))
      (when mcp-manager (register :mcp-manager mcp-manager))
      (when lsp-manager (register :lsp-manager lsp-manager))
      (register :model-gateway model-gateway)
      (register :agent-manager agent-manager))
    registry))

(defun make-runtime (&rest options)
  "Test wrapper around AILH-RUNTIME:MAKE-RUNTIME using a fixture registry.

Accepts legacy test-only keyword overrides and forwards only the service-only
production keyword arguments after composing or shadowing services."
  (let* ((context (%test-runtime-arg options :context))
         (config (%test-runtime-arg options :config (make-runtime-config)))
         (scope (%test-runtime-arg options :scope))
         (agent-preset (%test-runtime-arg options :agent-preset))
         (supplied-registry (%test-runtime-arg options :service-registry))
         (registry
           (or supplied-registry
               (%test-runtime-fixture-registry context config options)))
         (effective-registry registry))
    (when supplied-registry
      (let ((overrides '()))
        (dolist (entry '((:security-manager . :security-manager)
                         (:execution . :execution)
                         (:execution-service . :execution-service)
                         (:attachment-store . :attachment-store)
                         (:agent-manager . :agent-manager)))
          (when (%test-runtime-key-present-p options (car entry))
            (push (cons (cdr entry) (%test-runtime-arg options (car entry)))
                  overrides)))
        (when overrides
          (setf effective-registry (make-service-registry :parent registry))
          (dolist (entry overrides)
            (when (cdr entry)
              (service-registry-register effective-registry (car entry)
                                         :value (cdr entry)))))))
    (let ((runtime
            (ailh-runtime:make-runtime
             :context context
             :scope scope
             :config config
             :agent-preset agent-preset
             :service-registry effective-registry)))
      (when (%test-runtime-arg options :web-search-function)
        (setf (slot-value runtime 'ailh-runtime::web-search-function-p) t))
      runtime)))

(defun make-headless-profile (&rest options)
  "Test wrapper around AILH-SERVICES:MAKE-HEADLESS-PROFILE with fixture runtime."
  (let* ((id (or (getf options :id) "default"))
         (context (getf options :context))
         (runtime (getf options :runtime))
         (runtime-config (getf options :runtime-config))
         (service-registry (getf options :service-registry))
         (bootstrap-host (getf options :bootstrap-host)))
    (if (or runtime bootstrap-host service-registry)
        (apply #'ailh-services:make-headless-profile options)
        (let ((fixture-context (or context (make-context))))
          (let* ((fixture-config
                   (or runtime-config
                       (make-runtime-config
                        :id id
                        :workspace-root (uiop:getcwd)
                        :workspace-directory (uiop:getcwd))))
                 (fixture-runtime
                   (make-runtime :context fixture-context
                                 :config fixture-config))
                 (args (copy-list options)))
            (remf args :runtime-config)
            (setf args (append args (list :runtime fixture-runtime)))
            (when context
              (setf (getf args :context) context))
            (apply #'ailh-services:make-headless-profile args))))))
