(in-package #:ailh-services)

(let ((core-fields
        (list
         (config-field-spec :workspace-root :path :allow-nil t :default nil
           :description "Workspace root for instructions, sandbox, and containment.")
         (config-field-spec :workspace-directory :path :allow-nil t :default nil
           :description "Working/instruction directory below workspace root.")
         (config-field-spec :additional-roots :list :allow-nil t :default '()
           :description "Additional read-only sandbox roots.")
         (config-field-spec :sandbox-mode :enum
           :choices '(:read-only :workspace-write :danger-full-access)
           :normalizer :keyword :allow-nil t :default :workspace-write
           :description "Sandbox capability mode.")
         (config-field-spec :approval-policy :enum :choices '(:ask :never) :normalizer :keyword
           :allow-nil t :default :ask
           :description "Approval policy for guarded tools.")
         (config-field-spec :allow-network-p :boolean :allow-nil t :default nil
           :description "Whether sandboxed child processes may use the network.")
         (config-field-spec :artifact-directory :path :allow-nil t :default nil
           :description "Artifact/content store directory; omitted uses the user cache artifacts directory, NIL for memory.")
         (config-field-spec :subagent-max-active :positive-integer :default 4)
         (config-field-spec :subagent-max-depth :non-negative-integer :default 2)
         (config-field-spec :subagent-session-directory :path :allow-nil t
           :default nil
           :description "Subagent session directory; omitted uses the user state subagent-sessions directory, NIL for memory.")
         (config-field-spec :enabled-tools :list :allow-nil t :default nil)
         (config-field-spec :disabled-tools :list :allow-nil t :default nil)
         (config-field-spec :time-context :plist :child-domain :time-context :allow-nil t
           :default nil :merge-policy :deep-merge)
         (config-field-spec :terminal :plist :child-domain :terminal :allow-nil t
           :default nil)
         (config-field-spec :run-code :plist :child-domain :run-code :allow-nil t
           :default nil)
         (config-field-spec :worktrees :plist :child-domain :worktree :allow-nil t
           :default nil)
         (config-field-spec :instruction-files :list :allow-nil t
           :default '("AGENTS.md" "AGENTS.txt" "AGENTS.lisp"))
         (config-field-spec :instruction-max-file-bytes :positive-integer :default 16384)
         (config-field-spec :instruction-max-total-bytes :positive-integer :default 65536))))
  (register-default-config-domain :runtime
    :extends '(:attachment)
    :description "Programmatic runtime assembly configuration."
    :fields core-fields)
  (register-default-config-domain :profile-runtime
    :extends '(:attachment)
    :description "Profile runtime selection and safety configuration."
    :fields core-fields))

;;; Runtime configuration for profile v2 and programmatic assembly

(defparameter +runtime-profile-keys+
  (config-schema-domain-keys (default-config-schema-registry) :runtime)
  "Profile keys consumed by the default runtime assembly.")

(defun %runtime-schema-default (domain key)
  (multiple-value-bind (value supplied-p)
      (config-default-value (default-config-schema-registry) domain key)
    (unless supplied-p
      (%runtime-invalid "Missing schema default for ~S ~S." domain key))
    (copy-tree value)))

(defun %runtime-raise-invalid (reason &key layer key source)
  (error 'invalid-runtime-config
         :reason reason :layer layer :key key :source source))

(defun %runtime-invalid (format-control &rest arguments)
  (%runtime-raise-invalid (apply #'format nil format-control arguments)))

(defun %runtime-schema-error (control &rest arguments)
  (let ((context (config-current-error-context)))
    (%runtime-raise-invalid (apply #'format nil control arguments)
                            :layer (getf context :layer)
                            :key (getf context :key)
                            :source (getf context :source))))

(defun %runtime-value (plist key default)
  (if (config-plist-key-p plist key)
      (getf plist key)
      default))

(defvar *runtime-profile-source* nil)

(defun %runtime-validate-domain-plist (plist domain description)
  (validate-config-plist
   (default-config-schema-registry) domain plist
   :error-function #'%runtime-schema-error
   :description description
   :layer domain
   :source (or *runtime-profile-source* description)
   :validate-children t))

(defun %runtime-normalize-keyword (value description allowed &key allow-string)
  (let ((keyword
          (handler-case
              (when (or allow-string (keywordp value))
                (config-normalize-keyword value allowed))
            (ailh-config:invalid-configuration () nil))))
    (unless keyword
      (%runtime-invalid "~A must be one of ~{~S~^, ~}; got ~S."
                        description allowed value))
    keyword))

(defun %runtime-boolean (value description)
  (handler-case
      (config-normalize-boolean value :description description)
    (ailh-config:invalid-configuration (condition)
      (%runtime-invalid "~A" (config-error-reason condition)))))

(defun %runtime-resolve-pathname (value base &key directory)
  (handler-case
      (config-resolve-pathname value base :directory directory)
    (ailh-config:invalid-configuration (condition)
      (%runtime-invalid "~A" (config-error-reason condition)))))

(defun %runtime-canonical-directory (value base description &key allow-nil)
  (when (and (null value) allow-nil)
    (return-from %runtime-canonical-directory nil))
  (let ((directory (%runtime-resolve-pathname value base :directory t)))
    (handler-case
        (let ((true (truename directory)))
          (when (pathname-name true)
            (%runtime-invalid "~A must be a directory: ~S." description value))
          (uiop:ensure-directory-pathname true))
      (invalid-runtime-config (condition) (error condition))
      (error (condition)
        (%runtime-invalid "~A is not an existing directory ~S: ~A"
                          description value condition)))))

(defun %runtime-directory-inside-p (directory root)
  (let ((target (pathname-directory directory))
        (base (pathname-directory root)))
    (and (listp target) (listp base)
         (>= (length target) (length base))
         (equal (subseq target 0 (length base)) base))))

(defun %runtime-path-string (pathname)
  (and pathname (namestring pathname)))

(defun %runtime-normalize-tool-names (value description)
  (unless (or (null value) (config-proper-list-p value))
    (%runtime-invalid "~A must be a list of tool names, got ~S." description value))
  (let ((names '()))
    (dolist (item value (nreverse names))
      (let ((name (cond
                    ((stringp item) (string-upcase item))
                    ((symbolp item) (string-upcase (symbol-name item)))
                    (t nil))))
        (unless (and name (plusp (length name)))
          (%runtime-invalid "~A entries must be non-empty strings or symbols, got ~S."
                            description item))
        (push name names)))))

(defun %runtime-normalize-directory-list (value base description)
  (unless (or (null value) (config-proper-list-p value))
    (%runtime-invalid "~A must be a list of directories, got ~S." description value))
  (let ((directories '()))
    (dolist (item value (nreverse directories))
      (let ((directory (%runtime-canonical-directory item base description)))
        (unless (member directory directories :test #'equal)
          (push directory directories))))))

(defun %runtime-normalize-instruction-filenames (value)
  (when (null value)
    (return-from %runtime-normalize-instruction-filenames nil))
  (unless (config-proper-list-p value)
    (%runtime-invalid ":INSTRUCTION-FILES must be a list of filenames, got ~S." value))
  (let ((filenames '()))
    (dolist (item value (nreverse filenames))
      (unless (and (stringp item)
                   (plusp (length item))
                   (not (find #\/ item))
                   (not (find #\\ item))
                   (not (string= item "."))
                   (not (string= item "..")))
        (%runtime-invalid "Invalid instruction filename ~S." item))
      (push item filenames))))

(defun %runtime-normalize-terminal-config (value)
  (cond
    ((null value) (make-terminal-config))
    ((typep value 'terminal-config) value)
    ((listp value)
     (%runtime-validate-domain-plist value :terminal "Profile :TERMINAL")
     (let ((args '()))
       (flet ((maybe (key target)
                (when (config-plist-key-p value key)
                  (setf args (append args (list target (getf value key)))))))
         (maybe :enabled :enabled-p)
         (maybe :max-sessions :max-sessions)
         (maybe :max-buffer-bytes :max-buffer-bytes)
         (maybe :max-output-bytes :max-output-bytes)
         (maybe :default-timeout :default-timeout)
         (maybe :default-mode :default-mode)
         (maybe :shell :shell))
       (handler-case
           (apply #'make-terminal-config args)
         (error (condition)
           (%runtime-invalid "Invalid Profile :TERMINAL configuration: ~A" condition)))))
    (t
     (%runtime-invalid "Profile :TERMINAL must be a plist or TERMINAL-CONFIG, got ~S."
                       value))))

(defun %runtime-normalize-code-language (entry)
  (unless (and (listp entry) (evenp (length entry)))
    (%runtime-invalid "Profile :RUN-CODE language must be a plist, got ~S." entry))
  (%runtime-validate-domain-plist entry :run-code-language
                                    "Profile :RUN-CODE language")
  (let ((args '()))
    (flet ((maybe (key target)
             (when (config-plist-key-p entry key)
               (setf args (append args (list target (getf entry key)))))))
      (maybe :name :name)
      (maybe :executable :executable)
      (maybe :arguments :arguments)
      (maybe :extension :extension))
    args))

(defun %runtime-normalize-run-code-config (value)
  (cond
    ((null value) (make-run-code-config))
    ((typep value 'run-code-config) value)
    ((listp value)
     (%runtime-validate-domain-plist value :run-code "Profile :RUN-CODE")
     (let ((args '()))
       (flet ((maybe (key target)
                (when (config-plist-key-p value key)
                  (setf args (append args (list target (getf value key)))))))
         (maybe :enabled :enabled-p)
         (maybe :max-source-bytes :max-source-bytes)
         (maybe :timeout :timeout)
         (maybe :max-output-bytes :max-output-bytes)
         (maybe :default-language :default-language)
         (when (config-plist-key-p value :languages)
           (let ((languages (getf value :languages)))
             (unless (listp languages)
               (%runtime-invalid "Profile :RUN-CODE :LANGUAGES must be a list, got ~S."
                                 languages))
             (setf args
                   (append args
                           (list :languages
                                 (mapcar #'%runtime-normalize-code-language
                                         languages)))))))
       (handler-case
           (apply #'make-run-code-config args)
         (error (condition)
           (%runtime-invalid "Invalid Profile :RUN-CODE configuration: ~A" condition)))))
    (t
     (%runtime-invalid "Profile :RUN-CODE must be a plist or RUN-CODE-CONFIG, got ~S."
                       value))))

(defun %runtime-normalize-worktree-config (value)
  (cond
    ((null value) (make-worktree-config))
    ((typep value 'worktree-config) value)
    ((listp value)
     (%runtime-validate-domain-plist value :worktree "Profile :WORKTREES")
     (let ((args '()))
       (flet ((maybe (key target)
                (when (config-plist-key-p value key)
                  (setf args (append args (list target (getf value key)))))))
         (maybe :enabled :enabled-p)
         (maybe :directory :directory)
         (maybe :max-worktrees :max-worktrees)
         (maybe :git-executable :git-executable))
       (handler-case
           (apply #'make-worktree-config args)
         (error (condition)
           (%runtime-invalid "Invalid Profile :WORKTREES configuration: ~A" condition)))))
    (t
     (%runtime-invalid "Profile :WORKTREES must be a plist or WORKTREE-CONFIG, got ~S."
                       value))))
