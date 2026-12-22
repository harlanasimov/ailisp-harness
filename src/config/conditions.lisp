(in-package #:lisp-harness.config)

(define-condition config-error (harness-error)
  ((reason :initarg :reason :reader config-error-reason))
  (:report (lambda (condition stream)
             (format stream "~A" (config-error-reason condition))))
  (:documentation "Base condition for configuration schema and validation failures."))

(define-condition invalid-config-domain (config-error)
  ((domain :initarg :domain :initform nil :reader invalid-config-domain-name))
  (:report (lambda (condition stream)
             (format stream "Invalid configuration domain ~S: ~A"
                     (invalid-config-domain-name condition)
                     (config-error-reason condition))))
  (:documentation "Signaled for invalid or duplicate schema domain registration."))

(define-condition invalid-config-field (config-error)
  ((domain :initarg :domain :initform nil :reader invalid-config-field-domain)
   (key :initarg :key :initform nil :reader invalid-config-field-key))
  (:report (lambda (condition stream)
             (format stream "Invalid configuration field ~S in domain ~S: ~A"
                     (invalid-config-field-key condition)
                     (invalid-config-field-domain condition)
                     (config-error-reason condition))))
  (:documentation "Signaled for invalid or duplicate schema field registration."))

(define-condition invalid-configuration (config-error)
  ((domain :initarg :domain :initform nil :reader invalid-configuration-domain)
   (key :initarg :key :initform nil :reader invalid-configuration-key)
   (value :initarg :value :initform nil :reader invalid-configuration-value)
   (reason :initarg :reason :reader invalid-configuration-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid configuration in domain ~S~@[ key ~S~]: ~A"
                     (invalid-configuration-domain condition)
                     (invalid-configuration-key condition)
                     (invalid-configuration-reason condition))))
  (:documentation "Signaled when a configuration plist fails schema validation."))
