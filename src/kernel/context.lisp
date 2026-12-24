(in-package #:ailh-kernel)

(defclass context ()
  ((services :initform (make-hash-table :test #'eq)
             :reader %context-services))
  (:documentation "Dependency-injection container mapping non-nil symbol keys to values.

The context is passed explicitly to plugin lifecycle methods; the kernel never
relies on global mutable state."))

(defun make-context ()
  "Create and return an empty context."
  (make-instance 'context))

(defun %check-context-key (key)
  (check-type key (and symbol (not null))))

(defun context-set (context key value)
  "Associate VALUE with KEY in CONTEXT and return VALUE."
  (check-type context context)
  (%check-context-key key)
  (setf (gethash key (%context-services context)) value))

(defun context-get (context key &optional (default nil default-supplied-p))
  "Return the value associated with KEY in CONTEXT.

If KEY is absent and DEFAULT was supplied, return DEFAULT. Otherwise signal
MISSING-CONTEXT-ENTRY."
  (check-type context context)
  (%check-context-key key)
  (multiple-value-bind (value present-p)
      (gethash key (%context-services context))
    (cond (present-p value)
          (default-supplied-p default)
          (t (error 'missing-context-entry :key key)))))

(defun context-remove (context key)
  "Remove KEY from CONTEXT.

Return true when an entry was removed, NIL otherwise."
  (check-type context context)
  (%check-context-key key)
  (remhash key (%context-services context)))

(defun context-has-p (context key)
  "Return true when CONTEXT contains an entry for KEY."
  (check-type context context)
  (%check-context-key key)
  (nth-value 1 (gethash key (%context-services context))))

(defun context-keys (context)
  "Return a fresh, unordered list of keys registered in CONTEXT."
  (check-type context context)
  (let ((keys '()))
    (maphash (lambda (key value)
               (declare (ignore value))
               (push key keys))
             (%context-services context))
    keys))

(defun %snapshot-context (context)
  (loop for key in (context-keys context)
        collect (cons key (context-get context key nil))))

(defun %restore-context (context snapshot)
  (dolist (key (context-keys context))
    (context-remove context key))
  (dolist (entry snapshot)
    (context-set context (car entry) (cdr entry)))
  context)
