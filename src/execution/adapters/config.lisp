(in-package #:ailh-execution-adapters)

(register-default-config-domain :terminal
  :description "Persistent terminal/PTY session configuration."
  :fields
  (list
        (config-field-spec :enabled :boolean :default t)
        (config-field-spec :max-sessions :integer :minimum 1 :maximum 64 :default 4)
        (config-field-spec :max-buffer-bytes :integer :minimum 1024 :maximum 16777216
           :default (* 256 1024))
        (config-field-spec :max-output-bytes :integer :minimum 1 :maximum 2097152 :default 65536)
        (config-field-spec :default-timeout :real :minimum 0 :minimum-exclusive-p t :maximum 300
           :default 2.0)
        (config-field-spec :default-mode :enum :choices '(:auto :pty :pipe) :normalizer :keyword
           :default :auto)
        (config-field-spec :shell :path :allow-nil t :default nil)))

(register-default-config-domain :run-code-language
  :description "One external run_code language definition."
  :fields
  (list
        (config-field-spec :name :keyword :normalizer :keyword :required-p t)
        (config-field-spec :executable :path :required-p t)
        (config-field-spec :arguments :string-list :default '("{script}"))
        (config-field-spec :extension :string :default "txt")))

(register-default-config-domain :run-code
  :description "Sandboxed run_code language allowlist and limits."
  :fields
  (list
        (config-field-spec :enabled :boolean :default t)
        (config-field-spec :max-source-bytes :integer :minimum 1 :maximum 1048576 :default 65536)
        (config-field-spec :timeout :real :minimum 0 :minimum-exclusive-p t :maximum 3600
           :default 30)
        (config-field-spec :max-output-bytes :integer :minimum 1 :maximum 4194304 :default 65536)
        (config-field-spec :default-language :keyword :normalizer :keyword :default :shell)
        (config-field-spec :languages :list :item-domain :run-code-language :allow-nil t
           :default nil)))

(register-default-config-domain :worktree
  :description "Git worktree directory, limits, and executable configuration."
  :fields
  (list
        (config-field-spec :enabled :boolean :default t)
        (config-field-spec :directory :string :normalizer :safe-relative-directory
           :default ".ailisp-harness/worktrees")
        (config-field-spec :max-worktrees :integer :minimum 1 :maximum 64 :default 8)
        (config-field-spec :git-executable :path :allow-nil t :default nil)))

;;; Executable discovery

(defun %executable-file-p (path)
  (handler-case
      (let* ((pathname (uiop:ensure-pathname path :defaults nil))
             (probe (and pathname (probe-file pathname)))
             (true (and probe (truename probe))))
        (and true (pathname-name true) true))
    (error () nil)))

(defun find-executable (name &key (path (uiop:getenv "PATH")))
  "Return a canonical pathname for executable NAME on PATH, or NIL."
  (unless (and (stringp name) (plusp (length name))
               (not (position #\/ name)))
    (return-from find-executable nil))
  (dolist (directory (remove ""
                              (uiop:split-string (or path "")
                                                 :separator '(#\:))
                              :test #'string=))
    (let ((candidate (%executable-file-p
                      (merge-pathnames name
                                       (uiop:ensure-directory-pathname directory)))))
      (when candidate
        (return-from find-executable candidate))))
  nil)

(defun %default-path-directories ()
  (remove-duplicates
   (append (when (uiop:getenv "PATH")
             (remove "" (uiop:split-string (uiop:getenv "PATH")
                                           :separator '(#\:))
                     :test #'string=))
           '("/opt/homebrew/bin" "/usr/local/bin" "/usr/bin" "/bin"))
   :test #'string=))

(defun %find-executable-default (name)
  (or (find-executable name)
      (loop for directory in (%default-path-directories)
            for candidate = (%executable-file-p
                             (merge-pathnames name
                                              (uiop:ensure-directory-pathname directory)))
            when candidate return candidate)))

(defun default-shell-executable ()
  "Return the default POSIX shell executable pathname, or NIL."
  (loop for candidate in '("/bin/sh" "/bin/bash" "/usr/bin/sh" "/usr/bin/bash")
        for path = (%executable-file-p candidate)
        when path return path))

(defun resolve-shell-executable (value)
  "Resolve an explicit shell path or default shell, or NIL."
  (if value
      (or (%executable-file-p value)
          (error 'invalid-execution-config
                 :reason (format nil "Shell executable does not exist: ~S" value)))
      (default-shell-executable)))

;;; Shared validation helpers

(defun %config-invalid (control &rest arguments)
  (error 'invalid-execution-config
         :reason (apply #'format nil control arguments)))

(defun %execution-schema-default (domain key)
  (multiple-value-bind (value supplied-p)
      (config-default-value (default-config-schema-registry) domain key)
    (unless supplied-p
      (%config-invalid "Missing ~S schema default for ~S." domain key))
    value))

(defun %valid-name-string-p (value)
  (and (stringp value) (plusp (length value)) (<= (length value) 64)
       (every (lambda (character)
                (or (alphanumericp character)
                    (member character '(#\- #\_ #\.) :test #'char=)))
              value)
       (not (member (char value 0) '(#\- #\.) :test #'char=))))

;;; Terminal configuration

(defparameter +terminal-config-keys+
  (config-schema-domain-keys (default-config-schema-registry) :terminal))

(defclass terminal-config ()
  ((enabled-p :initarg :enabled-p :reader terminal-config-enabled-p)
   (max-sessions :initarg :max-sessions :reader terminal-config-max-sessions)
   (max-buffer-bytes :initarg :max-buffer-bytes
                     :reader terminal-config-max-buffer-bytes)
   (max-output-bytes :initarg :max-output-bytes
                     :reader terminal-config-max-output-bytes)
   (default-timeout :initarg :default-timeout
                    :reader terminal-config-default-timeout)
   (default-mode :initarg :default-mode :reader terminal-config-default-mode)
   (shell :initarg :shell :initform nil :reader terminal-config-shell))
  (:documentation "Validated configuration for persistent terminal/PTY sessions."))

(defun make-terminal-config (&key (enabled-p (%execution-schema-default :terminal :enabled))
                                  (max-sessions (%execution-schema-default :terminal :max-sessions))
                                  (max-buffer-bytes
                                    (%execution-schema-default :terminal :max-buffer-bytes))
                                  (max-output-bytes
                                    (%execution-schema-default :terminal :max-output-bytes))
                                  (default-timeout
                                    (%execution-schema-default :terminal :default-timeout))
                                  (default-mode
                                    (%execution-schema-default :terminal :default-mode))
                                  (shell (%execution-schema-default :terminal :shell)))
  "Create and validate a TERMINAL-CONFIG."
  (let* ((normalized
           (normalize-config-plist
            (default-config-schema-registry) :terminal
            (list :enabled enabled-p
                  :max-sessions max-sessions
                  :max-buffer-bytes max-buffer-bytes
                  :max-output-bytes max-output-bytes
                  :default-timeout default-timeout
                  :default-mode default-mode
                  :shell shell)
            :error-function #'%config-invalid))
         (shell-value (getf normalized :shell))
         (shell-path (when shell-value
                       (or (%executable-file-p shell-value)
                           (%config-invalid "Terminal shell does not exist: ~S"
                                            shell-value)))))
    (make-instance 'terminal-config
                   :enabled-p (getf normalized :enabled)
                   :max-sessions (getf normalized :max-sessions)
                   :max-buffer-bytes (getf normalized :max-buffer-bytes)
                   :max-output-bytes (getf normalized :max-output-bytes)
                   :default-timeout (getf normalized :default-timeout)
                   :default-mode (getf normalized :default-mode)
                   :shell shell-path)))

(defun terminal-config-effective-plist (config)
  "Return the effective terminal configuration as a plist."
  (check-type config terminal-config)
  (list :enabled (terminal-config-enabled-p config)
        :max-sessions (terminal-config-max-sessions config)
        :max-buffer-bytes (terminal-config-max-buffer-bytes config)
        :max-output-bytes (terminal-config-max-output-bytes config)
        :default-timeout (terminal-config-default-timeout config)
        :default-mode (terminal-config-default-mode config)
        :shell (and (terminal-config-shell config)
                    (namestring (terminal-config-shell config)))))

;;; Run-code configuration

(defparameter +run-code-config-keys+
  (config-schema-domain-keys (default-config-schema-registry) :run-code))

(defparameter +run-code-language-keys+
  (config-schema-domain-keys (default-config-schema-registry) :run-code-language))

(defclass run-code-config ()
  ((enabled-p :initarg :enabled-p :reader run-code-config-enabled-p)
   (max-source-bytes :initarg :max-source-bytes
                     :reader run-code-config-max-source-bytes)
   (timeout :initarg :timeout :reader run-code-config-timeout)
   (max-output-bytes :initarg :max-output-bytes
                     :reader run-code-config-max-output-bytes)
   (default-language :initarg :default-language
                     :reader run-code-config-default-language)
   (languages :initarg :languages :reader %run-code-config-languages))
  (:documentation "Validated configuration for external run_code languages."))

(defun run-code-config-languages (config)
  "Return the configured run_code language definitions."
  (check-type config run-code-config)
  (copy-tree (%run-code-config-languages config)))

(defun run-code-config-language (config name)
  "Return the configured run_code language entry for NAME."
  (check-type config run-code-config)
  (let ((key (cond ((keywordp name) name)
                   ((stringp name)
                    (intern (string-upcase (substitute #\- #\_ name)) :keyword))
                   (t nil))))
    (and key
         (find key (%run-code-config-languages config)
               :key (lambda (entry) (getf entry :name))
               :test #'eq))))

(defun %normalize-code-language-entry (entry)
  (let* ((normalized
           (normalize-config-plist
            (default-config-schema-registry) :run-code-language entry
            :include-defaults t
            :error-function #'%config-invalid))
         (normalized-name (getf normalized :name))
         (executable (getf normalized :executable))
         (arguments (or (getf normalized :arguments) '("{script}")))
         (extension (getf normalized :extension "txt"))
         (true-executable (%executable-file-p executable)))
    (unless (%valid-name-string-p (format nil "~(~A~)" normalized-name))
      (%config-invalid "Run-code language name ~S contains unsupported characters."
                       normalized-name))
    (unless true-executable
      (%config-invalid "Run-code language ~S executable does not exist: ~S."
                       normalized-name executable))
    (unless (and (listp arguments)
                 (every (lambda (argument)
                          (and (stringp argument)
                               (not (position #\Null argument))))
                        arguments))
      (%config-invalid "Run-code language ~S :ARGUMENTS must be a list of strings."
                       normalized-name))
    (unless (some (lambda (argument)
                    (search "{script}" argument))
                  arguments)
      (%config-invalid "Run-code language ~S :ARGUMENTS must include {script}."
                       normalized-name))
    (unless (and (stringp extension) (plusp (length extension))
                 (<= (length extension) 16)
                 (every (lambda (character)
                          (or (alphanumericp character)
                              (member character '(#\- #\_) :test #'char=)))
                        extension))
      (%config-invalid "Run-code language ~S :EXTENSION is invalid: ~S."
                       normalized-name extension))
    (list :name normalized-name
          :executable true-executable
          :arguments (copy-list arguments)
          :extension extension)))

(defun %default-run-code-languages ()
  (let ((languages '()))
    (when (default-shell-executable)
      (push (list :name :shell
                  :executable (default-shell-executable)
                  :arguments (list "{script}")
                  :extension "sh")
            languages))
    (let ((runtime (%executable-file-p (ailh-platform:runtime-executable-pathname)))
          (core (ailh-kernel:with-best-effort-value (nil)
       (let* ((core (ailh-platform:runtime-core-pathname))
                         (probe (and core (probe-file core)))
                         (true (and probe (truename probe))))
                    (and true (pathname-name true) true)))))
      (when (and runtime core)
        (push (list :name :lisp
                    :executable runtime
                    :arguments (list "--core" (namestring core)
                                     "--script" "{script}")
                    :extension "lisp")
              languages)))
    (let ((python (%find-executable-default "python3")))
      (when python
        (push (list :name :python3
                    :executable python
                    :arguments (list "-I" "{script}")
                    :extension "py")
              languages)))
    (let ((node (%find-executable-default "node")))
      (when node
        (push (list :name :node
                    :executable node
                    :arguments (list "{script}")
                    :extension "js")
              languages)))
    (nreverse languages)))

(defun %normalize-run-code-languages (supplied)
  (let ((defaults (%default-run-code-languages))
        (result '()))
    (labels ((add-entry (entry)
             (let ((existing (find (getf entry :name) result
                                   :key (lambda (item) (getf item :name))
                                   :test #'eq)))
               (if existing
                   (setf result
                         (mapcar (lambda (item)
                                   (if (eq item existing) entry item))
                                 result))
                   (setf result (append result (list entry)))))))
      (dolist (entry defaults)
        (add-entry entry))
      (unless (or (null supplied) (listp supplied))
        (%config-invalid "Run-code :LANGUAGES must be a list, got ~S." supplied))
      (dolist (entry supplied)
        (add-entry (%normalize-code-language-entry entry))))
    result))

(defun make-run-code-config (&key (enabled-p (%execution-schema-default :run-code :enabled))
                                  (max-source-bytes
                                    (%execution-schema-default :run-code :max-source-bytes))
                                  (timeout (%execution-schema-default :run-code :timeout))
                                  (max-output-bytes
                                    (%execution-schema-default :run-code :max-output-bytes))
                                  (default-language
                                    (%execution-schema-default :run-code :default-language))
                                  (languages (%execution-schema-default :run-code :languages)))
  "Create and validate a RUN-CODE-CONFIG."
  (let* ((schema-values
           (normalize-config-plist
            (default-config-schema-registry) :run-code
            (list :enabled enabled-p
                  :max-source-bytes max-source-bytes
                  :timeout timeout
                  :max-output-bytes max-output-bytes
                  :default-language default-language
                  :languages languages)
            :error-function #'%config-invalid
            :validate-children nil))
         (normalized-languages (%normalize-run-code-languages languages))
         (requested-default (getf schema-values :default-language)))
    (unless (find requested-default normalized-languages
                  :key (lambda (entry) (getf entry :name)) :test #'eq)
      (%config-invalid "Run-code default language ~S is not configured."
                       requested-default))
    (make-instance 'run-code-config
                   :enabled-p (getf schema-values :enabled)
                   :max-source-bytes (getf schema-values :max-source-bytes)
                   :timeout (getf schema-values :timeout)
                   :max-output-bytes (getf schema-values :max-output-bytes)
                   :default-language requested-default
                   :languages normalized-languages)))

(defun run-code-config-effective-plist (config)
  "Return the effective run_code configuration as a plist."
  (check-type config run-code-config)
  (list :enabled (run-code-config-enabled-p config)
        :max-source-bytes (run-code-config-max-source-bytes config)
        :timeout (run-code-config-timeout config)
        :max-output-bytes (run-code-config-max-output-bytes config)
        :default-language (run-code-config-default-language config)
        :languages (mapcar (lambda (entry)
                             (list :name (getf entry :name)
                                   :executable (namestring (getf entry :executable))
                                   :arguments (copy-list (getf entry :arguments))
                                   :extension (getf entry :extension)))
                           (run-code-config-languages config))))

;;; Worktree configuration

(defparameter +worktree-config-keys+
  (config-schema-domain-keys (default-config-schema-registry) :worktree))

(defclass worktree-config ()
  ((enabled-p :initarg :enabled-p :reader worktree-config-enabled-p)
   (directory :initarg :directory :reader worktree-config-directory)
   (max-worktrees :initarg :max-worktrees :reader worktree-config-max-worktrees)
   (git-executable :initarg :git-executable :initform nil
                   :reader worktree-config-git-executable))
  (:documentation "Validated configuration for workspace git worktrees."))

(defun make-worktree-config (&key (enabled-p (%execution-schema-default :worktree :enabled))
                                  (directory (%execution-schema-default :worktree :directory))
                                  (max-worktrees
                                    (%execution-schema-default :worktree :max-worktrees))
                                  (git-executable
                                    (%execution-schema-default :worktree :git-executable)))
  "Create and validate a WORKTREE-CONFIG."
  (let* ((normalized
           (normalize-config-plist
            (default-config-schema-registry) :worktree
            (list :enabled enabled-p
                  :directory directory
                  :max-worktrees max-worktrees
                  :git-executable git-executable)
            :error-function #'%config-invalid))
         (git-value (getf normalized :git-executable))
         (git (if git-value
                  (or (%executable-file-p git-value)
                      (%config-invalid "Worktree git executable does not exist: ~S"
                                       git-value))
                  (%find-executable-default "git"))))
    (make-instance 'worktree-config
                   :enabled-p (getf normalized :enabled)
                   :directory (getf normalized :directory)
                   :max-worktrees (getf normalized :max-worktrees)
                   :git-executable git)))

(defun worktree-config-effective-plist (config)
  "Return the effective worktree configuration as a plist."
  (check-type config worktree-config)
  (list :enabled (worktree-config-enabled-p config)
        :directory (worktree-config-directory config)
        :max-worktrees (worktree-config-max-worktrees config)
        :git-executable (and (worktree-config-git-executable config)
                             (namestring (worktree-config-git-executable config)))))