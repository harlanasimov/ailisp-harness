(in-package #:ailh-session)

(defconstant +session-store-context-key+ :ailh-session/store
  "Context key under which a SESSION-STORE is stored.")

(defclass session-store ()
  ()
  (:documentation "Base class for pluggable session stores.

Subclasses implement SESSION-STORE-SAVE, SESSION-STORE-LOAD,
SESSION-STORE-DELETE, and SESSION-STORE-IDS."))

(defgeneric session-store-save (store session)
  (:documentation "Persist SESSION in STORE and return SESSION.

Saving an existing session id replaces the stored snapshot."))

(defgeneric session-store-load (store session-id)
  (:documentation "Load and return the SESSION stored under SESSION-ID.

Signal UNKNOWN-SESSION when SESSION-ID is not present."))

(defgeneric session-store-delete (store session-id)
  (:documentation "Delete SESSION-ID from STORE.

Return true when a stored session was removed, NIL otherwise."))

(defgeneric session-store-ids (store)
  (:documentation "Return a deterministic fresh list of stored session ids."))

(defgeneric session-store-contains-p (store session-id)
  (:documentation "Return true when SESSION-ID exists in STORE."))

(defmethod session-store-contains-p ((store session-store) session-id)
  (handler-case
      (progn
        (session-store-load store session-id)
        t)
    (unknown-session () nil)))

(defun context-session-store (context)
  "Return the session store installed in CONTEXT.

Signal SESSION-STORE-MISSING when none is installed."
  (check-type context context)
  (or (context-get context +session-store-context-key+ nil)
      (error 'session-store-missing)))

(defun install-session-store (context store)
  "Install STORE in CONTEXT and return STORE."
  (check-type context context)
  (check-type store session-store)
  (context-set context +session-store-context-key+ store)
  store)

;;; Backend-backed compatibility stores

(defclass backend-session-store (session-store)
  ((backend :initarg :backend
            :reader %session-store-backend))
  (:documentation "Session snapshot compatibility facade over a SESSION-BACKEND.

Snapshot sessions are imported as event logs and reconstructed through the
shared handle/log projections, so memory and file stores use one persistence
adapter contract and one storage implementation."))

(defun %store-import-session (store session)
  (check-type store backend-session-store)
  (check-type session session)
  (session-backend-import-session (%session-store-backend store) session :overwrite t)
  session)

(defun %store-load-session (store session-id)
  (check-type store backend-session-store)
  (%validate-session-id session-id)
  (let ((backend (%session-store-backend store)))
    (unless (session-backend-exists-p backend session-id)
      (error 'unknown-session :session-id session-id))
    (let ((handle (open-session-handle backend session-id :mode :read :recover nil)))
      (unwind-protect
           (let* ((log (session-handle-log handle))
                  (messages (session-log-model-messages log))
                  (steps (agent-trace-steps (session-log-project-trace log))))
             (make-session :id session-id
                           :metadata (session-handle-metadata handle)
                           :messages messages
                           :steps steps))
        (session-handle-close handle)))))

(defmethod session-store-save ((store backend-session-store) session)
  (check-type store backend-session-store)
  (%store-import-session store session))

(defmethod session-store-load ((store backend-session-store) session-id)
  (check-type store backend-session-store)
  (%store-load-session store session-id))

(defmethod session-store-delete ((store backend-session-store) session-id)
  (check-type store backend-session-store)
  (%validate-session-id session-id)
  (session-backend-delete (%session-store-backend store) session-id))

(defmethod session-store-ids ((store backend-session-store))
  (check-type store backend-session-store)
  (session-backend-ids (%session-store-backend store)))

;;; In-memory store

(defclass memory-session-store (backend-session-store)
  ((order :initform '()
          :accessor %memory-session-store-order))
  (:documentation "In-memory session store preserving insertion order."))

(defun make-memory-session-store (&key sessions)
  "Create a memory store and optionally save SESSIONS in order."
  (check-type sessions list)
  (let ((store (make-instance 'memory-session-store
                              :backend (make-memory-session-backend))))
    (dolist (session sessions store)
      (session-store-save store session))))

(defmethod session-store-save ((store memory-session-store) session)
  (check-type store memory-session-store)
  (check-type session session)
  (let ((id (%validate-session-id (session-id session))))
    (unless (member id (%memory-session-store-order store) :test #'string=)
      (setf (%memory-session-store-order store)
            (append (%memory-session-store-order store) (list id))))
    (%store-import-session store session)))

(defmethod session-store-delete ((store memory-session-store) session-id)
  (check-type store memory-session-store)
  (let ((removed (session-backend-delete (%session-store-backend store) session-id)))
    (when removed
      (setf (%memory-session-store-order store)
            (remove session-id (%memory-session-store-order store)
                    :test #'string=)))
    removed))

(defmethod session-store-ids ((store memory-session-store))
  (check-type store memory-session-store)
  (copy-list (%memory-session-store-order store)))

;;; File store compatibility facade

(defclass file-session-store (backend-session-store)
  ()
  (:documentation "File-backed session store compatibility facade.

New saves use the durable M9 generation/journal format; existing legacy
`<id>.sexp` snapshot files remain readable through FILE-SESSION-BACKEND and are
replaced with generation storage on save."))

(defgeneric file-session-store-directory (store)
  (:documentation "Return the absolute directory backing file session STORE."))

(defun make-file-session-store (&key directory)
  "Create a file session store rooted at the absolute DIRECTORY pathname."
  (make-instance 'file-session-store
                 :backend (make-file-session-backend :directory directory)))

(defmethod file-session-store-directory ((store file-session-store))
  (check-type store file-session-store)
  (file-session-backend-directory (%session-store-backend store)))

;;; Context and agent integration

(defun save-session-with-context (context session)
  "Save SESSION using the session store installed in CONTEXT."
  (session-store-save (context-session-store context) session))

(defun load-session-with-context (context session-id)
  "Load SESSION-ID using the session store installed in CONTEXT."
  (session-store-load (context-session-store context) session-id))

(defun persist-agent-session (store session-id agent &key metadata)
  "Capture AGENT as a session named SESSION-ID and save it in STORE."
  (check-type store session-store)
  (session-store-save store
                      (session-from-agent session-id agent :metadata metadata)))

(defun persist-agent-session-with-context (context session-id agent &key metadata)
  "Capture AGENT and save it using the session store installed in CONTEXT."
  (let ((store (context-session-store context)))
    (persist-agent-session store session-id agent :metadata metadata)))
