(in-package #:ailh-persistence-sql)

;;; SQL persistence service and convenience constructor

(defclass sql-persistence-service (sql-store persistence-service)
  ()
  (:documentation "PERSISTENCE-SERVICE backed by a single SQL backend with transactional store operations."))

(defmethod call-with-transaction ((service sql-persistence-service)
                                  function &key isolation-level)
  (call-with-sql-transaction (sql-store-backend service)
                             function :isolation-level isolation-level))

(defun make-sql-persistence-service (backend &key (collection "default"))
  "Create a full RFC-0015 PERSISTENCE-SERVICE using SQL stores over BACKEND."
  (check-type backend sql-backend)
  (let ((state-repository (make-sql-state-repository backend :collection collection)))
    (make-persistence-service
     :service-class 'sql-persistence-service
     :service-initargs (list :backend backend)
     :event-store (make-sql-event-store backend)
     :checkpoint-store (make-sql-checkpoint-store backend)
     :definition-store (make-sql-definition-snapshot-store backend)
     :outbox (make-sql-outbox-store backend)
     :inbox (make-sql-inbox-store backend)
     :idempotency-store (make-sql-idempotency-store backend)
     :reconciliation-service (make-sql-reconciliation-service backend)
     :state-repository state-repository)))
