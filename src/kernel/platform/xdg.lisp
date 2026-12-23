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
