(in-package #:lisp-harness.platform)

(defclass <cancellation-token> ()
  ((cancelled-p :initarg :cancelled-p
                :reader %cancellation-token-flagged-p)
   (reason-lock :initarg :reason-lock
                :reader %cancellation-token-reason-lock)
   (reason :initform nil
           :accessor %cancellation-token-reason-slot))
  (:documentation "Thread-safe cooperative cancellation flag with an optional reason."))

(defun make-cancellation-token (&key (platform (current-platform)))
  "Create an uncancelled <CANCELLATION-TOKEN>."
  (make-instance '<cancellation-token>
                 :cancelled-p (platform-make-atomic platform :initial-value nil)
                 :reason-lock (platform-make-lock platform :name "cancellation-token")))

(defun cancellation-token-cancelled-p (token)
  "Return true when TOKEN has been cancelled."
  (check-type token <cancellation-token>)
  (and (atomic-value (%cancellation-token-flagged-p token)) t))

(defun cancellation-token-reason (token)
  "Return TOKEN's cancellation reason, or NIL."
  (check-type token <cancellation-token>)
  (call-with-platform-lock (%cancellation-token-reason-lock token)
    (lambda () (%cancellation-token-reason-slot token))))

(defun cancel-cancellation-token (token &optional reason)
  "Cancel TOKEN with optional REASON string and return TOKEN."
  (check-type token <cancellation-token>)
  (when (and reason (not (stringp reason)))
    (invalid-platform-argument
     (format nil "Cancellation reason must be a string, got ~S." reason)))
  (call-with-platform-lock (%cancellation-token-reason-lock token)
    (lambda ()
      (setf (%cancellation-token-reason-slot token)
            (or reason (%cancellation-token-reason-slot token)
                "Agent run was cancelled."))
      (setf (atomic-value (%cancellation-token-flagged-p token)) t)))
  token)
