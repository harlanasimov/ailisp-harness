(in-package #:ailh-persistence)

;;; Persistent entities

(defclass persistent-entity ()
  ((id :initarg :id
       :reader entity-id)
   (version :initarg :version
            :initform 1
            :accessor entity-version)
   (created-at :initarg :created-at
               :initform nil
               :accessor entity-created-at)
   (updated-at :initarg :updated-at
               :initform nil
               :accessor entity-updated-at)
   (metadata :initarg :metadata
             :initform nil
             :accessor entity-metadata))
  (:documentation "Base class for versioned persistent entities with stable ids."))

(defmethod initialize-instance :after ((entity persistent-entity) &key)
  (unless (%valid-id-p (entity-id entity))
    (%invalid-entity "Persistent entity id must be a non-empty string, keyword, or symbol."))
  (unless (and (integerp (entity-version entity)) (plusp (entity-version entity)))
    (%invalid-entity (format nil "Persistent entity version must be a positive integer, got ~S."
                             (entity-version entity))))
  (dolist (accessor (list #'entity-created-at #'entity-updated-at))
    (let ((value (funcall accessor entity)))
      (unless (or (null value) (realp value))
        (%invalid-entity "Persistent entity timestamps must be NIL or reals."))))
  (unless (or (null (entity-metadata entity)) (%proper-plist-p (entity-metadata entity)))
    (%invalid-entity "Persistent entity metadata must be NIL or a property list."))
  (setf (slot-value entity 'metadata) (copy-tree (entity-metadata entity))))

(defun make-persistent-entity (&key id (version 1) created-at updated-at metadata)
  "Create a validated PERSISTENT-ENTITY."
  (make-instance 'persistent-entity
                 :id id :version version
                 :created-at created-at :updated-at updated-at
                 :metadata metadata))

(defclass persistent-record (persistent-entity)
  ((kind :initarg :kind
         :initform :record
         :reader persistent-record-kind)
   (payload :initarg :payload
            :initform nil
            :accessor persistent-record-payload))
  (:documentation "Generic persistent entity carrying a kind keyword and safe payload datum.

This is the portable entity shape used by the file state repository; domain
records may subclass PERSISTENT-ENTITY in memory repositories."))

(defmethod initialize-instance :after ((record persistent-record) &key)
  (unless (and (persistent-record-kind record)
               (symbolp (persistent-record-kind record)))
    (%invalid-entity "Persistent record kind must be a non-nil symbol."))
  (unless (or (null (persistent-record-payload record))
              (listp (persistent-record-payload record)))
    (%invalid-entity "Persistent record payload must be NIL or a list."))
  (setf (slot-value record 'payload) (copy-tree (persistent-record-payload record))))

(defun make-persistent-record (&key id (version 1) (kind :record) payload
                                    created-at updated-at metadata)
  "Create a validated PERSISTENT-RECORD."
  (make-instance 'persistent-record
                 :id id :version version :kind kind :payload payload
                 :created-at created-at :updated-at updated-at
                 :metadata metadata))

;;; State repository interface

(defclass state-repository ()
  ()
  (:documentation "Repository for versioned state entities with optimistic concurrency."))

(defgeneric repository-get (repository id)
  (:documentation "Return the entity stored under ID in REPOSITORY, or NIL."))

(defgeneric repository-save (repository entity &key expected-version)
  (:documentation "Persist ENTITY in REPOSITORY and return the stored entity.

When EXPECTED-VERSION is non-NIL it must equal the current stored version or
AGGREGATE-VERSION-MISMATCH is signaled."))

(defgeneric repository-delete (repository id &key expected-version)
  (:documentation "Delete ID from REPOSITORY and return true when removed."))

(defgeneric repository-list (repository &key filters limit offset)
  (:documentation "Return stored entities in deterministic order with optional filters/bounds."))

(defgeneric repository-exists-p (repository id)
  (:documentation "Return true when ID exists in REPOSITORY."))

(defmethod repository-exists-p ((repository state-repository) id)
  (not (null (repository-get repository id))))

(defgeneric persist-state (repository entity &key expected-version)
  (:documentation "Persist ENTITY in REPOSITORY with optimistic concurrency and return it."))

(defmethod persist-state ((repository state-repository) entity &key expected-version)
  (repository-save repository entity :expected-version expected-version))

(defparameter +incomplete-execution-statuses+
  '(:created :queued :assigned :running :waiting :paused :recovering :incomplete
    :blocked :interrupted)
  "Statuses that indicate an execution may still require recovery handling.

These values are only a filter for recovery candidate queries; deciding
whether to resume, retry, reconcile, cancel, or abort belongs to RFC-0028.")

(defgeneric find-incomplete-executions (store &key owner kind statuses limit)
  (:documentation "Return incomplete execution records stored in STORE.

This is a recovery candidate query: it filters stored records by unfinished
status (and optionally OWNER/KIND) without making any recovery decision."))

(defmethod find-incomplete-executions ((repository state-repository)
                                       &key owner kind
                                         (statuses +incomplete-execution-statuses+)
                                         limit)
  (let ((results '()))
    (dolist (entity (repository-list repository))
      (let* ((record-p (typep entity 'persistent-record))
             (record-kind (and record-p (persistent-record-kind entity)))
             (payload (and record-p (persistent-record-payload entity)))
             (payload-plist-p (and record-p (%proper-plist-p payload)))
             (status (and payload-plist-p (getf payload :status)))
             (owner-value (or (getf (entity-metadata entity) :owner)
                              (and payload-plist-p (getf payload :owner))
                              (and payload-plist-p (getf payload :runtime-id)))))
        (when (and (or (null kind) (eq kind record-kind))
                   (or (null statuses) (member status statuses :test #'eq))
                   (or (null owner) (equal owner owner-value)))
          (setf results (append results (list entity))))))
    (if limit
        (subseq results 0 (min limit (length results)))
        results)))

(defgeneric call-with-transaction (database function &key isolation-level)
  (:documentation "Execute FUNCTION inside a transaction/lock boundary for DATABASE."))

(defun %entity-filter-value (entity key)
  (cond
    ((typep entity 'persistent-record)
     (case key
       (:kind (persistent-record-kind entity))
       (:status (let ((payload (persistent-record-payload entity)))
                  (and (listp payload) (getf payload :status))))
       (otherwise (or (getf (persistent-record-payload entity) key)
                      (getf (entity-metadata entity) key)))))
    (t (or (getf (entity-metadata entity) key)
           (getf (entity-metadata entity) key)))))

(defun %entity-matches-filters-p (entity filters)
  (or (null filters)
      (loop for (key expected) on filters by #'cddr
            always (equal expected (%entity-filter-value entity key)))))

(defun %bounded-entities (entities limit offset)
  (let* ((start (or offset 0))
         (after (if (>= start (length entities))
                    nil
                    (nthcdr start entities))))
    (if limit
        (subseq after 0 (min limit (length after)))
        after)))

(defclass memory-state-repository (state-repository)
  ((entities :initform (make-hash-table :test #'equal)
             :reader %state-repository-entities)
   (order :initform '()
          :accessor %state-repository-order)
   (lock :initform (%thread-lock "memory-state-repository")
         :reader %state-repository-lock))
  (:documentation "Thread-safe optimistic-concurrency in-memory state repository."))

(defun make-memory-state-repository (&key entities)
  "Create an in-memory state repository, optionally populated from ENTITIES."
  (check-type entities list)
  (let ((repository (make-instance 'memory-state-repository)))
    (dolist (entity entities repository)
      (repository-save repository entity))))

(defun %check-expected-version (id expected actual)
  (when (and expected (not (eql expected actual)))
    (error 'aggregate-version-mismatch
           :id id :expected expected :actual actual
           :reason "Aggregate version does not match expected-version.")))

(defmethod repository-get ((repository memory-state-repository) id)
  (check-type repository memory-state-repository)
  (with-lock ((%state-repository-lock repository))
    (values (gethash id (%state-repository-entities repository)))))

(defmethod repository-save ((repository memory-state-repository) entity &key expected-version)
  (check-type repository memory-state-repository)
  (check-type entity persistent-entity)
  (with-lock ((%state-repository-lock repository))
    (let* ((id (entity-id entity))
           (existing (gethash id (%state-repository-entities repository)))
           (now (persistence-now)))
      (if existing
          (progn
            (%check-expected-version id expected-version (entity-version existing))
            (setf (entity-version entity) (1+ (entity-version existing))
                  (entity-updated-at entity) now))
          (progn
            (when (and expected-version (not (eql expected-version 1)))
              (error 'aggregate-version-mismatch
                     :id id :expected expected-version :actual 0
                     :reason "Entity does not exist at the expected version."))
            (setf (slot-value entity 'created-at)
                  (or (entity-created-at entity) now)
                  (entity-updated-at entity) now)))
      (unless (nth-value 1 (gethash id (%state-repository-entities repository)))
        (setf (%state-repository-order repository)
              (append (%state-repository-order repository) (list id))))
      (setf (gethash id (%state-repository-entities repository)) entity)
      entity)))

(defmethod repository-delete ((repository memory-state-repository) id &key expected-version)
  (check-type repository memory-state-repository)
  (with-lock ((%state-repository-lock repository))
    (let ((existing (gethash id (%state-repository-entities repository))))
      (when existing
        (%check-expected-version id expected-version (entity-version existing))
        (remhash id (%state-repository-entities repository))
        (setf (%state-repository-order repository)
              (remove id (%state-repository-order repository) :test #'equal))
        t))))

(defmethod repository-list ((repository memory-state-repository)
                             &key filters limit offset)
  (check-type repository memory-state-repository)
  (with-lock ((%state-repository-lock repository))
    (let ((entities
            (loop for id in (%state-repository-order repository)
                  for entity = (gethash id (%state-repository-entities repository))
                  when (and entity (%entity-matches-filters-p entity filters))
                    collect entity)))
      (%bounded-entities entities limit offset))))

(defmethod repository-exists-p ((repository memory-state-repository) id)
  (with-lock ((%state-repository-lock repository))
    (nth-value 1 (gethash id (%state-repository-entities repository)))))

(defmethod call-with-transaction ((repository memory-state-repository)
                                  function &key isolation-level)
  (declare (ignore isolation-level))
  (with-lock ((%state-repository-lock repository))
    (funcall function)))

;;; Portable file state repository for persistent records

(defun %entity-to-data (entity)
  (cond
    ((typep entity 'persistent-record)
     (list :type :persistent-record
           :id (entity-id entity)
           :version (entity-version entity)
           :created-at (entity-created-at entity)
           :updated-at (entity-updated-at entity)
           :metadata (copy-tree (entity-metadata entity))
           :kind (persistent-record-kind entity)
           :payload (copy-tree (persistent-record-payload entity))))
    ((typep entity 'persistent-entity)
     (list :type :persistent-entity
           :id (entity-id entity)
           :version (entity-version entity)
           :created-at (entity-created-at entity)
           :updated-at (entity-updated-at entity)
           :metadata (copy-tree (entity-metadata entity))))
    (t (%invalid-entity "Value must be a PERSISTENT-ENTITY."))))

(defun %data-to-entity (data)
  (unless (%proper-plist-p data)
    (error 'persistence-error :reason "Stored entity data must be a property list."))
  (case (getf data :type)
    (:persistent-record
     (make-persistent-record
      :id (getf data :id)
      :version (getf data :version 1)
      :created-at (getf data :created-at)
      :updated-at (getf data :updated-at)
      :metadata (getf data :metadata)
      :kind (getf data :kind :record)
      :payload (getf data :payload)))
    (:persistent-entity
     (make-persistent-entity
      :id (getf data :id)
      :version (getf data :version 1)
      :created-at (getf data :created-at)
      :updated-at (getf data :updated-at)
      :metadata (getf data :metadata)))
    (otherwise
     (error 'persistence-error
            :reason (format nil "Unsupported stored entity type ~S." (getf data :type))))))

(defclass file-state-repository (state-repository)
  ((directory :initarg :directory
              :reader file-state-repository-directory)
   (lock :initform (%thread-lock "file-state-repository")
         :reader %file-state-repository-lock))
  (:documentation "File-backed state repository for portable persistent records across restarts."))

(defun make-file-state-repository (&key directory)
  "Create a file-backed state repository rooted at absolute DIRECTORY."
  (make-instance 'file-state-repository
                 :directory (%canonical-directory directory "File state repository directory")))

(defmethod initialize-instance :after ((repository file-state-repository) &key)
  (setf (slot-value repository 'directory)
        (%canonical-directory (file-state-repository-directory repository)
                              "File state repository directory")))

(defun %file-repository-path (repository id)
  (%digest-file-pathname (file-state-repository-directory repository) id))

(defmethod repository-get ((repository file-state-repository) id)
  (with-lock ((%file-state-repository-lock repository))
    (let ((path (%file-repository-path repository id)))
      (when (probe-file path)
        (let ((entity (%data-to-entity (%read-sexp-file path))))
          (unless (equal (entity-id entity) id)
            (error 'persistence-error :reason "Stored entity id does not match its file."))
          entity)))))

(defmethod repository-save ((repository file-state-repository) entity &key expected-version)
  (check-type entity persistent-entity)
  (with-lock ((%file-state-repository-lock repository))
    (let* ((id (entity-id entity))
           (path (%file-repository-path repository id))
           (existing (when (probe-file path)
                       (%data-to-entity (%read-sexp-file path))))
           (now (persistence-now)))
      (if existing
          (progn
            (%check-expected-version id expected-version (entity-version existing))
            (setf (entity-version entity) (1+ (entity-version existing))
                  (entity-updated-at entity) now))
          (progn
            (when (and expected-version (not (eql expected-version 1)))
              (error 'aggregate-version-mismatch
                     :id id :expected expected-version :actual 0))
            (setf (slot-value entity 'created-at)
                  (or (entity-created-at entity) now)
                  (entity-updated-at entity) now)))
      (%atomic-write-sexp path (%entity-to-data entity))
      entity)))

(defmethod repository-delete ((repository file-state-repository) id &key expected-version)
  (with-lock ((%file-state-repository-lock repository))
    (let ((path (%file-repository-path repository id)))
      (when (probe-file path)
        (let ((existing (%data-to-entity (%read-sexp-file path))))
          (%check-expected-version id expected-version (entity-version existing))
          (delete-file path)
          t)))))

(defmethod repository-list ((repository file-state-repository)
                             &key filters limit offset)
  (with-lock ((%file-state-repository-lock repository))
    (let ((entities
            (loop for path in (%sexp-files (file-state-repository-directory repository))
                  for entity = (%data-to-entity (%read-sexp-file path))
                  when (%entity-matches-filters-p entity filters)
                    collect entity)))
      (setf entities (sort entities #'string<
                           :key (lambda (entity) (princ-to-string (entity-id entity)))))
      (%bounded-entities entities limit offset))))

(defmethod repository-exists-p ((repository file-state-repository) id)
  (with-lock ((%file-state-repository-lock repository))
    (not (null (probe-file (%file-repository-path repository id))))))

(defmethod call-with-transaction ((repository file-state-repository)
                                  function &key isolation-level)
  (declare (ignore isolation-level))
  (with-lock ((%file-state-repository-lock repository))
    (funcall function)))

;;; Runtime leases

(defparameter +runtime-lease-statuses+ '(:active :released :expired))

(defclass runtime-lease ()
  ((runtime-id :initarg :runtime-id
               :reader runtime-lease-runtime-id)
   (owner :initarg :owner
          :reader runtime-lease-owner)
   (epoch :initarg :epoch
          :reader runtime-lease-epoch)
   (acquired-at :initarg :acquired-at
                :reader runtime-lease-acquired-at)
   (heartbeat-at :initarg :heartbeat-at
                 :reader runtime-lease-heartbeat-at)
   (expires-at :initarg :expires-at
               :accessor runtime-lease-expires-at)
   (status :initarg :status
           :initform :active
           :accessor runtime-lease-status))
  (:documentation "Runtime lease with epoch fencing token and expiry/heartbeat times."))

(defmethod initialize-instance :after ((lease runtime-lease) &key)
  (unless (%valid-id-p (runtime-lease-runtime-id lease))
    (%invalid-config "Runtime lease runtime id must be a non-empty id."))
  (unless (%valid-id-p (runtime-lease-owner lease))
    (%invalid-config "Runtime lease owner must be a non-empty id."))
  (unless (and (integerp (runtime-lease-epoch lease))
               (plusp (runtime-lease-epoch lease)))
    (%invalid-config "Runtime lease epoch must be a positive integer."))
  (dolist (accessor (list #'runtime-lease-acquired-at
                          #'runtime-lease-heartbeat-at
                          #'runtime-lease-expires-at))
    (unless (realp (funcall accessor lease))
      (%invalid-config "Runtime lease timestamps must be reals.")))
  (unless (member (runtime-lease-status lease) +runtime-lease-statuses+ :test #'eq)
    (%invalid-config "Runtime lease status is invalid.")))

(defgeneric current-runtime-lease (store runtime-id)
  (:documentation "Return the latest runtime lease record for RUNTIME-ID, or NIL."))

(defgeneric acquire-runtime-lease (store runtime-id &rest options)
  (:documentation "Acquire a new runtime epoch lease.

EPOCH may be supplied as the first positional argument after RUNTIME-ID or as
the :EPOCH keyword. The next epoch is derived from the stored lease; when EPOCH
is provided it must equal that next epoch. Other options are :OWNER,
:LEASE-SECONDS, :TTL (alias for :LEASE-SECONDS), and :NOW. Signals
RUNTIME-LEASE-CONFLICT when an unexpired active lease exists or the requested
epoch does not match."))

(defgeneric renew-runtime-lease (store runtime-id epoch &key lease-seconds ttl now)
  (:documentation "Heartbeat an active lease epoch; signal RUNTIME-LEASE-LOST on expiry/epoch mismatch."))

(defgeneric release-runtime-lease (store runtime-id epoch &key now)
  (:documentation "Release an active lease epoch and return the lease; signal RUNTIME-LEASE-LOST on invalid epoch."))

(defgeneric runtime-lease-valid-p (store runtime-id epoch &key now)
  (:documentation "Return true when EPOCH is the active unexpired lease for RUNTIME-ID."))

(defclass runtime-lease-store ()
  ()
  (:documentation "Store protocol for runtime epoch leases."))

(defclass memory-runtime-lease-store (runtime-lease-store)
  ((leases :initform (make-hash-table :test #'equal)
           :reader %runtime-lease-table)
   (lock :initform (%thread-lock "runtime-lease-store")
         :reader %runtime-lease-lock))
  (:documentation "Thread-safe in-memory runtime lease store."))

(defun make-memory-runtime-lease-store (&key leases)
  "Create an in-memory lease store, optionally seeded from LEASES."
  (let ((store (make-instance 'memory-runtime-lease-store)))
    (dolist (lease leases store)
      (setf (gethash (runtime-lease-runtime-id lease) (%runtime-lease-table store)) lease))))

(defmethod current-runtime-lease ((store memory-runtime-lease-store) runtime-id)
  (with-lock ((%runtime-lease-lock store))
    (values (gethash runtime-id (%runtime-lease-table store)))))

(defun %parse-lease-acquire-options (runtime-id options)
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
               (%invalid-config (format nil "Invalid runtime lease option ~S." key)))
             (unless remaining
               (%invalid-config (format nil "Runtime lease option ~S requires a value." key)))
             (let ((value (pop remaining)))
               (case key
                 (:owner (setf owner value))
                 (:epoch (setf epoch value))
                 (:lease-seconds (setf lease-seconds value))
                 (:ttl (setf ttl value))
                 (:now (setf now value))
                 (otherwise
                  (%invalid-config (format nil "Unknown runtime lease option ~S." key))))))
    (values owner epoch lease-seconds ttl now)))

(defun %validate-lease-seconds (value)
  (unless (and (realp value) (plusp value))
    (%invalid-config (format nil "Lease seconds must be a positive real, got ~S." value)))
  value)

(defun %normalized-lease-seconds (lease-seconds ttl)
  (let ((seconds (cond
                   ((and lease-seconds ttl)
                    (unless (= lease-seconds ttl)
                      (%invalid-config "LEASE-SECONDS and TTL must agree when both are supplied."))
                    ttl)
                   (ttl ttl)
                   (lease-seconds lease-seconds)
                   (t 30))))
    (%validate-lease-seconds seconds)))

(defun %check-requested-runtime-epoch (runtime-id requested next)
  (when (and requested (not (eql requested next)))
    (error 'runtime-lease-conflict
           :runtime-id runtime-id
           :reason (format nil "Requested epoch ~S does not match next epoch ~D."
                           requested next)))
  next)

(defmethod acquire-runtime-lease ((store memory-runtime-lease-store) runtime-id
                                 &rest options)
  (unless (%valid-id-p runtime-id)
    (%invalid-config "Runtime id must be a non-empty id."))
  (multiple-value-bind (owner epoch lease-seconds ttl now)
      (%parse-lease-acquire-options runtime-id options)
    (unless (%valid-id-p owner)
      (%invalid-config "Runtime lease owner must be a non-empty id."))
    (let ((seconds (%normalized-lease-seconds lease-seconds ttl)))
    (with-lock ((%runtime-lease-lock store))
      (let* ((existing (gethash runtime-id (%runtime-lease-table store)))
             (expired-p (and existing
                             (eq (runtime-lease-status existing) :active)
                             (>= now (runtime-lease-expires-at existing)))))
        (when (and existing
                   (eq (runtime-lease-status existing) :active)
                   (not expired-p))
          (error 'runtime-lease-conflict
                 :runtime-id runtime-id
                 :reason "An unexpired active runtime lease already exists."))
        (when expired-p
          (setf (runtime-lease-status existing) :expired))
        (let* ((next-epoch (if existing (1+ (runtime-lease-epoch existing)) 1))
               (assigned-epoch (%check-requested-runtime-epoch runtime-id epoch next-epoch))
               (lease
                 (make-instance 'runtime-lease
                                :runtime-id runtime-id
                                :owner owner
                                :epoch assigned-epoch
                                :acquired-at now
                                :heartbeat-at now
                                :expires-at (+ now seconds)
                                :status :active)))
          (setf (gethash runtime-id (%runtime-lease-table store)) lease)
          lease))))))

(defmethod renew-runtime-lease ((store memory-runtime-lease-store) runtime-id epoch
                                &key lease-seconds ttl (now (persistence-now)))
  (let ((seconds (%normalized-lease-seconds lease-seconds ttl)))
    (with-lock ((%runtime-lease-lock store))
      (let ((lease (gethash runtime-id (%runtime-lease-table store))))
        (unless (and lease
                     (eq (runtime-lease-status lease) :active)
                     (= (runtime-lease-epoch lease) epoch)
                     (< now (runtime-lease-expires-at lease)))
          (when (and lease (eq (runtime-lease-status lease) :active)
                     (>= now (runtime-lease-expires-at lease)))
            (setf (runtime-lease-status lease) :expired))
          (error 'runtime-lease-lost
                 :runtime-id runtime-id
                 :reason "Lease is expired, released, or epoch mismatch."))
        (setf (slot-value lease 'heartbeat-at) now
              (runtime-lease-expires-at lease) (+ now seconds))
        lease))))

(defmethod release-runtime-lease ((store memory-runtime-lease-store) runtime-id epoch
                                  &key (now (persistence-now)))
  (with-lock ((%runtime-lease-lock store))
    (let ((lease (gethash runtime-id (%runtime-lease-table store))))
      (unless (and lease
                   (eq (runtime-lease-status lease) :active)
                   (= (runtime-lease-epoch lease) epoch)
                   (< now (runtime-lease-expires-at lease)))
        (error 'runtime-lease-lost
               :runtime-id runtime-id
               :reason "Cannot release an expired, released, or superseded lease."))
      (setf (runtime-lease-status lease) :released)
      lease)))

(defmethod runtime-lease-valid-p ((store memory-runtime-lease-store) runtime-id epoch
                                  &key (now (persistence-now)))
  (with-lock ((%runtime-lease-lock store))
    (let ((lease (gethash runtime-id (%runtime-lease-table store))))
      (and lease
           (eq (runtime-lease-status lease) :active)
           (= (runtime-lease-epoch lease) epoch)
           (< now (runtime-lease-expires-at lease))))))


;;; File-backed runtime lease store

(defun %runtime-lease-to-data (lease)
  (list :type :runtime-lease
        :runtime-id (runtime-lease-runtime-id lease)
        :owner (runtime-lease-owner lease)
        :epoch (runtime-lease-epoch lease)
        :acquired-at (runtime-lease-acquired-at lease)
        :heartbeat-at (runtime-lease-heartbeat-at lease)
        :expires-at (runtime-lease-expires-at lease)
        :status (runtime-lease-status lease)))

(defun %runtime-lease-from-data (data)
  (unless (and (%proper-plist-p data) (eq (getf data :type) :runtime-lease))
    (%persistent-error 'invalid-persistence-config
                       "Stored runtime lease data is invalid."))
  (make-instance 'runtime-lease
                 :runtime-id (getf data :runtime-id)
                 :owner (getf data :owner)
                 :epoch (getf data :epoch)
                 :acquired-at (getf data :acquired-at)
                 :heartbeat-at (getf data :heartbeat-at)
                 :expires-at (getf data :expires-at)
                 :status (getf data :status :active)))

(defclass file-runtime-lease-store (runtime-lease-store)
  ((directory :initarg :directory
              :reader file-runtime-lease-store-directory)
   (lock :initform (%thread-lock "file-runtime-lease-store")
         :reader %file-runtime-lease-lock))
  (:documentation "File-backed runtime epoch lease store using portable S-expressions."))

(defun make-file-runtime-lease-store (&key directory leases)
  "Create a file-backed lease store rooted at absolute DIRECTORY, optionally seeded from LEASES."
  (let ((store (make-instance
                'file-runtime-lease-store
                :directory (%canonical-directory directory
                                               "File runtime lease store directory"))))
    (dolist (lease leases store)
      (%file-runtime-lease-save store lease))))

(defun %runtime-lease-file-path (store runtime-id)
  (%digest-file-pathname (file-runtime-lease-store-directory store)
                                 (list :runtime-lease runtime-id)))

(defun %file-runtime-lease-load (store runtime-id)
  (let ((path (%runtime-lease-file-path store runtime-id)))
    (when (probe-file path)
      (let ((lease (%runtime-lease-from-data (%read-sexp-file path))))
        (unless (equal (runtime-lease-runtime-id lease) runtime-id)
          (%persistent-error 'invalid-persistence-config
                             "Stored runtime lease runtime-id mismatch."))
        lease))))

(defun %file-runtime-lease-save (store lease)
  (%atomic-write-sexp (%runtime-lease-file-path store
                                                (runtime-lease-runtime-id lease))
                      (%runtime-lease-to-data lease))
  lease)

(defmethod current-runtime-lease ((store file-runtime-lease-store) runtime-id)
  (with-lock ((%file-runtime-lease-lock store))
    (values (%file-runtime-lease-load store runtime-id))))

(defmethod acquire-runtime-lease ((store file-runtime-lease-store) runtime-id
                                 &rest options)
  (unless (%valid-id-p runtime-id)
    (%invalid-config "Runtime id must be a non-empty id."))
  (multiple-value-bind (owner epoch lease-seconds ttl now)
      (%parse-lease-acquire-options runtime-id options)
    (unless (%valid-id-p owner)
      (%invalid-config "Runtime lease owner must be a non-empty id."))
    (let ((seconds (%normalized-lease-seconds lease-seconds ttl)))
    (with-lock ((%file-runtime-lease-lock store))
      (let* ((existing (%file-runtime-lease-load store runtime-id))
             (expired-p (and existing
                             (eq (runtime-lease-status existing) :active)
                             (>= now (runtime-lease-expires-at existing)))))
        (when (and existing
                   (eq (runtime-lease-status existing) :active)
                   (not expired-p))
          (error 'runtime-lease-conflict
                 :runtime-id runtime-id
                 :reason "An unexpired active runtime lease already exists."))
        (when expired-p
          (setf (runtime-lease-status existing) :expired))
        (let* ((next-epoch (if existing (1+ (runtime-lease-epoch existing)) 1))
               (assigned-epoch (%check-requested-runtime-epoch runtime-id epoch next-epoch))
               (lease
                 (make-instance 'runtime-lease
                                :runtime-id runtime-id
                                :owner owner
                                :epoch assigned-epoch
                                :acquired-at now
                                :heartbeat-at now
                                :expires-at (+ now seconds)
                                :status :active)))
          (%file-runtime-lease-save store lease)))))))

(defmethod renew-runtime-lease ((store file-runtime-lease-store) runtime-id epoch
                                &key lease-seconds ttl (now (persistence-now)))
  (let ((seconds (%normalized-lease-seconds lease-seconds ttl)))
    (with-lock ((%file-runtime-lease-lock store))
      (let ((lease (%file-runtime-lease-load store runtime-id)))
        (unless (and lease
                     (eq (runtime-lease-status lease) :active)
                     (= (runtime-lease-epoch lease) epoch)
                     (< now (runtime-lease-expires-at lease)))
          (when (and lease (eq (runtime-lease-status lease) :active)
                     (>= now (runtime-lease-expires-at lease)))
            (setf (runtime-lease-status lease) :expired)
            (%file-runtime-lease-save store lease))
          (error 'runtime-lease-lost
                 :runtime-id runtime-id
                 :reason "Lease is expired, released, or epoch mismatch."))
        (setf (slot-value lease 'heartbeat-at) now
              (runtime-lease-expires-at lease) (+ now seconds))
        (%file-runtime-lease-save store lease)))))

(defmethod release-runtime-lease ((store file-runtime-lease-store) runtime-id epoch
                                  &key (now (persistence-now)))
  (with-lock ((%file-runtime-lease-lock store))
    (let ((lease (%file-runtime-lease-load store runtime-id)))
      (unless (and lease
                   (eq (runtime-lease-status lease) :active)
                   (= (runtime-lease-epoch lease) epoch)
                   (< now (runtime-lease-expires-at lease)))
        (error 'runtime-lease-lost
               :runtime-id runtime-id
               :reason "Cannot release an expired, released, or superseded lease."))
      (setf (runtime-lease-status lease) :released)
      (%file-runtime-lease-save store lease))))

(defmethod runtime-lease-valid-p ((store file-runtime-lease-store) runtime-id epoch
                                  &key (now (persistence-now)))
  (with-lock ((%file-runtime-lease-lock store))
    (let ((lease (%file-runtime-lease-load store runtime-id)))
      (and lease
           (eq (runtime-lease-status lease) :active)
           (= (runtime-lease-epoch lease) epoch)
           (< now (runtime-lease-expires-at lease))))))
