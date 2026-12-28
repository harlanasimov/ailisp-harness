(in-package #:ailh-recovery)

;;; Semantic checkpoint operations (RFC-0028) over RFC-0015 storage primitives

(defgeneric create-checkpoint (store run &key reason)
  (:documentation "Create a semantic checkpoint for RUN using STORE's payload/metadata primitives."))

(defgeneric load-checkpoint (store checkpoint-id)
  (:documentation "Load checkpoint CHECKPOINT-ID metadata or signal CHECKPOINT-INVALID."))

(defgeneric latest-checkpoint (store run-id)
  (:documentation "Return the latest active checkpoint for RUN-ID, or NIL."))

(defgeneric validate-checkpoint (store checkpoint)
  (:documentation "Validate checkpoint integrity/version fields and return CHECKPOINT or signal a checkpoint condition."))

(defgeneric restore-checkpoint (store run checkpoint)
  (:documentation "Validate CHECKPOINT and return its restorable payload/context plist."))

(defgeneric invalidate-checkpoint (store checkpoint-id reason)
  (:documentation "Invalidate a checkpoint by id and return the updated metadata."))

(defgeneric checkpoint-store-list (store &key run-id)
  (:documentation "Return checkpoint metadata, optionally filtered by RUN-ID, in deterministic order."))

(defun %run-plist-get (run key &optional default)
  (cond
    ((%proper-plist-p run) (getf run key default))
    ((typep run 'persistent-record)
     (getf (persistent-record-payload run) key default))
    ((typep run 'persistent-entity)
     (getf (entity-metadata run) key default))
    (t default)))

(defun %run-id-from-value (run)
  (cond
    ((%valid-id-p run) run)
    ((%proper-plist-p run) (or (getf run :run-id) (getf run :id)))
    ((typep run 'persistent-entity) (entity-id run))
    (t nil)))

(defun %make-checkpoint-from-run (store run reason &key (checkpoints :compute))
  (let* ((run-id (%run-id-from-value run))
         (existing (if (eq checkpoints :compute)
                       (list-checkpoint-metadata store run-id)
                       checkpoints))
         (next-sequence (1+ (reduce #'max existing
                                    :key #'checkpoint-sequence-no
                                    :initial-value 0)))
         (payload (%run-plist-get run :payload
                                  (if (%proper-plist-p run)
                                      (let ((copy (copy-list run)))
                                        (remf copy :run-id)
                                        (remf copy :payload)
                                        copy)
                                      nil)))
         (hash (persistence-digest payload))
         (now (persistence-now)))
    (unless run-id
      (%recovery-error "Checkpoint run must identify a run-id."))
    (make-agent-checkpoint
     :id (format nil "checkpoint-~A-~D" run-id next-sequence)
     :run-id run-id
     :owner-type (or (%run-plist-get run :owner-type) :agent-run)
     :sequence-no next-sequence
     :event-position (%run-plist-get run :event-position 0)
     :aggregate-version (%run-plist-get run :aggregate-version 1)
     :definition-snapshot-id (%run-plist-get run :definition-snapshot-id)
     :runtime-version (or (%run-plist-get run :runtime-version) "1.0")
     :schema-version (or (%run-plist-get run :schema-version)
                         +checkpoint-schema-version+)
     :payload-reference (or (%run-plist-get run :payload-reference)
                            (format nil "checkpoint://~A/~D" run-id next-sequence))
     :payload-hash hash
     :payload payload
     :reason reason
     :created-at now)))

(defmethod create-checkpoint ((store checkpoint-store) run &key reason)
  (let ((checkpoint (%make-checkpoint-from-run store run reason)))
    (unless (string= (store-checkpoint-payload store
                                               (checkpoint-id checkpoint)
                                               (checkpoint-payload checkpoint))
                     (checkpoint-payload-hash checkpoint))
      (error 'checkpoint-invalid
             :reason "Computed checkpoint payload hash does not match stored digest."))
    (store-checkpoint-metadata store checkpoint)))

(defmethod load-checkpoint ((store checkpoint-store) checkpoint-id)
  (load-checkpoint-metadata store checkpoint-id))

(defmethod checkpoint-store-list ((store checkpoint-store) &key run-id)
  (list-checkpoint-metadata store run-id))

(defmethod latest-checkpoint ((store checkpoint-store) run-id)
  (let ((items (remove-if-not (lambda (checkpoint)
                                (eq (checkpoint-status checkpoint) :active))
                              (list-checkpoint-metadata store run-id))))
    (car (last items))))

(defmethod validate-checkpoint ((store checkpoint-store) checkpoint)
  (check-type checkpoint agent-checkpoint)
  (unless (eq (checkpoint-status checkpoint) :active)
    (error 'checkpoint-invalid
           :reason (format nil "Checkpoint ~S is not active (status ~S)."
                           (checkpoint-id checkpoint) (checkpoint-status checkpoint))))
  (when (> (checkpoint-schema-version checkpoint) +checkpoint-schema-version+)
    (error 'checkpoint-incompatible
           :reason (format nil "Checkpoint ~S schema version ~D is newer than supported ~D."
                           (checkpoint-id checkpoint)
                           (checkpoint-schema-version checkpoint)
                           +checkpoint-schema-version+)))
  (if (checkpoint-payload checkpoint)
      (let ((actual (persistence-digest (checkpoint-payload checkpoint))))
        (unless (string= actual (checkpoint-payload-hash checkpoint))
          (error 'checkpoint-invalid
                 :reason (format nil "Checkpoint ~S payload hash mismatch (stored ~A, actual ~A)."
                                 (checkpoint-id checkpoint)
                                 (checkpoint-payload-hash checkpoint) actual))))
      (verify-checkpoint-integrity store (checkpoint-id checkpoint)))
  checkpoint)

(defmethod restore-checkpoint ((store checkpoint-store) run checkpoint)
  (declare (ignore run))
  (validate-checkpoint store checkpoint)
  (list :checkpoint-id (checkpoint-id checkpoint)
        :run-id (checkpoint-run-id checkpoint)
        :event-position (checkpoint-event-position checkpoint)
        :aggregate-version (checkpoint-aggregate-version checkpoint)
        :definition-snapshot-id (checkpoint-definition-snapshot-id checkpoint)
        :payload (load-checkpoint-payload store (checkpoint-id checkpoint))))

(defmethod invalidate-checkpoint ((store checkpoint-store) checkpoint-id reason)
  (mark-checkpoint-invalid store checkpoint-id reason))
