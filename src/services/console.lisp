(in-package #:ailh-services)

;;; Public console utility helpers for UI and protocol clients

(defparameter +cli-release+ +ailisp-harness-release+
  "Harness release identifier exposed through the application services facade.")

(defun application-service-new-id (prefix)
  "Return a fresh time/random-suffixed identifier prefixed by PREFIX."
  (unless (and (stringp prefix) (plusp (length prefix)))
    (error 'invalid-cli-arguments
           :reason "Identifier prefix must be a non-empty string."))
  (format nil "~A-~D-~D" prefix (platform-universal-time) (random 1000000)))

(defun application-service-sleep (seconds)
  "Sleep SECONDS using the platform abstraction."
  (platform-sleep seconds))

(defun application-service-call-with-interrupt-handler
    (function &key (enabled t) handler)
  "Call FUNCTION with an optional SIGINT HANDLER when ENABLED."
  (if enabled
      (call-with-interrupt-handler :sigint handler function)
      (funcall function)))
