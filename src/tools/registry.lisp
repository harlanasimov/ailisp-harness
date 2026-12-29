(in-package #:ailh-tools)

(defclass tool-registry ()
  ((definitions :initform (make-hash-table :test #'eq)
                :reader %tool-registry-definitions)
   (versions :initform (make-hash-table :test #'equal)
             :reader %tool-registry-versions)
   (order :initform '()
          :accessor %tool-registry-order)
   (scope :initarg :scope
          :initform nil
          :accessor %tool-registry-scope-slot))
  (:documentation "Registry of TOOL-DEFINITION metadata keyed by tool id.

The registry is descriptive only; it does not execute tools. An optional
scope layers :TOOL contributions over local definitions. Multiple versions of
a tool may be registered and selected with TOOL-REGISTRY-FIND :VERSION."))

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

(defun %tool-version-key (tool-id version)
  (cons tool-id version))

(defun %tool-version-components (version)
  (let ((parts '())
        (start 0))
    (loop for index from 0 below (length version)
          when (char= (char version index) #\.)
            do (progn
                 (push (parse-integer (subseq version start index)
                                      :junk-allowed t)
                       parts)
                 (setf start (1+ index))))
    (push (parse-integer (subseq version start) :junk-allowed t) parts)
    (nreverse parts)))

(defun %tool-version-greater-or-equal-p (left right)
  (let* ((left-parts (%tool-version-components left))
         (right-parts (%tool-version-components right))
         (count (max (length left-parts) (length right-parts))))
    (dotimes (index count t)
      (let ((l (or (nth index left-parts) 0))
            (r (or (nth index right-parts) 0)))
        (cond ((> l r) (return-from %tool-version-greater-or-equal-p t))
              ((< l r) (return-from %tool-version-greater-or-equal-p nil)))))))

(defgeneric tool-registry-register (registry definition &key scope replace provider context)
  (:documentation "Register DEFINITION in REGISTRY and return DEFINITION.

With :SCOPE supplied, register a reversible :TOOL contribution in that scope
and return its EFFECT instead; :REPLACE controls replacement of an existing
same-id contribution. Local registrations made while a resource owner is active
attach a reversible removal resource to that owner. Signals DUPLICATE-TOOL when
the same tool id and version is already registered. Multiple versions of one
tool id may coexist and are selected with TOOL-REGISTRY-FIND :VERSION."))

(defmethod tool-registry-register
    ((registry tool-registry) (definition tool-definition)
     &key scope replace provider (context nil context-supplied-p))
  (declare (ignore provider context context-supplied-p))
  (if scope
      (progn
        (check-type scope scope)
        (scope-register scope :tool (tool-definition-id definition) definition
                        :replace replace))
      (let* ((id (tool-definition-id definition))
             (version (tool-definition-version definition))
             (version-key (%tool-version-key id version))
             (existing (gethash id (%tool-registry-definitions registry))))
        (when (nth-value 1 (gethash version-key (%tool-registry-versions registry)))
          (error 'duplicate-tool :tool-id id))
        (when existing
          (when (and (eq version (tool-definition-version existing))
                     (eq id (tool-definition-id existing)))
            (error 'duplicate-tool :tool-id id)))
        (setf (gethash version-key (%tool-registry-versions registry)) definition)
        (when (or (null existing)
                  (%tool-version-greater-or-equal-p
                   version (tool-definition-version existing)))
          (setf (gethash id (%tool-registry-definitions registry)) definition)
          (if existing
              (setf (%tool-registry-order registry)
                    (mapcar (lambda (item)
                              (if (eq item existing) definition item))
                            (%tool-registry-order registry)))
              (setf (%tool-registry-order registry)
                    (append (%tool-registry-order registry) (list definition)))))
        (when (current-resource-owner)
          (own-resource-in-current-owner
           (make-scope-resource
            (lambda ()
              (when (eq (gethash version-key (%tool-registry-versions registry))
                        definition)
                (remhash version-key (%tool-registry-versions registry))
                (when (eq (gethash id (%tool-registry-definitions registry))
                          definition)
                  (remhash id (%tool-registry-definitions registry))
                  (setf (%tool-registry-order registry)
                        (remove definition (%tool-registry-order registry)
                                :test #'eq)))))
            :description (format nil "tool definition ~S ~A" id version))))
        definition)))

(defgeneric tool-registry-find (registry tool-id &key version context)
  (:documentation "Return the definition for TOOL-ID in REGISTRY, or NIL.

Scoped :TOOL contributions override local definitions. When :VERSION is
supplied, return the matching registered version."))

(defmethod tool-registry-find
    ((registry tool-registry) tool-id &key version (context nil context-supplied-p))
  (declare (ignore context context-supplied-p))
  (if version
      (gethash (%tool-version-key tool-id version)
               (%tool-registry-versions registry))
      (let ((scope (tool-registry-scope registry)))
        (if (and scope (not (scope-disposed-p scope)))
            (multiple-value-bind (value found-p)
                (scope-find scope :tool tool-id)
              (if found-p
                  (%scoped-tool-definition value tool-id)
                  (gethash tool-id (%tool-registry-definitions registry))))
            (gethash tool-id (%tool-registry-definitions registry))))))

(defun %parse-find-options (arguments)
  (cond ((null arguments) (values nil nil))
        ((and (= (length arguments) 1)
              (listp (first arguments))
              (handler-case (evenp (length (first arguments)))
                (type-error () nil)))
         (values (getf (first arguments) :version)
                 (getf (first arguments) :context)))
        ((and (= (length arguments) 1)
              (or (stringp (first arguments)) (null (first arguments))))
         (values (first arguments) nil))
        ((handler-case (evenp (length arguments)) (type-error () nil))
         (values (getf arguments :version) (getf arguments :context)))
        (t (values (first arguments) (second arguments)))))

(defgeneric find-tool (registry tool-id &rest arguments)
  (:documentation "Alias generic for TOOL-REGISTRY-FIND used by RFC-0022 callers."))

(defmethod find-tool ((registry tool-registry) tool-id &rest arguments)
  (multiple-value-bind (version context) (%parse-find-options arguments)
    (tool-registry-find registry tool-id :version version :context context)))

(defgeneric register-tool (registry tool &key provider context)
  (:documentation "Alias generic for TOOL-REGISTRY-REGISTER used by RFC-0022 callers."))

(defmethod register-tool ((registry tool-registry) tool &key provider context)
  (tool-registry-register registry tool :provider provider :context context))

(defgeneric unregister-tool (registry tool-id &optional version context)
  (:documentation "Unregister TOOL-ID (or VERSION) from REGISTRY."))

(defmethod unregister-tool ((registry tool-registry) tool-id
                            &optional version context)
  (declare (ignore context))
  (tool-registry-remove registry tool-id :version version))

(defgeneric list-tools (registry &rest arguments)
  (:documentation "List tools in REGISTRY with optional RFC filters."))

(defmethod list-tools ((registry tool-registry) &rest arguments)
  (let* ((filters
           (cond ((null arguments) nil)
                 ((and (= (length arguments) 1)
                       (or (null (first arguments))
                           (and (listp (first arguments))
                                (handler-case (evenp (length (first arguments)))
                                  (type-error () nil)))))
                  (first arguments))
                 ((handler-case (evenp (length arguments)) (type-error () nil))
                  arguments)
                 (t (error 'invalid-tool-definition
                           :reason (format nil "Invalid tool list filters ~S."
                                           arguments)))))
         (capability (or (getf filters :capability)
                         (getf filters :capabilities)))
         (side-effect (or (getf filters :side-effect)
                          (getf filters :side-effect-class))))
    (tool-registry-list registry :capability capability
                                :side-effect side-effect
                                :context (getf filters :context))))

(defun tool-registry-versions-for (registry tool-id)
  "Return all registered versions of TOOL-ID in deterministic version order."
  (check-type registry tool-registry)
  (let ((definitions '()))
    (maphash (lambda (key definition)
               (when (eq (car key) tool-id)
                 (push definition definitions)))
             (%tool-registry-versions registry))
    (sort definitions #'string< :key #'tool-definition-version)))

(defun tool-registry-all-definitions (registry)
  "Return all registered tool definitions including non-primary versions."
  (check-type registry tool-registry)
  (let ((seen (make-hash-table :test #'equal))
        (result '()))
    (dolist (definition (tool-registry-definitions registry))
      (let ((key (cons (tool-definition-id definition)
                       (tool-definition-version definition))))
        (unless (gethash key seen)
          (setf (gethash key seen) t)
          (push definition result))))
    (maphash (lambda (key definition)
               (unless (gethash key seen)
                 (setf (gethash key seen) t)
                 (push definition result)))
             (%tool-registry-versions registry))
    (sort result (lambda (left right)
                   (let ((left-name (symbol-name (tool-definition-id left)))
                         (right-name (symbol-name (tool-definition-id right))))
                     (if (string= left-name right-name)
                         (string< (tool-definition-version left)
                                  (tool-definition-version right))
                         (string< left-name right-name)))))))

(defun tool-registry-remove (registry tool-id &key version)
  "Remove TOOL-ID from REGISTRY's local definitions.

With :VERSION, remove only that version and promote the highest remaining
version as primary. Return true when a definition was removed, NIL otherwise."
  (check-type registry tool-registry)
  (if version
      (let ((key (%tool-version-key tool-id version)))
        (when (nth-value 1 (gethash key (%tool-registry-versions registry)))
          (remhash key (%tool-registry-versions registry))
          (let* ((remaining (tool-registry-versions-for registry tool-id))
                 (primary (gethash tool-id (%tool-registry-definitions registry))))
            (when (and primary (string= version (tool-definition-version primary)))
              (when remaining
                (setf (gethash tool-id (%tool-registry-definitions registry))
                      (car (last remaining)))
                (setf (%tool-registry-order registry)
                      (mapcar (lambda (item)
                                (if (eq item primary) (car (last remaining)) item))
                              (%tool-registry-order registry)))))
            t)))
      (let ((definition (gethash tool-id (%tool-registry-definitions registry))))
        (when definition
          (remhash tool-id (%tool-registry-definitions registry))
          (maphash (lambda (key value)
                     (declare (ignore value))
                     (when (eq (car key) tool-id)
                       (remhash key (%tool-registry-versions registry))))
                   (%tool-registry-versions registry))
          (setf (%tool-registry-order registry)
                (remove definition (%tool-registry-order registry) :test #'eq))
          t))))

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

(defgeneric tool-registry-list (registry &key capability side-effect context)
  (:documentation "List tool definitions filtered by capability and side-effect class."))

(defmethod tool-registry-list ((registry tool-registry)
                               &key capability side-effect
                                 (context nil context-supplied-p))
  (declare (ignore context-supplied-p context))
  (remove-if-not
   (lambda (definition)
     (and (or (null capability)
              (member capability
                      (tool-definition-required-capabilities definition)
                      :test #'eq))
          (or (null side-effect)
              (eq side-effect
                  (tool-definition-side-effect-class definition)))))
   (tool-registry-all-definitions registry)))
