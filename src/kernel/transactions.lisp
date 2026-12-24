(in-package #:ailh-kernel)

(defclass plugin-transaction ()
  ((operation :initarg :operation
              :reader plugin-transaction-operation)
   (plugin-id :initarg :plugin-id
              :reader plugin-transaction-plugin-id)
   (status :initarg :status
           :initform :pending
           :accessor plugin-transaction-status)
   (plugin :initarg :plugin
           :initform nil
           :reader plugin-transaction-plugin)
   (new-plugin :initarg :new-plugin
               :initform nil
               :reader plugin-transaction-new-plugin)
   (condition :initarg :condition
              :initform nil
              :accessor plugin-transaction-condition)
   (rollback-errors :initarg :rollback-errors
                    :initform nil
                    :accessor plugin-transaction-rollback-errors))
  (:documentation "Audit record for a transactional plugin replace/unload operation."))

(defun %begin-plugin-transaction (kernel operation plugin-id &key plugin new-plugin)
  (let ((transaction (make-instance 'plugin-transaction
                                    :operation operation
                                    :plugin-id plugin-id
                                    :plugin plugin
                                    :new-plugin new-plugin)))
    (setf (%kernel-transactions kernel)
          (append (%kernel-transactions kernel) (list transaction)))
    transaction))

(defun %finish-plugin-transaction (transaction status &key condition rollback-errors)
  (setf (plugin-transaction-status transaction) status
        (plugin-transaction-condition transaction) condition
        (plugin-transaction-rollback-errors transaction) rollback-errors)
  transaction)
