(in-package #:ailh-memory)

(defparameter +memory-snapshot-repository-id+ "memory:snapshot")

(defclass durable-memory-store (memory-in-memory-store)
  ((repository :initarg :repository :reader %durable-store-repository)
   (snapshot-version :initform 0 :accessor %durable-store-snapshot-version)
   (loading-p :initform nil :accessor %durable-store-loading-p)
   (persisting-p :initform nil :accessor %durable-store-persisting-p))
  (:documentation "State-repository backed memory store persisting RFC-0013 snapshots."))

(defun %durable-store-save (store)
  (when (and (not (%durable-store-loading-p store))
             (not (%durable-store-persisting-p store)))
    (setf (%durable-store-persisting-p store) t)
    (unwind-protect
         (let* ((snapshot (memory-store-snapshot store))
                (version (1+ (%durable-store-snapshot-version store)))
                (entity (make-persistent-record
                         :id +memory-snapshot-repository-id+
                         :version version
                         :kind :memory-snapshot
                         :payload snapshot
                         :created-at (%memory-now)
                         :updated-at (%memory-now)
                         :metadata (list :owner :memory
                                         :snapshot-version 1)))
                (saved (repository-save (%durable-store-repository store)
                                        entity)))
           (setf (%durable-store-snapshot-version store)
                 (or (ailh-persistence:entity-version saved) version)))
      (setf (%durable-store-persisting-p store) nil))))

(defun %decode-memory-snapshot (store snapshot)
  (unless (%plist-p snapshot)
    (error 'memory-validation-failed
           :reason "Persisted memory snapshot payload is malformed."))
  (let ((loading-p (%durable-store-loading-p store)))
    (setf (%durable-store-loading-p store) t)
    (unwind-protect
         (progn
           (clrhash (%store-records store))
           (setf (%store-record-order store) nil)
           (clrhash (%store-scopes store))
           (clrhash (%store-acls store))
           (clrhash (%store-versions store))
           (clrhash (%store-embeddings store))
           (clrhash (%store-entities store))
           (clrhash (%store-relations store))
           (dolist (scope-plist (getf snapshot :scopes))
             (memory-store-scope-put store (memory-scope-from-plist scope-plist)))
           (dolist (record-plist (getf snapshot :records))
             (memory-store-put store (memory-record-from-plist record-plist)))
           (dolist (acl-plist (getf snapshot :acls))
             (memory-store-acl-add store (memory-acl-from-plist acl-plist)))
           (dolist (version-entry (getf snapshot :versions))
             (let ((version-plist (getf version-entry :version)))
               (when version-plist
                 (memory-store-version-put
                  store (memory-version-from-plist version-plist)))))
           (dolist (embedding-plist (getf snapshot :embeddings))
             (memory-store-embedding-put
              store (embedding-reference-from-plist embedding-plist)))
           (dolist (entity-plist (getf snapshot :entities))
             (memory-store-entity-put
              store (knowledge-entity-from-plist entity-plist)))
           (dolist (relation-plist (getf snapshot :relations))
             (memory-store-relation-put
              store (knowledge-relation-from-plist relation-plist)))
           store)
      (setf (%durable-store-loading-p store) loading-p))))

(defun make-durable-memory-store (&key repository)
  "Create a memory store backed by persistent state REPOSITORY."
  (unless (typep repository 'state-repository)
    (error 'memory-validation-failed
           :reason "Durable memory store requires a STATE-REPOSITORY."))
  (let ((store (make-instance 'durable-memory-store :repository repository)))
    (let ((entity (repository-get repository +memory-snapshot-repository-id+)))
      (when entity
        (setf (%durable-store-snapshot-version store)
              (or (ailh-persistence:entity-version entity) 1))
        (%decode-memory-snapshot store (persistent-record-payload entity))))
    store))

(defun make-memory-store (&key repository)
  "Create a memory store; use a durable repository-backed store when REPOSITORY is supplied."
  (if repository
      (make-durable-memory-store :repository repository)
      (make-memory-in-memory-store)))

(defmethod memory-store-put :after ((store durable-memory-store) record)
  (declare (ignore record))
  (%durable-store-save store))

(defmethod memory-store-delete :after ((store durable-memory-store) memory-id)
  (declare (ignore memory-id))
  (%durable-store-save store))

(defmethod memory-store-clear :after ((store durable-memory-store))
  (%durable-store-save store))

(defmethod memory-store-scope-put :after ((store durable-memory-store) scope)
  (declare (ignore scope))
  (%durable-store-save store))

(defmethod memory-store-scope-delete :after ((store durable-memory-store) scope-id)
  (declare (ignore scope-id))
  (%durable-store-save store))

(defmethod memory-store-acl-add :after ((store durable-memory-store) acl)
  (declare (ignore acl))
  (%durable-store-save store))

(defmethod memory-store-acl-remove :after ((store durable-memory-store) acl-id)
  (declare (ignore acl-id))
  (%durable-store-save store))

(defmethod memory-store-version-put :after ((store durable-memory-store) version)
  (declare (ignore version))
  (%durable-store-save store))

(defmethod memory-store-version-delete-list :after ((store durable-memory-store) memory-id)
  (declare (ignore memory-id))
  (%durable-store-save store))

(defmethod memory-store-embedding-put :after ((store durable-memory-store) reference)
  (declare (ignore reference))
  (%durable-store-save store))

(defmethod memory-store-embedding-delete :after ((store durable-memory-store)
                                                  memory-id &key embedding-id)
  (declare (ignore memory-id embedding-id))
  (%durable-store-save store))

(defmethod memory-store-entity-put :after ((store durable-memory-store) entity)
  (declare (ignore entity))
  (%durable-store-save store))

(defmethod memory-store-entity-delete :after ((store durable-memory-store) entity-id)
  (declare (ignore entity-id))
  (%durable-store-save store))

(defmethod memory-store-relation-put :after ((store durable-memory-store) relation)
  (declare (ignore relation))
  (%durable-store-save store))

(defmethod memory-store-relation-delete :after ((store durable-memory-store)
                                                 relation-id)
  (declare (ignore relation-id))
  (%durable-store-save store))

(defun memory-snapshot-record (store)
  "Return a persistent record snapshot for STORE (or its current snapshot)."
  (if (typep store 'durable-memory-store)
      (repository-get (%durable-store-repository store)
                      +memory-snapshot-repository-id+)
      (make-persistent-record :id +memory-snapshot-repository-id+
                              :kind :memory-snapshot
                              :version 1
                              :payload (memory-store-snapshot store)
                              :metadata (list :owner :memory))))

(defun memory-snapshot-payload (snapshot)
  "Return the safe snapshot payload from a persistent snapshot record or plist."
  (if (typep snapshot 'ailh-persistence:persistent-record)
      (persistent-record-payload snapshot)
      snapshot))
