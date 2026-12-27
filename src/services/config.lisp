(in-package #:ailh-services)

;;; Runtime configuration class, constructors, and profile translation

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
   (subagent-max-active :initarg :subagent-max-active
                        :initform (%runtime-schema-default :runtime :subagent-max-active)
                        :reader runtime-config-subagent-max-active)
   (subagent-max-depth :initarg :subagent-max-depth
                       :initform (%runtime-schema-default :runtime :subagent-max-depth)
                       :reader runtime-config-subagent-max-depth)
   (subagent-session-directory :initarg :subagent-session-directory :initform nil
                               :reader runtime-config-subagent-session-directory)
   (enabled-tools :initarg :enabled-tools :initform nil
                  :reader runtime-config-enabled-tools)
   (disabled-tools :initarg :disabled-tools :initform nil
                   :reader runtime-config-disabled-tools)
   (time-context :initarg :time-context :initform (make-time-context-config)
                 :reader runtime-config-time-context)
   (terminal :initarg :terminal :initform (make-terminal-config)
             :reader runtime-config-terminal)
   (run-code :initarg :run-code :initform (make-run-code-config)
             :reader runtime-config-run-code)
   (worktrees :initarg :worktrees :initform (make-worktree-config)
              :reader runtime-config-worktrees)
   (artifact-directory :initarg :artifact-directory :initform nil
                       :reader runtime-config-artifact-directory))
  (:documentation "Validated runtime selection and safety configuration."))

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
                                 (instruction-filenames
                                   (%runtime-schema-default :runtime :instruction-files))
                                 (instruction-max-file-bytes
                                   (%runtime-schema-default :runtime :instruction-max-file-bytes))
                                 (instruction-max-total-bytes
                                   (%runtime-schema-default :runtime :instruction-max-total-bytes))
                                 (additional-roots
                                   (%runtime-schema-default :runtime :additional-roots))
                                 (sandbox-mode
                                   (%runtime-schema-default :runtime :sandbox-mode))
                                 (approval-policy
                                   (%runtime-schema-default :runtime :approval-policy))
                                 (allow-network-p
                                   (%runtime-schema-default :runtime :allow-network-p))
                                 (attachment-directory +runtime-default-directory+)
                                 (attachment-max-files
                                   (%runtime-schema-default :attachment :attachment-max-files))
                                 (attachment-max-image-bytes
                                   (%runtime-schema-default :attachment :attachment-max-image-bytes))
                                 (attachment-max-file-bytes
                                   (%runtime-schema-default :attachment :attachment-max-file-bytes))
                                 (attachment-max-total-bytes
                                   (%runtime-schema-default :attachment :attachment-max-total-bytes))
                                 (subagent-max-active
                                   (%runtime-schema-default :runtime :subagent-max-active))
                                 (subagent-max-depth
                                   (%runtime-schema-default :runtime :subagent-max-depth))
                                 (subagent-session-directory +runtime-default-directory+)
                                 (enabled-tools nil)
                                 (disabled-tools nil)
                                 time-context
                                 terminal
                                 run-code
                                 worktrees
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
         (time-context-config (%runtime-normalize-time-context time-context))
         (terminal-config (%runtime-normalize-terminal-config terminal))
         (run-code-config (%runtime-normalize-run-code-config run-code))
         (worktree-config (%runtime-normalize-worktree-config worktrees))
         (artifact-directory
           (%runtime-directory-option artifact-directory
                                      #'user-cache-directory
                                      "artifacts/"
                                      base)))
    (unless (%runtime-directory-inside-p directory root)
      (%runtime-invalid "Workspace directory ~A must be inside workspace root ~A."
                        (namestring directory) (namestring root)))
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
                   :attachment-directory attachment-directory
                   :attachment-max-files attachment-max-files
                   :attachment-max-image-bytes attachment-max-image-bytes
                   :attachment-max-file-bytes attachment-max-file-bytes
                   :attachment-max-total-bytes attachment-max-total-bytes
                   :subagent-max-active subagent-max-active
                   :subagent-max-depth subagent-max-depth
                   :subagent-session-directory subagent-session-directory
                   :enabled-tools enabled
                   :disabled-tools disabled
                   :time-context time-context-config
                   :terminal terminal-config
                   :run-code run-code-config
                   :worktrees worktree-config
                   :artifact-directory artifact-directory)))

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
         (allowed-keys (append (list :id) runtime-keys profile-keys))
         (runtime-plist '()))
    (loop for (key nil) on plist by #'cddr
          do (unless (keywordp key)
               (%runtime-raise-invalid
                (format nil "Profile runtime key ~S must be a keyword. [layer :PROFILE, key ~S, source ~A]"
                        key key source)
                :layer :profile :key key :source source))
             (unless (member key allowed-keys :test #'eq)
               (%runtime-raise-invalid
                (format nil "Unknown profile runtime key ~S. [layer :PROFILE, key ~S, source ~A]"
                        key key source)
                :layer :profile :key key :source source))
             (when (member key runtime-keys :test #'eq)
               (setf runtime-plist
                     (append runtime-plist
                             (list key (getf plist key))))))
    (validate-config-plist registry :runtime runtime-plist
                           :description "profile runtime"
                           :layer :profile
                           :source source
                           :validate-children t
                           :error-function #'%runtime-schema-error))
  (let ((*runtime-profile-source* source))
    (let* ((base (%runtime-resolve-pathname base-directory base-directory :directory t))
           (args
             (list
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
              :subagent-max-active (%runtime-value plist :subagent-max-active 4)
              :subagent-max-depth (%runtime-value plist :subagent-max-depth 2)
              :enabled-tools (%runtime-value plist :enabled-tools nil)
              :disabled-tools (%runtime-value plist :disabled-tools nil)
              :time-context (%runtime-value plist :time-context nil)
              :terminal (%runtime-value plist :terminal nil)
              :run-code (%runtime-value plist :run-code nil)
              :worktrees (%runtime-value plist :worktrees nil))))
      (dolist (key '(:artifact-directory :attachment-directory :attachment-max-files
                     :attachment-max-image-bytes :attachment-max-file-bytes
                     :attachment-max-total-bytes :subagent-session-directory))
        (when (config-plist-key-p plist key)
          (setf args (append args (list key (getf plist key))))))
      (handler-case (apply #'make-runtime-config args)
        (invalid-runtime-config (condition)
          (if (and (null (invalid-runtime-config-layer condition))
                   (null (invalid-runtime-config-key condition))
                   (null (invalid-runtime-config-source condition)))
              (%runtime-raise-invalid
               (runtime-error-reason condition)
               :layer :profile
               :source source)
              (error condition)))))))

(defun runtime-config-from-composition (effective &key
                                                     (base-directory (uiop:getcwd))
                                                     (id "default")
                                                     (source "composition"))
  "Parse a resolved composition effective configuration plist into RUNTIME-CONFIGURATION.

EFFECTIVE is the plist returned by COMPOSITION-CONFIGURATION; composition
control fields are ignored by the shared runtime schema."
  (runtime-config-from-profile-plist effective
                                     :base-directory base-directory
                                     :id id
                                     :source source))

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
          :attachment-directory (runtime-config-attachment-directory config)
          :attachment-max-files (runtime-config-attachment-max-files config)
          :attachment-max-image-bytes (runtime-config-attachment-max-image-bytes config)
          :attachment-max-file-bytes (runtime-config-attachment-max-file-bytes config)
          :attachment-max-total-bytes (runtime-config-attachment-max-total-bytes config)
          :subagent-max-active (runtime-config-subagent-max-active config)
          :subagent-max-depth (runtime-config-subagent-max-depth config)
          :subagent-session-directory (runtime-config-subagent-session-directory config)
          :enabled-tools (copy-list (runtime-config-enabled-tools config))
          :disabled-tools (copy-list (runtime-config-disabled-tools config))
          :time-context (runtime-config-time-context config)
          :terminal (runtime-config-terminal config)
          :run-code (runtime-config-run-code config)
          :worktrees (runtime-config-worktrees config)
          :artifact-directory (runtime-config-artifact-directory config)
          :base-directory (runtime-config-workspace-root config))))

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
   :time-context (time-context-config-effective-plist
                  (runtime-config-time-context config))
   :terminal (terminal-config-effective-plist (runtime-config-terminal config))
   :run-code (run-code-config-effective-plist (runtime-config-run-code config))
   :worktrees (worktree-config-effective-plist (runtime-config-worktrees config))
   :orchestration
   (list :subagent-max-active (runtime-config-subagent-max-active config)
         :subagent-max-depth (runtime-config-subagent-max-depth config)
         :subagent-session-directory
         (and (runtime-config-subagent-session-directory config)
              (namestring (runtime-config-subagent-session-directory config))))
   :artifact-directory (and (runtime-config-artifact-directory config)
                            (namestring (runtime-config-artifact-directory config)))
   :attachments
   (list :directory (and (runtime-config-attachment-directory config)
                         (namestring (runtime-config-attachment-directory config)))
         :max-files (runtime-config-attachment-max-files config)
         :max-image-bytes (runtime-config-attachment-max-image-bytes config)
         :max-file-bytes (runtime-config-attachment-max-file-bytes config)
         :max-total-bytes (runtime-config-attachment-max-total-bytes config))))

(defun runtime-config-schema ()
  "Return a safe schema/description plist derived from the shared registry."
  (let ((registry (default-config-schema-registry)))
    (list
     :top-level (config-schema-domain-plists registry :runtime)
     :time-context (config-schema-domain-plists registry :time-context)
     :terminal (config-schema-domain-plists registry :terminal)
     :run-code (config-schema-domain-plists registry :run-code)
     :worktrees (config-schema-domain-plists registry :worktree)
     :attachment (config-schema-domain-plists registry :attachment))))
