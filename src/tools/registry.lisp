(in-package #:ailh-tools)

(defclass tool-registry ()
  ((definitions :initform (make-hash-table :test #'eq)
                :reader %tool-registry-definitions)
   (order :initform '()
          :accessor %tool-registry-order)
   (scope :initarg :scope
          :initform nil
          :accessor %tool-registry-scope-slot))
  (:documentation "Registry of TOOL-DEFINITION metadata keyed by tool id.

The registry is descriptive only; it does not execute tools. An optional
scope layers :TOOL contributions over local definitions."))

(defun tool-registry-scope (registry)
  "Return REGISTRY's attached SCOPE, or NIL."
  (check-type registry tool-registry)
  (%tool-registry-scope-slot registry))

(defun tool-registry-attach-scope (registry scope)
  "Attach SCOPE to REGISTRY (when still unattached) and return REGISTRY."
  (check-type registry tool-registry)
  (check-type scope scope)
  (when (tool-registry-scope registry)
    (error 'invalid-tool-definition
           :reason "Tool registry already has an attached scope."))
  (setf (%tool-registry-scope-slot registry) scope)
  registry)

(defun %validate-tool-registry-scope (scope)
  (when scope
    (unless (typep scope 'scope)
      (error 'invalid-tool-definition
             :reason (format nil "Tool registry scope must be NIL or a SCOPE, got ~S."
                             scope))))
  scope)

(defun make-tool-registry (&key definitions scope)
  "Create a tool registry and register DEFINITIONS in order.

SCOPE, when supplied, layers :TOOL contributions over local definitions."
  (check-type definitions list)
  (%validate-tool-registry-scope scope)
  (let ((registry (make-instance 'tool-registry :scope scope)))
    (dolist (definition definitions registry)
      (tool-registry-register registry definition))))

(defun %scoped-tool-definition (value tool-id)
  (unless (typep value 'tool-definition)
    (error 'invalid-tool-definition
           :reason (format nil "Scoped :TOOL contribution ~S is not a TOOL-DEFINITION."
                           tool-id)))
  value)

(defmethod plugin-contribution-validation-error
    ((namespace (eql :tool)) id value)
  (cond
    ((not (typep value 'tool-definition))
     (format nil "Value for :TOOL contribution ~S must be a TOOL-DEFINITION." id))
    ((not (equal id (tool-definition-id value)))
     (format nil "Contribution id ~S does not match tool definition id ~S."
             id (tool-definition-id value)))
    (t nil)))

(defun tool-registry-register (registry definition &key scope replace)
  "Register DEFINITION in REGISTRY and return DEFINITION.

With :SCOPE supplied, register a reversible :TOOL contribution in that scope
and return its EFFECT instead; :REPLACE controls replacement of an existing
same-id contribution. Local registrations made while a resource owner is active
attach a reversible removal resource to that owner. Signals DUPLICATE-TOOL when
a local id is already registered."
  (check-type registry tool-registry)
  (check-type definition tool-definition)
  (if scope
      (progn
        (check-type scope scope)
        (scope-register scope :tool (tool-definition-id definition) definition
                        :replace replace))
      (let ((id (tool-definition-id definition)))
        (when (nth-value 1 (gethash id (%tool-registry-definitions registry)))
          (error 'duplicate-tool :tool-id id))
        (setf (gethash id (%tool-registry-definitions registry)) definition)
        (setf (%tool-registry-order registry)
              (append (%tool-registry-order registry) (list definition)))
        (when (current-resource-owner)
          (own-resource-in-current-owner
           (make-scope-resource
            (lambda ()
              (when (eq (gethash id (%tool-registry-definitions registry))
                        definition)
                (remhash id (%tool-registry-definitions registry))
                (setf (%tool-registry-order registry)
                      (remove definition (%tool-registry-order registry)
                              :test #'eq))))
            :description (format nil "tool definition ~S" id))))
        definition)))

(defun tool-registry-find (registry tool-id)
  "Return the definition for TOOL-ID in REGISTRY, or NIL.

Scoped :TOOL contributions override local definitions."
  (check-type registry tool-registry)
  (let ((scope (tool-registry-scope registry)))
    (if (and scope (not (scope-disposed-p scope)))
        (multiple-value-bind (value found-p)
            (scope-find scope :tool tool-id)
          (if found-p
              (%scoped-tool-definition value tool-id)
              (gethash tool-id (%tool-registry-definitions registry))))
        (gethash tool-id (%tool-registry-definitions registry)))))

(defun tool-registry-remove (registry tool-id)
  "Remove TOOL-ID from REGISTRY's local definitions.

Return true when a definition was removed, NIL otherwise."
  (check-type registry tool-registry)
  (let ((definition (gethash tool-id (%tool-registry-definitions registry))))
    (when definition
      (remhash tool-id (%tool-registry-definitions registry))
      (setf (%tool-registry-order registry)
            (remove definition (%tool-registry-order registry) :test #'eq))
      t)))

(defun %merge-tool-definitions-with-scope (registry)
  (let ((definitions (copy-list (%tool-registry-order registry)))
        (scope (tool-registry-scope registry)))
    (when (and scope (not (scope-disposed-p scope)))
      (dolist (entry (scope-effective-entries scope :tool) definitions)
        (let* ((id (car entry))
               (definition (%scoped-tool-definition (cdr entry) id))
               (existing (find id definitions
                               :key #'tool-definition-id :test #'equal)))
          (if existing
              (setf (nth (position existing definitions :test #'eq) definitions)
                    definition)
              (setf definitions (append definitions (list definition)))))))
    definitions))

(defun tool-registry-definitions (registry &key (include-scoped-p t))
  "Return REGISTRY's effective definitions in deterministic order.

When INCLUDE-SCOPED-P is NIL only local definitions are returned."
  (check-type registry tool-registry)
  (if include-scoped-p
      (%merge-tool-definitions-with-scope registry)
      (copy-list (%tool-registry-order registry))))

(defgeneric tool-registry-for-scope (registry scope)
  (:documentation "Return a tool registry view for SCOPE.

The default method copies REGISTRY's local definitions and materializes scoped
:TOOL contributions from REGISTRY's scope that SCOPE cannot already see through
its lookup chain. When SCOPE is NIL, effective definitions are copied locally.
Custom registries may specialize this generic to preserve their implementation
behavior."))

(defmethod tool-registry-for-scope ((registry tool-registry) scope)
  (when scope
    (check-type scope scope))
  (if scope
      (progn
        (scope-copy-view-entries (tool-registry-scope registry) scope :tool)
        (make-tool-registry
         :scope scope
         :definitions (tool-registry-definitions registry :include-scoped-p nil)))
      (make-tool-registry
       :definitions (tool-registry-definitions registry :include-scoped-p t))))

(defun tool-registry-ids (registry)
  "Return REGISTRY's effective tool ids in deterministic order."
  (mapcar #'tool-definition-id (tool-registry-definitions registry)))
