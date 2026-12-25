(in-package #:ailh-kernel)

(defclass event-contract ()
  ()
  (:documentation "Protocol mixin for event descriptors stored in an EVENT-CONTRACT-REGISTRY.

Foundation event descriptors subclass this mixin and implement
EVENT-CONTRACT-TYPE and VALIDATE-EVENT-CONTRACT-DISPATCH so kernel dispatch can
enforce descriptor mode and payload contracts without depending on the
foundation event catalog package."))

(defgeneric event-contract-type (contract)
  (:documentation "Return the non-nil symbol event type described by CONTRACT."))

(defgeneric validate-event-contract-dispatch (contract type mode payload)
  (:documentation "Validate a dispatch of TYPE in MODE with PAYLOAD against CONTRACT.

Implementations signal a structured error before listeners run when the mode or
payload violates the descriptor contract.")
  (:method ((contract event-contract) type mode payload)
    (declare (ignore contract type mode payload))
    nil))

(defclass event-contract-registry ()
  ((contracts :initform (make-hash-table :test #'eq)
              :reader %event-contract-registry-contracts)
   (parent :initarg :parent
           :initform nil
           :accessor %event-contract-registry-parent)
   (isolated-p :initarg :isolated
               :initform nil
               :reader %event-contract-registry-isolated-p)
   (name :initarg :name
         :initform nil
         :reader event-contract-registry-name))
  (:documentation "Unified registry of event contracts/descriptors.

A registry may inherit contracts from a PARENT host, kernel, or scope registry.
When ISOLATED is true it remains linked to its parent for ownership/diagnostics
but performs no parent fallback for contract lookup."))

(defvar *default-event-contract-registry*
  (make-instance 'event-contract-registry :name :event-host)
  "Process-wide host-level event contract catalog inherited by default registries.")

(defun default-event-contract-registry ()
  "Return the process-wide host-level event contract registry."
  *default-event-contract-registry*)

(defun event-contract-registry-p (object)
  "Return true when OBJECT is an EVENT-CONTRACT-REGISTRY."
  (typep object 'event-contract-registry))

(defun event-contract-registry-isolated-p (registry)
  "Return true when REGISTRY stops contract lookup at its boundary."
  (check-type registry event-contract-registry)
  (%event-contract-registry-isolated-p registry))

(defun make-event-contract-registry (&key parent (isolated nil)
                                          (inherit-default-contracts t) name)
  "Create an event contract registry.

When PARENT is supplied it is used as the lookup parent. Otherwise, when
INHERIT-DEFAULT-CONTRACTS is true (the default), the process-wide default host
contract registry is used as parent. Pass :INHERIT-DEFAULT-CONTRACTS NIL to
create an isolated catalog with no host parent. ISOLATED true stops lookup at
this registry even when a parent link is retained."
  (check-type parent (or null event-contract-registry))
  (check-type isolated boolean)
  (let ((resolved-parent
          (or parent
              (and inherit-default-contracts
                   *default-event-contract-registry*))))
    (when (and parent isolated)
      ;; Parent is retained for diagnostics/ownership inspection, but lookup
      ;; stops at this registry.
      nil)
    (make-instance 'event-contract-registry
                   :parent resolved-parent
                   :isolated isolated
                   :name name)))

(defun %event-contract-registry-lookup-parent (registry)
  (unless (%event-contract-registry-isolated-p registry)
    (%event-contract-registry-parent registry)))

(defun %event-contract-registry-find-local-entry (registry type)
  (gethash type (%event-contract-registry-contracts registry)))

(defun find-event-contract (registry type)
  "Return the EVENT-CONTRACT for TYPE visible from REGISTRY, or NIL.

Lookup walks the parent chain unless REGISTRY is an isolated registry."
  (check-type registry event-contract-registry)
  (unless (and type (symbolp type))
    (error 'invalid-event
           :reason (format nil "Event contract type must be a non-nil symbol, got ~S."
                           type)))
  (loop for current = registry then (%event-contract-registry-lookup-parent current)
        while current
        do (let ((entry (%event-contract-registry-find-local-entry current type)))
             (when entry
               (return-from find-event-contract (getf entry :descriptor))))
        finally (return nil)))

(defun event-contract-registry-types (registry &key (include-inherited t))
  "Return sorted event contract type symbols visible from REGISTRY.

When INCLUDE-INHERITED is true (the default), contract-parent types are
included according to registry isolation; otherwise only local registrations
are returned."
  (check-type registry event-contract-registry)
  (let ((types '()))
    (loop for current = registry then (%event-contract-registry-lookup-parent current)
          while current
          do (maphash (lambda (type entry)
                        (declare (ignore entry))
                        (pushnew type types :test #'eq))
                      (%event-contract-registry-contracts current))
             (unless include-inherited
               (return)))
    (sort types #'string< :key #'symbol-name)))

(defun event-contract-registry-count (registry &key (include-inherited nil))
  "Return the number of event contracts visible from REGISTRY."
  (length (event-contract-registry-types registry
                                         :include-inherited include-inherited)))

(defun %event-contract-registry-dispose (registry)
  "Clear local registrations of REGISTRY and detach it from lookup parents."
  (when registry
    (check-type registry event-contract-registry)
    (clrhash (%event-contract-registry-contracts registry))
    (setf (%event-contract-registry-parent registry) nil))
  registry)

(defun %copy-event-contract-registry-entries (source target &key (include-inherited t))
  "Copy effective contracts from SOURCE into TARGET without creating effects."
  (check-type source event-contract-registry)
  (check-type target event-contract-registry)
  (let ((table (%event-contract-registry-contracts target)))
    (dolist (type (event-contract-registry-types
                   source :include-inherited include-inherited))
      (let ((contract (find-event-contract source type)))
        (when contract
          (setf (gethash type table)
                (list :descriptor contract
                      :type type
                      :scope nil
                      :owner nil
                      :effect nil)))))
    target))

;;; Context-level event contract registry binding

(defun context-bind-event-contract-registry (context registry)
  "Bind REGISTRY as CONTEXT's local authoritative event contract registry."
  (check-type context context)
  (check-type registry event-contract-registry)
  (with-lock ((%context-lock context))
    (%context-live-p context 'context-bind-event-contract-registry)
    (setf (%context-local-event-contract-registry context) registry))
  context)

(defun context-event-contract-registry (context)
  "Return the event contract registry associated with CONTEXT, or NIL.

Lookup walks context ancestors unless a context is isolated."
  (check-type context context)
  (loop for current = context then (%context-lookup-parent current)
        while current
        for registry = (%context-local-event-contract-registry current)
        when registry do (return registry)))

(defun ensure-context-event-contract-registry (context)
  "Return CONTEXT's bound event contract registry, creating one when absent.

A root/isolated context receives a local registry; child contexts inherit an
ancestor binding when one exists. Returns the effective registry."
  (check-type context context)
  (or (context-event-contract-registry context)
      (let ((registry
              (make-event-contract-registry
               :isolated (context-isolated-p context)
               :inherit-default-contracts (not (context-isolated-p context))
               :name (if (context-isolated-p context)
                         :context-isolated
                         :context))))
        (context-bind-event-contract-registry context registry)
        registry)))
