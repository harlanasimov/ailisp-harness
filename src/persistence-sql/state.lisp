(in-package #:ailh-persistence-sql)

;;; SQL state repository

(defclass sql-state-repository (sql-store state-repository)
  ((collection :initarg :collection
               :initform "default"
               :reader sql-state-repository-collection))
  (:documentation "SQL-backed versioned state repository with optimistic concurrency."))

(defun make-sql-state-repository (backend &key (collection "default"))
  "Create a SQL state repository over BACKEND in COLLECTION."
  (check-type backend sql-backend)
  (unless (%non-empty-string-p collection)
    (%sql-error "SQL state repository collection must be a non-empty string."))
  (make-instance 'sql-state-repository :backend backend :collection collection))

(defun %entity-to-sql (entity)
  (cond
    ((typep entity 'persistent-record)
     (values :persistent-record
             (persistent-record-kind entity)
             (persistent-record-payload entity)))
    ((typep entity 'persistent-entity)
     (values :persistent-entity nil nil))
    (t (%sql-error "Value must be a PERSISTENT-ENTITY, got ~S." (type-of entity)))))

(defun %entity-from-sql (id version entity-type kind created-at updated-at metadata payload)
  (case entity-type
    (:persistent-record
     (make-persistent-record
      :id id :version version :kind kind :payload payload
      :created-at created-at :updated-at updated-at :metadata metadata))
    (:persistent-entity
     (make-persistent-entity
      :id id :version version
      :created-at created-at :updated-at updated-at :metadata metadata))
    (otherwise
     (%sql-error "Unsupported persisted entity type ~S." entity-type))))

(defun %entity-row->entity (row)
  (destructuring-bind (id version entity-type kind created-at updated-at metadata payload) row
    (%entity-from-sql (%sql-decode-value id)
                      (%sql-int version)
                      (%sql-decode-value entity-type)
                      (%sql-decode-value kind)
                      (%sql-real created-at)
                      (%sql-real updated-at)
                      (%sql-decode-value metadata)
                      (%sql-decode-value payload))))

(defun %entity-filter-value (entity key)
  (cond
    ((typep entity 'persistent-record)
     (case key
       (:kind (persistent-record-kind entity))
       (:status (let ((payload (persistent-record-payload entity)))
                  (and (%proper-plist-p payload) (getf payload :status))))
       (otherwise
        (let ((payload (persistent-record-payload entity)))
          (or (and (%proper-plist-p payload) (getf payload key))
              (and (%proper-plist-p (entity-metadata entity))
                   (getf (entity-metadata entity) key)))))))
    (t (and (%proper-plist-p (entity-metadata entity))
            (getf (entity-metadata entity) key)))))

(defun %entity-matches-filters-p (entity filters)
  (or (null filters)
      (loop for (key expected) on filters by #'cddr
            always (equal expected (%entity-filter-value entity key)))))

(defmethod repository-get ((repository sql-state-repository) id)
  (let ((backend (sql-store-backend repository)))
    (with-sql-lock (backend)
      (let ((row (first (%raw-query
                         backend
                         "SELECT id, version, entity_type, kind, created_at, updated_at, metadata, payload FROM ailh_state_entities WHERE collection = ? AND id = ?"
                         (list (sql-state-repository-collection repository)
                               (%sql-encode-value id))))))
        (when row
          (%entity-row->entity row))))))

(defmethod repository-save ((repository sql-state-repository) entity &key expected-version)
  (check-type entity persistent-entity)
  (let ((backend (sql-store-backend repository)))
    (call-with-sql-transaction
     backend
     (lambda ()
       (multiple-value-bind (entity-type record-kind payload) (%entity-to-sql entity)
         (let* ((id (entity-id entity))
                (encoded-id (%sql-encode-value id))
                (collection (sql-state-repository-collection repository))
                (existing (first (%raw-query
                                  backend
                                  "SELECT version, created_at FROM ailh_state_entities WHERE collection = ? AND id = ?"
                                  (list collection encoded-id))))
                (now (persistence-now)))
           (if existing
               (let* ((actual (%sql-int (first existing)))
                      (created-at (or (entity-created-at entity)
                                      (%sql-real (second existing))))
                      (new-version (1+ actual)))
                 (when (and expected-version (not (eql expected-version actual)))
                   (error 'aggregate-version-mismatch
                          :id id :expected expected-version :actual actual
                          :reason "Aggregate version does not match expected-version."))
                 (setf (entity-version entity) new-version
                       (entity-created-at entity) created-at
                       (entity-updated-at entity) now)
                 (let ((changed
                         (%raw-execute
                          backend
                          "UPDATE ailh_state_entities SET version = ?, entity_type = ?, kind = ?, created_at = ?, updated_at = ?, metadata = ?, payload = ? WHERE collection = ? AND id = ? AND version = ?"
                          (list new-version
                                (%sql-encode-value entity-type)
                                (%sql-encode-value record-kind)
                                created-at now
                                (%sql-encode-value (entity-metadata entity))
                                (%sql-encode-value payload)
                                collection encoded-id actual))))
                   (when (zerop changed)
                     (error 'aggregate-version-mismatch
                            :id id :expected actual :actual actual
                            :reason "Concurrent update changed the aggregate version."))
                   entity))
               (progn
                 (when (and expected-version (not (eql expected-version 1)))
                   (error 'aggregate-version-mismatch
                          :id id :expected expected-version :actual 0
                          :reason "Entity does not exist at the expected version."))
                 (let ((created-at (or (entity-created-at entity) now)))
                   (setf (entity-version entity) 1
                         (entity-created-at entity) created-at
                         (entity-updated-at entity) now)
                   (handler-case
                       (progn
                         (%raw-execute
                          backend
                          "INSERT INTO ailh_state_entities (collection, id, version, entity_type, kind, created_at, updated_at, metadata, payload) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)"
                          (list collection encoded-id 1
                                (%sql-encode-value entity-type)
                                (%sql-encode-value record-kind)
                                created-at now
                                (%sql-encode-value (entity-metadata entity))
                                (%sql-encode-value payload)))
                         entity)
                     (sql-persistence-error (condition)
                       (if (repository-exists-p repository id)
                           (error 'aggregate-version-mismatch
                                  :id id :expected expected-version :actual 1
                                  :reason "Entity was created concurrently.")
                           (error condition)))))))))))))

(defmethod repository-delete ((repository sql-state-repository) id &key expected-version)
  (let ((backend (sql-store-backend repository)))
    (call-with-sql-transaction
     backend
     (lambda ()
       (let* ((collection (sql-state-repository-collection repository))
              (encoded-id (%sql-encode-value id))
              (existing (first (%raw-query
                                backend
                                "SELECT version FROM ailh_state_entities WHERE collection = ? AND id = ?"
                                (list collection encoded-id)))))
         (when existing
           (let ((actual (%sql-int (first existing))))
             (when (and expected-version (not (eql expected-version actual)))
               (error 'aggregate-version-mismatch
                      :id id :expected expected-version :actual actual
                      :reason "Aggregate version does not match expected-version."))
             (not (zerop (%raw-execute
                          backend
                          "DELETE FROM ailh_state_entities WHERE collection = ? AND id = ? AND version = ?"
                          (list collection encoded-id actual)))))))))))

(defmethod repository-list ((repository sql-state-repository)
                            &key filters limit offset)
  (let ((backend (sql-store-backend repository)))
    (with-sql-lock (backend)
      (let* ((rows (%raw-query
                    backend
                    "SELECT id, version, entity_type, kind, created_at, updated_at, metadata, payload FROM ailh_state_entities WHERE collection = ? ORDER BY id"
                    (list (sql-state-repository-collection repository))))
             (entities (remove-if-not
                        (lambda (entity)
                          (%entity-matches-filters-p entity filters))
                        (mapcar #'%entity-row->entity rows)))
             (start (or offset 0))
             (after (if (>= start (length entities))
                        nil
                        (nthcdr start entities))))
        (if limit
            (subseq after 0 (min limit (length after)))
            after)))))

(defmethod repository-exists-p ((repository sql-state-repository) id)
  (let ((backend (sql-store-backend repository)))
    (with-sql-lock (backend)
      (not (null (%raw-query
                  backend
                  "SELECT 1 FROM ailh_state_entities WHERE collection = ? AND id = ? LIMIT 1"
                  (list (sql-state-repository-collection repository)
                        (%sql-encode-value id))))))))

(defmethod call-with-transaction ((repository sql-state-repository)
                                  function &key isolation-level)
  (call-with-sql-transaction (sql-store-backend repository)
                             function :isolation-level isolation-level))

;;; SQL runtime lease store

(defclass sql-runtime-lease-store (sql-store runtime-lease-store)
  ()
  (:documentation "SQL-backed runtime epoch lease store with fencing."))

(defun make-sql-runtime-lease-store (backend)
  "Create a SQL runtime lease store over BACKEND."
  (check-type backend sql-backend)
  (make-instance 'sql-runtime-lease-store :backend backend))

(defun %lease-row->lease (row)
  (destructuring-bind (runtime-id owner epoch acquired-at heartbeat-at expires-at status) row
    (make-instance 'runtime-lease
                   :runtime-id (%sql-decode-value runtime-id)
                   :owner (%sql-decode-value owner)
                   :epoch (%sql-int epoch)
                   :acquired-at (%sql-real acquired-at)
                   :heartbeat-at (%sql-real heartbeat-at)
                   :expires-at (%sql-real expires-at)
                   :status (%sql-decode-value status))))

(defun %sql-query-lease-row (backend runtime-id)
  (first (%raw-query
          backend
          "SELECT runtime_id, owner, epoch, acquired_at, heartbeat_at, expires_at, status FROM ailh_runtime_leases WHERE runtime_id = ?"
          (list (%sql-encode-value runtime-id)))))

(defun %sql-save-lease (backend lease existing-p)
  (if existing-p
      (%raw-execute
       backend
       "UPDATE ailh_runtime_leases SET owner = ?, epoch = ?, acquired_at = ?, heartbeat_at = ?, expires_at = ?, status = ? WHERE runtime_id = ?"
       (list (%sql-encode-value (runtime-lease-owner lease))
             (runtime-lease-epoch lease)
             (runtime-lease-acquired-at lease)
             (runtime-lease-heartbeat-at lease)
             (runtime-lease-expires-at lease)
             (%sql-encode-value (runtime-lease-status lease))
             (%sql-encode-value (runtime-lease-runtime-id lease))))
      (%raw-execute
       backend
       "INSERT INTO ailh_runtime_leases (runtime_id, owner, epoch, acquired_at, heartbeat_at, expires_at, status) VALUES (?, ?, ?, ?, ?, ?, ?)"
       (list (%sql-encode-value (runtime-lease-runtime-id lease))
             (%sql-encode-value (runtime-lease-owner lease))
             (runtime-lease-epoch lease)
             (runtime-lease-acquired-at lease)
             (runtime-lease-heartbeat-at lease)
             (runtime-lease-expires-at lease)
             (%sql-encode-value (runtime-lease-status lease))))))

(defun %sql-lease-seconds (lease-seconds ttl)
  (let ((seconds (cond
                   ((and lease-seconds ttl)
                    (unless (= lease-seconds ttl)
                      (error 'invalid-persistence-config
                             :reason "LEASE-SECONDS and TTL must agree when both are supplied."))
                    ttl)
                   (ttl ttl)
                   (lease-seconds lease-seconds)
                   (t 30))))
    (unless (and (realp seconds) (plusp seconds))
      (error 'invalid-persistence-config
             :reason (format nil "Lease seconds must be a positive real, got ~S." seconds)))
    seconds))

(defun %sql-parse-acquire-options (runtime-id options)
  (let ((epoch nil)
        (owner runtime-id)
        (lease-seconds nil)
        (ttl nil)
        (now (persistence-now))
        (remaining options))
    (when (and remaining (not (keywordp (first remaining))))
      (setf epoch (pop remaining)))
    (loop while remaining
          for key = (pop remaining)
          do (unless (keywordp key)
               (error 'invalid-persistence-config
                      :reason (format nil "Invalid runtime lease option ~S." key)))
             (unless remaining
               (error 'invalid-persistence-config
                      :reason (format nil "Runtime lease option ~S requires a value." key)))
             (let ((value (pop remaining)))
               (case key
                 (:owner (setf owner value))
                 (:epoch (setf epoch value))
                 (:lease-seconds (setf lease-seconds value))
                 (:ttl (setf ttl value))
                 (:now (setf now value))
                 (otherwise
                  (error 'invalid-persistence-config
                         :reason (format nil "Unknown runtime lease option ~S." key))))))
    (values owner epoch lease-seconds ttl now)))

(defmethod current-runtime-lease ((store sql-runtime-lease-store) runtime-id)
  (let ((backend (sql-store-backend store)))
    (with-sql-lock (backend)
      (let ((row (%sql-query-lease-row backend runtime-id)))
        (when row (%lease-row->lease row))))))

(defmethod acquire-runtime-lease ((store sql-runtime-lease-store) runtime-id &rest options)
  (let ((backend (sql-store-backend store)))
    (call-with-sql-transaction
     backend
     (lambda ()
       (multiple-value-bind (owner epoch lease-seconds ttl now)
           (%sql-parse-acquire-options runtime-id options)
           (unless (%non-empty-string-p runtime-id)
             (error 'invalid-persistence-config
                    :reason "Runtime id must be a non-empty id."))
           (unless (%non-empty-string-p owner)
             (error 'invalid-persistence-config
                    :reason "Runtime lease owner must be a non-empty id."))
           (let* ((seconds (%sql-lease-seconds lease-seconds ttl))
                  (existing-row (%sql-query-lease-row backend runtime-id))
                  (existing (and existing-row (%lease-row->lease existing-row)))
                  (expired-p (and existing
                                  (eq (runtime-lease-status existing) :active)
                                  (>= now (runtime-lease-expires-at existing)))))
             (when (and existing
                        (eq (runtime-lease-status existing) :active)
                        (not expired-p))
               (error 'runtime-lease-conflict
                      :runtime-id runtime-id
                      :reason "An unexpired active runtime lease already exists."))
             (when (and existing expired-p)
               (setf (runtime-lease-status existing) :expired)
               (%sql-save-lease backend existing t))
             (let* ((next-epoch (if existing (1+ (runtime-lease-epoch existing)) 1)))
               (when (and epoch (not (eql epoch next-epoch)))
                 (error 'runtime-lease-conflict
                        :runtime-id runtime-id
                        :reason (format nil "Requested epoch ~S does not match next epoch ~D."
                                        epoch next-epoch)))
               (let ((lease (make-instance 'runtime-lease
                                           :runtime-id runtime-id
                                           :owner owner
                                           :epoch next-epoch
                                           :acquired-at now
                                           :heartbeat-at now
                                           :expires-at (+ now seconds)
                                           :status :active)))
                 (%sql-save-lease backend lease (not (null existing)))
                 lease))))))))

(defmethod renew-runtime-lease ((store sql-runtime-lease-store) runtime-id epoch
                                &key lease-seconds ttl (now (persistence-now)))
  (let ((backend (sql-store-backend store)))
    (call-with-sql-transaction
     backend
     (lambda ()
       (let ((seconds (%sql-lease-seconds lease-seconds ttl))
             (lease (let ((row (%sql-query-lease-row backend runtime-id)))
                      (when row (%lease-row->lease row)))))
         (unless (and lease
                      (eq (runtime-lease-status lease) :active)
                      (= (runtime-lease-epoch lease) epoch)
                      (< now (runtime-lease-expires-at lease)))
           (when (and lease (eq (runtime-lease-status lease) :active)
                      (>= now (runtime-lease-expires-at lease)))
             (setf (runtime-lease-status lease) :expired)
             (%sql-save-lease backend lease t))
           (error 'runtime-lease-lost
                  :runtime-id runtime-id
                  :reason "Lease is expired, released, or epoch mismatch."))
         (let ((renewed (make-instance 'runtime-lease
                                       :runtime-id (runtime-lease-runtime-id lease)
                                       :owner (runtime-lease-owner lease)
                                       :epoch (runtime-lease-epoch lease)
                                       :acquired-at (runtime-lease-acquired-at lease)
                                       :heartbeat-at now
                                       :expires-at (+ now seconds)
                                       :status (runtime-lease-status lease))))
           (%sql-save-lease backend renewed t)
           renewed))))))

(defmethod release-runtime-lease ((store sql-runtime-lease-store) runtime-id epoch
                                  &key (now (persistence-now)))
  (let ((backend (sql-store-backend store)))
    (call-with-sql-transaction
     backend
     (lambda ()
       (let ((row (%sql-query-lease-row backend runtime-id))
             (lease nil))
         (when row (setf lease (%lease-row->lease row)))
         (unless (and lease
                      (eq (runtime-lease-status lease) :active)
                      (= (runtime-lease-epoch lease) epoch)
                      (< now (runtime-lease-expires-at lease)))
           (error 'runtime-lease-lost
                  :runtime-id runtime-id
                  :reason "Cannot release an expired, released, or superseded lease."))
         (let ((released (make-instance 'runtime-lease
                                        :runtime-id (runtime-lease-runtime-id lease)
                                        :owner (runtime-lease-owner lease)
                                        :epoch (runtime-lease-epoch lease)
                                        :acquired-at (runtime-lease-acquired-at lease)
                                        :heartbeat-at (runtime-lease-heartbeat-at lease)
                                        :expires-at (runtime-lease-expires-at lease)
                                        :status :released)))
           (%sql-save-lease backend released t)
           released))))))

(defmethod runtime-lease-valid-p ((store sql-runtime-lease-store) runtime-id epoch
                                  &key (now (persistence-now)))
  (let ((backend (sql-store-backend store)))
    (with-sql-lock (backend)
      (let ((row (%sql-query-lease-row backend runtime-id)))
        (when row
          (let ((lease (%lease-row->lease row)))
            (and (eq (runtime-lease-status lease) :active)
                 (= (runtime-lease-epoch lease) epoch)
                 (< now (runtime-lease-expires-at lease)))))))))
