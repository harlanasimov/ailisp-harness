(in-package #:ailh-kernel)

(defclass service-definition ()
  ((id :initarg :id
       :reader service-definition-id)
   (dependencies :initarg :dependencies
                 :initform '()
                 :reader service-definition-dependencies
                 :documentation "Required dependency service ids.")
   (required-dependency-declarations :initarg :required-dependency-declarations
                                     :initform '()
                                     :reader %service-definition-required-dependency-declarations)
   (optional-dependency-declarations :initarg :optional-dependency-declarations
                                     :initform '()
                                     :reader %service-definition-optional-dependency-declarations)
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
   (contract :initarg :contract
             :initform nil
             :reader service-definition-contract)
   (interface :initarg :interface
              :initform nil
              :reader service-definition-interface)
   (implementation :initarg :implementation
                   :initform nil
                   :reader service-definition-implementation)
   (contract-version :initarg :contract-version
                     :initform "1.0"
                     :reader service-definition-contract-version)
   (configuration :initarg :configuration
                  :initform nil
                  :reader service-definition-configuration)
   (metadata :initarg :metadata
             :initform nil
             :reader service-definition-metadata)
   (state :initarg :state
          :initform :registered
          :accessor %service-definition-state)
   (state-history :initarg :state-history
                  :initform '(:registered)
                  :accessor %service-definition-state-history)
   (failure-condition :initarg :failure-condition
                      :initform nil
                      :accessor %service-definition-failure-condition)
   (cache :initform (make-hash-table :test #'eq)
          :reader %service-definition-cache)
   (cache-lock :initform (make-lock :name "service-definition-cache")
               :reader %service-definition-cache-lock)
   (lock :initform (make-lock :name "service-definition")
         :reader %service-definition-lock))
  (:documentation "Definition of a named injectable service.

A service definition carries unique identity, contract/interface,
implementation, contract version, owning plugin, lifecycle state,
required/optional dependency declarations with optional version constraints,
configuration, and metadata. Exactly one of :FACTORY or :VALUE supplies the
implementation. FACTORY is called with (DEPENDENCY-PLIST CONTEXT);
DEPENDENCY-PLIST maps injection keys to resolved dependency values. Singleton
cache entries are keyed by resolving registry so child registries with local
overrides never share cached parent values."))

(defparameter +service-lifecycle-states+
  '(:registered :initialized :available :unavailable :failed :unregistered)
  "Closed set of service lifecycle states.")

(defparameter +service-state-transitions+
  '((:registered :initialized :failed)
    (:initialized :available :failed)
    (:available :unavailable :failed)
    (:unavailable :available :unregistered :failed)
    (:failed :unregistered)
    (:unregistered))
  "Allowed service lifecycle transitions.")

(defun %proper-plist-p (value)
  (and (listp value)
       (handler-case (evenp (length value))
         (type-error () nil))))

(defun %validate-service-version (version label)
  (unless (%service-contract-version-valid-p version)
    (error 'invalid-service-definition
           :reason (format nil "~A must be a dotted numeric string, got ~S."
                           label version)))
  version)

(defun %normalize-service-dependency-entry (entry context)
  (cond
    ((and entry (symbolp entry))
     (list :id entry))
    ((%proper-plist-p entry)
     (let ((plist (copy-list entry))
           (seen '()))
       (loop for (key nil) on plist by #'cddr
             do (unless (member key '(:id :contract-version :version
                                     :min-version :max-version)
                                :test #'eq)
                  (error 'invalid-service-definition
                         :reason (format nil "Unknown service dependency key ~S in ~A."
                                         key context)))
                (when (member key seen :test #'eq)
                  (error 'invalid-service-definition
                         :reason (format nil "Duplicate service dependency key ~S in ~A."
                                         key context)))
                (push key seen))
       (let ((id (getf plist :id))
             (contract-version (or (getf plist :contract-version)
                                   (getf plist :version)))
             (min-version (getf plist :min-version))
             (max-version (getf plist :max-version)))
         (unless (and id (symbolp id))
           (error 'invalid-service-definition
                  :reason (format nil "~A dependency :ID must be a non-nil symbol, got ~S."
                                  context id)))
         (when contract-version
           (%validate-service-version contract-version
                                      (format nil "~A dependency ~S :CONTRACT-VERSION"
                                              context id)))
         (when min-version
           (%validate-service-version min-version
                                      (format nil "~A dependency ~S :MIN-VERSION"
                                              context id)))
         (when max-version
           (%validate-service-version max-version
                                      (format nil "~A dependency ~S :MAX-VERSION"
                                              context id)))
         (when (and min-version max-version
                    (> (compare-versions min-version max-version) 0))
           (error 'invalid-service-definition
                  :reason (format nil "~A dependency ~S minimum version exceeds maximum version."
                                  context id)))
         (append (list :id id)
                 (when contract-version (list :contract-version contract-version))
                 (when min-version (list :min-version min-version))
                 (when max-version (list :max-version max-version))))))
    (t
     (error 'invalid-service-definition
            :reason (format nil "~A dependency must be a symbol or property list, got ~S."
                            context entry)))))

(defun %normalize-service-dependency-list (value label)
  (let ((entries (or value '())))
    (unless (listp entries)
      (error 'invalid-service-definition
             :reason (format nil "~A dependencies must be a list, got ~S."
                             label value)))
    (let ((normalized
            (mapcar (lambda (entry)
                      (%normalize-service-dependency-entry entry label))
                    entries))
          (seen '()))
      (dolist (entry normalized)
        (let ((id (getf entry :id)))
          (when (member id seen :test #'eq)
            (error 'invalid-service-definition
                   :reason (format nil "Duplicate ~A dependency ~S." label id)))
          (push id seen)))
      normalized)))

(defun %dependency-declaration-ids (declarations)
  (mapcar (lambda (entry) (getf entry :id)) declarations))

(defun %normalize-service-dependency-requirements (registry-dependencies)
  (dolist (entry registry-dependencies)
    (unless (and (%proper-plist-p entry)
                 (getf entry :id))
      (error 'invalid-service-definition
             :reason (format nil "Service dependency requirement must be a property list with :ID, got ~S."
                             entry))))
  (mapcar (lambda (entry)
            (if (member (getf entry :required t) '(t nil) :test #'eq)
                entry
                (error 'invalid-service-definition
                       :reason (format nil "Service dependency :REQUIRED must be T or NIL, got ~S."
                                       (getf entry :required)))))
          registry-dependencies))

(defun %normalize-service-metadata-plist (value label)
  (unless (or (null value) (%proper-plist-p value))
    (error 'invalid-service-definition
           :reason (format nil "Service ~A must be NIL or a property list, got ~S."
                           label value)))
  (copy-tree value))

(defun %validate-service-dependencies (dependencies &optional optional-dependencies)
  "Validate and return normalized required and optional dependency declarations."
  (values (%normalize-service-dependency-list dependencies "Required")
          (%normalize-service-dependency-list optional-dependencies "Optional")))

(defun %normalize-service-inject (inject dependencies &optional optional-dependencies)
  (let ((allowed (append dependencies optional-dependencies)))
    (cond
      ((null inject)
       (loop for dependency in allowed
             append (list dependency dependency)))
      ((and (%proper-plist-p inject) inject)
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
                  (unless (member service-id allowed :test #'eq)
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
              :reason "Service :INJECT must be a property list mapping keys to dependency ids.")))))

(defun service-definition-state (definition)
  "Return DEFINITION's lifecycle state keyword."
  (check-type definition service-definition)
  (with-lock ((%service-definition-lock definition))
    (%service-definition-state definition)))

(defun service-definition-lifecycle-state (definition)
  "Alias for SERVICE-DEFINITION-STATE."
  (service-definition-state definition))

(defun service-definition-state-history (definition)
  "Return DEFINITION's lifecycle state history oldest first."
  (check-type definition service-definition)
  (with-lock ((%service-definition-lock definition))
    (copy-list (%service-definition-state-history definition))))

(defun service-definition-failure-condition (definition)
  (check-type definition service-definition)
  (%service-definition-failure-condition definition))

(defun service-definition-available-p (definition)
  "Return true when DEFINITION is in AVAILABLE lifecycle state."
  (and (typep definition 'service-definition)
       (eq (service-definition-state definition) :available)))

(defun service-definition-required-dependencies (definition)
  (check-type definition service-definition)
  (copy-list (service-definition-dependencies definition)))

(defun service-definition-optional-dependencies (definition)
  (check-type definition service-definition)
  (%dependency-declaration-ids
   (%service-definition-optional-dependency-declarations definition)))

(defun service-definition-required-dependency-declarations (definition)
  (check-type definition service-definition)
  (copy-tree (%service-definition-required-dependency-declarations definition)))

(defun service-definition-optional-dependency-declarations (definition)
  (check-type definition service-definition)
  (copy-tree (%service-definition-optional-dependency-declarations definition)))

(defun service-definition-dependency-declarations (definition)
  (check-type definition service-definition)
  (append (service-definition-required-dependency-declarations definition)
          (service-definition-optional-dependency-declarations definition)))

(defun service-definition-version (definition)
  (service-definition-contract-version definition))
