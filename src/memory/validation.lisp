(in-package #:ailh-memory)

(defgeneric normalize-memory (target &rest args)
  (:documentation "Normalize a memory record via SERVICE or directly as a record."))
(defgeneric classify-memory (target &rest args)
  (:documentation "Classify memory content into a memory type via SERVICE or directly."))
(defgeneric deduplicate-memory (service record &key context)
  (:documentation "Return an equivalent existing record in the same scope, if any."))
(defgeneric validate-memory (target &rest args)
  (:documentation "Validate a memory record via SERVICE or directly as a record."))

(defun %classify-memory-content (content &key title metadata)
  (let* ((text (string-downcase
                (format nil "~A ~A" (or title "") (%memory-content-text content))))
         (metadata (or metadata nil)))
    (cond
      ((or (getf metadata :artifact-id) (getf metadata :artifact-reference))
       :artifact)
      ((or (getf metadata :episode-type) (getf metadata :events)
           (not (null (%find-substring "episode" text))))
       :episodic)
      ((or (getf metadata :subject) (getf metadata :predicate)
           (not (null (%find-substring "fact" text))))
       :semantic)
      ((or (not (null (%find-substring "procedure" text)))
           (not (null (%find-substring "workaround" text)))
           (not (null (%find-substring "step " text))))
       :procedural)
      (t :semantic))))

(defun %normalize-memory-record (record)
  (let* ((copy (copy-memory-record record))
         (tags (remove-duplicates
                (mapcar (lambda (tag)
                          (string-trim '(#\Space #\Tab #\Newline #\Return)
                                       (string tag)))
                        (remove-if-not #'stringp (memory-tags copy)))
                :test #'string-equal))
         (metadata (%copy-safe-data (memory-metadata copy))))
    (setf (memory-tags copy) tags
          (memory-metadata copy) metadata
          (memory-title copy) (when (memory-title copy)
                                (string-trim '(#\Space #\Tab #\Newline #\Return)
                                             (memory-title copy))))
    copy))

(defmethod normalize-memory ((service memory-service) &rest args)
  (declare (ignore service))
  (%normalize-memory-record (first args)))

(defmethod normalize-memory ((record memory-record) &rest args)
  (declare (ignore args))
  (%normalize-memory-record record))

(defmethod classify-memory ((service memory-service) &rest args)
  (declare (ignore service))
  (apply #'%classify-memory-content args))

(defmethod classify-memory ((content t) &rest args)
  (apply #'%classify-memory-content content args))

(defmethod deduplicate-memory ((service memory-service) record &key context)
  (declare (ignore context))
  (let* ((store (memory-service-store service))
         (hash (memory-record-content-hash record))
         (text (memory-record-normalized-text record)))
    (find-if
     (lambda (candidate)
       (and (not (%identifier= (memory-id candidate) (memory-id record)))
            (memory-record-visible-p candidate)
            (eq (memory-type candidate) (memory-type record))
            (or (string= hash (memory-record-content-hash candidate))
                (string= text (memory-record-normalized-text candidate)))))
     (memory-store-list store :scope-id (memory-scope-id record)
                              :memory-type (memory-type record)
                              :tenant-id (memory-tenant-id record)))))

(defun %validate-memory-arguments (args default-provenance-p)
  (let ((record (first args))
        (rest-args (rest args)))
    (list :record record
          :require-provenance
          (or (getf rest-args :require-provenance) default-provenance-p)
          :require-scope (or (getf rest-args :require-scope) t))))

(defmethod validate-memory ((service memory-service) &rest args)
  (let* ((parsed (%validate-memory-arguments
                  args (%memory-service-require-provenance service))))
    (validate-memory-record (getf parsed :record)
                            :require-provenance (getf parsed :require-provenance)
                            :require-scope (getf parsed :require-scope))))

(defmethod validate-memory ((record memory-record) &rest args)
  (let ((rest-args args))
    (validate-memory-record record
                            :require-provenance
                            (if (getf rest-args :require-provenance)
                                (getf rest-args :require-provenance)
                                t)
                            :require-scope
                            (if (getf rest-args :require-scope)
                                (getf rest-args :require-scope)
                                t))))

