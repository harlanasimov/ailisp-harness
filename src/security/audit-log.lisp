(in-package #:ailh-security)

;;; Append-only security audit log over AILH-PERSISTENCE state repositories

(defparameter +security-audit-log-genesis-hash+
  "0000000000000000"
  "Previous-hash sentinel for the first append-only audit log entry.")

(defclass security-audit-log ()
  ((repository :initarg :repository
               :reader security-audit-log-repository)
   (persistence-service :initarg :persistence-service
                        :initform nil
                        :reader %security-audit-log-persistence-service)
   (lock :initform (make-lock :name "security-audit-log")
         :reader %security-audit-log-lock))
  (:documentation "Append-only, hash-chained security audit record log.

Records are appended with a monotonically increasing sequence number and
previous-record hash through an AILH-PERSISTENCE STATE-REPOSITORY. The API has
no update/delete/clear operation; returned values are detached copies. No
database driver is imported and cloud/remote providers stay replaceable."))

(defun make-security-audit-log (&key repository persistence-service
                                     (repository-key :default))
  "Create a SECURITY-AUDIT-LOG over REPOSITORY, PERSISTENCE-SERVICE, or a fresh
memory state repository."
  (when (and repository (not (typep repository 'state-repository)))
    (%security-invalid 'invalid-security-pipeline
                       "Audit log repository must be a STATE-REPOSITORY."))
  (when (and persistence-service
             (not (typep persistence-service 'persistence-service)))
    (%security-invalid 'invalid-security-pipeline
                       "Audit log persistence-service must be a PERSISTENCE-SERVICE."))
  (let ((effective-repository
          (or repository
              (and persistence-service
                   (persistence-service-state-repository
                    persistence-service repository-key))
              (make-memory-state-repository))))
    (make-instance 'security-audit-log
                   :repository effective-repository
                   :persistence-service persistence-service)))

(defun %security-audit-log-entry-id (sequence)
  (format nil "security-audit:~16,'0D" sequence))

(defun %security-audit-log-record-data (record)
  (cond
    ((typep record 'security-audit-record)
     (security-audit-record-data record))
    ((and (%security-proper-list-p record)
          (evenp (length record))
          (loop for (key nil) on record by #'cddr always (keywordp key)))
     (%security-redact-value record))
    (t
     (%security-invalid
      'invalid-security-pipeline
      (format nil "Audit record must be a SECURITY-AUDIT-RECORD or plist, got ~S."
              record)))))

(defun %security-audit-log-entries-internal (log)
  (let ((entries
          (mapcar #'persistent-record-payload
                  (repository-list (security-audit-log-repository log)
                                   :filters (list :kind :security-audit-record)))))
    (sort entries #'< :key (lambda (entry) (or (getf entry :sequence) 0)))))

(defun security-audit-log-append (log record)
  "Append RECORD to LOG and return its detached hash-chained entry plist.

Entries contain :SEQUENCE, :PREVIOUS-HASH, :RECORD-HASH, and :RECORD (a safe
redacted audit data plist). Existing entries are never modified."
  (check-type log security-audit-log)
  (let ((data (%security-audit-log-record-data record)))
    (with-lock ((%security-audit-log-lock log))
      (let* ((entries (%security-audit-log-entries-internal log))
             (sequence (1+ (length entries)))
             (previous-hash (if entries
                                (getf (car (last entries)) :record-hash)
                                +security-audit-log-genesis-hash+))
             (content (list :sequence sequence
                            :previous-hash previous-hash
                            :record data))
             (record-hash (persistence-digest content))
             (entry (append content (list :record-hash record-hash)))
             (persistent
               (make-persistent-record
                :id (%security-audit-log-entry-id sequence)
                :kind :security-audit-record
                :payload entry
                :metadata (list :owner :security
                                :record-kind :security-audit-record
                                :sequence sequence))))
        (when (repository-exists-p (security-audit-log-repository log)
                                   (%security-audit-log-entry-id sequence))
          (error 'security-error
                 :reason (format nil "Append-only security audit entry ~D already exists."
                                 sequence)))
        (repository-save (security-audit-log-repository log)
                         persistent :expected-version 1)
        (copy-tree entry)))))

(defun security-audit-log-entries (log)
  "Return detached hash-chained entries from LOG in sequence order."
  (check-type log security-audit-log)
  (with-lock ((%security-audit-log-lock log))
    (copy-tree (%security-audit-log-entries-internal log))))

(defun security-audit-log-records (log)
  "Return detached redacted audit record data plists from LOG in sequence order."
  (mapcar (lambda (entry) (getf entry :record))
          (security-audit-log-entries log)))

(defun security-audit-log-length (log)
  "Return the number of appended entries in LOG."
  (check-type log security-audit-log)
  (with-lock ((%security-audit-log-lock log))
    (length (repository-list (security-audit-log-repository log)
                             :filters (list :kind :security-audit-record)))))

(defun security-audit-log-head-hash (log)
  "Return LOG's latest record hash, or the genesis hash when empty."
  (check-type log security-audit-log)
  (with-lock ((%security-audit-log-lock log))
    (let ((entries (%security-audit-log-entries-internal log)))
      (if entries
          (getf (car (last entries)) :record-hash)
          +security-audit-log-genesis-hash+))))

(defun security-audit-log-verify (log)
  "Verify LOG's sequence continuity and hash chain.

Returns a plist with :OK, :LENGTH, :HEAD-HASH, and :ISSUES."
  (check-type log security-audit-log)
  (let ((entries (security-audit-log-entries log))
        (expected-sequence 1)
        (previous-hash +security-audit-log-genesis-hash+)
        (issues '()))
    (dolist (entry entries)
      (let* ((sequence (getf entry :sequence))
             (record (getf entry :record))
             (record-hash (getf entry :record-hash))
             (expected-hash (persistence-digest
                             (list :sequence sequence
                                   :previous-hash previous-hash
                                   :record record))))
        (unless (eql sequence expected-sequence)
          (setf issues (append issues
                               (list (list :issue :sequence-gap
                                           :expected expected-sequence
                                           :actual sequence)))))
        (unless (equal previous-hash (getf entry :previous-hash))
          (setf issues (append issues
                               (list (list :issue :previous-hash-mismatch
                                           :sequence sequence)))))
        (unless (equal record-hash expected-hash)
          (setf issues (append issues
                               (list (list :issue :record-hash-mismatch
                                           :sequence sequence)))))
        (setf previous-hash (or record-hash previous-hash)
              expected-sequence (1+ (or sequence expected-sequence)))))
    (list :ok (null issues)
          :length (length entries)
          :head-hash previous-hash
          :issues issues)))

(defun security-audit-log-sink (log)
  "Return a callable security-decision-pipeline audit sink backed by LOG."
  (check-type log security-audit-log)
  (lambda (record)
    (security-audit-log-append log record)))
