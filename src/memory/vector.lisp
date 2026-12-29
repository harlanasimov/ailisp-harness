(in-package #:ailh-memory)

;;; Vector store and embedding provider protocols

(defclass vector-store ()
  ()
  (:documentation "Replaceable vector index protocol for semantic memory retrieval."))

(defgeneric initialize-vector-store (store &rest args)
  (:documentation "Initialize VECTOR-STORE, optionally with a safe configuration plist."))
(defgeneric dispose-vector-store (store)
  (:documentation "Release resources held by VECTOR-STORE."))
(defgeneric upsert-vector (store id vector &rest args)
  (:documentation "Insert or replace VECTOR under ID in STORE."))
(defgeneric delete-vector (store id)
  (:documentation "Delete the vector stored under ID and return true when removed."))
(defgeneric search-vectors (store query &rest args)
  (:documentation "Return candidate vectors ranked by similarity to QUERY."))
(defgeneric fetch-vector (store id)
  (:documentation "Return the stored vector record for ID, or NIL."))
(defgeneric vector-store-health (store)
  (:documentation "Return a health indicator for VECTOR-STORE."))
(defgeneric vector-store-count (store)
  (:documentation "Return the number of vectors in STORE."))

(defclass embedding-provider ()
  ()
  (:documentation "Replaceable embedding provider protocol."))

(defgeneric embed-text (provider text &key model-id)
  (:documentation "Return a numeric embedding vector for TEXT."))
(defgeneric embedding-provider-model-id (provider))
(defgeneric embedding-provider-dimensions (provider))
(defgeneric embedding-provider-health (provider))

(defclass function-embedding-provider (embedding-provider)
  ((function :initarg :function :reader %embedding-provider-function)
   (model-id :initarg :model-id :initform "function-embedding"
             :reader %embedding-provider-model-id-slot)
   (dimensions :initarg :dimensions :initform nil
               :reader %embedding-provider-dimensions-slot))
  (:documentation "Embedding provider backed by a caller-supplied function."))

(defun make-function-embedding-provider (function &key (model-id "function-embedding")
                                                     dimensions)
  "Create an embedding provider invoking FUNCTION with a text string."
  (unless (functionp function)
    (error 'memory-validation-failed
           :reason "Embedding provider requires a function."))
  (make-instance 'function-embedding-provider
                 :function function
                 :model-id model-id
                 :dimensions dimensions))

(defmethod embed-text ((provider function-embedding-provider) text &key model-id)
  (declare (ignore model-id))
  (let ((vector (funcall (%embedding-provider-function provider)
                         (%memory-content-text text))))
    (validate-embedding-vector vector)))

(defmethod embedding-provider-model-id ((provider function-embedding-provider))
  (%embedding-provider-model-id-slot provider))

(defmethod embedding-provider-dimensions ((provider function-embedding-provider))
  (or (%embedding-provider-dimensions-slot provider)
      (let ((probe (embed-text provider "probe")))
        (length probe))))

(defmethod embedding-provider-health ((provider function-embedding-provider))
  (if (functionp (%embedding-provider-function provider)) :healthy :unhealthy))

(defun validate-embedding-vector (vector)
  "Validate VECTOR as a non-empty list of finite real numbers."
  (unless (and (%proper-list-p vector)
               (plusp (length vector))
               (every (lambda (value)
                        (and (realp value)
                             (or (floatp value) (integerp value))))
                      vector))
    (error 'memory-embedding-failed
           :reason (format nil "Embedding vector must be a non-empty list of finite numbers, got ~S."
                           vector)))
  (mapcar (lambda (value) (float value 1.0d0)) vector))

(defclass memory-vector-store (vector-store)
  ((vectors :initform (make-hash-table :test #'equal) :reader %vector-store-vectors)
   (lock :initform (make-lock :name "memory-vector-store") :reader %vector-store-lock)
   (initialized-p :initform t :accessor %vector-store-initialized-p))
  (:documentation "In-memory cosine-similarity vector store for RFC-0013 memory retrieval."))

(defun make-memory-vector-store ()
  "Create an empty in-memory vector store."
  (make-instance 'memory-vector-store))

(defmethod initialize-vector-store ((store memory-vector-store) &rest args)
  (declare (ignore args))
  (with-lock ((%vector-store-lock store))
    (setf (%vector-store-initialized-p store) t))
  store)

(defmethod dispose-vector-store ((store memory-vector-store))
  (with-lock ((%vector-store-lock store))
    (clrhash (%vector-store-vectors store))
    (setf (%vector-store-initialized-p store) nil))
  t)

(defun cosine-similarity (left right)
  "Return the cosine similarity of numeric vectors LEFT and RIGHT."
  (let ((left (validate-embedding-vector left))
        (right (validate-embedding-vector right)))
    (unless (= (length left) (length right))
      (error 'memory-search-failed
             :reason (format nil "Vector dimensions differ: ~D vs ~D."
                             (length left) (length right))))
    (let ((dot 0.0d0)
          (left-norm 0.0d0)
          (right-norm 0.0d0))
      (loop for a in left
            for b in right
            do (incf dot (* a b))
               (incf left-norm (* a a))
               (incf right-norm (* b b)))
      (if (or (zerop left-norm) (zerop right-norm))
          0.0d0
          (/ dot (sqrt (* left-norm right-norm)))))))

(defmethod upsert-vector ((store memory-vector-store) id vector &rest args)
  (let ((metadata nil)
        (model-id nil))
    (cond
      ((null args) nil)
      ((keywordp (first args))
       (setf metadata (getf args :metadata)
             model-id (getf args :model-id)))
      ((and (%proper-list-p (first args))
            (or (null (first args)) (keywordp (first (first args)))))
       (if (or (member :metadata (first args)) (member :model-id (first args)))
           (setf metadata (getf (first args) :metadata)
                 model-id (getf (first args) :model-id))
           (setf metadata (first args)
                 model-id (second args))))
      (t
       (setf metadata (first args)
             model-id (second args))))
    (%validate-identifier id :what "Vector id")
    (let ((validated (validate-embedding-vector vector)))
      (when metadata
        (%ensure-proper-plist metadata :what "Vector metadata"))
      (with-lock ((%vector-store-lock store))
        (setf (gethash (%memory-key id) (%vector-store-vectors store))
              (list :id id
                    :vector validated
                    :model-id model-id
                    :metadata (%copy-safe-data metadata)
                    :updated-at (%memory-now))))
      (list :id id
            :vector validated
            :model-id model-id
            :metadata (%copy-safe-data metadata)))))

(defmethod delete-vector ((store memory-vector-store) id)
  (with-lock ((%vector-store-lock store))
    (let ((key (%memory-key id)))
      (prog1 (not (null (gethash key (%vector-store-vectors store))))
        (remhash key (%vector-store-vectors store))))))

(defmethod fetch-vector ((store memory-vector-store) id)
  (with-lock ((%vector-store-lock store))
    (let ((entry (gethash (%memory-key id) (%vector-store-vectors store))))
      (when entry
        (list :id (getf entry :id)
              :vector (copy-list (getf entry :vector))
              :model-id (getf entry :model-id)
              :metadata (%copy-safe-data (getf entry :metadata)))))))

(defmethod vector-store-count ((store memory-vector-store))
  (with-lock ((%vector-store-lock store))
    (hash-table-count (%vector-store-vectors store))))

(defmethod vector-store-health ((store memory-vector-store))
  (if (%vector-store-initialized-p store) :healthy :degraded))

(defmethod search-vectors ((store memory-vector-store) query &rest args)
  (let ((limit 10)
        (min-score nil)
        (filter nil))
    (let ((options
            (cond
              ((null args) nil)
              ((keywordp (first args)) args)
              ((and (%proper-list-p (first args))
                    (or (null (first args)) (keywordp (first (first args)))))
               (first args))
              ((integerp (first args))
               (append (list :limit (first args))
                       (and (second args) (%proper-list-p (second args))
                            (keywordp (first (second args)))
                            (second args))))
              (t nil))))
      (setf limit (or (getf options :limit) limit)
            min-score (getf options :min-score)
            filter (getf options :filter)))
    (let ((query-vector (validate-embedding-vector query))
          (results '()))
      (unless (and (integerp limit) (>= limit 0))
        (error 'memory-validation-failed
               :reason "Vector search limit must be a non-negative integer."))
      (with-lock ((%vector-store-lock store))
        (maphash
         (lambda (key entry)
           (declare (ignore key))
           (let* ((id (getf entry :id))
                  (metadata (getf entry :metadata))
                  (vector (getf entry :vector))
                  (allowed (or (null filter)
                               (funcall filter id metadata))))
             (when allowed
               (let ((score (cosine-similarity query-vector vector)))
                 (when (or (null min-score) (>= score min-score))
                   (push (list :id id
                               :score score
                               :metadata (%copy-safe-data metadata)
                               :model-id (getf entry :model-id))
                         results))))))
         (%vector-store-vectors store)))
      (let ((sorted (sort results #'> :key (lambda (result) (getf result :score)))))
        (if limit (subseq sorted 0 (min limit (length sorted))) sorted)))))
