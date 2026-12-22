(in-package #:lisp-harness.execution)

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

(defun %config-boolean (value description)
  (unless (member value '(t nil) :test #'eq)
    (%config-invalid "~A must be T or NIL, got ~S." description value))
  value)

(defun %config-integer (value description &key minimum maximum)
  (unless (and (integerp value)
               (or (null minimum) (>= value minimum))
               (or (null maximum) (<= value maximum)))
    (%config-invalid "~A must be an integer in ~A, got ~S."
                     description
                     (cond ((and minimum maximum)
                            (format nil "[~D, ~D]" minimum maximum))
                           (minimum (format nil ">= ~D" minimum))
                           (maximum (format nil "<= ~D" maximum))
                           (t "range"))
                     value))
  value)

(defun %config-positive-real (value description &key maximum)
  (unless (and (realp value) (plusp value)
               (or (null maximum) (<= value maximum)))
    (%config-invalid "~A must be a positive real~@[ <= ~A~], got ~S."
                     description maximum value))
  value)

(defun %normalize-mode-keyword (value description allowed)
  (let ((name (cond
                ((keywordp value) value)
                ((and (stringp value) (plusp (length value)))
                 (intern (string-upcase (substitute #\- #\_ value)) :keyword))
                ((and (symbolp value) value)
                 (intern (string-upcase (substitute #\- #\_ (symbol-name value)))
                         :keyword))
                (t nil))))
    (unless (member name allowed :test #'eq)
      (%config-invalid "~A must be one of ~{~S~^, ~}, got ~S."
                       description allowed value))
    name))

(defun %valid-name-string-p (value)
  (and (stringp value) (plusp (length value)) (<= (length value) 64)
       (every (lambda (character)
                (or (alphanumericp character)
                    (member character '(#\- #\_ #\.) :test #'char=)))
              value)
       (not (member (char value 0) '(#\- #\.) :test #'char=))))

;;; Terminal configuration

(defparameter +terminal-config-keys+
  '(:enabled :max-sessions :max-buffer-bytes :max-output-bytes
    :default-timeout :default-mode :shell))

(defclass <terminal-config> ()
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

(defun make-terminal-config (&key (enabled-p t) (max-sessions 4)
                                  (max-buffer-bytes (* 256 1024))
                                  (max-output-bytes 65536)
                                  (default-timeout 2.0)
                                  (default-mode :auto)
                                  shell)
  "Create and validate a <TERMINAL-CONFIG>."
  (%config-boolean enabled-p "Terminal enabled flag")
  (%config-integer max-sessions "Terminal max sessions" :minimum 1 :maximum 64)
  (%config-integer max-buffer-bytes "Terminal max buffer bytes"
                   :minimum 1024 :maximum (* 16 1024 1024))
  (%config-integer max-output-bytes "Terminal max output bytes"
                   :minimum 1 :maximum (* 2 1024 1024))
  (%config-positive-real default-timeout "Terminal default timeout" :maximum 300)
  (let ((mode (%normalize-mode-keyword default-mode "Terminal default mode"
                                       '(:auto :pty :pipe)))
        (shell-path (when shell (or (%executable-file-p shell)
                                    (%config-invalid "Terminal shell does not exist: ~S"
                                                     shell)))))
    (make-instance '<terminal-config>
                   :enabled-p enabled-p
                   :max-sessions max-sessions
                   :max-buffer-bytes max-buffer-bytes
                   :max-output-bytes max-output-bytes
                   :default-timeout default-timeout
                   :default-mode mode
                   :shell shell-path)))

(defun terminal-config-effective-plist (config)
  (check-type config <terminal-config>)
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
  '(:enabled :max-source-bytes :timeout :max-output-bytes
    :default-language :languages))

(defparameter +run-code-language-keys+
  '(:name :executable :arguments :extension))

(defclass <run-code-config> ()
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
  (check-type config <run-code-config>)
  (copy-tree (%run-code-config-languages config)))

(defun run-code-config-language (config name)
  (check-type config <run-code-config>)
  (let ((key (cond ((keywordp name) name)
                   ((stringp name)
                    (intern (string-upcase (substitute #\- #\_ name)) :keyword))
                   (t nil))))
    (and key
         (find key (%run-code-config-languages config)
               :key (lambda (entry) (getf entry :name))
               :test #'eq))))

(defun %normalize-code-language-entry (entry)
  (unless (and (listp entry) (evenp (length entry)))
    (%config-invalid "Run-code language must be a plist, got ~S." entry))
  (loop for (key nil) on entry by #'cddr
        do (unless (member key +run-code-language-keys+ :test #'eq)
             (%config-invalid "Unknown run-code language key ~S." key)))
  (let* ((name (getf entry :name))
         (normalized-name
           (cond
             ((keywordp name) name)
             ((and (stringp name) (plusp (length name)))
              (intern (string-upcase (substitute #\- #\_ name)) :keyword))
             ((and (symbolp name) name)
              (intern (string-upcase (substitute #\- #\_ (symbol-name name))) :keyword))
             (t (%config-invalid "Run-code language :NAME is invalid: ~S." name))))
         (executable (getf entry :executable))
         (arguments (or (getf entry :arguments) '("{script}")))
         (extension (getf entry :extension "txt"))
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
    #+sbcl
    (let ((runtime (%executable-file-p sb-ext:*runtime-pathname*))
          (core (ignore-errors
                  (let* ((core sb-ext:*core-pathname*)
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

(defun make-run-code-config (&key (enabled-p t)
                                  (max-source-bytes 65536)
                                  (timeout 30)
                                  (max-output-bytes 65536)
                                  (default-language :shell)
                                  languages)
  "Create and validate a <RUN-CODE-CONFIG>."
  (%config-boolean enabled-p "Run-code enabled flag")
  (%config-integer max-source-bytes "Run-code max source bytes"
                   :minimum 1 :maximum (* 1024 1024))
  (%config-positive-real timeout "Run-code timeout" :maximum 3600)
  (%config-integer max-output-bytes "Run-code max output bytes"
                   :minimum 1 :maximum (* 4 1024 1024))
  (let* ((normalized-languages (%normalize-run-code-languages languages))
         (normalized-default
           (%normalize-mode-keyword default-language "Run-code default language"
                                    (mapcar (lambda (entry) (getf entry :name))
                                            normalized-languages))))
    (make-instance '<run-code-config>
                   :enabled-p enabled-p
                   :max-source-bytes max-source-bytes
                   :timeout timeout
                   :max-output-bytes max-output-bytes
                   :default-language normalized-default
                   :languages normalized-languages)))

(defun run-code-config-effective-plist (config)
  (check-type config <run-code-config>)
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
  '(:enabled :directory :max-worktrees :git-executable))

(defun %safe-relative-directory-string (value description)
  (unless (and (stringp value) (plusp (length value))
               (<= (length value) 256)
               (not (position #\Null value)))
    (%config-invalid "~A must be a non-empty relative path string, got ~S."
                     description value))
  (let ((parts (remove "" (uiop:split-string value :separator '(#\\ #\/))
                       :test #'string=)))
    (when (or (zerop (length parts))
              (member ".." parts :test #'string=)
              (member "." parts :test #'string=))
      (%config-invalid "~A must not contain . or .. components: ~S." description value))
    (let ((joined (format nil "~{~A~^/~}" parts)))
      (when (or (zerop (length joined))
                (and (plusp (length value)) (char= (char value 0) #\/)))
        (%config-invalid "~A must be a relative path under the workspace: ~S."
                         description value))
      joined)))

(defclass <worktree-config> ()
  ((enabled-p :initarg :enabled-p :reader worktree-config-enabled-p)
   (directory :initarg :directory :reader worktree-config-directory)
   (max-worktrees :initarg :max-worktrees :reader worktree-config-max-worktrees)
   (git-executable :initarg :git-executable :initform nil
                   :reader worktree-config-git-executable))
  (:documentation "Validated configuration for workspace git worktrees."))

(defun make-worktree-config (&key (enabled-p t)
                                  (directory ".lisp-harness/worktrees")
                                  (max-worktrees 8)
                                  git-executable)
  "Create and validate a <WORKTREE-CONFIG>."
  (%config-boolean enabled-p "Worktree enabled flag")
  (%config-integer max-worktrees "Worktree max worktrees" :minimum 1 :maximum 64)
  (let ((normalized-directory (%safe-relative-directory-string
                               directory "Worktree directory"))
        (git (if git-executable
                 (or (%executable-file-p git-executable)
                     (%config-invalid "Worktree git executable does not exist: ~S"
                                      git-executable))
                 (%find-executable-default "git"))))
    (make-instance '<worktree-config>
                   :enabled-p enabled-p
                   :directory normalized-directory
                   :max-worktrees max-worktrees
                   :git-executable git)))

(defun worktree-config-effective-plist (config)
  (check-type config <worktree-config>)
  (list :enabled (worktree-config-enabled-p config)
        :directory (worktree-config-directory config)
        :max-worktrees (worktree-config-max-worktrees config)
        :git-executable (and (worktree-config-git-executable config)
                             (namestring (worktree-config-git-executable config)))))
