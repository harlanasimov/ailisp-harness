(in-package #:ailh-persistence-sql)

(define-condition sql-persistence-error (persistence-error)
  ((reason :initarg :reason
           :reader sql-persistence-error-reason))
  (:report (lambda (condition stream)
             (format stream "SQL persistence error: ~A"
                     (sql-persistence-error-reason condition))))
  (:documentation "Signaled when a SQL persistence backend operation fails."))
