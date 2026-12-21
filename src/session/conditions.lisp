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
            :reader session-replayed-condition-message)
   (metadata :initarg :metadata
             :initform nil
             :reader session-replayed-condition-metadata))
  (:report (lambda (condition stream)
             (format stream "[~A] ~A"
                     (session-replayed-condition-type-name condition)
                     (session-replayed-condition-message condition))))
  (:documentation "Reconstructed error associated with a replayed trace step.

Serialized conditions retain their original condition type name and report text;
the original condition object cannot be reconstructed portably."))

(defun make-session-replayed-condition (type-name message &key metadata)
  "Create a SESSION-REPLAYED-CONDITION with TYPE-NAME, MESSAGE, and optional METADATA."
  (unless (and (stringp type-name) (plusp (length type-name)))
    (error 'invalid-session-data
           :reason (format nil "Replayed condition type name must be a non-empty string, got ~S."
                           type-name)))
  (unless (stringp message)
    (error 'invalid-session-data
           :reason (format nil "Replayed condition message must be a string, got ~S."
                           message)))
  (unless (or (null metadata)
              (and (listp metadata) (evenp (length metadata))))
    (error 'invalid-session-data
           :reason (format nil "Replayed condition metadata must be NIL or a property list, got ~S."
                           metadata)))
  (make-instance 'session-replayed-condition
                 :type-name type-name
                 :message message
                 :metadata (copy-list metadata)))

(define-condition invalid-session-mode (session-error)
  ((reason :initarg :reason
           :reader invalid-session-mode-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid session mode: ~A"
                     (invalid-session-mode-reason condition))))
  (:documentation "Signaled when a session handle is opened with an unsupported mode."))

(define-condition session-not-writable (session-error)
  ((session-id :initarg :session-id
               :reader session-not-writable-session-id))
  (:report (lambda (condition stream)
             (format stream "Session ~S is not open for writing."
                     (session-not-writable-session-id condition))))
  (:documentation "Signaled when a mutation is attempted through a read-only handle."))

(define-condition session-handle-closed (session-error)
  ((session-id :initarg :session-id
               :reader session-handle-closed-session-id))
  (:report (lambda (condition stream)
             (format stream "Session handle for ~S is closed."
                     (session-handle-closed-session-id condition))))
  (:documentation "Signaled when an operation is attempted on a closed session handle."))

(define-condition session-write-locked (session-error)
  ((session-id :initarg :session-id
               :reader session-write-locked-session-id))
  (:report (lambda (condition stream)
             (format stream "Session ~S already has an active write handle."
                     (session-write-locked-session-id condition))))
  (:documentation "Signaled when a second writer is opened for the same session."))

(define-condition session-already-exists (session-error)
  ((session-id :initarg :session-id
               :reader session-already-exists-session-id))
  (:report (lambda (condition stream)
             (format stream "Session ~S already exists."
                     (session-already-exists-session-id condition))))
  (:documentation "Signaled when creating or importing over an existing session without overwrite."))

(define-condition unsupported-session-version (session-error)
  ((reason :initarg :reason
           :reader unsupported-session-version-reason))
  (:report (lambda (condition stream)
             (format stream "Unsupported session format version: ~A"
                     (unsupported-session-version-reason condition))))
  (:documentation "Signaled when no adjacent migration path reaches the requested version."))

(define-condition invalid-session-migration (session-error)
  ((reason :initarg :reason
           :reader invalid-session-migration-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid session migration: ~A"
                     (invalid-session-migration-reason condition))))
  (:documentation "Signaled when session data cannot be migrated through adjacent edges."))

(define-condition invalid-session-query (session-error)
  ((reason :initarg :reason
           :reader invalid-session-query-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid session query: ~A"
                     (invalid-session-query-reason condition))))
  (:documentation "Signaled when session query bounds or filters are invalid."))

(define-condition invalid-session-fixture (session-error)
  ((reason :initarg :reason
           :reader invalid-session-fixture-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid session fixture: ~A"
                     (invalid-session-fixture-reason condition))))
  (:documentation "Signaled when a replay fixture is malformed or unsupported."))
