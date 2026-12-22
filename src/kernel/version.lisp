(in-package #:ailh.kernel)

(defparameter +ailisp-harness-version+
  (uiop:read-file-line
   (merge-pathnames "VERSION" (asdf:system-source-directory "ailh")))
  "Public AILisp Harness version string shared by runtime, control, and CLI.")

(defparameter +ailisp-harness-release+ "M35"
  "Current documentation milestone/release identifier.")

(defun ailisp-harness-version-string ()
  "Return the human-readable runtime version string."
  (format nil "ailisp-harness ~A (~A)" +ailisp-harness-version+ +ailisp-harness-release+))

(defun ailisp-harness-runtime-info ()
  "Return deterministic runtime implementation metadata for diagnostics."
  (list :implementation :sbcl
        :implementation-version (lisp-implementation-version)
        :version +ailisp-harness-version+
        :release +ailisp-harness-release+))
