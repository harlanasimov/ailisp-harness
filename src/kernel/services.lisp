(in-package #:ailh-kernel)

(declaim (ftype (function (t t t) t)
                %protected-service-internal-overlay-allowed-p))

(declaim (ftype (function (t t t t) t)
                %enforce-protected-service-provision))

(declaim (ftype (function (t t &rest t) t) kernel-authorize))
(declaim (ftype (function (t t) (or null t)) kernel-find-plugin))

;;; Active plugin scope bindings (bound dynamically by the kernel lifecycle)

(defvar *current-kernel* nil
  "Kernel currently invoking a plugin lifecycle or helper.")

(defvar *current-plugin-id* nil
  "Plugin id currently executing a lifecycle method.")

(defvar *current-plugin-scope* nil
  "Plugin scope bound while a plugin lifecycle method is running.")

(defparameter +missing-service-definition+ (list :missing-service-definition)
  "Sentinel cached in child registry effective-definition lookups for absence.")

(defclass service-registry ()
  ((parent :initarg :parent
           :initform nil
           :reader service-registry-parent)
   (children :initform '()
             :accessor %service-registry-children)
   (detached-p :initform nil
               :accessor %service-registry-detached-p)
   (isolated-p :initarg :isolated
               :initform nil
               :reader %service-registry-isolated-p)
   (definitions :initform (make-hash-table :test #'eq)
                :reader %service-registry-definitions)
   (order :initform '()
          :accessor %service-registry-order)
   (listeners :initform '()
              :accessor %service-registry-listeners)
   (listener-errors :initform '()
                    :accessor %service-registry-listener-errors)
   (kernel :initarg :kernel
           :initform nil
           :accessor %service-registry-kernel)
   (definition-cache :initform (make-hash-table :test #'eq)
                     :reader %service-registry-definition-cache)
   (cache-generation :initform 0
                     :accessor %service-registry-cache-generation)
   (authorizer :initarg :authorize
               :initform nil
               :reader service-registry-authorizer)
   (lock :initform (make-lock :name "service-registry")
         :reader %service-registry-lock))
  (:documentation "Registry of named services with explicit dependency injection.

A registry may have a PARENT registry. Local definitions shadow parent
definitions for lookups and resolution without mutating the parent; removing
or disposing local definitions restores parent lookup. An isolated registry is
a strict lookup boundary and does not fall back to its parent."))

(defun make-service-registry (&key parent definitions (isolated nil) authorize)
  "Create an empty service registry, optionally inheriting from PARENT.

DEFINITIONS is optional; use SERVICE-REGISTRY-REGISTER to add services.
When ISOLATED is true, the registry remains linked to PARENT for ownership and
kernel inheritance but does not fall back to parent definitions."
  (check-type parent (or null service-registry))
  (check-type isolated boolean)
  (check-type authorize (or null function))
  (when definitions
    (error 'invalid-service-definition
           :reason "Use SERVICE-REGISTRY-REGISTER to add service definitions."))
  (let ((registry (make-instance 'service-registry
                                 :parent parent
                                 :isolated isolated
                                 :authorize authorize
                                 :kernel (and parent (%service-registry-kernel parent)))))
    (when parent
      (with-lock ((%service-registry-lock parent))
        (setf (%service-registry-children parent)
              (append (%service-registry-children parent) (list registry)))))
    registry))

(defun service-registry-isolated-p (registry)
  "Return true when REGISTRY is a strict isolation boundary."
  (check-type registry service-registry)
  (with-lock ((%service-registry-lock registry))
    (%service-registry-isolated-p registry)))

(defun %service-registry-lookup-parent (registry)
  (unless (%service-registry-isolated-p registry)
    (service-registry-parent registry)))

(defun %service-registry-chain (registry)
  "Return REGISTRY's lookup chain ordered from isolation root to REGISTRY."
  (let ((chain '()))
    (loop for current = registry then (service-registry-parent current)
          while current
          do (push current chain)
             (when (%service-registry-isolated-p current)
               (return)))
    chain))

(defun %service-registry-child-registries (registry)
  (with-lock ((%service-registry-lock registry))
    (copy-list (%service-registry-children registry))))

(defun %service-registry-descendants (registry)
  (let ((seen '())
        (queue (list registry)))
    (loop while queue
          do (let ((current (pop queue)))
               (dolist (child (%service-registry-child-registries current))
                 (unless (member child seen :test #'eq)
                   (push child seen)
                   (push child queue)))))
    seen))

(defun %service-registry-local-definition (registry id)
  (with-lock ((%service-registry-lock registry))
    (gethash id (%service-registry-definitions registry))))

(defun %service-definition-cache-get (definition registry)
  (with-lock ((%service-definition-cache-lock definition))
    (gethash registry (%service-definition-cache definition))))

(defun %service-definition-cache-set (definition registry value)
  (with-lock ((%service-definition-cache-lock definition))
    (setf (gethash registry (%service-definition-cache definition)) value))
  value)

(defun %service-definition-cache-clear (definition registry)
  (with-lock ((%service-definition-cache-lock definition))
    (remhash registry (%service-definition-cache definition)))
  definition)

(defun %service-registry-detach (registry)
  "Detach REGISTRY from its parent's cache-invalidation children list."
  (let ((parent (service-registry-parent registry)))
    (when parent
      (with-lock ((%service-registry-lock parent))
        (setf (%service-registry-children parent)
              (remove registry (%service-registry-children parent)
                      :test #'eq))))
    (with-lock ((%service-registry-lock registry))
      (clrhash (%service-registry-definition-cache registry))
      (incf (%service-registry-cache-generation registry)))
    (setf (%service-registry-detached-p registry) t))
  registry)

(defun %service-registry-clear-cache (registry)
  "Invalidate singleton and effective-definition caches for REGISTRY and descendants."
  (dolist (target (cons registry (%service-registry-descendants registry)))
    (with-lock ((%service-registry-lock target))
      (clrhash (%service-registry-definition-cache target))
      (incf (%service-registry-cache-generation target)))
    (dolist (current (%service-registry-chain target))
      (let ((definitions '()))
        (with-lock ((%service-registry-lock current))
          (maphash (lambda (id definition)
                     (declare (ignore id))
                     (push definition definitions))
                   (%service-registry-definitions current)))
        (dolist (definition definitions)
          (%service-definition-cache-clear definition target))))))

(defun %normalize-service-factory (factory)
  (cond
    ((functionp factory) factory)
    ((and factory (symbolp factory) (fboundp factory)) (symbol-function factory))
    (t nil)))

(defun %service-contract-version-valid-p (version)
  (and (stringp version)
       (plusp (length version))
       (every (lambda (character)
                (or (digit-char-p character) (char= character #\.)))
              version)))

(defun %service-contract-major-version (version)
  (let ((dot (position #\. version)))
    (parse-integer (if dot (subseq version 0 dot) version))))

(defun service-contract-version-compatible-p (available required)
  "Return true when AVAILABLE contract version satisfies REQUIRED.

Both versions are dotted numeric strings. The major version must match and
AVAILABLE must be greater than or equal to REQUIRED."
  (unless (and (%service-contract-version-valid-p available)
               (%service-contract-version-valid-p required))
    (return-from service-contract-version-compatible-p nil))
  (and (= (%service-contract-major-version available)
          (%service-contract-major-version required))
       (>= (compare-versions available required) 0)))

(defun %service-registry-add-listener (registry listener)
  (check-type registry service-registry)
  (check-type listener function)
  (with-lock ((%service-registry-lock registry))
    (setf (%service-registry-listeners registry)
          (append (%service-registry-listeners registry) (list listener))))
  listener)

(defun %service-registry-authorize
    (registry operation service-id &key context owner reason)
  (let ((authorizer (service-registry-authorizer registry))
        (kernel (%service-registry-kernel registry)))
    (when authorizer
      (let ((decision
              (funcall authorizer
                       (list :operation operation
                             :service-id service-id
                             :owner owner
                             :context context
                             :reason reason))))
        (unless decision
          (error 'service-authorization-denied
                 :service-id service-id
                 :operation operation
                 :reason (or reason
                             "Service registry authorizer denied the operation.")))))
    (when kernel
      (kernel-authorize kernel operation
                        :service-id service-id
                        :owner owner
                        :context context
                        :reason reason
                        :service-registry registry)))
  t)

(defun %service-registry-notify-listeners (registry type id definition
                                           &key previous-contract-version
                                             previous-owner previous-state)
  (when definition
    (let* ((change (list :type type
                         :state (service-definition-state definition)
                         :id id
                         :contract-version
                         (service-definition-contract-version definition)
                         :contract (service-definition-contract definition)
                         :interface (service-definition-interface definition)
                         :owner (service-definition-owner definition)
                         :previous-contract-version previous-contract-version
                         :previous-owner previous-owner
                         :previous-state previous-state))
           (listeners
             (with-lock ((%service-registry-lock registry))
               (copy-list (%service-registry-listeners registry)))))
      (dolist (listener listeners)
        (handler-case
            (funcall listener change)
          (error (condition)
            (with-lock ((%service-registry-lock registry))
              (setf (%service-registry-listener-errors registry)
                    (append (%service-registry-listener-errors registry)
                            (list (list :listener listener
                                        :condition condition
                                        :change change))))))))
      change)))

(defun %service-transition-allowed-p (from to)
  (or (eq to :failed)
      (member to (cdr (assoc from +service-state-transitions+)) :test #'eq)))

(defun %service-definition-transition
    (registry definition new-state &key operation notify (condition nil))
  (let ((current (service-definition-state definition)))
    (when (eq current new-state)
      (return-from %service-definition-transition definition))
    (unless (%service-transition-allowed-p current new-state)
      (error 'invalid-service-state-transition
             :service-id (service-definition-id definition)
             :from-state current
             :to-state new-state
             :operation operation))
    (with-lock ((%service-definition-lock definition))
      (setf (%service-definition-state definition) new-state
            (%service-definition-state-history definition)
            (append (%service-definition-state-history definition)
                    (list new-state)))
      (when (eq new-state :failed)
        (setf (%service-definition-failure-condition definition)
              (or condition (%service-definition-failure-condition definition)))))
    (when notify
      (%service-registry-notify-listeners registry new-state
                                          (service-definition-id definition)
                                          definition
                                          :previous-state current))
    definition))

(defun %service-definition-mark-failed (registry definition operation condition)
  (when (and (typep definition 'service-definition)
             (not (eq (service-definition-state definition) :failed)))
    (%service-definition-transition registry definition :failed
                                    :operation operation
                                    :condition condition
                                    :notify t)
    (%service-registry-clear-cache registry))
  (error condition))

(defun %service-definition-mark-unregistered (registry definition)
  (with-lock ((%service-definition-lock definition))
    (let ((current (%service-definition-state definition)))
      (unless (eq current :unregistered)
        (when (eq current :available)
          (setf (%service-definition-state definition) :unavailable
                (%service-definition-state-history definition)
                (append (%service-definition-state-history definition)
                        (list :unavailable))))
        (setf (%service-definition-state definition) :unregistered
              (%service-definition-state-history definition)
              (append (%service-definition-state-history definition)
                      (list :unregistered))))))
  (%service-registry-notify-listeners registry :unregistered
                                      (service-definition-id definition)
                                      definition)
  definition)

(defun %service-registry-remove-local (registry id definition)
  (let ((removed nil))
    (with-lock ((%service-registry-lock registry))
      (let ((current (gethash id (%service-registry-definitions registry))))
        (when (eq current definition)
          (remhash id (%service-registry-definitions registry))
          (setf (%service-registry-order registry)
                (remove id (%service-registry-order registry) :test #'eq))
          (setf removed t))))
    (when removed
      (%service-registry-clear-cache registry)
      (%service-definition-mark-unregistered registry definition))
    removed))

(defun %service-registry-dispose-local (registry)
  "Remove all local definitions from REGISTRY, restoring parent lookup."
  (check-type registry service-registry)
  (let ((entries '()))
    (with-lock ((%service-registry-lock registry))
      (dolist (id (%service-registry-order registry))
        (let ((definition (gethash id (%service-registry-definitions registry))))
          (when definition
            (push (cons id definition) entries))))
      (clrhash (%service-registry-definitions registry))
      (setf (%service-registry-order registry) '()))
    (setf entries (nreverse entries))
    (%service-registry-clear-cache registry)
    (dolist (entry entries)
      (%service-definition-mark-unregistered registry (cdr entry)))
    (length entries)))

(defun %service-dependency-constraint-p (available declaration)
  (let ((contract-version (getf declaration :contract-version))
        (min-version (getf declaration :min-version))
        (max-version (getf declaration :max-version)))
    (and (or (null contract-version)
             (service-contract-version-compatible-p
              available contract-version))
         (or (null min-version)
             (>= (compare-versions available min-version) 0))
         (or (null max-version)
             (<= (compare-versions available max-version) 0)))))

(defun %service-dependency-constraint-description (declaration)
  (or (getf declaration :contract-version)
      (let ((min (getf declaration :min-version))
            (max (getf declaration :max-version)))
        (cond
          ((and min max) (format nil ">=~A <=~A" min max))
          (min (format nil ">=~A" min))
          (max (format nil "<=~A" max))
          (t "1.0")))))

(defun %service-owner-plugin-inactive-p (registry definition)
  "Return true when DEFINITION's owning plugin is deactivating or inactive."
  (let ((kernel (%service-registry-kernel registry))
        (owner (service-definition-owner definition)))
    (when (and kernel owner)
      (let ((plugin (kernel-find-plugin kernel owner)))
        (and plugin
             (member (plugin-state plugin)
                     '(:deactivating :stopped :unloaded :failed)
                     :test #'eq))))))

(defun %service-definition-resolvable-p (registry definition)
  "Return true when DEFINITION is AVAILABLE and its owner permits access."
  (and definition
       (service-definition-available-p definition)
       (not (%service-owner-plugin-inactive-p registry definition))))

(defun %find-service-dependency-cycle (registry id &optional (path '()))
  (if (member id path :test #'eq)
      (append (reverse path) (list id))
      (let ((definition (service-registry-find registry id)))
        (when definition
          (loop for declaration in
                  (%service-definition-required-dependency-declarations definition)
                for dependency = (getf declaration :id)
                for cycle = (%find-service-dependency-cycle
                             registry dependency (cons id path))
                when cycle return cycle)))))

(defun %validate-service-dependency-declarations
    (registry service-id required-declarations optional-declarations
     &key require-available)
  (dolist (declaration required-declarations)
    (let* ((dependency-id (getf declaration :id))
           (dependency (service-registry-find registry dependency-id)))
      (unless dependency
        (error 'missing-service-dependency
               :service-id service-id
               :dependency dependency-id))
      (when (and require-available
                 (not (%service-definition-resolvable-p registry dependency)))
        (error 'service-unavailable
               :service-id dependency-id
               :state (if (%service-owner-plugin-inactive-p
                           registry dependency)
                          :unavailable
                          (service-definition-state dependency))))
      (let ((available-version
              (service-definition-contract-version dependency)))
        (unless (%service-dependency-constraint-p available-version declaration)
          (error 'service-compatibility-error
                 :service-id service-id
                 :dependency dependency-id
                 :required-version
                 (%service-dependency-constraint-description declaration)
                 :actual-version available-version
                 :reason
                 (format nil "Required dependency ~S version ~A does not satisfy ~A."
                         dependency-id available-version
                         (%service-dependency-constraint-description declaration)))))))
  (dolist (declaration optional-declarations)
    (let* ((dependency-id (getf declaration :id))
           (dependency (service-registry-find registry dependency-id)))
      (when dependency
        (let ((available-version
                (service-definition-contract-version dependency)))
          (unless (%service-dependency-constraint-p available-version declaration)
            (error 'service-compatibility-error
                   :service-id service-id
                   :dependency dependency-id
                   :required-version
                   (%service-dependency-constraint-description declaration)
                   :actual-version available-version
                   :reason
                   (format nil "Optional dependency ~S version ~A does not satisfy ~A."
                           dependency-id available-version
                           (%service-dependency-constraint-description declaration))))))))
  t)

(defun %find-service-dependency-cycle-with-override
    (registry id override-declarations &optional (path '()))
  (if (member id path :test #'eq)
      (append (reverse path) (list id))
      (let* ((definition (service-registry-find registry id))
             (declarations
               (if (and definition (eq (service-definition-id definition) id)
                        override-declarations)
                   override-declarations
                   (and definition
                        (%service-definition-required-dependency-declarations
                         definition)))))
        (when declarations
          (loop for declaration in declarations
                for dependency = (getf declaration :id)
                for cycle = (%find-service-dependency-cycle-with-override
                             registry dependency nil (cons id path))
                when cycle return cycle)))))

(defun %validate-service-definition-dependencies
    (registry definition &key require-available)
  (let ((service-id (service-definition-id definition)))
    (%validate-service-dependency-declarations
     registry service-id
     (%service-definition-required-dependency-declarations definition)
     (%service-definition-optional-dependency-declarations definition)
     :require-available require-available)
    (let ((cycle (%find-service-dependency-cycle-with-override
                  registry service-id
                  (%service-definition-required-dependency-declarations
                   definition))))
      (when cycle
        (error 'service-dependency-cycle :service-ids cycle)))
    t))

(defun %require-local-service-definition (registry id)
  (or (%service-registry-local-definition registry id)
      (error 'unknown-service :service-id id)))

(defun service-registry-state (registry id)
  "Return service ID's lifecycle state as visible from REGISTRY."
  (check-type registry service-registry)
  (let ((definition (service-registry-find registry id)))
    (unless definition
      (error 'unknown-service :service-id id))
    (service-definition-state definition)))

(defun service-registry-available-p (registry id)
  "Return true when local service ID exists and is AVAILABLE."
  (check-type registry service-registry)
  (let ((definition (service-registry-find registry id)))
    (%service-definition-resolvable-p registry definition)))

(defun service-available-p (registry id)
  "Alias for SERVICE-REGISTRY-AVAILABLE-P."
  (service-registry-available-p registry id))

(defun service-registry-initialize (registry id)
  "Initialize service ID, validating declared dependencies and cycles."
  (check-type registry service-registry)
  (let ((definition (%require-local-service-definition registry id)))
    (%service-registry-authorize registry :initialize id
                                 :owner (service-definition-owner definition))
    (unless (eq (service-definition-state definition) :registered)
      (error 'invalid-service-state-transition
             :service-id id
             :from-state (service-definition-state definition)
             :to-state :initialized
             :operation 'service-registry-initialize))
    (handler-case
        (progn
          (%validate-service-definition-dependencies
           registry definition :require-available nil)
          (%service-definition-transition
           registry definition :initialized
           :operation 'service-registry-initialize :notify t)
          (%service-registry-clear-cache registry)
          definition)
      (error (condition)
        (unless (typep condition 'invalid-service-state-transition)
          (%service-definition-mark-failed
           registry definition 'service-registry-initialize condition))
        (error condition)))))

(defun service-registry-activate (registry id)
  "Activate service ID into AVAILABLE state after dependency validation."
  (check-type registry service-registry)
  (let ((definition (%require-local-service-definition registry id)))
    (%service-registry-authorize registry :activate id
                                 :owner (service-definition-owner definition))
    (unless (member (service-definition-state definition)
                    '(:initialized :unavailable) :test #'eq)
      (error 'invalid-service-state-transition
             :service-id id
             :from-state (service-definition-state definition)
             :to-state :available
             :operation 'service-registry-activate))
    (handler-case
        (progn
          (%validate-service-definition-dependencies
           registry definition :require-available t)
          (%service-definition-transition
           registry definition :available
           :operation 'service-registry-activate :notify t)
          (%service-registry-clear-cache registry)
          definition)
      (error (condition)
        (unless (typep condition 'invalid-service-state-transition)
          (%service-definition-mark-failed
           registry definition 'service-registry-activate condition))
        (error condition)))))

(defun service-registry-deactivate (registry id)
  "Move AVAILABLE service ID to UNAVAILABLE, making it unresolvable."
  (check-type registry service-registry)
  (let ((definition (%require-local-service-definition registry id)))
    (%service-registry-authorize registry :deactivate id
                                 :owner (service-definition-owner definition))
    (unless (eq (service-definition-state definition) :available)
      (error 'invalid-service-state-transition
             :service-id id
             :from-state (service-definition-state definition)
             :to-state :unavailable
             :operation 'service-registry-deactivate))
    (%service-registry-clear-cache registry)
    (%service-definition-transition
     registry definition :unavailable
     :operation 'service-registry-deactivate :notify t)
    definition))

(defun service-registry-fail (registry id &optional condition)
  "Mark service ID FAILED, preventing resolution until unregistered/recovered."
  (check-type registry service-registry)
  (let ((definition (%require-local-service-definition registry id)))
    (%service-registry-authorize registry :fail id
                                 :owner (service-definition-owner definition)
                                 :reason (and condition (princ-to-string condition)))
    (%service-registry-clear-cache registry)
    (when (not (eq (service-definition-state definition) :failed))
      (%service-definition-transition
       registry definition :failed
       :operation 'service-registry-fail
       :condition condition :notify t))
    definition))

(defun %normalize-service-designator (value label)
  (unless (or (null value) (symbolp value) (stringp value))
    (error 'invalid-service-definition
           :reason (format nil "~A must be NIL, a symbol, or a string, got ~S."
                           label value)))
  value)

(defun service-registry-register
    (registry id &key dependencies required-dependencies optional-dependencies
                 dependency-requirements inject factory
                 (value nil value-supplied-p) (scope :singleton) owner
                 contract interface implementation
                 (version nil version-supplied-p)
                 (contract-version nil contract-version-supplied-p)
                 configuration metadata
                 (auto-activate t) (own-resource-p t))
  "Register a service definition ID in REGISTRY and return an EFFECT that
unregisters it when disposed.

DEPENDENCIES/REQUIRED-DEPENDENCIES declare required dependencies and
OPTIONAL-DEPENDENCIES declare optional dependencies. Entries may be symbols or
property lists with :ID and optional :CONTRACT-VERSION/:VERSION/:MIN-VERSION/
:MAX-VERSION constraints. DEPENDENCY-REQUIREMENTS accepts entries carrying a
:REQUIRED boolean. INJECT maps factory argument keys to dependency ids; by
default every dependency is injected under its own id. FACTORY is called with
(DEPENDENCY-PLIST CONTEXT) and VALUE supplies a constant service; specify
exactly one. SCOPE is :SINGLETON (cached first resolution) or :TRANSIENT.
OWNER identifies the owning plugin/runtime component. CONTRACT, INTERFACE,
IMPLEMENTATION, CONTRACT-VERSION/VERSION, CONFIGURATION, and METADATA describe
the service definition. AUTO-ACTIVATE defaults true and advances a validly
formed definition through :REGISTERED -> :INITIALIZED -> :AVAILABLE without
eager dependency validation; pass NIL for explicit lifecycle operations.

When OWN-RESOURCE-P is true and a resource owner is active, the returned
resource is also owned by that owner."
  (check-type registry service-registry)
  (unless (and id (symbolp id))
    (error 'invalid-service-definition
           :reason (format nil "Service id must be a non-nil symbol, got ~S." id)))
  (let* ((effective-contract-version
           (cond
             ((and version-supplied-p contract-version-supplied-p
                   (not (string= version contract-version)))
              (error 'invalid-service-definition
                     :reason (format nil "Conflicting service :VERSION ~S and :CONTRACT-VERSION ~S."
                                     version contract-version)))
             (version-supplied-p version)
             (contract-version-supplied-p contract-version)
             (t "1.0"))))
    (%validate-service-version effective-contract-version "Service contract version")
    (let ((kernel (%service-registry-kernel registry)))
      (%service-registry-authorize registry :register id
                                   :owner owner
                                   :context (and kernel (kernel-context kernel)))
      (when (and kernel
                 (not (%protected-service-internal-overlay-allowed-p
                       kernel id registry)))
        (%enforce-protected-service-provision kernel id
                                              effective-contract-version
                                              *current-plugin-id*)))
    (when (%service-registry-local-definition registry id)
      (error 'duplicate-service :service-id id))
    (unless (member scope '(:singleton :transient) :test #'eq)
      (error 'invalid-service-definition
             :reason (format nil "Service scope must be :SINGLETON or :TRANSIENT, got ~S."
                             scope)))
    (let* ((raw-factory factory)
           (factory (when raw-factory (%normalize-service-factory raw-factory))))
      (when (and raw-factory (null factory))
        (error 'invalid-service-definition
               :reason (format nil "Service factory must be a function or fbound symbol, got ~S."
                               raw-factory)))
      (when (and factory value-supplied-p)
        (error 'invalid-service-definition
               :reason "Specify exactly one of :FACTORY or :VALUE for a service."))
      (when (and (null factory) (not value-supplied-p))
        (error 'invalid-service-definition
               :reason "Service definition requires :FACTORY or :VALUE."))
      (dolist (entry (list (cons ":DEPENDENCIES" dependencies)
                           (cons ":REQUIRED-DEPENDENCIES"
                                 required-dependencies)
                           (cons ":OPTIONAL-DEPENDENCIES"
                                 optional-dependencies)
                           (cons ":DEPENDENCY-REQUIREMENTS"
                                 dependency-requirements)))
        (unless (or (null (cdr entry)) (listp (cdr entry)))
          (error 'invalid-service-definition
                 :reason (format nil "Service ~A must be a list, got ~S."
                                 (car entry) (cdr entry)))))
      (let* ((requirements
               (%normalize-service-dependency-requirements
                (or dependency-requirements '())))
             (raw-required (append (or dependencies '())
                                   (or required-dependencies '())))
             (raw-optional (copy-list (or optional-dependencies '())))
             (validated-requirements
               (mapcar (lambda (entry)
                         (let ((required-p (getf entry :required t))
                               (copy (copy-tree entry)))
                           (remf copy :required)
                           (list required-p copy)))
                       requirements)))
        (dolist (req validated-requirements)
          (if (first req)
              (setf raw-required (append raw-required (list (second req))))
              (setf raw-optional (append raw-optional (list (second req))))))
        (multiple-value-bind (required-declarations optional-declarations)
            (%validate-service-dependencies raw-required raw-optional)
          (let ((required-ids (%dependency-declaration-ids required-declarations))
                (optional-ids (%dependency-declaration-ids optional-declarations)))
            (let ((seen '()))
              (dolist (dep-id (append required-ids optional-ids))
                (when (member dep-id seen :test #'eq)
                  (error 'invalid-service-definition
                         :reason (format nil "Duplicate service dependency ~S." dep-id)))
                (push dep-id seen)))
            (let* ((inject (%normalize-service-inject
                            inject required-ids optional-ids))
                   (resolved-contract
                     (%normalize-service-designator
                      (or contract interface id) "Service contract"))
                   (resolved-interface
                     (%normalize-service-designator
                      (or interface contract id) "Service interface"))
                   (resolved-implementation
                     (or implementation
                         (if value-supplied-p value factory)))
                   (resolved-configuration
                     (%normalize-service-metadata-plist configuration
                                                       ":CONFIGURATION"))
                   (resolved-metadata
                     (%normalize-service-metadata-plist metadata ":METADATA"))
                   (definition
                     (make-instance 'service-definition
                                    :id id
                                    :dependencies required-ids
                                    :required-dependency-declarations
                                    required-declarations
                                    :optional-dependency-declarations
                                    optional-declarations
                                    :inject inject
                                    :factory factory
                                    :value value
                                    :value-supplied-p value-supplied-p
                                    :scope scope
                                    :owner owner
                                    :contract resolved-contract
                                    :interface resolved-interface
                                    :implementation resolved-implementation
                                    :contract-version effective-contract-version
                                    :configuration resolved-configuration
                                    :metadata resolved-metadata
                                    :state :registered
                                    :state-history '(:registered)))
                   (effect (make-scope-resource
                            (lambda ()
                              (%service-registry-remove-local
                               registry id definition))
                            :description (format nil "service ~S" id)
                            :owner owner)))
              (with-lock ((%service-registry-lock registry))
                (when (nth-value 1 (gethash id (%service-registry-definitions registry)))
                  (error 'duplicate-service :service-id id))
                (setf (gethash id (%service-registry-definitions registry)) definition)
                (setf (%service-registry-order registry)
                      (append (%service-registry-order registry) (list id))))
              (%service-registry-clear-cache registry)
              (%service-registry-notify-listeners registry :registered id definition)
              (when auto-activate
                (%service-definition-transition
                 registry definition :initialized
                 :operation 'service-registry-register :notify t)
                (%service-definition-transition
                 registry definition :available
                 :operation 'service-registry-register :notify t))
              (when own-resource-p
                (own-resource-in-current-owner effect))
              effect)))))))

(defun service-definition-value-supplied-p (definition)
  "Return true when DEFINITION supplies a constant :VALUE rather than a factory."
  (check-type definition service-definition)
  (%service-definition-value-supplied-p definition))

(defun %service-registry-find-uncached (registry id)
  (loop for current = registry then (%service-registry-lookup-parent current)
        while current
        do (multiple-value-bind (definition found-p)
               (with-lock ((%service-registry-lock current))
                 (gethash id (%service-registry-definitions current)))
             (when found-p
               (return-from %service-registry-find-uncached definition))))
  nil)

(defun service-registry-find (registry id)
  "Return the effective SERVICE-DEFINITION for ID in REGISTRY, or NIL.

Root registries read their local definition table directly. Child overlay
registries cache effective lookups with mutation-generation invalidation so
scoped lookups avoid repeated ancestor-chain traversal."
  (check-type registry service-registry)
  (cond
    ((or (null (service-registry-parent registry))
         (%service-registry-isolated-p registry))
     (with-lock ((%service-registry-lock registry))
       (gethash id (%service-registry-definitions registry))))
    ((%service-registry-detached-p registry)
     (%service-registry-find-uncached registry id))
    (t
     (multiple-value-bind (cached found-p generation)
         (with-lock ((%service-registry-lock registry))
           (multiple-value-bind (cached found-p)
               (gethash id (%service-registry-definition-cache registry))
             (values cached found-p
                     (%service-registry-cache-generation registry))))
       (if found-p
           (if (eq cached +missing-service-definition+) nil cached)
           (let ((definition (%service-registry-find-uncached registry id)))
             (with-lock ((%service-registry-lock registry))
               (when (= generation (%service-registry-cache-generation registry))
                 (setf (gethash id (%service-registry-definition-cache registry))
                       (if definition definition +missing-service-definition+))))
             definition))))))

(defun service-registry-ids (registry &key include-inherited)
  "Return local service ids in registration order.

With INCLUDE-INHERITED true return effective ids across the ancestor chain,
keeping a parent position when a local override has the same id and appending
new local ids."
  (check-type registry service-registry)
  (if (not include-inherited)
      (with-lock ((%service-registry-lock registry))
        (copy-list (%service-registry-order registry)))
      (let ((ids '()))
        (dolist (current (%service-registry-chain registry) (copy-list ids))
          (dolist (id (with-lock ((%service-registry-lock current))
                        (copy-list (%service-registry-order current))))
            (unless (member id ids :test #'eq)
              (setf ids (append ids (list id)))))))))

(defun service-registry-unregister (registry id &key (check-dependents nil) force)
  "Unregister local service ID from REGISTRY.

Looks only in REGISTRY's local definitions so a child registry cannot remove a
parent definition; removing a local override restores parent lookup. Returns
(VALUES REMOVED-P IMPACT-REPORT), where IMPACT-REPORT is the
SERVICE-REGISTRY-CONSUMER-IMPACT plist for ID when present. When
CHECK-DEPENDENTS is true and dependent consumers exist, signals
SERVICE-HAS-DEPENDENTS unless FORCE is true."
  (check-type registry service-registry)
  (let ((definition (%service-registry-local-definition registry id)))
    (if definition
        (let* ((impact (service-registry-consumer-impact registry id))
               (dependents (getf impact :consumers)))
          (when (and check-dependents (not force) dependents)
            (error 'service-has-dependents
                   :service-id id
                   :dependents dependents))
          (%service-registry-authorize registry :unregister id
                                       :owner (service-definition-owner definition)
                                       :reason "Service unregistration.")
          (values (%service-registry-remove-local registry id definition)
                  impact))
        (values nil nil))))

(defun %resolve-service-dependency
    (registry declaration parent stack context)
  (let* ((dependency (getf declaration :id))
         (definition (service-registry-find registry dependency)))
    (unless definition
      (error 'missing-service-dependency
             :service-id parent
             :dependency dependency))
    (unless (%service-definition-resolvable-p registry definition)
      (error 'service-unavailable
             :service-id dependency
             :state (if (%service-owner-plugin-inactive-p registry definition)
                        :unavailable
                        (service-definition-state definition))))
    (let ((actual-version (service-definition-contract-version definition)))
      (unless (%service-dependency-constraint-p actual-version declaration)
        (error 'service-compatibility-error
               :service-id parent
               :dependency dependency
               :required-version
               (%service-dependency-constraint-description declaration)
               :actual-version actual-version
               :reason
               (format nil "Dependency ~S version ~A does not satisfy ~A."
                       dependency actual-version
                       (%service-dependency-constraint-description declaration)))))
    (service-registry-resolve registry dependency :context context :stack stack)))

(defun service-registry-resolve (registry id &key context (stack nil))
  "Resolve AVAILABLE service ID through REGISTRY, injecting dependencies.

Signals UNKNOWN-SERVICE when ID is absent, SERVICE-UNAVAILABLE when ID exists
but is not AVAILABLE, MISSING-SERVICE-DEPENDENCY for a missing required
dependency, SERVICE-COMPATIBILITY-ERROR for dependency version constraints,
SERVICE-DEPENDENCY-CYCLE on cycles, and SERVICE-FACTORY-ERROR when a factory
fails (which also marks the service FAILED). :SINGLETON values are cached on
the definition; :TRANSIENT values are recomputed each call. STACK is internal
cycle tracking."
  (check-type registry service-registry)
  (let ((definition (service-registry-find registry id)))
    (unless definition
      (error 'unknown-service :service-id id))
    (unless (%service-definition-resolvable-p registry definition)
      (error 'service-unavailable
             :service-id id
             :state (if (%service-owner-plugin-inactive-p registry definition)
                        :unavailable
                        (service-definition-state definition))))
    (%service-registry-authorize registry :resolve id
                                 :owner (service-definition-owner definition)
                                 :context context)
    (when (member id stack :test #'eq)
      (error 'service-dependency-cycle
             :service-ids (reverse (cons id stack))))
    (when (and (eq (service-definition-scope definition) :singleton)
               (not (%service-registry-detached-p registry)))
      (multiple-value-bind (value found-p)
          (%service-definition-cache-get definition registry)
        (when found-p
          (return-from service-registry-resolve value))))
    (let* ((next-stack (cons id stack))
           (required-values
             (loop for declaration in
                     (%service-definition-required-dependency-declarations
                      definition)
                   collect
                   (cons (getf declaration :id)
                         (%resolve-service-dependency
                          registry declaration id next-stack context))))
           (optional-values
             (loop for declaration in
                     (%service-definition-optional-dependency-declarations
                      definition)
                   for dependency = (getf declaration :id)
                   for dependency-definition
                     = (service-registry-find registry dependency)
                   collect
                   (cons
                    dependency
                    (when (and dependency-definition
                               (%service-definition-resolvable-p
                                registry dependency-definition))
                      (%resolve-service-dependency
                       registry declaration id next-stack context)))))
           (values-by-id (append required-values optional-values))
           (injected
             (loop for (key service-id) on
                     (service-definition-inject definition) by #'cddr
                   for pair = (assoc service-id values-by-id :test #'eq)
                   collect key
                   collect (and pair (cdr pair))))
           (value
             (cond
               ((%service-definition-value-supplied-p definition)
                (service-definition-value definition))
               (t
                (handler-case
                    (funcall (service-definition-factory definition)
                             injected context)
                  (error (condition)
                    (%service-registry-clear-cache registry)
                    (%service-definition-transition
                     registry definition :failed
                     :operation 'service-registry-resolve
                     :condition condition :notify t)
                    (error 'service-factory-error
                           :service-id id
                           :cause condition)))))))
      (when (and (eq (service-definition-scope definition) :singleton)
                 (not (%service-registry-detached-p registry)))
        (%service-definition-cache-set definition registry value))
      value)))
