(in-package #:ailh-kernel)

(defclass service-definition ()
  ((id :initarg :id
       :reader service-definition-id)
   (dependencies :initarg :dependencies
                 :initform '()
                 :reader service-definition-dependencies)
   (inject :initarg :inject
           :initform nil
           :reader service-definition-inject)
   (factory :initarg :factory
            :initform nil
            :reader service-definition-factory)
   (value :initarg :value
          :initform nil
          :reader service-definition-value)
   (value-supplied-p :initarg :value-supplied-p
                     :initform nil
                     :reader %service-definition-value-supplied-p)
   (scope :initarg :scope
          :initform :singleton
          :reader service-definition-scope)
   (owner :initarg :owner
          :initform nil
          :reader service-definition-owner)
   (contract-version :initarg :contract-version
                     :initform "1.0"
                     :reader service-definition-contract-version)
   (cached-p :initform nil
             :accessor %service-definition-cached-p)
   (cached-value :initform nil
                 :accessor %service-definition-cached-value))
  (:documentation "Definition of a named injectable service.

Exactly one of :FACTORY or :VALUE is supplied. FACTORY is called with
(DEPENDENCY-PLIST CONTEXT); DEPENDENCY-PLIST maps injection keys to resolved
dependency values."))

(defun %validate-service-dependencies (dependencies)
  (unless (listp dependencies)
    (error 'invalid-service-definition
           :reason (format nil "Service dependencies must be a list, got ~S."
                           dependencies)))
  (dolist (dependency dependencies)
    (unless (and dependency (symbolp dependency))
      (error 'invalid-service-definition
             :reason (format nil "Service dependency must be a non-nil symbol, got ~S."
                             dependency))))
  (copy-list dependencies))

(defun %normalize-service-inject (inject dependencies)
  (cond
    ((null inject)
     (loop for dependency in dependencies
           append (list dependency dependency)))
    ((and (listp inject) (evenp (length inject)))
     (let ((seen '()))
       (loop for (key service-id) on inject by #'cddr
             do (unless (and key (symbolp key))
                  (error 'invalid-service-definition
                         :reason (format nil "Service injection key must be a non-nil symbol, got ~S."
                                         key)))
                (unless (and service-id (symbolp service-id))
                  (error 'invalid-service-definition
                         :reason (format nil "Service injection target must be a non-nil symbol, got ~S."
                                         service-id)))
                (unless (member service-id dependencies :test #'eq)
                  (error 'invalid-service-definition
                         :reason (format nil "Injected service ~S is not listed in :DEPENDENCIES."
                                         service-id)))
                (when (member key seen :test #'eq)
                  (error 'invalid-service-definition
                         :reason (format nil "Duplicate service injection key ~S." key)))
                (push key seen))
       (copy-list inject)))
    (t
     (error 'invalid-service-definition
            :reason "Service :INJECT must be a property list mapping keys to dependency ids."))))

(defclass service-registry ()
  ((definitions :initform (make-hash-table :test #'eq)
                :reader %service-registry-definitions)
   (order :initform '()
          :accessor %service-registry-order)
   (listeners :initform '()
              :accessor %service-registry-listeners)
   (listener-errors :initform '()
                    :accessor %service-registry-listener-errors))
  (:documentation "Registry of named services with explicit dependency injection."))

(defun make-service-registry (&key definitions)
  "Create an empty service registry.

DEFINITIONS is optional; use SERVICE-REGISTRY-REGISTER to add services."
  (when definitions
    (error 'invalid-service-definition
           :reason "Use SERVICE-REGISTRY-REGISTER to add service definitions."))
  (make-instance 'service-registry))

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
  (setf (%service-registry-listeners registry)
        (append (%service-registry-listeners registry) (list listener)))
  listener)

(defun %service-registry-notify-listeners (registry type id definition)
  (when definition
    (let ((change (list :type type
                        :id id
                        :contract-version
                        (service-definition-contract-version definition)
                        :owner (service-definition-owner definition))))
      (dolist (listener (copy-list (%service-registry-listeners registry)))
        (handler-case
            (funcall listener change)
          (error (condition)
            (setf (%service-registry-listener-errors registry)
                  (append (%service-registry-listener-errors registry)
                          (list (list :listener listener
                                      :condition condition
                                      :change change)))))))
      change)))

(defun service-registry-register (registry id &key dependencies inject factory
                                               (value nil value-supplied-p)
                                               (scope :singleton) owner
                                               (contract-version "1.0"))
  "Register a service definition ID in REGISTRY and return an EFFECT that
unregisters it when disposed.

DEPENDENCIES is a list of service ids resolved before this service. INJECT,
when supplied, is a plist mapping factory argument keys to dependency ids; by
default each dependency is injected under its own id. FACTORY is called with
(DEPENDENCY-PLIST CONTEXT) and VALUE supplies a constant service; specify
exactly one. SCOPE is :SINGLETON (cached first resolution) or :TRANSIENT
(resolved on every lookup). OWNER is optional metadata (for example a plugin
id)."
  (check-type registry service-registry)
  (unless (and id (symbolp id))
    (error 'invalid-service-definition
           :reason (format nil "Service id must be a non-nil symbol, got ~S." id)))
  (unless (%service-contract-version-valid-p contract-version)
    (error 'invalid-service-definition
           :reason (format nil "Service contract version must be a dotted numeric string, got ~S."
                           contract-version)))
  (when (nth-value 1 (gethash id (%service-registry-definitions registry)))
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
    (let* ((dependencies (%validate-service-dependencies dependencies))
           (inject (%normalize-service-inject inject dependencies))
           (definition
             (make-instance 'service-definition
                            :id id
                            :dependencies dependencies
                            :inject inject
                            :factory factory
                            :value value
                            :value-supplied-p value-supplied-p
                            :scope scope
                            :owner owner
                            :contract-version contract-version))
           (effect (make-effect
                    (lambda ()
                      (let ((current (gethash id (%service-registry-definitions registry))))
                        (when (eq current definition)
                          (remhash id (%service-registry-definitions registry))
                          (setf (%service-registry-order registry)
                                (remove id (%service-registry-order registry) :test #'eq))
                          (%service-registry-notify-listeners
                           registry :unregistered id definition)
                          t)))
                    :description (format nil "service ~S" id)
                    :owner owner)))
      (setf (gethash id (%service-registry-definitions registry)) definition)
      (setf (%service-registry-order registry)
            (append (%service-registry-order registry) (list id)))
      (%service-registry-notify-listeners registry :registered id definition)
      effect)))

(defun service-definition-value-supplied-p (definition)
  "Return true when DEFINITION supplies a constant :VALUE rather than a factory."
  (check-type definition service-definition)
  (%service-definition-value-supplied-p definition))

(defun service-registry-find (registry id)
  "Return the SERVICE-DEFINITION for ID in REGISTRY, or NIL."
  (check-type registry service-registry)
  (gethash id (%service-registry-definitions registry)))

(defun service-registry-ids (registry)
  "Return service ids in registration order."
  (check-type registry service-registry)
  (copy-list (%service-registry-order registry)))

(defun service-registry-unregister (registry id)
  "Unregister service ID from REGISTRY, returning true when removed."
  (check-type registry service-registry)
  (let ((definition (service-registry-find registry id)))
    (if definition
        (let ((effect (make-effect
                       (lambda ()
                         (let ((current (gethash id (%service-registry-definitions registry))))
                           (when (eq current definition)
                             (remhash id (%service-registry-definitions registry))
                             (setf (%service-registry-order registry)
                                   (remove id (%service-registry-order registry) :test #'eq))
                             (%service-registry-notify-listeners
                              registry :unregistered id definition)
                             t))))))
          (not (null (effect-dispose effect))))
        nil)))

(defun %resolve-service-dependency (registry dependency parent stack context)
  (let ((definition (service-registry-find registry dependency)))
    (unless definition
      (error 'missing-service-dependency
             :service-id parent
             :dependency dependency)))
  (service-registry-resolve registry dependency :context context :stack stack))

(defun service-registry-resolve (registry id &key context (stack nil))
  "Resolve service ID through REGISTRY, injecting declared dependencies.

Signals UNKNOWN-SERVICE when ID is absent, MISSING-SERVICE-DEPENDENCY for a
missing dependency, SERVICE-DEPENDENCY-CYCLE on cycles, and
SERVICE-FACTORY-ERROR when a factory fails. :SINGLETON values are cached on
the definition; :TRANSIENT values are recomputed each call. STACK is internal
cycle tracking."
  (check-type registry service-registry)
  (let ((definition (service-registry-find registry id)))
    (unless definition
      (error 'unknown-service :service-id id))
    (when (member id stack :test #'eq)
      (error 'service-dependency-cycle
             :service-ids (reverse (cons id stack))))
    (when (and (eq (service-definition-scope definition) :singleton)
               (%service-definition-cached-p definition))
      (return-from service-registry-resolve
        (%service-definition-cached-value definition)))
    (let* ((next-stack (cons id stack))
           (values-by-id
             (loop for dependency in (service-definition-dependencies definition)
                   collect (cons dependency
                                 (%resolve-service-dependency
                                  registry dependency id next-stack context))))
           (injected
             (loop for (key service-id) on (service-definition-inject definition) by #'cddr
                   for pair = (assoc service-id values-by-id :test #'eq)
                   collect key
                   collect (cdr pair)))
           (value
             (cond
               ((%service-definition-value-supplied-p definition)
                (service-definition-value definition))
               (t
                (handler-case
                    (funcall (service-definition-factory definition) injected context)
                  (error (condition)
                    (error 'service-factory-error
                           :service-id id
                           :cause condition)))))))
      (when (eq (service-definition-scope definition) :singleton)
        (setf (%service-definition-cached-p definition) t
              (%service-definition-cached-value definition) value))
      value)))

(defun service-inject (registry ids &key context)
  "Resolve IDS and return a plist mapping each id to its service value."
  (check-type registry service-registry)
  (unless (listp ids)
    (error 'invalid-service-definition
           :reason (format nil "Service injection ids must be a list, got ~S." ids)))
  (loop for id in ids
        append (list id (service-registry-resolve registry id :context context))))

(defun service-registry-reset-cache (registry)
  "Clear cached singleton values in REGISTRY and return REGISTRY."
  (check-type registry service-registry)
  (maphash (lambda (id definition)
             (declare (ignore id))
             (setf (%service-definition-cached-p definition) nil
                   (%service-definition-cached-value definition) nil))
           (%service-registry-definitions registry))
  registry)
