(in-package #:ailh-task)

(defclass task-store ()
  ()
  (:documentation "Replaceable Task repository protocol. Implementations provide
TASK-STORE-GET/PUT/DELETE/LIST; the Task service performs lifecycle, dependency,
authorization, and completion-criteria evaluation over this protocol."))

(defclass memory-task-store (task-store)
  ((tasks :initform (make-hash-table :test #'equal)
          :reader %memory-task-store-tasks)
   (order :initform nil :accessor %memory-task-store-order)
   (lock :initform (make-lock :name "task-store")
         :reader %memory-task-store-lock))
  (:documentation "In-memory Task repository used by default and in tests."))

(defun make-memory-task-store ()
  "Create an empty in-memory Task store."
  (make-instance 'memory-task-store))

(defgeneric task-store-get (store task-id)
  (:documentation "Return the Task with TASK-ID from STORE, or NIL."))

(defgeneric task-store-put (store task)
  (:documentation "Store TASK in STORE and return TASK."))

(defgeneric task-store-delete (store task-id)
  (:documentation "Remove TASK-ID from STORE and return true when removed."))

(defgeneric task-store-list (store)
  (:documentation "Return all Tasks in STORE in stable creation order."))

(defgeneric task-store-exists-p (store task-id)
  (:documentation "Return true when TASK-ID exists in STORE."))

(defmethod task-store-get ((store memory-task-store) task-id)
  (with-lock ((%memory-task-store-lock store))
    (multiple-value-bind (task present-p)
        (gethash task-id (%memory-task-store-tasks store))
      (when present-p
        (%copy-task task)))))

(defmethod task-store-put ((store memory-task-store) task)
  (check-type task task)
  (with-lock ((%memory-task-store-lock store))
    (let* ((table (%memory-task-store-tasks store))
           (id (task-id task)))
      (multiple-value-bind (existing present-p) (gethash id table)
        (declare (ignore existing))
        (unless present-p
          (setf (%memory-task-store-order store)
                (append (%memory-task-store-order store) (list id)))))
      (setf (gethash id table) (%copy-task task))
      (%copy-task task))))

(defmethod task-store-delete ((store memory-task-store) task-id)
  (with-lock ((%memory-task-store-lock store))
    (let ((table (%memory-task-store-tasks store)))
      (multiple-value-bind (existing present-p) (gethash task-id table)
        (declare (ignore existing))
        (when present-p
          (remhash task-id table)
          (setf (%memory-task-store-order store)
                (remove task-id (%memory-task-store-order store) :test #'string=)))
        present-p))))

(defmethod task-store-list ((store memory-task-store))
  (with-lock ((%memory-task-store-lock store))
    (let ((table (%memory-task-store-tasks store)))
      (loop for id in (%memory-task-store-order store)
            for task = (gethash id table)
            when task collect (%copy-task task)))))

(defmethod task-store-exists-p ((store memory-task-store) task-id)
  (with-lock ((%memory-task-store-lock store))
    (not (null (nth-value 1 (gethash task-id (%memory-task-store-tasks store)))))))

(defun make-task-store (&key (store nil store-supplied-p))
  "Create a replaceable Task store; defaults to an in-memory repository."
  (if store-supplied-p
      (progn
        (unless (typep store 'task-store)
          (error 'invalid-task
                 :reason (format nil "Task store must be a TASK-STORE, got ~S."
                                 store)))
        store)
      (make-memory-task-store)))
