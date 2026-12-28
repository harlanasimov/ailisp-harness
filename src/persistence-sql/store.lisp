(in-package #:ailh-persistence-sql)

;;; Common SQL store base

(defclass sql-store ()
  ((backend :initarg :backend
            :reader sql-store-backend))
  (:documentation "Base class for stores backed by a SQL-BACKEND."))

(defmethod shared-initialize :after ((store sql-store) slot-names &key backend)
  (declare (ignore slot-names))
  (check-type backend sql-backend))
