(in-package #:ailh-kernel)

(defparameter *runtime-object-id-counter* 0)
(defparameter *runtime-object-id-lock* (make-lock :name "runtime-object-id"))

(defvar *current-context* nil
  "Dynamically bound execution context for the current managed code path.")

(defun %next-object-id (prefix &optional explicit)
  "Return EXPLICIT when supplied, otherwise a fresh monotonic object ID."
  (or explicit
      (with-lock (*runtime-object-id-lock*)
        (format nil "~A-~D"
                (string-downcase (string prefix))
                (incf *runtime-object-id-counter*)))))

(defclass context ()
  ((id :initarg :id
       :reader context-id)
   (runtime-id :initarg :runtime-id
               :initform nil
               :accessor context-runtime-id)
   (execution-id :initarg :execution-id
                 :initform nil
                 :accessor context-execution-id)
   (parent :initarg :parent
           :initform nil
           :reader context-parent)
   (children :initform '()
             :accessor %context-children)
   (plugin-id :initarg :plugin-id
              :initform nil
              :accessor context-plugin-id)
   (active-scope :initarg :active-scope
                 :initform nil
                 :accessor context-active-scope)
   (cancellation-token :initarg :cancellation-token
                       :accessor context-cancellation-token)
   (trace-id :initarg :trace-id
             :initform nil
             :accessor context-trace-id)
   (correlation-id :initarg :correlation-id
                   :initform nil
                   :accessor context-correlation-id)
   (span-id :initarg :span-id
            :initform nil
            :accessor context-span-id)
   (diagnostics-sink :initarg :diagnostics-sink
                     :initform nil
                     :accessor context-diagnostics-sink)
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
  (:documentation "Structured execution context with explicit identity and metadata.

A Context carries runtime identity, execution identity, parent link, plugin
identity, active Scope, cancellation token, trace/correlation metadata, and
optional diagnostics sink. Services are resolved only through the bound service
registry; Context is never an arbitrary key/value dependency-injection store.
Child contexts inherit metadata unless explicitly supplied and form a strict
isolation boundary when ISOLATED is true."))

(defun %normalize-context-token (value)
  (cond
    ((null value) nil)
    ((typep value 'ailh-platform:cancellation-token) value)
    (t (error 'invalid-context-metadata
              :field :cancellation-token
              :value value))))

(defun make-context (&key parent
                          id
                          runtime-id
                          execution-id
                          plugin-id
                          active-scope
                          cancellation-token
                          trace-id
                          correlation-id
                          span-id
                          diagnostics-sink
                          (isolated nil))
  "Create and return a structured execution CONTEXT.

When PARENT is supplied, metadata is inherited unless explicitly supplied; the
child receives a cancellation token linked to the parent's token. ISOLATED
makes the context a strict boundary for service-registry and event-contract
lookups while preserving explicit metadata propagation."
  (check-type parent (or null context))
  (check-type isolated boolean)
  (when parent
    (with-lock ((%context-lock parent))
      (when (%context-disposed-p parent)
        (error 'context-disposed
               :context parent
               :operation 'make-context))))
  (let* ((inherit-parent-p (and parent (not isolated)))
         (resolved-runtime-id (or runtime-id
                                  (and inherit-parent-p
                                       (context-runtime-id parent))))
         (resolved-execution-id (or execution-id
                                    (and inherit-parent-p
                                         (context-execution-id parent))))
         (resolved-plugin-id (or plugin-id
                                 (and inherit-parent-p
                                      (context-plugin-id parent))))
         (resolved-active-scope (or active-scope
                                    (and inherit-parent-p
                                         (context-active-scope parent))))
         (resolved-trace-id (or trace-id
                                (and inherit-parent-p
                                     (context-trace-id parent))))
         (resolved-correlation-id (or correlation-id
                                       (and inherit-parent-p
                                            (context-correlation-id parent))))
         (resolved-span-id (or span-id
                               (and inherit-parent-p
                                    (context-span-id parent))))
         (resolved-diagnostics-sink (or diagnostics-sink
                                        (and inherit-parent-p
                                             (context-diagnostics-sink parent))))
         (parent-token (and parent (context-cancellation-token parent)))
         (resolved-token
           (cond
             (cancellation-token (%normalize-context-token cancellation-token))
             (t (ailh-platform:make-cancellation-token :parent parent-token))))
         (context (make-instance 'context
                                 :id (%next-object-id "context" id)
                                 :runtime-id resolved-runtime-id
                                 :execution-id resolved-execution-id
                                 :parent parent
                                 :plugin-id resolved-plugin-id
                                 :active-scope resolved-active-scope
                                 :cancellation-token resolved-token
                                 :trace-id resolved-trace-id
                                 :correlation-id resolved-correlation-id
                                 :span-id resolved-span-id
                                 :diagnostics-sink resolved-diagnostics-sink
                                 :isolated isolated)))
    (when parent
      (with-lock ((%context-lock parent))
        (when (%context-disposed-p parent)
          (error 'context-disposed
                 :context parent
                 :operation 'make-context))
        (setf (%context-children parent)
              (append (%context-children parent) (list context)))))
    context))

(defun %context-lookup-parent (context)
  (unless (%context-isolated-p context)
    (context-parent context)))

(defun context-isolated-p (context)
  "Return true when CONTEXT is a strict isolation boundary."
  (check-type context context)
  (with-lock ((%context-lock context))
    (%context-isolated-p context)))

(defun context-child (parent &rest initargs)
  "Create and attach a child context to PARENT using INITARGS."
  (apply #'make-context :parent parent initargs))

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

(defun %context-live-p (context operation)
  (when (%context-disposed-p context)
    (error 'context-disposed :context context :operation operation)))

(defun context-trace-metadata (context)
  "Return CONTEXT's detached trace/correlation metadata plist."
  (check-type context context)
  (list :trace-id (context-trace-id context)
        :correlation-id (context-correlation-id context)
        :span-id (context-span-id context)))

(defun context-cancel (context &optional reason)
  "Cancel CONTEXT's cancellation token and return CONTEXT."
  (check-type context context)
  (when (context-disposed-p context)
    (error 'context-disposed :context context :operation 'context-cancel))
  (ailh-platform:cancel-cancellation-token
   (context-cancellation-token context)
   reason)
  context)

(defun context-cancelled-p (context)
  "Return true when CONTEXT's cancellation token is cancelled."
  (check-type context context)
  (ailh-platform:cancellation-token-cancelled-p
   (context-cancellation-token context)))

(defun context-metadata (context)
  "Return a detached structured metadata plist for CONTEXT."
  (check-type context context)
  (list :id (context-id context)
        :runtime-id (context-runtime-id context)
        :execution-id (context-execution-id context)
        :plugin-id (context-plugin-id context)
        :active-scope (context-active-scope context)
        :cancelled-p (context-cancelled-p context)
        :trace-id (context-trace-id context)
        :correlation-id (context-correlation-id context)
        :span-id (context-span-id context)))

(defun %context-metadata-snapshot (context)
  (list :runtime-id (context-runtime-id context)
        :execution-id (context-execution-id context)
        :plugin-id (context-plugin-id context)
        :active-scope (context-active-scope context)
        :cancellation-token (context-cancellation-token context)
        :trace-id (context-trace-id context)
        :correlation-id (context-correlation-id context)
        :span-id (context-span-id context)
        :diagnostics-sink (context-diagnostics-sink context)))

(defun %snapshot-context (context)
  "Return a detached structured metadata snapshot of CONTEXT."
  (check-type context context)
  (%context-metadata-snapshot context))

(defun %restore-context (context snapshot)
  "Restore structured metadata fields of CONTEXT from SNAPSHOT."
  (check-type context context)
  (setf (context-runtime-id context) (getf snapshot :runtime-id)
        (context-execution-id context) (getf snapshot :execution-id)
        (context-plugin-id context) (getf snapshot :plugin-id)
        (context-active-scope context) (getf snapshot :active-scope)
        (context-cancellation-token context) (getf snapshot :cancellation-token)
        (context-trace-id context) (getf snapshot :trace-id)
        (context-correlation-id context) (getf snapshot :correlation-id)
        (context-span-id context) (getf snapshot :span-id)
        (context-diagnostics-sink context) (getf snapshot :diagnostics-sink))
  context)

(defun %context-copy-entries (target source &key (include-inherited t))
  "Copy structured execution metadata from SOURCE into TARGET."
  (declare (ignore include-inherited))
  (check-type target context)
  (check-type source context)
  (setf (context-runtime-id target) (context-runtime-id source)
        (context-execution-id target) (context-execution-id source)
        (context-plugin-id target) (context-plugin-id source)
        (context-active-scope target) (context-active-scope source)
        (context-trace-id target) (context-trace-id source)
        (context-correlation-id target) (context-correlation-id source)
        (context-span-id target) (context-span-id source)
        (context-diagnostics-sink target) (context-diagnostics-sink source))
  target)

(defun context-dispose (context)
  "Dispose CONTEXT, child contexts, and cancel its cancellation token.

Children are disposed in reverse creation order. Disposal is idempotent and
detaches CONTEXT from its parent; returns CONTEXT."
  (check-type context context)
  (let ((children '()))
    (with-lock ((%context-lock context))
      (when (%context-disposed-p context)
        (return-from context-dispose context))
      (setf (%context-disposed-p context) t
            children (reverse (copy-list (%context-children context)))
            (%context-children context) '()))
    (ailh-platform:cancel-cancellation-token
     (context-cancellation-token context)
     "Context was disposed.")
    (dolist (child children)
      (context-dispose child))
    (let ((parent (context-parent context)))
      (when parent
        (with-lock ((%context-lock parent))
          (unless (%context-disposed-p parent)
            (setf (%context-children parent)
                  (remove context (%context-children parent) :test #'eq))))))
    context))

(defun current-context ()
  "Return the dynamically bound execution context, or NIL."
  *current-context*)

(defmacro with-context ((var &rest initargs) &body body)
  "Execute BODY with VAR bound to a fresh CONTEXT, disposing it afterwards."
  `(let* ((,var (make-context ,@initargs))
          (*current-context* ,var))
     (unwind-protect
          (progn ,@body)
       (context-dispose ,var))))
