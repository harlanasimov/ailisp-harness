(in-package #:ailh.kernel)

(defparameter +ailisp-harness-version+ "0.1.0"
  "Public AILisp Harness version string shared by runtime, control, and CLI.")

(defparameter +ailisp-harness-release+ "M25"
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
