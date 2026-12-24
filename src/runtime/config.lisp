(in-package #:ailh-runtime)

;;; Runtime configuration class, constructors, profiles, and schema

(defclass runtime-configuration ()
  ((id :initarg :id :reader runtime-config-id)
   (workspace-root :initarg :workspace-root :reader runtime-config-workspace-root)
   (workspace-directory :initarg :workspace-directory
                        :reader runtime-config-workspace-directory)
   (instruction-filenames :initarg :instruction-filenames
                          :reader runtime-config-instruction-filenames)
   (instruction-max-file-bytes :initarg :instruction-max-file-bytes
                               :reader runtime-config-instruction-max-file-bytes)
   (instruction-max-total-bytes :initarg :instruction-max-total-bytes
                                :reader runtime-config-instruction-max-total-bytes)
   (additional-roots :initarg :additional-roots
                     :reader runtime-config-additional-roots)
   (sandbox-mode :initarg :sandbox-mode :reader runtime-config-sandbox-mode)
   (approval-policy :initarg :approval-policy
                    :reader runtime-config-approval-policy)
   (allow-network-p :initarg :allow-network-p
                    :reader runtime-config-allow-network-p)
   (mcp-servers :initarg :mcp-servers :initform nil
                :reader runtime-config-mcp-servers)
   (lsp-servers :initarg :lsp-servers :initform nil
                :reader runtime-config-lsp-servers)
   (bundles :initarg :bundles :initform +runtime-default-bundles+
            :reader runtime-config-bundles)
   (disabled-bundles :initarg :disabled-bundles :initform nil
                     :reader runtime-config-disabled-bundles)
   (attachment-directory :initarg :attachment-directory :initform nil
                         :reader runtime-config-attachment-directory)
   (attachment-max-files :initarg :attachment-max-files
                         :initform +attachment-max-files+
                         :reader runtime-config-attachment-max-files)
   (attachment-max-image-bytes :initarg :attachment-max-image-bytes
                               :initform +attachment-max-image-bytes+
                               :reader runtime-config-attachment-max-image-bytes)
   (attachment-max-file-bytes :initarg :attachment-max-file-bytes
                              :initform +attachment-max-file-bytes+
                              :reader runtime-config-attachment-max-file-bytes)
   (attachment-max-total-bytes :initarg :attachment-max-total-bytes
                               :initform +attachment-max-total-bytes+
                               :reader runtime-config-attachment-max-total-bytes)
   (skill-directories :initarg :skill-directories :initform nil
                      :reader runtime-config-skill-directories)
   (workflow-directories :initarg :workflow-directories :initform nil
                         :reader runtime-config-workflow-directories)
   (subagent-max-active :initarg :subagent-max-active :initform (%runtime-schema-default :runtime :subagent-max-active)
                        :reader runtime-config-subagent-max-active)
   (subagent-max-depth :initarg :subagent-max-depth :initform (%runtime-schema-default :runtime :subagent-max-depth)
                       :reader runtime-config-subagent-max-depth)
   (subagent-session-directory :initarg :subagent-session-directory :initform nil
                               :reader runtime-config-subagent-session-directory)
   (enabled-tools :initarg :enabled-tools :initform nil
                  :reader runtime-config-enabled-tools)
   (disabled-tools :initarg :disabled-tools :initform nil
                   :reader runtime-config-disabled-tools)
   (web :initarg :web :initform (make-web-config)
        :reader runtime-config-web)
   (time-context :initarg :time-context :initform (make-time-context-config)
                 :reader runtime-config-time-context)
   (terminal :initarg :terminal :initform (make-terminal-config)
             :reader runtime-config-terminal)
   (run-code :initarg :run-code :initform (make-run-code-config)
             :reader runtime-config-run-code)
   (worktrees :initarg :worktrees :initform (make-worktree-config)
              :reader runtime-config-worktrees)
   (context-window :initarg :context-window :initform (%runtime-schema-default :runtime-context :context-window)
                   :reader runtime-config-context-window)
   (context-window-explicit-p :initarg :context-window-explicit-p :initform nil
                               :reader runtime-config-context-window-explicit-p)
   (output-reserve :initarg :output-reserve :initform (%runtime-schema-default :runtime-context :output-reserve)
                   :reader runtime-config-output-reserve)
   (pressure-threshold :initarg :pressure-threshold :initform (%runtime-schema-default :runtime-context :pressure-threshold)
                       :reader runtime-config-pressure-threshold)
   (critical-threshold :initarg :critical-threshold :initform (%runtime-schema-default :runtime-context :critical-threshold)
                       :reader runtime-config-critical-threshold)
   (keep-recent-turns :initarg :keep-recent-turns :initform (%runtime-schema-default :runtime-context :keep-recent-turns)
                      :reader runtime-config-keep-recent-turns)
   (keep-recent-events :initarg :keep-recent-events :initform (%runtime-schema-default :runtime-context :keep-recent-events)
                       :reader runtime-config-keep-recent-events)
   (prune-tool-results-p :initarg :prune-tool-results-p :initform (%runtime-schema-default :runtime-context :prune-tool-results)
                         :reader runtime-config-prune-tool-results-p)
   (keep-recent-tool-results :initarg :keep-recent-tool-results :initform (%runtime-schema-default :runtime-context :keep-recent-tool-results)
                             :reader runtime-config-keep-recent-tool-results)
   (max-summary-chars :initarg :max-summary-chars :initform (%runtime-schema-default :runtime-context :max-summary-chars)
                      :reader runtime-config-max-summary-chars)
   (spill-max-inline-bytes :initarg :spill-max-inline-bytes :initform (%runtime-schema-default :runtime-context :spill-max-inline-bytes)
                           :reader runtime-config-spill-max-inline-bytes)
   (spill-preview-bytes :initarg :spill-preview-bytes :initform (%runtime-schema-default :runtime-context :spill-preview-bytes)
                        :reader runtime-config-spill-preview-bytes)
   (spill-enabled-p :initarg :spill-enabled-p :initform (%runtime-schema-default :runtime-context :spill-enabled)
                    :reader runtime-config-spill-enabled-p)
   (artifact-directory :initarg :artifact-directory :initform nil
                       :reader runtime-config-artifact-directory))
  (:documentation "Validated profile runtime configuration for assembly."))

(defun %runtime-get-or (plist key default)
  (if (config-plist-key-p plist key) (getf plist key) default))

(defparameter +runtime-default-directory+
  (gensym "RUNTIME-DEFAULT-DIRECTORY-"))

(defun %runtime-default-user-subdirectory (base-function subdirectory)
  (handler-case
      (let ((base (funcall base-function "ailisp-harness")))
        (and base (merge-pathnames subdirectory base)))
    (error () nil)))

(defun %runtime-directory-option (value base-function subdirectory base)
  (cond
    ((eq value +runtime-default-directory+)
     (let ((default (%runtime-default-user-subdirectory base-function subdirectory)))
       (when default
         (%runtime-resolve-pathname default base :directory t))))
    ((null value) nil)
    (t (%runtime-resolve-pathname value base :directory t))))

(defun %runtime-integer-option (value description &key minimum)
  (unless (and (integerp value)
               (or (null minimum) (>= value minimum)))
    (if minimum
        (%runtime-invalid "~A must be an integer >= ~D, got ~S."
                          description minimum value)
        (%runtime-invalid "~A must be an integer, got ~S." description value)))
  value)

(defun %runtime-real-option (value description)
  (unless (realp value)
    (%runtime-invalid "~A must be a real number, got ~S." description value))
  value)

(defun make-runtime-config (&key (id "default")
                                 workspace-root
                                 workspace-directory
                                 (instruction-filenames (%runtime-schema-default :runtime :instruction-files))
                                 (instruction-max-file-bytes (%runtime-schema-default :runtime :instruction-max-file-bytes))
                                 (instruction-max-total-bytes (%runtime-schema-default :runtime :instruction-max-total-bytes))
                                 (additional-roots (%runtime-schema-default :runtime :additional-roots))
                                 (sandbox-mode (%runtime-schema-default :runtime :sandbox-mode))
                                 (approval-policy (%runtime-schema-default :runtime :approval-policy))
                                 (allow-network-p (%runtime-schema-default :runtime :allow-network-p))
                                 (mcp-servers (%runtime-schema-default :runtime :mcp-servers))
                                 (lsp-servers (%runtime-schema-default :runtime :lsp-servers))
                                 (bundles (%runtime-schema-default :runtime :bundles))
                                 (disabled-bundles (%runtime-schema-default :runtime :disabled-bundles))
                                 (attachment-directory +runtime-default-directory+)
                                 (attachment-max-files (%runtime-schema-default :attachment :attachment-max-files))
                                 (attachment-max-image-bytes (%runtime-schema-default :attachment :attachment-max-image-bytes))
                                 (attachment-max-file-bytes (%runtime-schema-default :attachment :attachment-max-file-bytes))
                                 (attachment-max-total-bytes (%runtime-schema-default :attachment :attachment-max-total-bytes))
                                 (skill-directories (%runtime-schema-default :runtime :skill-directories))
                                 (workflow-directories (%runtime-schema-default :runtime :workflow-directories))
                                 (subagent-max-active (%runtime-schema-default :runtime :subagent-max-active))
                                 (subagent-max-depth (%runtime-schema-default :runtime :subagent-max-depth))
                                 (subagent-session-directory +runtime-default-directory+)
                                 (enabled-tools nil)
                                 (disabled-tools nil)
                                 web
                                 time-context
                                 terminal
                                 run-code
                                 worktrees
                                 (context-window nil context-window-supplied-p)
                                 (context-window-explicit-p nil context-window-explicit-p-supplied-p)
                                 (output-reserve (%runtime-schema-default :runtime-context :output-reserve))
                                 (pressure-threshold (%runtime-schema-default :runtime-context :pressure-threshold))
                                 (critical-threshold (%runtime-schema-default :runtime-context :critical-threshold))
                                 (keep-recent-turns (%runtime-schema-default :runtime-context :keep-recent-turns))
                                 (keep-recent-events (%runtime-schema-default :runtime-context :keep-recent-events))
                                 (prune-tool-results-p (%runtime-schema-default :runtime-context :prune-tool-results))
                                 (keep-recent-tool-results (%runtime-schema-default :runtime-context :keep-recent-tool-results))
                                 (max-summary-chars (%runtime-schema-default :runtime-context :max-summary-chars))
                                 (spill-max-inline-bytes (%runtime-schema-default :runtime-context :spill-max-inline-bytes))
                                 (spill-preview-bytes (%runtime-schema-default :runtime-context :spill-preview-bytes))
                                 (spill-enabled-p (%runtime-schema-default :runtime-context :spill-enabled))
                                 (artifact-directory +runtime-default-directory+)
                                 (base-directory (uiop:getcwd)))
  "Create and validate a RUNTIME-CONFIGURATION."
  (unless (and (stringp id) (plusp (length id)))
    (%runtime-invalid "Runtime id must be a non-empty string, got ~S." id))
  (let* ((base (or (and (pathnamep base-directory) base-directory)
                   (uiop:ensure-directory-pathname
                    (if (stringp base-directory) base-directory (uiop:getcwd)))))
         (root (%runtime-canonical-directory
                (or workspace-root (uiop:getcwd)) base "Workspace root"))
         (directory (%runtime-canonical-directory
                     (or workspace-directory root) base "Workspace directory"))
         (normalized-filenames (%runtime-normalize-instruction-filenames
                                 instruction-filenames))
         (max-file (%runtime-integer-option
                    instruction-max-file-bytes
                    ":INSTRUCTION-MAX-FILE-BYTES" :minimum 1))
         (max-total (%runtime-integer-option
                     instruction-max-total-bytes
                     ":INSTRUCTION-MAX-TOTAL-BYTES" :minimum 1))
         (sandbox-mode (%runtime-normalize-keyword
                        sandbox-mode "Sandbox mode"
                        '(:read-only :workspace-write :danger-full-access)
                        :allow-string t))
         (approval-policy (%runtime-normalize-keyword
                           approval-policy "Approval policy"
                           '(:ask :never) :allow-string t))
         (allow-network-p (%runtime-boolean allow-network-p ":ALLOW-NETWORK-P"))
         (additional (%runtime-normalize-directory-list
                      additional-roots base ":ADDITIONAL-ROOTS"))
         (mcp-configs (%runtime-normalize-server-list
                       mcp-servers base #'%runtime-normalize-mcp-config-item
                       "MCP server"))
         (lsp-configs (%runtime-normalize-server-list
                       lsp-servers base #'%runtime-normalize-lsp-config-item
                       "LSP server"))
         (normalized-bundles
           (%runtime-normalize-bundle-list
            bundles
            ":BUNDLES"))
         (normalized-disabled-bundles
           (%runtime-normalize-bundle-list disabled-bundles ":DISABLED-BUNDLES"))
         (attachment-directory
           (%runtime-directory-option attachment-directory
                                      #'user-state-directory
                                      "attachments/"
                                      base))
         (attachment-max-files
           (%runtime-integer-option attachment-max-files
                                    "Attachment max files" :minimum 1))
         (attachment-max-image-bytes
           (%runtime-integer-option attachment-max-image-bytes
                                    "Attachment max image bytes" :minimum 1))
         (attachment-max-file-bytes
           (%runtime-integer-option attachment-max-file-bytes
                                    "Attachment max file bytes" :minimum 1))
         (attachment-max-total-bytes
           (%runtime-integer-option attachment-max-total-bytes
                                    "Attachment max total bytes" :minimum 1))
         (skill-dirs (%runtime-normalize-directory-list
                      skill-directories base ":SKILL-DIRECTORIES"))
         (workflow-dirs (%runtime-normalize-directory-list
                         workflow-directories base ":WORKFLOW-DIRECTORIES"))
         (subagent-max-active
           (%runtime-integer-option subagent-max-active
                                    ":SUBAGENT-MAX-ACTIVE" :minimum 1))
         (subagent-max-depth
           (%runtime-integer-option subagent-max-depth
                                    ":SUBAGENT-MAX-DEPTH" :minimum 0))
         (subagent-session-directory
           (%runtime-directory-option subagent-session-directory
                                      #'user-state-directory
                                      "subagent-sessions/"
                                      base))
         (enabled (%runtime-normalize-tool-names enabled-tools ":ENABLED-TOOLS"))
         (disabled (%runtime-normalize-tool-names disabled-tools ":DISABLED-TOOLS"))
         (web-config (%runtime-normalize-web-config web))
         (time-context-config (%runtime-normalize-time-context time-context))
         (terminal-config (%runtime-normalize-terminal-config terminal))
         (run-code-config (%runtime-normalize-run-code-config run-code))
         (worktree-config (%runtime-normalize-worktree-config worktrees))
         (raw-context-window
           (if context-window-supplied-p
               context-window
               (%runtime-schema-default :runtime-context :context-window)))
         (context-window (%runtime-integer-option raw-context-window "Context window" :minimum 1))
         (explicit-window-p
           (if context-window-explicit-p-supplied-p
               (not (null context-window-explicit-p))
               context-window-supplied-p))
         (output-reserve (%runtime-integer-option output-reserve "Output reserve" :minimum 0))
         (pressure-threshold (%runtime-real-option pressure-threshold "Pressure threshold"))
         (critical-threshold (%runtime-real-option critical-threshold "Critical threshold"))
         (keep-recent-turns (%runtime-integer-option
                             keep-recent-turns "Keep recent turns" :minimum 0))
         (keep-recent-events (%runtime-integer-option
                              keep-recent-events "Keep recent events" :minimum 0))
         (prune-tool-results-p (%runtime-boolean
                                prune-tool-results-p ":PRUNE-TOOL-RESULTS"))
         (keep-recent-tool-results (%runtime-integer-option
                                    keep-recent-tool-results
                                    "Keep recent tool results" :minimum 0))
         (max-summary-chars (%runtime-integer-option
                             max-summary-chars "Max summary chars" :minimum 1))
         (spill-max-inline-bytes (%runtime-integer-option
                                  spill-max-inline-bytes
                                  "Spill max inline bytes" :minimum 1))
         (spill-preview-bytes (%runtime-integer-option
                               spill-preview-bytes "Spill preview bytes" :minimum 0))
         (spill-enabled-p (%runtime-boolean spill-enabled-p ":SPILL-ENABLED"))
         (artifact-directory
           (%runtime-directory-option artifact-directory
                                      #'user-cache-directory
                                      "artifacts/"
                                      base)))
    (unless (%runtime-directory-inside-p directory root)
      (%runtime-invalid "Workspace directory ~A must be inside workspace root ~A."
                        (namestring directory) (namestring root)))
    (handler-case
        (progn
          (make-context-budget :context-window context-window
                               :output-reserve output-reserve
                               :pressure-threshold pressure-threshold
                               :critical-threshold critical-threshold)
          (make-compaction-policy :keep-recent-turns keep-recent-turns
                                  :keep-recent-events keep-recent-events
                                  :prune-tool-results-p prune-tool-results-p
                                  :keep-recent-tool-results keep-recent-tool-results
                                  :max-summary-chars max-summary-chars)
          (make-spill-policy :max-inline-bytes spill-max-inline-bytes
                             :preview-bytes spill-preview-bytes
                             :enabled-p spill-enabled-p))
      (invalid-runtime-config (condition) (error condition))
      (error (condition)
        (%runtime-invalid "Invalid context budget/policy configuration: ~A" condition)))
    (make-instance 'runtime-configuration
                   :id id
                   :workspace-root root
                   :workspace-directory directory
                   :instruction-filenames normalized-filenames
                   :instruction-max-file-bytes max-file
                   :instruction-max-total-bytes max-total
                   :additional-roots additional
                   :sandbox-mode sandbox-mode
                   :approval-policy approval-policy
                   :allow-network-p allow-network-p
                   :mcp-servers mcp-configs
                   :lsp-servers lsp-configs
                   :bundles normalized-bundles
                   :disabled-bundles normalized-disabled-bundles
                   :attachment-directory attachment-directory
                   :attachment-max-files attachment-max-files
                   :attachment-max-image-bytes attachment-max-image-bytes
                   :attachment-max-file-bytes attachment-max-file-bytes
                   :attachment-max-total-bytes attachment-max-total-bytes
                   :skill-directories skill-dirs
                   :workflow-directories workflow-dirs
                   :subagent-max-active subagent-max-active
                   :subagent-max-depth subagent-max-depth
                   :subagent-session-directory subagent-session-directory
                   :enabled-tools enabled
                   :disabled-tools disabled
                   :web web-config
                   :time-context time-context-config
                   :terminal terminal-config
                   :run-code run-code-config
                   :worktrees worktree-config
                   :context-window context-window
                   :context-window-explicit-p explicit-window-p
                   :output-reserve output-reserve
                   :pressure-threshold pressure-threshold
                   :critical-threshold critical-threshold
                   :keep-recent-turns keep-recent-turns
                   :keep-recent-events keep-recent-events
                   :prune-tool-results-p prune-tool-results-p
                   :keep-recent-tool-results keep-recent-tool-results
                   :max-summary-chars max-summary-chars
                   :spill-max-inline-bytes spill-max-inline-bytes
                   :spill-preview-bytes spill-preview-bytes
                   :spill-enabled-p spill-enabled-p
                   :artifact-directory artifact-directory)))

(defun %runtime-context-args-from-plist (context-plist)
  (%runtime-validate-domain-plist context-plist :runtime-context
                                  "Profile :CONTEXT")
  (let ((args '()))
    (flet ((maybe (key target &optional transform)
             (when (config-plist-key-p context-plist key)
               (let ((value (getf context-plist key)))
                 (setf args (append args (list target (if transform
                                                          (funcall transform value)
                                                          value))))))))
      (maybe :context-window :context-window)
      (maybe :output-reserve :output-reserve)
      (maybe :pressure-threshold :pressure-threshold)
      (maybe :critical-threshold :critical-threshold)
      (maybe :keep-recent-turns :keep-recent-turns)
      (maybe :keep-recent-events :keep-recent-events)
      (maybe :prune-tool-results :prune-tool-results-p)
      (maybe :keep-recent-tool-results :keep-recent-tool-results)
      (maybe :max-summary-chars :max-summary-chars)
      (maybe :spill-max-inline-bytes :spill-max-inline-bytes)
      (maybe :spill-preview-bytes :spill-preview-bytes)
      (maybe :spill-enabled :spill-enabled-p)
      (maybe :artifact-directory :artifact-directory))
    args))

(defun %runtime-effective-context-window (config model-context-window)
  "Return the effective context window for CONFIG given MODEL-CONTEXT-WINDOW.

An explicitly configured :CONTEXT-WINDOW is capped at the model capability; when
not explicitly configured, a known model context window is used automatically."
  (let ((configured (runtime-config-context-window config)))
    (cond
      ((not (and (integerp model-context-window) (plusp model-context-window)))
       configured)
      ((runtime-config-context-window-explicit-p config)
       (min configured model-context-window))
      (t model-context-window))))

(defun %runtime-context-budget (config model-context-window &key name)
  "Build a CONTEXT-BUDGET for CONFIG using MODEL-CONTEXT-WINDOW when available."
  (let* ((window (%runtime-effective-context-window config model-context-window))
         (configured-reserve (runtime-config-output-reserve config))
         (reserve (if (< configured-reserve window)
                       configured-reserve
                       (max 0 (1- window)))))
    (make-context-budget
     :name (or name (runtime-config-id config))
     :context-window window
     :output-reserve reserve
     :pressure-threshold (runtime-config-pressure-threshold config)
     :critical-threshold (runtime-config-critical-threshold config))))

(defun %runtime-validate-profile-web-policy (plist web-config)
  "Validate explicit profile web/network/search combinations with clear errors."
  (when (and (config-plist-key-p plist :web)
             (web-config-enabled-p web-config))
    (let* ((raw-web (getf plist :web))
           (web-plist-p (listp raw-web))
           (enabled-explicit-p (and web-plist-p
                                    (config-plist-key-p raw-web :enabled)))
           (backend-explicit-p (and web-plist-p
                                    (config-plist-key-p raw-web :search-backend)))
           (backend (web-config-search-backend web-config))
           (allow-network-p
             (%runtime-boolean (%runtime-value plist :allow-network-p nil)
                               ":ALLOW-NETWORK-P")))
      (when (or enabled-explicit-p backend-explicit-p)
        (let ((network-missing-p (not allow-network-p))
              (backend-missing-p (and enabled-explicit-p
                                      (not backend-explicit-p)
                                      (eq backend :none))))
          (cond
            ((and network-missing-p backend-missing-p)
             (%runtime-invalid
              "Profile enables :WEB but :ALLOW-NETWORK-P is NIL and :SEARCH-BACKEND is not configured (:NONE). Set :ALLOW-NETWORK-P T and :SEARCH-BACKEND :TAVILY or :BRAVE (with :SEARCH-ENDPOINT and :SEARCH-API-KEY-ENV), or explicitly set :SEARCH-BACKEND :NONE for web_fetch-only use."))
            (network-missing-p
             (%runtime-invalid
              "Profile enables :WEB network/search tools but :ALLOW-NETWORK-P is NIL. Set :ALLOW-NETWORK-P T or disable :WEB with :ENABLED NIL."))
            (backend-missing-p
             (%runtime-invalid
              "Profile enables :WEB tools but no search backend is configured (:SEARCH-BACKEND defaults to :NONE). Set :SEARCH-BACKEND :TAVILY or :BRAVE with :SEARCH-ENDPOINT and :SEARCH-API-KEY-ENV, explicitly set :SEARCH-BACKEND :NONE for web_fetch-only use, or configure a search MCP server via :MCP-SERVERS."))))))))

(defun runtime-config-from-profile-plist (plist &key (base-directory (uiop:getcwd))
                                                (id "default") (source "profile"))
  "Parse runtime-related keys from a validated profile PLIST into a RUNTIME-CONFIGURATION."
  (unless (config-proper-plist-p plist)
    (%runtime-invalid "Profile must be a property list."))
  (let* ((registry (default-config-schema-registry))
         (runtime-keys (config-schema-domain-keys registry :runtime))
         (profile-keys
           (when (member :profile (config-schema-domain-names registry))
             (config-schema-domain-keys registry :profile)))
         (runtime-plist '()))
    (loop for (key nil) on plist by #'cddr
          do (unless (keywordp key)
               (%runtime-raise-invalid
                (format nil
                        "Profile runtime key ~S must be a keyword. [layer :PROFILE, key ~S, source ~A]"
                        key key source)
                :layer :profile :key key :source source))
             (unless (or (member key runtime-keys :test #'eq)
                         (member key profile-keys :test #'eq))
               (%runtime-raise-invalid
                (format nil
                        "Unknown profile runtime key ~S. [layer :PROFILE, key ~S, source ~A]"
                        key key source)
                :layer :profile :key key :source source))
             (when (member key runtime-keys :test #'eq)
               (setf runtime-plist
                     (append runtime-plist
                             (list key (getf plist key))))))
    (validate-config-keys registry :runtime runtime-plist
                          :allow-control-p t
                          :description "profile runtime"
                          :layer :profile
                          :source source
                          :error-function #'%runtime-schema-error))
  (let ((*runtime-profile-source* source))
    (let* ((context-plist (%runtime-value plist :context '()))
         (context-args (%runtime-context-args-from-plist context-plist))
         (web-config (%runtime-normalize-web-config (%runtime-value plist :web nil)))
         (base (%runtime-resolve-pathname base-directory base-directory :directory t))
         (args (list
                :id id
                :base-directory base
                :workspace-root (%runtime-value plist :workspace-root nil)
                :workspace-directory (%runtime-value plist :workspace-directory nil)
                :instruction-filenames
                (%runtime-value plist :instruction-files
                                '("AGENTS.md" "AGENTS.txt" "AGENTS.lisp"))
                :instruction-max-file-bytes
                (%runtime-value plist :instruction-max-file-bytes 16384)
                :instruction-max-total-bytes
                (%runtime-value plist :instruction-max-total-bytes 65536)
                :additional-roots (%runtime-value plist :additional-roots '())
                :sandbox-mode (%runtime-value plist :sandbox-mode :workspace-write)
                :approval-policy (%runtime-value plist :approval-policy :ask)
                :allow-network-p (%runtime-value plist :allow-network-p nil)
                :mcp-servers (%runtime-value plist :mcp-servers '())
                :lsp-servers (%runtime-value plist :lsp-servers '())
                :skill-directories (%runtime-value plist :skill-directories '())
                :workflow-directories (%runtime-value plist :workflow-directories '())
                :subagent-max-active (%runtime-value plist :subagent-max-active 4)
                :subagent-max-depth (%runtime-value plist :subagent-max-depth 2)
                :enabled-tools (%runtime-value plist :enabled-tools nil)
                :disabled-tools (%runtime-value plist :disabled-tools nil)
                :web web-config
                :time-context (%runtime-value plist :time-context nil)
                :terminal (%runtime-value plist :terminal nil)
                :run-code (%runtime-value plist :run-code nil)
                :worktrees (%runtime-value plist :worktrees nil))))
      (when (config-plist-key-p plist :bundles)
        (setf args (append args (list :bundles (getf plist :bundles)))))
      (when (config-plist-key-p plist :disabled-bundles)
        (setf args (append args (list :disabled-bundles (getf plist :disabled-bundles)))))
      (dolist (key '(:artifact-directory :attachment-directory :attachment-max-files
                     :attachment-max-image-bytes :attachment-max-file-bytes
                     :attachment-max-total-bytes
                     :subagent-session-directory))
        (when (config-plist-key-p plist key)
          (setf args (append args (list key (getf plist key))))))
      (%runtime-validate-profile-web-policy plist web-config)
      (apply #'make-runtime-config (append args context-args)))))

(defun runtime-config-with-permission-overrides (config &key
                                                          (sandbox-mode nil sandbox-mode-p)
                                                          (approval-policy nil approval-policy-p)
                                                          (add-directories '())
                                                          (allow-network-p nil allow-network-p-p))
  "Return a new RUNTIME-CONFIGURATION based on CONFIG with permission overrides.

ADD-DIRECTORIES are appended to CONFIG's existing additional roots. Supplied
mode and policy values are validated by MAKE-RUNTIME-CONFIG."
  (check-type config runtime-configuration)
  (unless (or (null add-directories) (listp add-directories))
    (%runtime-invalid "Additional directories must be a list, got ~S." add-directories))
  (apply #'make-runtime-config
         (append
          (list
           :id (runtime-config-id config)
           :workspace-root (runtime-config-workspace-root config)
           :workspace-directory (runtime-config-workspace-directory config)
           :instruction-filenames (copy-list (runtime-config-instruction-filenames config))
           :instruction-max-file-bytes (runtime-config-instruction-max-file-bytes config)
           :instruction-max-total-bytes (runtime-config-instruction-max-total-bytes config)
           :additional-roots (append (copy-list (runtime-config-additional-roots config))
                                     (copy-list add-directories))
           :sandbox-mode (if sandbox-mode-p
                             sandbox-mode
                             (runtime-config-sandbox-mode config))
           :approval-policy (if approval-policy-p
                                 approval-policy
                                 (runtime-config-approval-policy config))
           :allow-network-p (if allow-network-p-p
                                allow-network-p
                                (runtime-config-allow-network-p config))
           :mcp-servers (copy-list (runtime-config-mcp-servers config))
           :lsp-servers (copy-list (runtime-config-lsp-servers config))
           :bundles (copy-list (runtime-config-bundles config))
           :disabled-bundles (copy-list (runtime-config-disabled-bundles config))
           :attachment-directory (runtime-config-attachment-directory config)
           :attachment-max-files (runtime-config-attachment-max-files config)
           :attachment-max-image-bytes (runtime-config-attachment-max-image-bytes config)
           :attachment-max-file-bytes (runtime-config-attachment-max-file-bytes config)
           :attachment-max-total-bytes (runtime-config-attachment-max-total-bytes config)
           :skill-directories (copy-list (runtime-config-skill-directories config))
           :workflow-directories (copy-list (runtime-config-workflow-directories config))
           :subagent-max-active (runtime-config-subagent-max-active config)
           :subagent-max-depth (runtime-config-subagent-max-depth config)
           :subagent-session-directory (runtime-config-subagent-session-directory config)
           :enabled-tools (copy-list (runtime-config-enabled-tools config))
           :disabled-tools (copy-list (runtime-config-disabled-tools config))
           :web (runtime-config-web config)
           :time-context (runtime-config-time-context config)
           :terminal (runtime-config-terminal config)
           :run-code (runtime-config-run-code config)
           :worktrees (runtime-config-worktrees config)
           :context-window (runtime-config-context-window config)
           :context-window-explicit-p (runtime-config-context-window-explicit-p config)
           :output-reserve (runtime-config-output-reserve config)
           :pressure-threshold (runtime-config-pressure-threshold config)
           :critical-threshold (runtime-config-critical-threshold config)
           :keep-recent-turns (runtime-config-keep-recent-turns config)
           :keep-recent-events (runtime-config-keep-recent-events config)
           :prune-tool-results-p (runtime-config-prune-tool-results-p config)
           :keep-recent-tool-results (runtime-config-keep-recent-tool-results config)
           :max-summary-chars (runtime-config-max-summary-chars config)
           :spill-max-inline-bytes (runtime-config-spill-max-inline-bytes config)
           :spill-preview-bytes (runtime-config-spill-preview-bytes config)
           :spill-enabled-p (runtime-config-spill-enabled-p config)
           :artifact-directory (runtime-config-artifact-directory config)
           :base-directory (runtime-config-workspace-root config))
          '())))

(defun runtime-config-effective-plist (config)
  "Return a sanitized, deterministic plist describing CONFIG."
  (check-type config runtime-configuration)
  (list
   :id (runtime-config-id config)
   :workspace-root (namestring (runtime-config-workspace-root config))
   :workspace-directory (namestring (runtime-config-workspace-directory config))
   :instruction-files (copy-list (runtime-config-instruction-filenames config))
   :instruction-max-file-bytes (runtime-config-instruction-max-file-bytes config)
   :instruction-max-total-bytes (runtime-config-instruction-max-total-bytes config)
   :additional-roots (mapcar #'namestring (runtime-config-additional-roots config))
   :sandbox-mode (runtime-config-sandbox-mode config)
   :approval-policy (runtime-config-approval-policy config)
   :allow-network-p (runtime-config-allow-network-p config)
   :enabled-tools (copy-list (runtime-config-enabled-tools config))
   :disabled-tools (copy-list (runtime-config-disabled-tools config))
   :web (web-config-effective-plist (runtime-config-web config))
   :time-context (time-context-config-effective-plist
                  (runtime-config-time-context config))
   :terminal (terminal-config-effective-plist (runtime-config-terminal config))
   :run-code (run-code-config-effective-plist (runtime-config-run-code config))
   :worktrees (worktree-config-effective-plist (runtime-config-worktrees config))
   :skill-directories (mapcar #'namestring (runtime-config-skill-directories config))
   :workflow-directories
   (mapcar #'namestring (runtime-config-workflow-directories config))
   :orchestration
   (list :subagent-max-active (runtime-config-subagent-max-active config)
         :subagent-max-depth (runtime-config-subagent-max-depth config)
         :subagent-session-directory
         (and (runtime-config-subagent-session-directory config)
              (namestring (runtime-config-subagent-session-directory config))))
   :context (list
             :context-window (runtime-config-context-window config)
             :context-window-explicit-p (runtime-config-context-window-explicit-p config)
             :output-reserve (runtime-config-output-reserve config)
             :pressure-threshold (runtime-config-pressure-threshold config)
             :critical-threshold (runtime-config-critical-threshold config)
             :keep-recent-turns (runtime-config-keep-recent-turns config)
             :keep-recent-events (runtime-config-keep-recent-events config)
             :prune-tool-results (runtime-config-prune-tool-results-p config)
             :keep-recent-tool-results (runtime-config-keep-recent-tool-results config)
             :max-summary-chars (runtime-config-max-summary-chars config)
             :spill-max-inline-bytes (runtime-config-spill-max-inline-bytes config)
             :spill-preview-bytes (runtime-config-spill-preview-bytes config)
             :spill-enabled (runtime-config-spill-enabled-p config)
             :artifact-directory (and (runtime-config-artifact-directory config)
                                      (namestring (runtime-config-artifact-directory config))))
   :bundles (copy-list (runtime-config-bundles config))
   :disabled-bundles (copy-list (runtime-config-disabled-bundles config))
   :attachments
   (list :directory (and (runtime-config-attachment-directory config)
                         (namestring (runtime-config-attachment-directory config)))
         :max-files (runtime-config-attachment-max-files config)
         :max-image-bytes (runtime-config-attachment-max-image-bytes config)
         :max-file-bytes (runtime-config-attachment-max-file-bytes config)
         :max-total-bytes (runtime-config-attachment-max-total-bytes config))
   :mcp-servers
   (mapcar (lambda (server)
             (list :id (mcp-server-config-id server)
                   :transport (mcp-server-config-transport server)
                   :command (mcp-server-config-command server)
                   :arguments (copy-list (mcp-server-config-arguments server))
                   :working-directory (and (mcp-server-config-working-directory server)
                                           (namestring
                                            (mcp-server-config-working-directory server)))
                   :environment-keys
                   (mapcar (lambda (entry)
                             (if (symbolp (car entry))
                                 (symbol-name (car entry))
                                 (princ-to-string (car entry))))
                           (mcp-server-config-environment server))
                   :url (mcp-server-config-url server)
                   :header-names (mapcar #'car (mcp-server-config-headers server))
                   :timeout (mcp-server-config-timeout server)
                   :allow-tools (copy-list (mcp-server-config-allow-tools server))
                   :deny-tools (copy-list (mcp-server-config-deny-tools server))
                   :tool-loading-policy (mcp-server-config-tool-loading-policy server)
                   :auto-approve-read-only-p
                   (mcp-server-config-auto-approve-read-only-p server)
                   :require-approval-for-writes-p
                   (mcp-server-config-require-approval-for-writes-p server)
                   :authorization (copy-tree (mcp-server-config-authorization server))
                   :roots (mapcar (lambda (root) (getf root :uri))
                                  (mcp-server-config-roots server))
                   :sampling-policy (mcp-server-config-sampling-policy server)
                   :sampling-max-tokens (mcp-server-config-sampling-max-tokens server)
                   :elicitation-policy (mcp-server-config-elicitation-policy server)))
           (runtime-config-mcp-servers config))
   :lsp-servers
   (mapcar (lambda (server)
             (list :id (lsp-server-config-id server)
                   :command (lsp-server-config-command server)
                   :arguments (copy-list (lsp-server-config-arguments server))
                   :environment-keys
                   (mapcar (lambda (entry)
                             (if (symbolp (car entry))
                                 (symbol-name (car entry))
                                 (princ-to-string (car entry))))
                           (lsp-server-config-environment server))
                   :working-directory (and (lsp-server-config-working-directory server)
                                           (namestring
                                            (lsp-server-config-working-directory server)))
                   :language-id (lsp-server-config-language-id server)
                   :workspace-roots
                   (mapcar #'namestring (lsp-server-config-workspace-roots server))
                   :timeout (lsp-server-config-timeout server)))
           (runtime-config-lsp-servers config))))

(defun runtime-config-schema ()
  "Return a safe schema/description plist derived from the shared registry."
  (let ((registry (default-config-schema-registry)))
    (list
     :top-level (config-schema-domain-plists registry :runtime)
     :context (config-schema-domain-plists registry :runtime-context)
     :time-context (config-schema-domain-plists registry :time-context)
     :web (config-schema-domain-plists registry :web)
     :terminal (config-schema-domain-plists registry :terminal)
     :run-code (config-schema-domain-plists registry :run-code)
     :worktrees (config-schema-domain-plists registry :worktree)
     :attachment (config-schema-domain-plists registry :attachment)
     :mcp-server (config-schema-domain-plists registry :mcp-server)
     :lsp-server (config-schema-domain-plists registry :lsp-server))))

(defun runtime-config-enabled-bundles (config)
  "Return CONFIG's enabled bundle ids in declared order."
  (check-type config runtime-configuration)
  (let ((disabled (runtime-config-disabled-bundles config)))
    (remove-if (lambda (bundle) (member bundle disabled :test #'eq))
               (copy-list (runtime-config-bundles config)))))

(defun runtime-config-bundle-enabled-p (config bundle-id)
  "Return true when BUNDLE-ID is enabled in CONFIG."
  (check-type config runtime-configuration)
  (let ((bundle (cond
                  ((keywordp bundle-id) bundle-id)
                  ((stringp bundle-id)
                   (intern (string-upcase (substitute #\- #\_ bundle-id)) :keyword))
                  ((symbolp bundle-id)
                   (intern (string-upcase
                            (substitute #\- #\_ (symbol-name bundle-id)))
                           :keyword))
                  (t nil))))
    (and bundle (member bundle (runtime-config-enabled-bundles config) :test #'eq) t)))
