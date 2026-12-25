(in-package #:ailh-kernel)

(defclass context ()
  ((parent :initarg :parent
           :initform nil
           :reader context-parent)
   (children :initform '()
             :accessor %context-children)
   (services :initform (make-hash-table :test #'eq)
             :reader %context-services)
   (service-registry :initarg :service-registry
                     :initform nil
                     :accessor %context-local-service-registry)
   (event-contract-registry :initarg :event-contract-registry
                            :initform nil
                            :accessor %context-local-event-contract-registry)
   (isolated-p :initarg :isolated
               :initform nil
               :reader %context-isolated-p)
   (disposed-p :initform nil
               :accessor %context-disposed-p)
   (lock :initform (make-lock :name "kernel-context")
         :reader %context-lock))
  (:documentation "Dependency-injection container mapping non-nil symbol keys to values.

A context may have a parent. Child lookups search the context and then its
ancestors; local entries override parent values and removing them reveals the
parent value again. An isolated context is a strict lookup boundary and does not
fall back to its parent for keys or service-registry bindings. Contexts own
child contexts and dispose them deterministically."))

(defun make-context (&key parent (isolated nil))
  "Create and return an empty context, optionally inheriting from PARENT.

When ISOLATED is true, CONTEXT remains linked to PARENT for ownership and
disposal but performs no parent fallback for key or service-registry lookups."
  (check-type parent (or null context))
  (check-type isolated boolean)
  (when parent
    (with-lock ((%context-lock parent))
      (when (%context-disposed-p parent)
        (error 'context-disposed
               :context parent
               :operation 'make-context))))
  (let ((context (make-instance 'context :parent parent :isolated isolated)))
    (when parent
      (with-lock ((%context-lock parent))
        (when (%context-disposed-p parent)
          (error 'context-disposed
                 :context parent
                 :operation 'make-context))
        (setf (%context-children parent)
              (append (%context-children parent) (list context)))))
    context))

(defun context-isolated-p (context)
  "Return true when CONTEXT is a strict isolation boundary."
  (check-type context context)
  (with-lock ((%context-lock context))
    (%context-isolated-p context)))

(defun context-child (parent &key (isolated nil))
  "Create and attach a child context to PARENT."
  (make-context :parent parent :isolated isolated))

(defun %context-lookup-parent (context)
  (unless (%context-isolated-p context)
    (context-parent context)))

(defun context-children (context)
  "Return CONTEXT's direct child contexts in creation order."
  (check-type context context)
  (with-lock ((%context-lock context))
    (copy-list (%context-children context))))

(defun context-ancestor-p (ancestor context)
  "Return true when ANCESTOR is CONTEXT or one of its ancestors."
  (check-type ancestor context)
  (check-type context context)
  (loop for current = context then (context-parent current)
        while current
        thereis (eq current ancestor)))

(defun context-disposed-p (context)
  "Return true when CONTEXT has been disposed."
  (check-type context context)
  (with-lock ((%context-lock context))
    (%context-disposed-p context)))

(defun %check-context-key (key)
  (check-type key (and symbol (not null))))

(defun %context-chain (context)
  "Return CONTEXT's lookup chain ordered from isolation root to CONTEXT."
  (let ((chain '()))
    (loop for current = context then (context-parent current)
          while current
          do (push current chain)
             (when (%context-isolated-p current)
               (return)))
    chain))

(defun %context-live-p (context operation)
  (when (%context-disposed-p context)
    (error 'context-disposed :context context :operation operation)))

(defun %context-set-raw (context key value &optional (operation 'context-set))
  (check-type context context)
  (%check-context-key key)
  (with-lock ((%context-lock context))
    (%context-live-p context operation)
    (setf (gethash key (%context-services context)) value)))

(defun context-set (context key value)
  "Associate VALUE with KEY locally in CONTEXT and return VALUE.

When an effect fiber is active, a reversible effect is registered on it so
stopping the owning plugin restores the previous local value (or removes the
key when it was absent)."
  (check-type context context)
  (%check-context-key key)
  (let ((previous-value nil)
        (previous-present-p nil))
    (with-lock ((%context-lock context))
      (%context-live-p context 'context-set)
      (multiple-value-setq (previous-value previous-present-p)
        (gethash key (%context-services context)))
      (setf (gethash key (%context-services context)) value))
    (when *current-effect-fiber*
      (let ((effect
              (make-effect
               (lambda ()
                 (with-lock ((%context-lock context))
                   (when (not (%context-disposed-p context))
                     (multiple-value-bind (current-value current-present-p)
                         (gethash key (%context-services context))
                       (when (and current-present-p (eq current-value value))
                         (if previous-present-p
                             (setf (gethash key (%context-services context))
                                   previous-value)
                             (remhash key (%context-services context))))))))
               :description (format nil "context key ~S" key))))
        (own-effect-in-current-fiber effect)))
    value))

(defun context-get (context key &optional (default nil default-supplied-p))
  "Return the value associated with KEY in CONTEXT or its ancestors.

Local entries override ancestors. If KEY is absent and DEFAULT was supplied,
return DEFAULT. Otherwise signal MISSING-CONTEXT-ENTRY."
  (check-type context context)
  (%check-context-key key)
  (loop for current = context then (%context-lookup-parent current)
        while current
        do (multiple-value-bind (value present-p)
               (with-lock ((%context-lock current))
                 (%context-live-p current 'context-get)
                 (gethash key (%context-services current)))
             (when present-p
               (return-from context-get value))))
  (if default-supplied-p
      default
      (error 'missing-context-entry :key key)))

(defun context-remove (context key)
  "Remove local KEY from CONTEXT, returning true when removed.

A parent entry with the same key remains visible after local removal."
  (check-type context context)
  (%check-context-key key)
  (with-lock ((%context-lock context))
    (%context-live-p context 'context-remove)
    (remhash key (%context-services context))))

(defun context-has-p (context key)
  "Return true when CONTEXT or an ancestor contains KEY."
  (check-type context context)
  (%check-context-key key)
  (loop for current = context then (%context-lookup-parent current)
        while current
        do (when (with-lock ((%context-lock current))
                  (%context-live-p current 'context-has-p)
                  (multiple-value-bind (value present-p)
                      (gethash key (%context-services current))
                    (declare (ignore value))
                    present-p))
             (return-from context-has-p t)))
  nil)

(defun context-keys (context &key include-inherited)
  "Return a fresh list of keys registered in CONTEXT.

By default only local keys are returned, preserving root-context behavior.
With INCLUDE-INHERITED true return effective keys across the ancestor chain."
  (check-type context context)
  (if (not include-inherited)
      (with-lock ((%context-lock context))
        (%context-live-p context 'context-keys)
        (let ((keys '()))
          (maphash (lambda (key value)
                     (declare (ignore value))
                     (push key keys))
                   (%context-services context))
          keys))
      (let ((keys '()))
        (dolist (current (%context-chain context) (copy-list keys))
          (with-lock ((%context-lock current))
            (%context-live-p current 'context-keys)
            (maphash (lambda (key value)
                       (declare (ignore value))
                       (pushnew key keys :test #'eq))
                     (%context-services current)))))))

(defun context-dispose (context)
  "Dispose CONTEXT, its child contexts, and its local entries.

Children are disposed in reverse creation order. Disposal is idempotent and
detaches CONTEXT from its parent; returns CONTEXT."
  (check-type context context)
  (let ((children '()))
    (with-lock ((%context-lock context))
      (when (%context-disposed-p context)
        (return-from context-dispose context))
      (setf (%context-disposed-p context) t
            children (reverse (copy-list (%context-children context)))
            (%context-children context) '())
      (clrhash (%context-services context)))
    (dolist (child children)
      (context-dispose child))
    (let ((parent (context-parent context)))
      (when parent
        (with-lock ((%context-lock parent))
          (unless (%context-disposed-p parent)
            (setf (%context-children parent)
                  (remove context (%context-children parent) :test #'eq))))))
    context))

(defmacro with-context ((var &rest initargs) &body body)
  "Execute BODY with VAR bound to a fresh CONTEXT, disposing it afterwards."
  `(let ((,var (make-context ,@initargs)))
     (unwind-protect
          (progn ,@body)
       (context-dispose ,var))))

(defun %snapshot-context (context)
  (loop for key in (context-keys context)
        collect (cons key (context-get context key nil))))

(defun %restore-context (context snapshot)
  (dolist (key (context-keys context))
    (context-remove context key))
  (dolist (entry snapshot)
    (%context-set-raw context (car entry) (cdr entry) 'context-restore))
  context)

(defun %context-copy-entries (target source &key (include-inherited t))
  "Copy effective entries from SOURCE into TARGET and return TARGET."
  (check-type target context)
  (check-type source context)
  (dolist (key (context-keys source :include-inherited include-inherited))
    (%context-set-raw target key (context-get source key nil) 'context-copy))
  target)
