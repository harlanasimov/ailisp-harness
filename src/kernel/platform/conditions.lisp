(in-package #:ailh-platform)

(define-condition platform-error (error)
  ((reason :initarg :reason
           :initform "Platform operation failed."
           :reader platform-error-reason))
  (:report (lambda (condition stream)
             (format stream "~A" (platform-error-reason condition))))
  (:documentation "Base condition for platform runtime primitive failures."))

(define-condition platform-timeout (platform-error)
  ((timeout-seconds :initarg :timeout-seconds
                    :initform nil
                    :reader platform-timeout-seconds))
  (:report (lambda (condition stream)
             (format stream "Platform operation timed out~@[ after ~A second~:P~]."
                     (platform-timeout-seconds condition))))
  (:documentation "Signaled when a bounded platform operation exceeds its timeout."))

(define-condition platform-cancelled (platform-error)
  ((token :initarg :token
          :initform nil
          :reader platform-cancelled-token)
   (cancellation-reason :initarg :cancellation-reason
                        :initform nil
                        :reader platform-cancelled-reason))
  (:report (lambda (condition stream)
             (format stream "Operation was cancelled~@[ (~A)~]."
                     (or (platform-cancelled-reason condition)
                         (platform-error-reason condition)))))
  (:documentation "Signaled when an operation observes cancellation."))

(define-condition platform-unavailable (platform-error)
  ((operation :initarg :operation
              :initform nil
              :reader platform-unavailable-operation))
  (:report (lambda (condition stream)
             (format stream "Platform operation ~S is unavailable: ~A"
                     (platform-unavailable-operation condition)
                     (platform-error-reason condition))))
  (:documentation "Signaled when the current implementation cannot provide a primitive."))

(define-condition invalid-platform-argument (platform-error)
  ()
  (:documentation "Signaled for invalid platform primitive arguments."))

(defun invalid-platform-argument (reason)
  "Signal an invalid platform argument error with REASON."
  (error 'invalid-platform-argument :reason reason))
