(in-package #:ailh-dsl)

;;; Macro expansion inspection and REPL-facing definition introspection

(defclass definition-expansion ()
  ((form :initarg :form :reader definition-expansion-form)
   (expanded :initarg :expanded :initform nil :reader definition-expansion-expanded)
   (kind :initarg :kind :initform nil :reader definition-expansion-kind)
   (valid-p :initarg :valid-p :initform nil :reader definition-expansion-valid-p)
   (definition :initarg :definition :initform nil :reader definition-expansion-definition)
   (condition :initarg :condition :initform nil :reader definition-expansion-condition))
  (:documentation "Inspectable result of expanding an RFC-0014 definition form."))

(defun definition-expansion-p (value)
  "Return true when VALUE is a DEFINITION-EXPANSION."
  (typep value 'definition-expansion))

(defun %current-source-file ()
  (let ((pathname (or *compile-file-truename* *load-truename*)))
    (and pathname (namestring pathname))))

(defun %definition-from-normalized-spec (spec form &key (source-file nil)
                                                   (status :validated))
  (make-definition
   :kind (getf spec :kind)
   :id (getf spec :id)
   :name (getf spec :name)
   :version (getf spec :version)
   :description (getf spec :description)
   :schema :ailh-definition
   :owner :dsl
   :source (list :file source-file :form form)
   :metadata (getf spec :metadata)
   :content spec
   :dependencies (getf spec :dependencies)
   :status status))

(defun %dsl-macro-kind (macro-name)
  (case macro-name
    (define-agent :agent)
    (define-tool :tool)
    (define-workflow :workflow)
    (define-policy :policy)
    (define-plugin :plugin)
    (define-memory-scope :memory-scope)
    (define-memory-policy :memory-policy)
    (define-memory-processor :memory-processor)
    (define-memory-retrieval :memory-retrieval)
    (define-memory-consolidation :memory-consolidation)
    (define-execution-profile :execution-profile)
    (define-model :model)
    (define-team :team)
    (define-runtime-profile :runtime)
    (otherwise nil)))

(defun %macroexpand-definition-body (form environment)
  (unless (and (%proper-list-p form) (symbolp (first form)))
    (return-from %macroexpand-definition-body
      (make-instance 'definition-expansion
                     :form form
                     :valid-p nil
                     :condition nil)))
  (let* ((macro-name (first form))
         (generic-p (eq macro-name 'define-definition))
         (kind (if generic-p
                   (handler-case (%normalize-kind (second form))
                     (dsl-error () nil))
                   (%dsl-macro-kind macro-name)))
         (expanded nil)
         (definition nil)
         (condition nil)
         (valid-p nil))
    (when (or (member macro-name +dsl-macro-names+ :test #'eq) generic-p)
      (handler-case
          (let* ((resolved (if generic-p
                               (%macro-name-for-kind (second form))
                               macro-name))
                 (name (if generic-p (third form) (second form)))
                 (clauses (if generic-p (cdddr form) (cddr form)))
                 (spec (%normalize-definition-form resolved name clauses)))
            (setf definition (%definition-from-normalized-spec
                              spec form :source-file (%current-source-file))
                  valid-p t))
        (dsl-error (caught)
          (setf condition caught
                valid-p nil)))
      (handler-case
          (setf expanded (macroexpand-1 form environment))
        (error (caught)
          (unless condition (setf condition caught))
          (setf valid-p nil))))
    (make-instance 'definition-expansion
                   :form form
                   :expanded expanded
                   :kind kind
                   :valid-p (and valid-p t)
                   :definition definition
                   :condition condition)))

(defun macroexpand-definition (form &optional environment)
  "Expand and validate FORM without executing user code.

Returns a DEFINITION-EXPANSION containing the original form, raw Common Lisp
expansion, definition kind, parsed definition (when valid), and any validation
condition. Expansion never registers, activates, or invokes external
services. The RETRY-EXPANSION and ABORT-DEFINITION restarts are available to
handlers."
  (loop
    (restart-case
        (return (%macroexpand-definition-body form environment))
      (retry-expansion ()
        :report "Retry expanding the definition form."
        nil)
      (abort-definition ()
        :report "Abort definition expansion and return an invalid expansion."
        (return (make-instance 'definition-expansion
                               :form form
                               :valid-p nil
                               :condition nil))))))

(defun show-definition-expansion (form-or-definition &key (stream *standard-output*))
  "Print the inspectable macro expansion for FORM-OR-DEFINITION and return the expansion object."
  (let* ((expansion (cond
                      ((definition-expansion-p form-or-definition)
                       form-or-definition)
                      ((definition-p form-or-definition)
                       (macroexpand-definition
                        (or (definition-form form-or-definition) form-or-definition)))
                      (t (macroexpand-definition form-or-definition)))))
    (format stream "Definition expansion~@[ kind=~S~]: ~S~%"
            (definition-expansion-kind expansion)
            (definition-expansion-form expansion))
    (if (definition-expansion-valid-p expansion)
        (format stream "  valid-p: T~%  expanded: ~S~%"
                (definition-expansion-expanded expansion))
        (format stream "  valid-p: NIL~%  condition: ~A~%"
                (or (and (definition-expansion-condition expansion)
                         (princ-to-string (definition-expansion-condition expansion)))
                    "validation failed")))
    expansion))

(defun explain-definition-error (condition &key (stream *standard-output*))
  "Print a human-readable explanation of a DSL CONDITION and return CONDITION."
  (if (typep condition 'dsl-error)
      (format stream "~A~%"
              (or (dsl-error-reason condition) (princ-to-string condition)))
      (format stream "~A~%" (princ-to-string condition)))
  condition)

(defun inspect-definition (definition)
  "Return a portable inspection plist for DEFINITION for REPL and workbench use."
  (check-type definition definition)
  (list :id (definition-id definition)
        :name (definition-name definition)
        :kind (definition-kind definition)
        :version (definition-version definition)
        :status (definition-status definition)
        :schema (definition-schema definition)
        :owner (definition-owner definition)
        :source (definition-source definition)
        :metadata (definition-metadata definition)
        :dependencies (definition-dependencies definition)
        :content (definition-content definition)
        :content-hash (definition-content-hash definition)
        :lifecycle (definition-lifecycle definition)
        :validation (definition-validation definition)))

(defun describe-definition (definition &key (stream *standard-output*))
  "Print a concise summary of DEFINITION and return DEFINITION."
  (check-type definition definition)
  (format stream "Definition ~S/~S version ~A [~A]~@[ (~A)~]~%"
          (definition-kind definition)
          (definition-id definition)
          (definition-version definition)
          (definition-status definition)
          (definition-name definition))
  (format stream "  content-hash: ~A~%  dependencies: ~D~%"
          (definition-content-hash definition)
          (length (definition-dependencies definition)))
  (when (definition-form definition)
    (format stream "  source: ~S~%" (definition-form definition)))
  definition)

(defun show-definition-source (definition-or-id &key (stream *standard-output*)
                                              (registry nil) (kind nil))
  "Print the declarative source form for DEFINITION-OR-ID and return the definition."
  (let ((definition (cond
                      ((definition-p definition-or-id) definition-or-id)
                      ((and registry (typep registry 'dsl-registry))
                       (%resolve-registry-definition registry kind definition-or-id))
                      (t (error 'definition-not-found :kind kind :id definition-or-id)))))
    (let ((form (definition-form definition)))
      (if form
          (format stream "~S~%" form)
          (format stream "~S~%" (definition-content definition))))
    definition))
