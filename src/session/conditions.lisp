(in-package #:lisp-harness.session)

(define-condition session-error (harness-error)
  ()
  (:documentation "Base condition for session model, store, and serialization errors."))

(define-condition invalid-session-id (session-error)
  ((reason :initarg :reason
           :reader invalid-session-id-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid session id: ~A"
                     (invalid-session-id-reason condition))))
  (:documentation "Signaled when a session id is empty, too long, or unsafe."))

(define-condition invalid-session (session-error)
  ((reason :initarg :reason
           :reader invalid-session-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid session: ~A"
                     (invalid-session-reason condition))))
  (:documentation "Signaled when a session snapshot is malformed."))

(define-condition invalid-session-data (session-error)
  ((reason :initarg :reason
           :reader invalid-session-data-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid session data: ~A"
                     (invalid-session-data-reason condition))))
  (:documentation "Signaled when serialized session content is malformed or unsupported."))

(define-condition invalid-session-store (session-error)
  ((reason :initarg :reason
           :reader invalid-session-store-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid session store: ~A"
                     (invalid-session-store-reason condition))))
  (:documentation "Signaled when a session store is configured with invalid settings."))

(define-condition session-store-missing (session-error)
  ()
  (:report (lambda (condition stream)
             (declare (ignore condition))
             (format stream "No session store is installed in the context.")))
  (:documentation "Signaled when context lookup finds no session store."))

(define-condition unknown-session (session-error)
  ((session-id :initarg :session-id
               :reader unknown-session-id))
  (:report (lambda (condition stream)
             (format stream "No stored session with id ~S."
                     (unknown-session-id condition))))
  (:documentation "Signaled when a session id is not present in a store."))

(define-condition session-persistence-error (session-error)
  ((reason :initarg :reason
           :reader session-persistence-error-reason))
  (:report (lambda (condition stream)
             (format stream "Session persistence error: ~A"
                     (session-persistence-error-reason condition))))
  (:documentation "Signaled when a session store fails to read, write, or inspect storage."))

(define-condition session-replayed-condition (error)
  ((type-name :initarg :type-name
              :reader session-replayed-condition-type-name)
   (message :initarg :message
            :reader session-replayed-condition-message))
  (:report (lambda (condition stream)
             (format stream "[~A] ~A"
                     (session-replayed-condition-type-name condition)
                     (session-replayed-condition-message condition))))
  (:documentation "Reconstructed error associated with a replayed trace step.

Serialized conditions retain their original condition type name and report text;
the original condition object cannot be reconstructed portably."))

(defun make-session-replayed-condition (type-name message)
  "Create a SESSION-REPLAYED-CONDITION with TYPE-NAME and MESSAGE strings."
  (unless (and (stringp type-name) (plusp (length type-name)))
    (error 'invalid-session-data
           :reason (format nil "Replayed condition type name must be a non-empty string, got ~S."
                           type-name)))
  (unless (stringp message)
    (error 'invalid-session-data
           :reason (format nil "Replayed condition message must be a string, got ~S."
                           message)))
  (make-instance 'session-replayed-condition
                 :type-name type-name
                 :message message))
