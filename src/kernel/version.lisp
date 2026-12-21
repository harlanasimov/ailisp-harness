(in-package #:lisp-harness.kernel)

(defparameter +lisp-harness-version+ "0.1.0"
  "Public Lisp Harness version string shared by runtime, control, and CLI.")

(defparameter +lisp-harness-release+ "M18"
  "Current documentation milestone/release identifier.")

(defun lisp-harness-version-string ()
  "Return the human-readable runtime version string."
  (format nil "lisp-harness ~A (~A)" +lisp-harness-version+ +lisp-harness-release+))

(defun lisp-harness-runtime-info ()
  "Return deterministic runtime implementation metadata for diagnostics."
  (list :implementation :sbcl
        :implementation-version (lisp-implementation-version)
        :version +lisp-harness-version+
        :release +lisp-harness-release+))
