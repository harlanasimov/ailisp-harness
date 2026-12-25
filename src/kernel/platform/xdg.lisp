(in-package #:ailh-platform)

;;; XDG Base Directory resolution

(defun %xdg-absolute-directory (value)
  (when (and (stringp value)
             (plusp (length value))
             (not (find (code-char 0) value)))
    (handler-case
        (let ((pathname (uiop:parse-native-namestring value)))
          (when (eq :absolute (first (pathname-directory pathname)))
            (uiop:ensure-directory-pathname pathname)))
      (error () nil))))

(defun %xdg-environment-directory (variable)
  (%xdg-absolute-directory (environment-variable variable)))

(defun %xdg-home-directory ()
  (or (%xdg-environment-directory "HOME")
      (let ((home (user-homedir-pathname)))
        (and home (uiop:ensure-directory-pathname home)))))

(defun %xdg-default-directory (relative)
  (let ((home (%xdg-home-directory)))
    (and home (merge-pathnames relative home))))

(defun xdg-config-home ()
  "Return the user configuration base directory.

Uses $XDG_CONFIG_HOME when it is a non-empty absolute path; otherwise returns
$HOME/.config per the XDG Base Directory Specification."
  (or (%xdg-environment-directory "XDG_CONFIG_HOME")
      (%xdg-default-directory ".config/")))

(defun xdg-data-home ()
  "Return the user data base directory.

Uses $XDG_DATA_HOME when it is a non-empty absolute path; otherwise returns
$HOME/.local/share per the XDG Base Directory Specification."
  (or (%xdg-environment-directory "XDG_DATA_HOME")
      (%xdg-default-directory ".local/share/")))

(defun xdg-state-home ()
  "Return the user state base directory.

Uses $XDG_STATE_HOME when it is a non-empty absolute path; otherwise returns
$HOME/.local/state per the XDG Base Directory Specification."
  (or (%xdg-environment-directory "XDG_STATE_HOME")
      (%xdg-default-directory ".local/state/")))

(defun xdg-cache-home ()
  "Return the user cache base directory.

Uses $XDG_CACHE_HOME when it is a non-empty absolute path; otherwise returns
$HOME/.cache per the XDG Base Directory Specification."
  (or (%xdg-environment-directory "XDG_CACHE_HOME")
      (%xdg-default-directory ".cache/")))

(defun xdg-runtime-directory ()
  "Return the user runtime directory, or NIL when unavailable.

Uses $XDG_RUNTIME_DIR only when it is a non-empty absolute path. The XDG Base
Directory Specification defines no default fallback for this variable."
  (%xdg-environment-directory "XDG_RUNTIME_DIR"))

(defun %xdg-application-name (application)
  (unless (and (stringp application)
               (plusp (length application))
               (not (member application '("." "..") :test #'string=))
               (every (lambda (character)
                        (and (not (char= character #\/))
                             (not (char= character #\\))
                             (not (char= character (code-char 0)))))
                      application))
    (invalid-platform-argument
     (format nil "XDG application directory name must be one path segment, got ~S."
             application)))
  application)

(defun %xdg-application-directory (base application)
  (unless base
    (error 'platform-unavailable
           :operation :xdg-directory
           :reason "Cannot resolve an XDG directory without a user home."))
  (merge-pathnames (concatenate 'string (%xdg-application-name application) "/")
                   base))

(defun xdg-config-directory (application)
  "Return the APPLICATION configuration directory under XDG-CONFIG-HOME."
  (%xdg-application-directory (xdg-config-home) application))

(defun xdg-data-directory (application)
  "Return the APPLICATION data directory under XDG-DATA-HOME."
  (%xdg-application-directory (xdg-data-home) application))

(defun xdg-state-directory (application)
  "Return the APPLICATION state directory under XDG-STATE-HOME."
  (%xdg-application-directory (xdg-state-home) application))

(defun xdg-cache-directory (application)
  "Return the APPLICATION cache directory under XDG-CACHE-HOME."
  (%xdg-application-directory (xdg-cache-home) application))

;;; Per-user application directories (XDG with $HOME/.APPLICATION compatibility fallback)

(defun %application-dot-directory (application)
  (let ((home (%xdg-home-directory)))
    (and home
         (merge-pathnames (concatenate 'string "." (%xdg-application-name application) "/")
                          home))))

(defun %existing-directory-p (pathname)
  (handler-case
      (and pathname (uiop:directory-exists-p pathname))
    (error () nil)))

(defun %user-application-directory (xdg-variable xdg-directory-function application)
  "Resolve one per-user directory with persisted $HOME/.APPLICATION compatibility fallback."
  (let ((legacy (%application-dot-directory application)))
    (cond
      ((%xdg-environment-directory xdg-variable)
       (funcall xdg-directory-function application))
      ((%existing-directory-p legacy) legacy)
      (t (funcall xdg-directory-function application)))))

(defun %user-application-directories (xdg-variable xdg-directory-function application)
  (let* ((preferred (%user-application-directory xdg-variable
                                                 xdg-directory-function application))
         (candidates (remove-duplicates
                      (list preferred
                            (funcall xdg-directory-function application)
                            (%application-dot-directory application))
                      :test #'equal :from-end t))
         (existing (remove-if-not #'%existing-directory-p candidates)))
    (or existing (list preferred))))

(defun user-config-directory (application)
  "Return the preferred per-user configuration directory for APPLICATION.

Uses $XDG_CONFIG_HOME/APPLICATION when XDG_CONFIG_HOME is a valid absolute
path, otherwise an existing legacy $HOME/.APPLICATION directory when present,
otherwise the XDG fallback $HOME/.config/APPLICATION."
  (%user-application-directory "XDG_CONFIG_HOME"
                               #'xdg-config-directory application))

(defun user-config-directories (application)
  "Return candidate per-user configuration directories for APPLICATION.

The preferred directory from USER-CONFIG-DIRECTORY comes first. Existing XDG
and legacy $HOME/.APPLICATION directories are both included so discovery
supports both locations; when neither exists, the preferred path is returned."
  (%user-application-directories "XDG_CONFIG_HOME"
                                 #'xdg-config-directory application))

(defun user-data-directory (application)
  "Return the preferred per-user data directory for APPLICATION.

Uses $XDG_DATA_HOME/APPLICATION when XDG_DATA_HOME is a valid absolute path,
otherwise an existing legacy $HOME/.APPLICATION directory when present,
otherwise the XDG fallback $HOME/.local/share/APPLICATION."
  (%user-application-directory "XDG_DATA_HOME"
                               #'xdg-data-directory application))

(defun user-data-directories (application)
  "Return candidate per-user data directories for APPLICATION.

The preferred directory from USER-DATA-DIRECTORY comes first. Existing XDG and
legacy $HOME/.APPLICATION directories are both included; when neither exists,
the preferred path is returned."
  (%user-application-directories "XDG_DATA_HOME"
                                 #'xdg-data-directory application))

(defun user-state-directory (application)
  "Return the preferred per-user state directory for APPLICATION.

Uses $XDG_STATE_HOME/APPLICATION when XDG_STATE_HOME is a valid absolute path,
otherwise an existing legacy $HOME/.APPLICATION directory when present,
otherwise the XDG fallback $HOME/.local/state/APPLICATION."
  (%user-application-directory "XDG_STATE_HOME"
                               #'xdg-state-directory application))

(defun user-cache-directory (application)
  "Return the preferred per-user cache directory for APPLICATION.

Uses $XDG_CACHE_HOME/APPLICATION when XDG_CACHE_HOME is a valid absolute path,
otherwise an existing legacy $HOME/.APPLICATION directory when present,
otherwise the XDG fallback $HOME/.cache/APPLICATION."
  (%user-application-directory "XDG_CACHE_HOME"
                               #'xdg-cache-directory application))
