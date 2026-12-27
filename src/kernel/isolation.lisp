(in-package #:ailh-kernel)

;;; Strict isolation primitives for contexts, scopes, and service registries

(defgeneric isolate (target &key copy-p name)
  (:documentation "Return a strictly isolated view of TARGET.

The returned context, scope, or service registry performs no parent fallback
lookup. When COPY-P is true, TARGET's current effective state is snapshotted
into the new boundary; when false, the boundary starts empty. TARGET is not
modified."))

(defun %clone-service-definition (definition)
  (make-instance 'service-definition
                 :id (service-definition-id definition)
                 :dependencies (copy-list
                                (service-definition-dependencies definition))
                 :required-dependency-declarations
                 (service-definition-required-dependency-declarations definition)
                 :optional-dependency-declarations
                 (service-definition-optional-dependency-declarations definition)
                 :inject (copy-list (service-definition-inject definition))
                 :factory (service-definition-factory definition)
                 :value (service-definition-value definition)
                 :value-supplied-p
                 (service-definition-value-supplied-p definition)
                 :scope (service-definition-scope definition)
                 :owner (service-definition-owner definition)
                 :contract (service-definition-contract definition)
                 :interface (service-definition-interface definition)
                 :implementation (service-definition-implementation definition)
                 :contract-version
                 (service-definition-contract-version definition)
                 :configuration (copy-tree
                                 (service-definition-configuration definition))
                 :metadata (copy-tree (service-definition-metadata definition))
                 :state (service-definition-state definition)
                 :state-history (service-definition-state-history definition)
                 :failure-condition
                 (service-definition-failure-condition definition)))

(defun %service-registry-copy-effective-definitions (source target)
  (let ((clones '()))
    (dolist (id (service-registry-ids source :include-inherited t))
      (let ((definition (service-registry-find source id)))
        (when definition
          (push (cons id (%clone-service-definition definition)) clones))))
    (with-lock ((%service-registry-lock target))
      (dolist (entry (nreverse clones))
        (let ((id (car entry))
              (definition (cdr entry)))
          (when (nth-value 1 (gethash id (%service-registry-definitions target)))
            (error 'duplicate-service :service-id id))
          (setf (gethash id (%service-registry-definitions target)) definition)
          (setf (%service-registry-order target)
                (append (%service-registry-order target) (list id))))))
    (%service-registry-clear-cache target)
    target))

(defmethod isolate ((registry event-contract-registry) &key (copy-p t) name)
  (let ((isolated (make-event-contract-registry
                   :parent registry
                   :isolated t
                   :inherit-default-contracts nil
                   :name (or name :event-isolated))))
    (when copy-p
      (%copy-event-contract-registry-entries registry isolated
                                             :include-inherited t))
    isolated))

(defmethod isolate ((registry service-registry) &key (copy-p t) name)
  (declare (ignore name))
  (let ((isolated (make-service-registry :parent registry :isolated t)))
    (when copy-p
      (%service-registry-copy-effective-definitions registry isolated))
    isolated))

(defmethod isolate ((context context) &key (copy-p t) name)
  (declare (ignore name))
  (let ((isolated (make-context :parent context :isolated t)))
    (when copy-p
      (%context-copy-entries isolated context))
    (let ((registry (context-service-registry context)))
      (when registry
        (context-bind-service-registry
         isolated (isolate registry :copy-p copy-p))))
    (let ((contract-registry (context-event-contract-registry context)))
      (when contract-registry
        (context-bind-event-contract-registry
         isolated (isolate contract-registry :copy-p copy-p))))
    isolated))

(defmethod isolate ((scope scope) &key (copy-p t) name)
  (let* ((scope-name (scope-name scope))
         (effective-name
           (or name
               (list :isolated
                     (if (symbolp scope-name) scope-name :scope))))
         (isolated (make-scope :parent scope
                               :name effective-name
                               :isolated t)))
    (when copy-p
      (let ((source-context (scope-context scope))
            (isolated-context (scope-context isolated)))
        (when (and source-context isolated-context)
          (%context-copy-entries isolated-context source-context)))
      (let ((source-registry (scope-service-registry scope))
            (isolated-registry (scope-service-registry isolated)))
        (when (and source-registry isolated-registry)
          (%service-registry-copy-effective-definitions
           source-registry isolated-registry)))
      (let ((source-contracts (scope-event-contract-registry scope))
            (isolated-contracts (scope-event-contract-registry isolated)))
        (when (and source-contracts isolated-contracts)
          (%copy-event-contract-registry-entries
           source-contracts isolated-contracts :include-inherited t)))
      (dolist (namespace (%scope-namespaces scope))
        (scope-copy-view-entries scope isolated namespace)))
    isolated))

(defmacro with-isolated-service
    ((var service-id value
      &key context (copy-p t) (contract-version "1.0") owner)
     &body body)
  "Execute BODY with VAR bound to a strictly isolated context.

The isolated context is derived from CONTEXT when supplied (otherwise a fresh
isolated context is created), snapshots CONTEXT when COPY-P is true, and
installs SERVICE-ID as VALUE without falling back to CONTEXT or its parents.
The isolated context, scope, and service registry are disposed afterwards."
  (let ((context-var (gensym "ISOLATED-CONTEXT"))
        (registry-var (gensym "ISOLATED-REGISTRY"))
        (scope-var (gensym "ISOLATED-SCOPE")))
    `(let* ((,context-var
              ,(if context
                   `(isolate ,context :copy-p ,copy-p)
                   `(make-context :isolated t)))
            (,registry-var (ensure-context-service-registry ,context-var))
            (,scope-var (make-scope :name :isolated-service
                                    :isolated t
                                    :context ,context-var
                                    :dispose-context-p t
                                    :service-registry ,registry-var
                                    :dispose-service-registry-p t)))
       (declare (ignorable ,scope-var))
       (unwind-protect
            (progn
              (when (service-registry-find ,registry-var ,service-id)
                (service-registry-unregister ,registry-var ,service-id))
              (let ((*current-resource-owner* nil))
                (context-install-service ,context-var ,service-id ,value
                                         :contract-version ,contract-version
                                         :owner ,owner))
              (let ((,var ,context-var))
                ,@body))
         (scope-dispose ,scope-var :signal-errors nil)))))
