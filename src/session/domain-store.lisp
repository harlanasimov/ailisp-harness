(in-package #:ailh-session)

;;; RFC-0010 Session aggregate replaceable repository

(defclass session-domain-store ()
  ()
  (:documentation "Replaceable Session aggregate repository. Implementations
provide SESSION-DOMAIN-STORE-GET/PUT/DELETE/LIST/EXISTS-P; the session domain
service evaluates lifecycle, authorization, and cross-entity reference rules
over this protocol."))

(defclass memory-session-domain-store (session-domain-store)
  ((sessions :initform (make-hash-table :test #'equal)
             :reader %memory-session-domain-sessions)
   (order :initform nil :accessor %memory-session-domain-order)
   (lock :initform (make-lock :name "session-domain-store")
         :reader %memory-session-domain-lock))
  (:documentation "In-memory Session aggregate repository used by default and in tests."))

(defun %copy-session-entity
    (session &key state participants agent-ids run-ids task-ids workspace-ids
                  history history-ref created-at updated-at closed-at version
                  metadata)
  (make-instance 'session
                 :id (session-id session)
                 :metadata (or metadata (session-metadata session))
                 :messages (session-messages session)
                 :steps (session-steps session)
                 :state (or state (session-state session))
                 :participants (or participants (session-participants session))
                 :agent-ids (or agent-ids (session-agent-ids session))
                 :run-ids (or run-ids (session-run-ids session))
                 :task-ids (or task-ids (session-task-ids session))
                 :workspace-ids (or workspace-ids (session-workspace-ids session))
                 :history-ref (or history-ref (session-history-ref session))
                 :history (or history (session-history session))
                 :created-at (or created-at (session-created-at session))
                 :updated-at (or updated-at (platform-universal-time))
                 :closed-at (or closed-at (session-closed-at session))
                 :version (or version (session-version session))))

(defgeneric session-domain-store-get (store session-id)
  (:documentation "Return the Session aggregate SESSION-ID from STORE, or NIL."))
(defgeneric session-domain-store-put (store session)
  (:documentation "Store SESSION aggregate in STORE and return the stored copy."))
(defgeneric session-domain-store-delete (store session-id)
  (:documentation "Remove SESSION-ID from STORE and return true when removed."))
(defgeneric session-domain-store-list (store)
  (:documentation "Return all Session aggregates in STORE in stable order."))
(defgeneric session-domain-store-exists-p (store session-id)
  (:documentation "Return true when SESSION-ID exists in STORE."))

(defmethod session-domain-store-get ((store memory-session-domain-store) session-id)
  (with-lock ((%memory-session-domain-lock store))
    (multiple-value-bind (session present-p)
        (gethash session-id (%memory-session-domain-sessions store))
      (when present-p
        (%copy-session-entity session)))))

(defmethod session-domain-store-put ((store memory-session-domain-store) session)
  (check-type session session)
  (with-lock ((%memory-session-domain-lock store))
    (let* ((table (%memory-session-domain-sessions store))
           (id (session-id session)))
      (multiple-value-bind (existing present-p) (gethash id table)
        (declare (ignore existing))
        (unless present-p
          (setf (%memory-session-domain-order store)
                (append (%memory-session-domain-order store) (list id)))))
      (setf (gethash id table) (%copy-session-entity session))
      (%copy-session-entity session))))

(defmethod session-domain-store-delete ((store memory-session-domain-store) session-id)
  (with-lock ((%memory-session-domain-lock store))
    (let ((table (%memory-session-domain-sessions store)))
      (multiple-value-bind (existing present-p) (gethash session-id table)
        (declare (ignore existing))
        (when present-p
          (remhash session-id table)
          (setf (%memory-session-domain-order store)
                (remove session-id (%memory-session-domain-order store)
                        :test #'string=)))
        present-p))))

(defmethod session-domain-store-list ((store memory-session-domain-store))
  (with-lock ((%memory-session-domain-lock store))
    (let ((table (%memory-session-domain-sessions store)))
      (loop for id in (%memory-session-domain-order store)
            for session = (gethash id table)
            when session collect (%copy-session-entity session)))))

(defmethod session-domain-store-exists-p ((store memory-session-domain-store) session-id)
  (with-lock ((%memory-session-domain-lock store))
    (not (null (nth-value 1 (gethash session-id
                                     (%memory-session-domain-sessions store)))))))

(defun make-memory-session-domain-store ()
  "Create an empty in-memory Session aggregate store."
  (make-instance 'memory-session-domain-store))

(defun make-session-domain-store (&key (store nil store-supplied-p))
  "Create a replaceable Session aggregate store; defaults to in-memory."
  (if store-supplied-p
      (progn
        (unless (typep store 'session-domain-store)
          (error 'invalid-session-store
                 :reason (format nil "Session domain store must be a SESSION-DOMAIN-STORE, got ~S."
                                 store)))
        store)
      (make-memory-session-domain-store)))
