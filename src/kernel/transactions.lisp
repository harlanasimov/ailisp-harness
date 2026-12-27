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
                    :accessor plugin-transaction-rollback-errors)
   (owned-resources :initform nil
                  :accessor plugin-transaction-owned-resources)
   (effect-objects :initarg :effect-objects
                   :initform nil
                   :accessor %plugin-transaction-effect-objects)
   (kernel :initarg :kernel
           :initform nil
           :reader %plugin-transaction-kernel))
  (:documentation "Audit record for a transactional plugin replace/unload operation.

OWNED-EFFECTS lists detached summaries of effects captured from the operated
plugin scope at transaction start (and, for a committed replacement, from the
active replacement plugin scope at finish)."))

(defun %plugin-scope-effect-objects (kernel plugin-id)
  (let ((scope (and kernel (kernel-plugin-scope kernel plugin-id))))
    (when scope
      (scope-owned-resources scope))))

(defun %begin-plugin-transaction (kernel operation plugin-id &key plugin new-plugin)
  (let ((transaction (make-instance 'plugin-transaction
                                    :operation operation
                                    :plugin-id plugin-id
                                    :plugin plugin
                                    :new-plugin new-plugin
                                    :kernel kernel
                                    :effect-objects
                                    (%plugin-scope-effect-objects kernel plugin-id))))
    (%with-kernel-operation-lock (kernel)
      (setf (%kernel-transactions kernel)
            (%bounded-history-append
             (%kernel-transactions kernel) transaction
             (kernel-history-limit kernel))))
    transaction))

(defun %finish-plugin-transaction (transaction status &key condition rollback-errors)
  (let* ((kernel (%plugin-transaction-kernel transaction))
         (old-effects (%plugin-transaction-effect-objects transaction))
         (new-plugin (plugin-transaction-new-plugin transaction))
         (new-effects
           (when (and kernel new-plugin
                      (eq status :committed)
                      (%plugin-active-status-p new-plugin))
             (%plugin-scope-effect-objects kernel (plugin-id new-plugin)))))
    (setf (plugin-transaction-owned-resources transaction)
          (mapcar #'scope-resource-summary (append old-effects new-effects))
          (plugin-transaction-status transaction) status
          (plugin-transaction-condition transaction) condition
          (plugin-transaction-rollback-errors transaction) rollback-errors)
    transaction))
