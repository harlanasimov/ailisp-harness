(in-package #:ailh-kernel)

(defvar *current-effect-fiber* nil
  "Effect ownership fiber bound while plugin or explicit effect-owning code runs.")

(defgeneric effect-fiber-own (fiber effect &key exclude-scope)
  (:documentation "Attach EFFECT to FIBER's owning scope and return EFFECT.

When EXCLUDE-SCOPE is the fiber's own scope, no additional attachment is
performed; callers use this when the effect already lives in that scope.
Implementations fill an absent effect owner from the fiber identity."))

(defclass effect ()
  ((function :initarg :function
             :reader %effect-function)
   (description :initarg :description
                :initform nil
                :reader effect-description)
   (owner :initarg :owner
          :initform nil
          :accessor %effect-owner)
   (disposed-p :initform nil
               :accessor %effect-disposed-p)
   (failed-p :initform nil
             :accessor %effect-failed-p)
   (condition :initarg :condition
              :initform nil
              :accessor effect-condition))
  (:documentation "Reversible side effect executed at most once when disposed.

Disposal marks the effect disposed before invoking its thunk so recursive or
repeated disposal is idempotent. A failing disposer records its condition and
re-signals it; aggregators such as scope disposal collect failures."))

(defun make-effect (function &key description owner)
  "Create an EFFECT from FUNCTION.

FUNCTION must be a function or fbound symbol. DESCRIPTION is optional
human-readable metadata and OWNER is an optional symbol/string identifying the
contributor."
  (let ((fn (cond
              ((functionp function) function)
              ((and function (symbolp function) (fboundp function))
               (symbol-function function))
              (t nil))))
    (unless fn
      (error 'invalid-effect
             :reason (format nil "Effect function must be a function or fbound symbol, got ~S."
                             function)))
    (unless (or (null description) (stringp description))
      (error 'invalid-effect
             :reason "Effect description must be NIL or a string."))
    (make-instance 'effect
                   :function fn
                   :description description
                   :owner owner)))

(defun effect-disposed-p (effect)
  "Return true when EFFECT has already been disposed or failed during disposal."
  (check-type effect effect)
  (%effect-disposed-p effect))

(defun effect-owner (effect)
  "Return EFFECT's owner metadata, or NIL."
  (check-type effect effect)
  (%effect-owner effect))

(defun current-effect-fiber ()
  "Return the dynamically bound effect ownership fiber, or NIL."
  *current-effect-fiber*)

(defun effect-summary (effect)
  "Return a detached report plist describing EFFECT."
  (check-type effect effect)
  (list :description (effect-description effect)
        :owner (effect-owner effect)
        :disposed-p (effect-disposed-p effect)
        :failed-p (effect-failed-p effect)
        :condition (effect-condition effect)))

(defun own-effect-in-current-fiber (effect &key exclude-scope)
  "Attach EFFECT to the current effect fiber when one is bound.

When attachment fails the effect is disposed so its registration is rolled
back before the condition is re-signaled. Returns EFFECT."
  (when *current-effect-fiber*
    (handler-case
        (effect-fiber-own *current-effect-fiber* effect
                          :exclude-scope exclude-scope)
      (error (condition)
        (handler-case
            (effect-dispose effect)
          (error () nil))
        (error condition))))
  effect)

(defun effect-failed-p (effect)
  "Return true when EFFECT's disposer signaled an error."
  (check-type effect effect)
  (%effect-failed-p effect))

(defun effect-dispose (effect)
  "Run EFFECT's disposer once and return its values.

Signals INVALID-EFFECT for non-effects. Repeated calls are no-ops returning NIL.
If the disposer signals, the error is recorded and re-signaled after marking
the effect disposed and failed."
  (check-type effect effect)
  (when (%effect-disposed-p effect)
    (return-from effect-dispose nil))
  (setf (%effect-disposed-p effect) t)
  (handler-case
      (funcall (%effect-function effect))
    (error (condition)
      (setf (%effect-failed-p effect) t
            (effect-condition effect) condition)
      (error condition))))

(defun dispose-effects (effects)
  "Attempt to dispose EFFECTS in reverse order and return collected errors.

Each error entry is a plist (:EFFECT effect :CONDITION condition). Disposal
continues after failures so every disposer is attempted."
  (let ((errors '()))
    (dolist (effect (reverse (copy-list effects)) (nreverse errors))
      (handler-case
          (effect-dispose effect)
        (error (condition)
          (push (list :effect effect :condition condition) errors))))))
