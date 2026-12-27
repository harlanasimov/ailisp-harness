(in-package #:ailh-platform)

(defclass cancellation-token ()
  ((parent :initarg :parent
           :initform nil
           :reader cancellation-token-parent)
   (children :initform '()
             :accessor %cancellation-token-children)
   (callbacks :initform '()
              :accessor %cancellation-token-callbacks)
   (platform :initarg :platform
             :reader %cancellation-token-platform)
   (cancelled-p :initarg :cancelled-p
                :reader %cancellation-token-flagged-p)
   (reason-lock :initarg :reason-lock
                :reader %cancellation-token-reason-lock)
   (reason :initform nil
           :accessor %cancellation-token-reason-slot))
  (:documentation "Thread-safe cooperative cancellation token with parent-child propagation.

Cancellation is monotonic: once cancelled, a token stays cancelled. Cancelling
a parent propagates to all descendants; registered callbacks run once after the
token transitions to cancelled."))

(defun %cancel-token-state (token reason)
  (let ((callbacks '())
        (children '())
        (became-cancelled-p nil))
    (call-with-platform-lock (%cancellation-token-reason-lock token)
      (lambda ()
        (let ((already-p (and (atomic-value (%cancellation-token-flagged-p token)) t)))
          (unless already-p
            (setf (%cancellation-token-reason-slot token)
                  (or reason (%cancellation-token-reason-slot token)
                      "Operation was cancelled."))
            (setf (atomic-value (%cancellation-token-flagged-p token)) t)
            (setf became-cancelled-p t)))
        (setf callbacks (reverse (copy-list (%cancellation-token-callbacks token)))
              (%cancellation-token-callbacks token) '()
              children (copy-list (%cancellation-token-children token)))))
    ;; Children propagate even when this token was already cancelled so late
    ;; registrations cannot remain uncancelled.
    (dolist (child children)
      (cancel-cancellation-token child reason))
    (when became-cancelled-p
      (dolist (callback callbacks)
        (handler-case
            (funcall callback token)
          (error () nil))))
    token))

(defun make-cancellation-token (&key (platform (current-platform)) parent)
  "Create an uncancelled CANCELLATION-TOKEN, optionally linked to PARENT.

When PARENT is supplied the token is registered as a child and inherits
cancellation if PARENT is already cancelled."
  (check-type parent (or null cancellation-token))
  (let* ((token (make-instance 'cancellation-token
                               :platform platform
                               :parent parent
                               :cancelled-p (platform-make-atomic platform :initial-value nil)
                               :reason-lock (platform-make-lock platform :name "cancellation-token")))
         (parent-cancelled-p nil)
         (parent-reason nil))
    (when parent
      (call-with-platform-lock (%cancellation-token-reason-lock parent)
        (lambda ()
          (unless (member token (%cancellation-token-children parent) :test #'eq)
            (setf (%cancellation-token-children parent)
                  (append (%cancellation-token-children parent) (list token))))
          (setf parent-cancelled-p
                (and (atomic-value (%cancellation-token-flagged-p parent)) t))
          (setf parent-reason (%cancellation-token-reason-slot parent)))))
    (when parent-cancelled-p
      (cancel-cancellation-token token parent-reason))
    token))

(defun cancellation-token-cancelled-p (token)
  "Return true when TOKEN has been cancelled."
  (check-type token cancellation-token)
  (and (atomic-value (%cancellation-token-flagged-p token)) t))

(defun cancellation-token-reason (token)
  "Return TOKEN's cancellation reason, or NIL."
  (check-type token cancellation-token)
  (call-with-platform-lock (%cancellation-token-reason-lock token)
    (lambda () (%cancellation-token-reason-slot token))))

(defun cancellation-token-children (token)
  "Return TOKEN's registered child cancellation tokens in creation order."
  (check-type token cancellation-token)
  (call-with-platform-lock (%cancellation-token-reason-lock token)
    (lambda () (copy-list (%cancellation-token-children token)))))

(defun cancellation-token-register-callback (token callback)
  "Register CALLBACK to run once when TOKEN becomes cancelled.

Returns TOKEN. When TOKEN is already cancelled CALLBACK runs immediately.
Callback errors are isolated so cancellation propagation is not interrupted."
  (check-type token cancellation-token)
  (unless (functionp callback)
    (invalid-platform-argument
     (format nil "Cancellation callback must be callable, got ~S." callback)))
  (let ((run-immediately-p nil))
    (call-with-platform-lock (%cancellation-token-reason-lock token)
      (lambda ()
        (if (and (atomic-value (%cancellation-token-flagged-p token)) t)
            (setf run-immediately-p t)
            (setf (%cancellation-token-callbacks token)
                  (append (%cancellation-token-callbacks token) (list callback))))))
    (when run-immediately-p
      (handler-case
          (funcall callback token)
        (error () nil)))
    token))

(defun cancel-cancellation-token (token &optional reason)
  "Cancel TOKEN (and descendants) with optional REASON string and return TOKEN.

The original cancellation reason is preserved on repeated cancellation."
  (check-type token cancellation-token)
  (when (and reason (not (stringp reason)))
    (invalid-platform-argument
     (format nil "Cancellation reason must be a string, got ~S." reason)))
  (%cancel-token-state token reason))

(defun check-cancellation-token (token &optional reason)
  "Signal PLATFORM-CANCELLED when TOKEN is cancelled, otherwise return NIL."
  (check-type token cancellation-token)
  (when (cancellation-token-cancelled-p token)
    (error 'platform-cancelled
           :token token
           :cancellation-reason (or reason
                       (cancellation-token-reason token)
                       "Operation was cancelled.")))
  nil)
