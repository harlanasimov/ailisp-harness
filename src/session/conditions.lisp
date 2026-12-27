(in-package #:ailh-session)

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

(define-condition invalid-session-plugin-composition (session-error)
  ((reason :initarg :reason
           :reader invalid-session-plugin-composition-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid session plugin composition: ~A"
                     (invalid-session-plugin-composition-reason condition))))
  (:documentation "Signaled when recorded session plugin composition metadata is malformed or unsupported."))

(define-condition session-plugin-composition-incompatible (session-error)
  ((reason :initarg :reason
           :reader session-plugin-composition-incompatible-reason)
   (recorded :initarg :recorded
             :reader session-plugin-composition-incompatible-recorded)
   (current :initarg :current
            :reader session-plugin-composition-incompatible-current)
   (mismatches :initarg :mismatches
               :reader session-plugin-composition-incompatible-mismatches))
  (:report (lambda (condition stream)
             (format stream "Session plugin composition is incompatible: ~A"
                     (session-plugin-composition-incompatible-reason condition))))
  (:documentation "Signaled when replay, fork, or import cannot validate a session's recorded plugin composition against the current composition."))

(define-condition invalid-session-transition (session-error)
  ((session-id :initarg :session-id
               :reader invalid-session-transition-session-id)
   (from :initarg :from :reader invalid-session-transition-from)
   (to :initarg :to :reader invalid-session-transition-to)
   (reason :initarg :reason :initform nil
           :reader invalid-session-transition-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid session transition for ~S: ~S -> ~S~@[ (~A)~]."
                     (invalid-session-transition-session-id condition)
                     (invalid-session-transition-from condition)
                     (invalid-session-transition-to condition)
                     (invalid-session-transition-reason condition))))
  (:documentation "Signaled when a Session lifecycle transition or closed-session mutation is rejected."))

(define-condition session-access-denied (session-error)
  ((session-id :initarg :session-id
               :reader session-access-denied-session-id)
   (action :initarg :action :reader session-access-denied-action)
   (reason :initarg :reason :reader session-access-denied-reason))
  (:report (lambda (condition stream)
             (format stream "Session ~S access denied for ~S: ~A"
                     (session-access-denied-session-id condition)
                     (session-access-denied-action condition)
                     (session-access-denied-reason condition))))
  (:documentation "Signaled when authorization or governance policy denies a Session operation."))
