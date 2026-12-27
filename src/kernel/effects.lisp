(in-package #:ailh-kernel)

(defvar *current-resource-owner* nil
  "Resource owner bound while plugin or explicit resource-owning code runs.")

(defclass scope-resource ()
  ((id :initarg :id
       :reader scope-resource-id)
   (function :initarg :function
             :reader %scope-resource-function)
   (description :initarg :description
                :initform nil
                :reader scope-resource-description)
   (owner :initarg :owner
          :initform nil
          :accessor %scope-resource-owner)
   (disposed-p :initform nil
               :accessor %scope-resource-disposed-p)
   (failed-p :initform nil
             :accessor %scope-resource-failed-p)
   (condition :initarg :condition
              :initform nil
              :accessor scope-resource-condition))
  (:documentation "Reversible cleanup resource owned by a Scope.

Disposal marks the resource disposed before invoking its cleanup handler so
recursive or repeated disposal is idempotent. A failing cleanup records its
condition and re-signals it; scope disposal isolates failures and continues
deterministic reverse-order cleanup."))

(defun make-scope-resource (function &key description owner id)
  "Create a SCOPE-RESOURCE from cleanup FUNCTION.

FUNCTION must be a function or fbound symbol. DESCRIPTION is optional
human-readable metadata and OWNER is an optional symbol/string identifying the
contributor. ID is an optional unique resource identifier."
  (let ((fn (cond
              ((functionp function) function)
              ((and function (symbolp function) (fboundp function))
               (symbol-function function))
              (t nil))))
    (unless fn
      (error 'invalid-effect
             :reason (format nil "Resource cleanup function must be a function or fbound symbol, got ~S."
                             function)))
    (unless (or (null description) (stringp description))
      (error 'invalid-effect
             :reason "Resource description must be NIL or a string."))
    (make-instance 'scope-resource
                   :id (or id (%next-object-id "resource"))
                   :function fn
                   :description description
                   :owner owner)))

(defun scope-resource-disposed-p (resource)
  "Return true when RESOURCE has already been disposed or failed during disposal."
  (check-type resource scope-resource)
  (%scope-resource-disposed-p resource))

(defun scope-resource-owner (resource)
  "Return RESOURCE's owner metadata, or NIL."
  (check-type resource scope-resource)
  (%scope-resource-owner resource))

(defun current-resource-owner ()
  "Return the dynamically bound resource owner, or NIL."
  *current-resource-owner*)

(defun scope-resource-summary (resource)
  "Return a detached report plist describing RESOURCE."
  (check-type resource scope-resource)
  (list :id (scope-resource-id resource)
        :description (scope-resource-description resource)
        :owner (scope-resource-owner resource)
        :disposed-p (scope-resource-disposed-p resource)
        :failed-p (scope-resource-failed-p resource)
        :condition (scope-resource-condition resource)))

(defun own-resource-in-current-owner (resource &key exclude-scope)
  "Attach RESOURCE to the current resource owner when one is bound.

When attachment fails the resource is disposed so its registration is rolled
back before the condition is re-signaled. Returns RESOURCE."
  (when *current-resource-owner*
    (handler-case
        (resource-owner-own *current-resource-owner* resource
                            :exclude-scope exclude-scope)
      (error (condition)
        (handler-case
            (scope-resource-dispose resource)
          (error () nil))
        (error condition))))
  resource)

(defun scope-resource-failed-p (resource)
  "Return true when RESOURCE's cleanup handler signaled an error."
  (check-type resource scope-resource)
  (%scope-resource-failed-p resource))

(defun scope-resource-dispose (resource)
  "Run RESOURCE's cleanup handler once and return its values.

Signals INVALID-EFFECT for non-resources. Repeated calls are no-ops returning
NIL. If the cleanup handler signals, the error is recorded and re-signaled
after marking the resource disposed and failed."
  (check-type resource scope-resource)
  (when (%scope-resource-disposed-p resource)
    (return-from scope-resource-dispose nil))
  (setf (%scope-resource-disposed-p resource) t)
  (handler-case
      (funcall (%scope-resource-function resource))
    (error (condition)
      (setf (%scope-resource-failed-p resource) t
            (scope-resource-condition resource) condition)
      (error condition))))

(defun dispose-scope-resources (resources)
  "Attempt to dispose RESOURCES in reverse order and return collected errors.

Each error entry is a plist (:RESOURCE resource :CONDITION condition). Disposal
continues after failures so every cleanup handler is attempted."
  (let ((errors '()))
    (dolist (resource (reverse (copy-list resources)) (nreverse errors))
      (handler-case
          (scope-resource-dispose resource)
        (error (condition)
          (push (list :resource resource :condition condition) errors))))))
