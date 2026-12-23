(in-package #:ailh-runtime)

(define-condition runtime-error (harness-error)
  ((reason :initarg :reason :reader runtime-error-reason))
  (:report (lambda (condition stream)
             (format stream "~A" (runtime-error-reason condition))))
  (:documentation "Base condition for default runtime assembly failures."))

(define-condition invalid-runtime-config (runtime-error)
  ((layer :initarg :layer :initform nil :reader invalid-runtime-config-layer)
   (key :initarg :key :initform nil :reader invalid-runtime-config-key)
   (source :initarg :source :initform nil :reader invalid-runtime-config-source))
  (:documentation "Signaled when a profile runtime configuration is invalid."))
