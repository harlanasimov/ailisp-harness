(in-package #:lisp-harness.kernel)

(defun %valid-scope-name-p (name)
  (or (and name (symbolp name))
      (and (stringp name) (plusp (length name)))
      (and (consp name)
           (every (lambda (component)
                    (and component (symbolp component)))
                  name))))

(defun %valid-scope-key-p (key)
  (or (and key (symbolp key))
      (and (stringp key) (plusp (length key)))))

(defstruct (%scope-entry
            (:constructor %make-scope-entry (namespace id value owner token effect)))
  namespace
  id
  value
  owner
  token
  effect)

(defclass <scope> ()
  ((name :initarg :name
         :reader scope-name)
   (parent :initarg :parent
           :initform nil
           :reader scope-parent)
   (children :initform '()
             :accessor %scope-children)
   (contributions :initform (make-hash-table :test #'equal)
                  :reader %scope-contributions)
   (contribution-order :initform '()
                        :accessor %scope-contribution-order)
   (effects :initform '()
            :accessor %scope-effects)
   (disposed-p :initform nil
               :accessor %scope-disposed-p))
  (:documentation "Lifetime and contribution scope with parent inheritance and LIFO disposal.

A scope owns reversible registrations (contributions/effects) and child scopes.
Disposing a scope disposes children first, then runs effects in reverse
registration order, removes all contributions, and is idempotent."))

(defun make-scope (&key parent (name :scope))
  "Create and return a <SCOPE>, optionally attached to PARENT.

NAME must be a non-nil symbol, non-empty string, or non-empty list of symbols."
  (when parent
    (check-type parent <scope>)
    (when (%scope-disposed-p parent)
      (error 'scope-disposed :scope parent :operation 'make-scope)))
  (unless (%valid-scope-name-p name)
    (error 'invalid-scope
           :reason (format nil "Scope name must be a non-nil symbol, non-empty string, or non-empty list of symbols, got ~S."
                           name)))
  (let ((scope (make-instance '<scope> :name name :parent parent)))
    (when parent
      (setf (%scope-children parent)
            (append (%scope-children parent) (list scope))))
    scope))

(defun scope-disposed-p (scope)
  "Return true when SCOPE has been disposed."
  (check-type scope <scope>)
  (%scope-disposed-p scope))

(defun %require-live-scope (scope operation)
  (check-type scope <scope>)
  (when (%scope-disposed-p scope)
    (error 'scope-disposed :scope scope :operation operation))
  scope)

(defun scope-children (scope)
  "Return SCOPE's direct child scopes in creation order."
  (check-type scope <scope>)
  (copy-list (%scope-children scope)))

(defun scope-ancestor-p (ancestor scope)
  "Return true when ANCESTOR is SCOPE or one of its ancestors."
  (check-type ancestor <scope>)
  (check-type scope <scope>)
  (loop for current = scope then (scope-parent current)
        while current
        thereis (eq current ancestor)))

(defun %scope-add-effect-internal (scope effect)
  (setf (%scope-effects scope)
        (append (%scope-effects scope) (list effect)))
  effect)

(defun scope-add-effect (scope effect)
  "Attach EFFECT to SCOPE for disposal and return EFFECT."
  (%require-live-scope scope 'scope-add-effect)
  (check-type effect <effect>)
  (%scope-add-effect-internal scope effect))

(defun scope-effect (scope function &key description owner)
  "Create an effect from FUNCTION, attach it to SCOPE, and return the effect."
  (scope-add-effect scope (make-effect function
                                       :description description
                                       :owner owner)))

(defun %scope-entry-key (namespace id)
  (list namespace id))

(defun %remove-scope-entry-by-token (scope namespace id token)
  (let* ((key (%scope-entry-key namespace id))
         (table (%scope-contributions scope))
         (entry (gethash key table)))
    (when (and entry (eq (slot-value entry 'token) token))
      (remhash key table)
      (setf (%scope-contribution-order scope)
            (remove key (%scope-contribution-order scope) :test #'equal))
      t)))

(defun scope-register (scope namespace id value &key owner replace)
  "Register VALUE as contribution ID in NAMESPACE within SCOPE.

Returns an <EFFECT> whose disposal removes the contribution (if it is still
current). Replacing an existing contribution keeps its order position; the
previous contribution's disposer becomes a no-op. Signals
DUPLICATE-SCOPE-CONTRIBUTION when the id already exists unless REPLACE is true."
  (%require-live-scope scope 'scope-register)
  (unless (and namespace (symbolp namespace))
    (error 'invalid-scope
           :reason (format nil "Scope namespace must be a non-nil symbol, got ~S."
                           namespace)))
  (unless (%valid-scope-key-p id)
    (error 'invalid-scope
           :reason (format nil "Scope contribution id must be a non-nil symbol or non-empty string, got ~S."
                           id)))
  (when owner
    (unless (%valid-scope-key-p owner)
      (error 'invalid-scope
             :reason (format nil "Scope contribution owner must be NIL, a non-nil symbol, or a non-empty string, got ~S."
                             owner))))
  (let* ((key (%scope-entry-key namespace id))
         (table (%scope-contributions scope))
         (existing (gethash key table)))
    (when (and existing (not replace))
      (error 'duplicate-scope-contribution :namespace namespace :id id))
    (let* ((token (list :scope-token))
           (effect (make-effect
                    (lambda ()
                      (%remove-scope-entry-by-token scope namespace id token))
                    :description (format nil "scope contribution ~S/~S" namespace id)
                    :owner owner))
           (entry (%make-scope-entry namespace id value owner token effect)))
      (setf (gethash key table) entry)
      (unless existing
        (setf (%scope-contribution-order scope)
              (append (%scope-contribution-order scope) (list key))))
      (%scope-add-effect-internal scope effect)
      effect)))

(defun scope-find (scope namespace id)
  "Look up contribution ID in NAMESPACE from SCOPE or its ancestors.

Returns (values value found-p). Signals SCOPE-DISPOSED when SCOPE is disposed."
  (%require-live-scope scope 'scope-find)
  (unless (and namespace (symbolp namespace))
    (error 'invalid-scope
           :reason (format nil "Scope namespace must be a non-nil symbol, got ~S."
                           namespace)))
  (unless (%valid-scope-key-p id)
    (error 'invalid-scope
           :reason (format nil "Scope contribution id must be a non-nil symbol or non-empty string, got ~S."
                           id)))
  (loop for current = scope then (scope-parent current)
        while current
        do (let ((entry (gethash (%scope-entry-key namespace id)
                                 (%scope-contributions current))))
             (when entry
               (return-from scope-find
                 (values (slot-value entry 'value) t)))))
  (values nil nil))

(defun scope-get (scope namespace id &optional (default nil default-supplied-p))
  "Return contribution ID from SCOPE or ancestors.

Signals MISSING-SCOPE-CONTRIBUTION if absent and no DEFAULT was supplied."
  (multiple-value-bind (value found-p) (scope-find scope namespace id)
    (cond (found-p value)
          (default-supplied-p default)
          (t (error 'missing-scope-contribution :namespace namespace :id id)))))

(defun scope-remove (scope namespace id)
  "Remove ID from SCOPE's own NAMESPACE contributions.

Returns true when a contribution was removed, NIL otherwise."
  (%require-live-scope scope 'scope-remove)
  (let ((entry (gethash (%scope-entry-key namespace id)
                        (%scope-contributions scope))))
    (if entry
        (progn
          (effect-dispose (slot-value entry 'effect))
          t)
        nil)))

(defun %scope-chain (scope)
  "Return SCOPE and its ancestors ordered from root to SCOPE."
  (let ((chain '()))
    (loop for current = scope then (scope-parent current)
          while current
          do (push current chain))
    chain))

(defun scope-keys (scope namespace &key include-inherited)
  "Return contribution ids in NAMESPACE.

With INCLUDE-INHERITED true return effective ids across the ancestor chain,
with later scopes overriding values at the same position."
  (%require-live-scope scope 'scope-keys)
  (unless (and namespace (symbolp namespace))
    (error 'invalid-scope
           :reason (format nil "Scope namespace must be a non-nil symbol, got ~S."
                           namespace)))
  (if include-inherited
      (mapcar #'car (scope-effective-entries scope namespace))
      (let ((ids '()))
        (dolist (key (%scope-contribution-order scope) (nreverse ids))
          (when (eq (first key) namespace)
            (let ((entry (gethash key (%scope-contributions scope))))
              (when entry
                (push (slot-value entry 'id) ids))))))))

(defun scope-effective-entries (scope namespace)
  "Return effective (ID . VALUE) entries for NAMESPACE from root to SCOPE.

Later scopes override values for the same ID in place; new IDs append in
registration order."
  (%require-live-scope scope 'scope-effective-entries)
  (unless (and namespace (symbolp namespace))
    (error 'invalid-scope
           :reason (format nil "Scope namespace must be a non-nil symbol, got ~S."
                           namespace)))
  (let ((entries '()))
    (dolist (current (%scope-chain scope) (copy-list entries))
      (dolist (key (%scope-contribution-order current))
        (when (eq (first key) namespace)
          (let ((entry (gethash key (%scope-contributions current))))
            (when entry
              (let* ((id (slot-value entry 'id))
                     (value (slot-value entry 'value))
                     (existing (assoc id entries :test #'equal)))
                (if existing
                    (setf (cdr existing) value)
                    (setf entries (append entries (list (cons id value)))))))))))))

(defun scope-child (parent &key (name :child))
  "Create and attach a child scope to PARENT."
  (%require-live-scope parent 'scope-child)
  (make-scope :parent parent :name name))

(defun %collect-scope-disposal-errors (scope)
  (let ((errors '()))
    (dolist (child (reverse (copy-list (%scope-children scope))))
      (handler-case
          (let ((child-errors (scope-dispose child :signal-errors nil)))
            (setf errors (append errors child-errors)))
        (error (condition)
          (setf errors (append errors
                               (list (list :scope child :condition condition)))))))
    (setf (%scope-children scope) '())
    (dolist (effect (reverse (copy-list (%scope-effects scope))))
      (handler-case
          (effect-dispose effect)
        (error (condition)
          (setf errors (append errors
                               (list (list :effect effect :condition condition)))))))
    (setf (%scope-effects scope) '())
    (clrhash (%scope-contributions scope))
    (setf (%scope-contribution-order scope) '())
    (let ((parent (scope-parent scope)))
      (when (and parent (not (%scope-disposed-p parent)))
        (setf (%scope-children parent)
              (remove scope (%scope-children parent) :test #'eq))))
    errors))

(defun scope-dispose (scope &key (signal-errors t))
  "Dispose SCOPE, its children, and its effects once.

Children are disposed in reverse creation order before this scope's effects,
which run in reverse registration order. Returns the list of collected error
plists (:SCOPE/:CONDITION or :EFFECT/:CONDITION). When SIGNAL-ERRORS is true
and errors occurred, signals SCOPE-DISPOSAL-ERROR after all disposers ran."
  (check-type scope <scope>)
  (when (%scope-disposed-p scope)
    (return-from scope-dispose '()))
  (setf (%scope-disposed-p scope) t)
  (let ((errors (%collect-scope-disposal-errors scope)))
    (when (and errors signal-errors)
      (error 'scope-disposal-error :scope scope :errors errors))
    errors))

(defmacro with-scope ((var &rest initargs) &body body)
  "Execute BODY with VAR bound to a fresh <SCOPE>, disposing it afterwards."
  `(let ((,var (make-scope ,@initargs)))
     (unwind-protect
          (progn ,@body)
       (scope-dispose ,var :signal-errors nil))))

;;; Active plugin scope bindings (bound dynamically by the kernel lifecycle)

(defvar *current-kernel* nil
  "Kernel currently invoking a plugin lifecycle or helper.")

(defvar *current-plugin-id* nil
  "Plugin id currently executing a lifecycle method.")

(defvar *current-plugin-scope* nil
  "Plugin scope bound while a plugin lifecycle method is running.")

(defun current-kernel ()
  "Return the kernel bound during the current plugin lifecycle, or NIL."
  *current-kernel*)

(defun current-plugin-id ()
  "Return the plugin id bound during the current plugin lifecycle, or NIL."
  *current-plugin-id*)

(defun current-plugin-scope ()
  "Return the plugin scope bound during the current plugin lifecycle, or NIL."
  *current-plugin-scope*)
