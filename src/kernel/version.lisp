(in-package #:ailh-kernel)

(defparameter +ailisp-harness-version+
  (uiop:read-file-line
   (merge-pathnames "VERSION" (asdf:system-source-directory "ailh")))
  "Public AILisp Harness version string shared by runtime, control, and CLI.")

(defun %ailisp-harness-commit-id ()
  "Return the build-time Git commit ID or \"unknown\" when unavailable."
  (let* ((raw (environment-variable "AILISP_HARNESS_GIT_COMMIT"))
         (trimmed (and raw
                       (string-trim '(#\Space #\Tab #\Newline #\Return) raw))))
    (if (and trimmed (plusp (length trimmed)))
        trimmed
        "unknown")))

(defparameter +ailisp-harness-commit+ (%ailisp-harness-commit-id)
  "Build-time Git commit ID injected by the harness build scripts.")

(defun ailisp-harness-version-string ()
  "Return the human-readable runtime version string."
  (format nil "ailisp-harness ~A (commit ~A)"
          +ailisp-harness-version+ +ailisp-harness-commit+))

(defun ailisp-harness-runtime-info ()
  "Return deterministic runtime implementation metadata for diagnostics."
  (list :implementation :sbcl
        :implementation-version (lisp-implementation-version)
        :version +ailisp-harness-version+
        :commit +ailisp-harness-commit+))
