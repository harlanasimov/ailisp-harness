(in-package #:ailh-definition-registry)

(define-condition definition-error (harness-error)
  ((reason :initarg :reason
           :initform "Definition contract error."
           :reader definition-error-reason))
  (:report (lambda (condition stream)
             (format stream "~A" (definition-error-reason condition))))
  (:documentation "Base condition for definition descriptor, adaptation, and registry failures."))

(define-condition invalid-definition-descriptor (definition-error)
  ()
  (:report (lambda (condition stream)
             (format stream "Invalid definition descriptor: ~A"
                     (definition-error-reason condition))))
  (:documentation "Signaled when a definition descriptor field or lifecycle value is invalid."))

(define-condition unknown-definition (definition-error)
  ((kind :initarg :kind
         :initform nil
         :reader unknown-definition-kind)
   (id :initarg :id
       :reader unknown-definition-id)
   (version :initarg :version
            :initform nil
            :reader unknown-definition-version))
  (:report (lambda (condition stream)
             (format stream "No ~@[~S ~]definition ~S~@[ version ~A~] is registered."
                     (unknown-definition-kind condition)
                     (unknown-definition-id condition)
                     (unknown-definition-version condition))))
  (:documentation "Signaled when a definition registry lookup cannot resolve a definition."))

(define-condition duplicate-definition (definition-error)
  ((kind :initarg :kind
         :reader duplicate-definition-kind)
   (id :initarg :id
       :reader duplicate-definition-id)
   (version :initarg :version
            :reader duplicate-definition-version)
   (existing-content-hash :initarg :existing-content-hash
                          :reader duplicate-definition-existing-content-hash)
   (content-hash :initarg :content-hash
                 :reader duplicate-definition-content-hash))
  (:report (lambda (condition stream)
             (format stream "Definition ~S ~S version ~A conflicts with an existing content hash."
                     (duplicate-definition-kind condition)
                     (duplicate-definition-id condition)
                     (duplicate-definition-version condition))))
  (:documentation "Signaled when one kind/id/version is registered with different content."))

(define-condition invalid-definition-transition (definition-error)
  ((kind :initarg :kind
         :reader invalid-definition-transition-kind)
   (id :initarg :id
       :reader invalid-definition-transition-id)
   (version :initarg :version
            :reader invalid-definition-transition-version)
   (from :initarg :from
         :reader invalid-definition-transition-from)
   (to :initarg :to
         :reader invalid-definition-transition-to))
  (:report (lambda (condition stream)
             (format stream "Definition ~S ~S version ~A cannot transition from ~S to ~S."
                     (invalid-definition-transition-kind condition)
                     (invalid-definition-transition-id condition)
                     (invalid-definition-transition-version condition)
                     (invalid-definition-transition-from condition)
                     (invalid-definition-transition-to condition))))
  (:documentation "Signaled when a definition lifecycle status transition is not allowed."))
