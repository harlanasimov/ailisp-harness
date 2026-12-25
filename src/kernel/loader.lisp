(in-package #:ailh-kernel)

(defparameter +supported-plugin-manifest-version+ 1)

(defparameter +plugin-manifest-max-bytes+ (* 1024 1024)
  "Maximum manifest file size in bytes accepted by LOAD-PLUGIN-DESCRIPTOR.")

(defparameter +plugin-manifest-max-depth+ 32
  "Maximum manifest S-expression nesting depth.")

(defparameter +plugin-manifest-max-nodes+ 16384
  "Maximum number of cons/number/symbol/string nodes in a manifest.")

(defparameter +plugin-manifest-max-string-length+ (* 1024 1024)
  "Maximum string or symbol-name length in a manifest.")

(defun %plugin-manifest-safe-value-p (value)
  (let ((seen (make-hash-table :test #'eq))
        (node-count 0))
    (labels
        ((count-node ()
           (incf node-count)
           (<= node-count +plugin-manifest-max-nodes+))
         (walk-list (list depth)
           (loop for current = list then (cdr current)
                 do (cond
                      ((null current) (return t))
                      ((not (consp current)) (return (walk current depth)))
                      ((>= depth +plugin-manifest-max-depth+) (return nil))
                      ((gethash current seen) (return nil))
                      (t
                       (setf (gethash current seen) t)
                       (unless (count-node) (return nil))
                       (unless (walk (car current) (1+ depth)) (return nil))))))
         (walk (node depth)
           (cond
             ((>= depth +plugin-manifest-max-depth+) nil)
             ((or (null node) (eq node t)) t)
             ((symbolp node)
              (and (count-node)
                   (<= (length (symbol-name node))
                       +plugin-manifest-max-string-length+)))
             ((stringp node)
              (and (count-node)
                   (<= (length node)
                       +plugin-manifest-max-string-length+)))
             ((numberp node) (and (realp node) (count-node)))
             ((pathnamep node) (count-node))
             ((consp node) (and (count-node) (walk-list node depth)))
             (t nil))))
      (walk value 0))))

(defparameter +plugin-source-type-built-in+ :built-in
  "Source type for descriptors supplied by the built-in core plugin catalog.")

(defparameter +plugin-source-type-external+ :external
  "Source type for descriptors loaded from external manifests or plugin stores.")

(defparameter +plugin-source-types+
  (list +plugin-source-type-built-in+ +plugin-source-type-external+))

(defun %normalize-plugin-source-type (value context)
  (let ((normalized
          (cond
            ((member value +plugin-source-types+ :test #'eq) value)
            ((and (stringp value) (plusp (length value)))
             (intern (string-upcase (substitute #\- #\_ value)) :keyword))
            ((and (symbolp value) value)
             (intern (string-upcase (substitute #\- #\_ (symbol-name value))) :keyword))
            (t nil))))
    (unless (member normalized +plugin-source-types+ :test #'eq)
      (error 'invalid-plugin-descriptor
             :source context
             :reason (format nil "Plugin source type must be one of ~{~S~^, ~}, got ~S."
                             +plugin-source-types+ value)))
    normalized))

(defun %valid-dependency-symbol-p (value)
  (and value (symbolp value)))

(defun %normalize-dependency-symbol (value context)
  (cond
    ((%valid-dependency-symbol-p value) value)
    ((and (stringp value) (plusp (length value)))
     (intern (string-upcase (substitute #\- #\_ value)) :keyword))
    (t (error 'invalid-plugin-descriptor
              :source context
              :reason (format nil "Plugin dependency must be a symbol or non-empty string, got ~S."
                              value)))))

(defun %normalize-dependency-list (value context label)
  (unless (or (null value) (listp value))
    (error 'invalid-plugin-descriptor
           :source context
           :reason (format nil "~A must be NIL or a list." label)))
  (mapcar (lambda (item) (%normalize-dependency-symbol item context)) value))

(defun %normalize-descriptor-version-requirements (value context)
  (unless (or (null value) (listp value))
    (error 'invalid-plugin-descriptor
           :source context
           :reason "Version requirements must be NIL or a list."))
  (mapcar
   (lambda (requirement)
     (unless (and (listp requirement) (evenp (length requirement))
                  (not (null requirement)))
       (error 'invalid-plugin-descriptor
              :source context
              :reason (format nil "Version requirement must be a property list, got ~S."
                              requirement)))
     (let ((normalized (copy-list requirement)))
       (loop for (key nil) on normalized by #'cddr
             do (unless (member key '(:id :min-version :max-version) :test #'eq)
                  (error 'invalid-plugin-descriptor
                         :source context
                         :reason (format nil "Unknown version requirement key ~S." key)))
                (when (and (eq key :id) (getf normalized :id))
                  (setf (getf normalized :id)
                        (%normalize-dependency-symbol (getf normalized :id) context))))
       (unless (and (getf normalized :id) (symbolp (getf normalized :id)))
         (error 'invalid-plugin-descriptor
                :source context
                :reason "Version requirement :ID must be a non-nil symbol."))
       (dolist (key '(:min-version :max-version))
         (let ((version (getf normalized key)))
           (when version
             (unless (and (stringp version) (plusp (length version)))
               (error 'invalid-plugin-descriptor
                      :source context
                      :reason (format nil "Version requirement ~A must be a string." key))))))
       normalized))
   value))

(defun %normalize-service-contracts (value context)
  (unless (or (null value) (listp value))
    (error 'invalid-plugin-descriptor
           :source context
           :reason "Service contracts must be NIL or a list."))
  (mapcar
   (lambda (contract)
     (unless (and (listp contract) (evenp (length contract)) contract)
       (error 'invalid-plugin-descriptor
              :source context
              :reason (format nil "Service contract must be a property list, got ~S."
                              contract)))
     (let ((normalized (copy-list contract)))
       (loop for (key nil) on normalized by #'cddr
             do (unless (member key '(:id :version) :test #'eq)
                  (error 'invalid-plugin-descriptor
                         :source context
                         :reason (format nil "Unknown service contract key ~S." key))))
       (let ((id (getf normalized :id))
             (version (getf normalized :version)))
         (unless (or (and id (symbolp id))
                     (and (stringp id) (plusp (length id))))
           (error 'invalid-plugin-descriptor
                  :source context
                  :reason "Service contract :ID must be a non-nil symbol or string."))
         (unless (and (stringp version) (plusp (length version)))
           (error 'invalid-plugin-descriptor
                  :source context
                  :reason "Service contract :VERSION must be a non-empty string."))
         (setf (getf normalized :id)
               (%normalize-dependency-symbol id context)
               (getf normalized :version) version))
       normalized))
   value))

(defun %validate-manifest-version (value context)
  (unless (and (integerp value) (plusp value))
    (error 'invalid-plugin-descriptor
           :source context
           :reason "Manifest version must be a positive integer."))
  value)

(defun %normalize-plugin-permissions (value source)
  (cond
    ((null value) nil)
    ((not (listp value))
     (error 'invalid-plugin-descriptor
            :source source
            :reason "Plugin permissions must be a list of permission keywords or strings."))
    (t
     (let ((normalized '())
           (seen '()))
       (dolist (item value (nreverse normalized))
         (let ((permission
                 (cond
                   ((and item (keywordp item)) item)
                   ((and item (symbolp item))
                    (intern (string-upcase (substitute #\- #\_ (symbol-name item))) :keyword))
                   ((and (stringp item) (plusp (length item)))
                    (intern (string-upcase (substitute #\- #\_ item)) :keyword))
                   (t
                    (error 'invalid-plugin-descriptor
                           :source source
                           :reason (format nil "Plugin permission ~S must be a non-nil symbol or non-empty string."
                                           item))))))
           (when (member permission seen :test #'eq)
             (error 'invalid-plugin-descriptor
                    :source source
                    :reason (format nil "Duplicate plugin permission ~S." permission)))
           (push permission seen)
           (push permission normalized)))))))

(defun %plugin-descriptor-proper-list-p (value)
  (handler-case
      (and (listp value) (integerp (list-length value)))
    (error () nil)))

(defun %normalize-plugin-descriptor-metadata (value source)
  (cond
    ((null value) nil)
    ((and (%plugin-descriptor-proper-list-p value)
          (evenp (length value)))
     (let ((copy (copy-tree value))
           (seen '()))
       (loop for (key nil) on copy by #'cddr
             do (unless (and key (symbolp key))
                  (error 'invalid-plugin-descriptor
                         :source source
                         :reason
                         (format nil "Descriptor metadata key must be a non-nil symbol, got ~S."
                                 key)))
                (when (member key seen :test #'eq)
                  (error 'invalid-plugin-descriptor
                         :source source
                         :reason (format nil "Duplicate descriptor metadata key ~S." key)))
                (push key seen))
       copy))
    (t
     (error 'invalid-plugin-descriptor
            :source source
            :reason "Descriptor metadata must be NIL or a property list."))))

(defclass plugin-descriptor ()
  ((id :initarg :id
       :reader plugin-descriptor-id)
   (system :initarg :system
           :reader plugin-descriptor-system)
   (factory :initarg :factory
            :reader plugin-descriptor-factory)
   (description :initarg :description
                :initform nil
                :reader plugin-descriptor-description)
   (source :initarg :source
           :initform nil
           :reader plugin-descriptor-source)
   (source-type :initarg :source-type
                :initform :external
                :reader plugin-descriptor-source-type)
   (version :initarg :version
            :initform +ailisp-harness-version+
            :reader plugin-descriptor-version)
   (runtime-min-version :initarg :runtime-min-version
                        :initform nil
                        :reader plugin-descriptor-runtime-min-version)
   (runtime-max-version :initarg :runtime-max-version
                        :initform nil
                        :reader plugin-descriptor-runtime-max-version)
   (manifest-version :initarg :manifest-version
                     :initform 1
                     :reader plugin-descriptor-manifest-version)
   (depends-on :initarg :depends-on
               :initform '()
               :reader plugin-descriptor-depends-on)
   (optional-dependencies :initarg :optional-dependencies
                          :initform '()
                          :reader plugin-descriptor-optional-dependencies)
   (version-requirements :initarg :version-requirements
                         :initform '()
                         :reader plugin-descriptor-version-requirements)
   (service-contracts :initarg :service-contracts
                      :initform '()
                      :reader plugin-descriptor-service-contracts)
   (permissions :initarg :permissions
                :initform nil
                :reader plugin-descriptor-permissions)
   (required-service-injections :initarg :required-service-injections
                                :initform '()
                                :reader plugin-descriptor-required-service-injections)
   (optional-service-injections :initarg :optional-service-injections
                                :initform '()
                                :reader plugin-descriptor-optional-service-injections)
   (metadata :initarg :metadata
             :initform nil
             :reader plugin-descriptor-metadata))
  (:documentation "Declarative description of a loadable plugin.

FACTORY may be a function, a symbol naming a function, or a string containing
a package-qualified symbol name resolved after the system is loaded. METADATA
is an opaque validated property list for descriptor-level declarations used by
host composition (built-in catalogs use it for runtime config bindings)."))

(defun make-plugin-descriptor (&key id system factory description source
                                    (source-type +plugin-source-type-external+)
                                    (version +ailisp-harness-version+)
                                    runtime-min-version runtime-max-version
                                    (manifest-version 1)
                                    depends-on optional-dependencies
                                    version-requirements service-contracts
                                    permissions
                                    required-service-injections
                                    optional-service-injections
                                    metadata)
  "Create and validate a plugin descriptor.

ID must be a non-nil symbol, SYSTEM a non-empty string, and FACTORY a
function, non-nil symbol, or non-empty string. DESCRIPTION is NIL or a string.
METADATA is NIL or a property list of descriptor-level declarations."
  (flet ((invalid (reason)
           (error 'invalid-plugin-descriptor :source source :reason reason)))
    (unless (and id (symbolp id))
      (invalid "Plugin id must be a non-nil symbol."))
    (unless (and (stringp system) (plusp (length system)))
      (invalid "Plugin system must be a non-empty string."))
    (unless (or (functionp factory)
                (and factory (symbolp factory))
                (and (stringp factory) (plusp (length factory))))
      (invalid "Plugin factory must be a function, symbol, or non-empty string."))
    (unless (or (null description) (stringp description))
      (invalid "Plugin description must be NIL or a string."))
    (unless (and (stringp version) (plusp (length version)))
      (invalid "Plugin version must be a non-empty dotted numeric string."))
    (handler-case (%validate-version-string version)
      (error () (invalid "Plugin version must be a dotted numeric string.")))
    (dolist (entry (list (cons runtime-min-version "runtime minimum version")
                         (cons runtime-max-version "runtime maximum version")))
      (when (car entry)
        (unless (and (stringp (car entry)) (plusp (length (car entry))))
          (invalid (format nil "~A must be a dotted numeric string." (cdr entry))))
        (handler-case (%validate-version-string (car entry))
          (error () (invalid (format nil "~A must be a dotted numeric string." (cdr entry)))))))
    (when (and runtime-min-version runtime-max-version
               (> (compare-versions runtime-min-version runtime-max-version) 0))
      (invalid "Runtime minimum version exceeds runtime maximum version."))
    (let* ((normalized-source-type
             (%normalize-plugin-source-type source-type source))
           (normalized-manifest (%validate-manifest-version manifest-version source))
           (normalized-depends (%normalize-dependency-list depends-on source "Depends-on"))
           (normalized-optional
             (%normalize-dependency-list optional-dependencies source
                                         "Optional dependencies"))
           (normalized-requirements
             (%normalize-descriptor-version-requirements version-requirements source))
           (normalized-permissions
             (%normalize-plugin-permissions permissions source))
           (normalized-metadata
             (%normalize-plugin-descriptor-metadata metadata source))
           (declared (append normalized-depends normalized-optional)))
      (dolist (requirement normalized-requirements)
        (unless (member (getf requirement :id) declared :test #'eq)
          (invalid (format nil "Version requirement id ~S is not declared in dependencies."
                           (getf requirement :id))))
        (when (and (getf requirement :min-version)
                   (getf requirement :max-version)
                   (> (compare-versions (getf requirement :min-version)
                                        (getf requirement :max-version))
                      0))
          (invalid "Version requirement minimum exceeds maximum.")))
      (let ((normalized-service-contracts
              (%normalize-service-contracts service-contracts source)))
        (multiple-value-bind (normalized-required-injections
                              normalized-optional-injections)
            (%normalize-plugin-service-injections
             required-service-injections
             optional-service-injections
             (%plugin-provided-service-ids normalized-service-contracts)
             (lambda (reason) (invalid reason)))
          (make-instance 'plugin-descriptor
                         :id id
                         :system system
                         :factory factory
                         :description description
                         :source source
                         :source-type normalized-source-type
                         :version version
                         :runtime-min-version runtime-min-version
                         :runtime-max-version runtime-max-version
                         :manifest-version normalized-manifest
                         :depends-on normalized-depends
                         :optional-dependencies normalized-optional
                         :version-requirements normalized-requirements
                         :service-contracts normalized-service-contracts
                         :permissions normalized-permissions
                         :required-service-injections normalized-required-injections
                         :optional-service-injections normalized-optional-injections
                         :metadata normalized-metadata))))))

(defun plugin-descriptor-compatibility-report
    (descriptor &key (runtime-version +ailisp-harness-version+))
  "Return a compatibility report for DESCRIPTOR against RUNTIME-VERSION."
  (check-type descriptor plugin-descriptor)
  (let ((issues '()))
    (when (> (plugin-descriptor-manifest-version descriptor)
             +supported-plugin-manifest-version+)
      (push (list :issue :unsupported-manifest-version
                  :message (format nil "Manifest version ~D exceeds supported ~D."
                                   (plugin-descriptor-manifest-version descriptor)
                                   +supported-plugin-manifest-version+))
            issues))
    (when (and (plugin-descriptor-runtime-min-version descriptor)
               (< (compare-versions runtime-version
                                    (plugin-descriptor-runtime-min-version descriptor))
                  0))
      (push (list :issue :runtime-too-old
                  :message (format nil "Runtime ~A is older than required minimum ~A."
                                   runtime-version
                                   (plugin-descriptor-runtime-min-version descriptor))
                  :required-version
                  (plugin-descriptor-runtime-min-version descriptor)
                  :actual-version runtime-version)
            issues))
    (when (and (plugin-descriptor-runtime-max-version descriptor)
               (> (compare-versions runtime-version
                                    (plugin-descriptor-runtime-max-version descriptor))
                  0))
      (push (list :issue :runtime-too-new
                  :message (format nil "Runtime ~A is newer than supported maximum ~A."
                                   runtime-version
                                   (plugin-descriptor-runtime-max-version descriptor))
                  :required-version
                  (plugin-descriptor-runtime-max-version descriptor)
                  :actual-version runtime-version)
            issues))
    (list :ok (null issues)
          :plugin-id (plugin-descriptor-id descriptor)
          :source-type (plugin-descriptor-source-type descriptor)
          :manifest-version (plugin-descriptor-manifest-version descriptor)
          :runtime-version runtime-version
          :runtime-min-version (plugin-descriptor-runtime-min-version descriptor)
          :runtime-max-version (plugin-descriptor-runtime-max-version descriptor)
          :required-service-injections
          (copy-tree (plugin-descriptor-required-service-injections descriptor))
          :optional-service-injections
          (copy-tree (plugin-descriptor-optional-service-injections descriptor))
          :issues (nreverse issues))))

(defun validate-plugin-descriptor-compatibility
    (descriptor &key (runtime-version +ailisp-harness-version+))
  "Signal PLUGIN-COMPATIBILITY-ERROR when DESCRIPTOR is incompatible."
  (let ((report (plugin-descriptor-compatibility-report
                 descriptor :runtime-version runtime-version)))
    (unless (getf report :ok)
      (let ((first-issue (first (getf report :issues))))
        (error 'plugin-compatibility-error
               :plugin-id (plugin-descriptor-id descriptor)
               :reason (getf first-issue :message)
               :required-version (getf first-issue :required-version)
               :actual-version (getf first-issue :actual-version))))
    report))

(defun plugin-bundle-report (descriptor)
  "Return bundle structure/compatibility report for DESCRIPTOR.

Built-in descriptors carry their manifest data in the catalog, so they report
an implicit manifest and validate compatibility without a plugin.sexp path."
  (check-type descriptor plugin-descriptor)
  (let* ((source-type (plugin-descriptor-source-type descriptor))
         (built-in-p (eq source-type +plugin-source-type-built-in+))
         (source (plugin-descriptor-source descriptor))
         (bundle-directory
           (and (not built-in-p)
                source
                (handler-case
                    (if (uiop:directory-pathname-p source)
                        (uiop:ensure-directory-pathname source)
                        (uiop:pathname-directory-pathname source))
                  (error () nil))))
         (manifest-path
           (and bundle-directory
                (merge-pathnames "plugin.sexp" bundle-directory)))
         (manifest-present-p
           (or built-in-p (and manifest-path (probe-file manifest-path) t)))
         (compatibility (plugin-descriptor-compatibility-report descriptor)))
    (list :ok (and manifest-present-p (getf compatibility :ok))
          :plugin-id (plugin-descriptor-id descriptor)
          :source-type source-type
          :bundle-directory (and bundle-directory (namestring bundle-directory))
          :manifest-present-p manifest-present-p
          :system (plugin-descriptor-system descriptor)
          :compatibility compatibility)))

(defun validate-plugin-bundle (descriptor)
  "Validate DESCRIPTOR's manifest bundle and compatibility, returning DESCRIPTOR."
  (let ((report (plugin-bundle-report descriptor)))
    (unless (getf report :ok)
      (error 'plugin-compatibility-error
             :plugin-id (plugin-descriptor-id descriptor)
             :reason (if (getf report :manifest-present-p)
                         "Plugin bundle is incompatible with the runtime."
                         "Plugin bundle manifest is missing.")))
    descriptor))

(defun load-plugin-descriptor (pathname &key (max-bytes +plugin-manifest-max-bytes+))
  "Read and validate a plugin descriptor from PATHNAME.

The file must contain exactly one property list using known manifest keys
(:ID, :SYSTEM, :FACTORY, :DESCRIPTION, :VERSION, :RUNTIME-MIN-VERSION,
:RUNTIME-MAX-VERSION, :MANIFEST-VERSION, :DEPENDS-ON,
:OPTIONAL-DEPENDENCIES, :VERSION-REQUIREMENTS, :SERVICE-CONTRACTS,
:PERMISSIONS, :REQUIRED-SERVICE-INJECTIONS,
:OPTIONAL-SERVICE-INJECTIONS, :METADATA). Reading uses *READ-EVAL* NIL and standard IO
syntax; no code is evaluated. MAX-BYTES bounds the manifest file size
(default one MiB), and nested/cyclic/shared/oversized values are rejected
before descriptor validation."
  (let* ((source (merge-pathnames pathname))
         (form
           (handler-case
               (progn
                 (unless (and (integerp max-bytes) (plusp max-bytes))
                   (error 'invalid-plugin-descriptor
                          :source source
                          :reason "Manifest :MAX-BYTES must be a positive integer."))
                 (with-open-file (stream source :direction :input
                                                :external-format :utf-8)
                   (let ((length (file-length stream)))
                     (when (and (integerp length) (> length max-bytes))
                       (error 'invalid-plugin-descriptor
                              :source source
                              :reason (format nil "Descriptor file exceeds ~D byte manifest limit."
                                              max-bytes))))
                   (with-standard-io-syntax
                     (let ((*read-eval* nil)
                           (*readtable* (copy-readtable nil)))
                       (let ((first (read stream nil :eof)))
                         (when (eq first :eof)
                           (error 'invalid-plugin-descriptor
                                  :source source
                                  :reason "Descriptor file is empty."))
                         (let ((trailing (read stream nil :eof)))
                           (unless (eq trailing :eof)
                             (error 'invalid-plugin-descriptor
                                    :source source
                                    :reason "Descriptor file must contain exactly one form.")))
                         first)))))
             (invalid-plugin-descriptor (condition)
               (error condition))
             (error (condition)
               (error 'invalid-plugin-descriptor
                      :source source
                      :reason (format nil "Could not read descriptor: ~A" condition))))))
    (flet ((invalid (reason)
             (error 'invalid-plugin-descriptor :source source :reason reason)))
      (unless (%plugin-manifest-safe-value-p form)
        (invalid "Descriptor contains an unsafe, cyclic, overly deep, or oversized value."))
      (unless (and (listp form) (evenp (length form)))
        (invalid "Descriptor must be a property list."))
      (let ((allowed '(:id :system :factory :description :version
                       :runtime-min-version :runtime-max-version :manifest-version
                       :depends-on :optional-dependencies :version-requirements
                       :service-contracts :permissions
                       :required-service-injections
                       :optional-service-injections
                       :metadata))
            (seen '()))
        (loop for (key nil) on form by #'cddr
              do (unless (member key allowed :test #'eq)
                   (invalid (format nil "Unknown descriptor key ~S." key)))
                 (when (member key seen :test #'eq)
                   (invalid (format nil "Duplicate descriptor key ~S." key)))
                 (push key seen)))
      (let ((id (getf form :id))
            (system (getf form :system))
            (factory (getf form :factory))
            (description (getf form :description))
            (version (getf form :version +ailisp-harness-version+))
            (runtime-min (getf form :runtime-min-version))
            (runtime-max (getf form :runtime-max-version))
            (manifest-version (getf form :manifest-version 1))
            (depends-on (getf form :depends-on))
            (optional-dependencies (getf form :optional-dependencies))
            (version-requirements (getf form :version-requirements))
            (service-contracts (getf form :service-contracts))
            (permissions (getf form :permissions))
            (required-service-injections
              (getf form :required-service-injections))
            (optional-service-injections
              (getf form :optional-service-injections))
            (metadata (getf form :metadata)))
        (unless (and id (symbolp id))
          (invalid "Descriptor :ID must be a non-nil symbol."))
        (unless (and (stringp system) (plusp (length system)))
          (invalid "Descriptor :SYSTEM must be a non-empty string."))
        (unless (and (stringp factory) (plusp (length factory)))
          (invalid "Descriptor :FACTORY must be a non-empty string."))
        (unless (or (null description) (stringp description))
          (invalid "Descriptor :DESCRIPTION must be a string when present."))
        (handler-case
            (make-plugin-descriptor
             :id id :system system :factory factory :description description
             :source source :version version
             :runtime-min-version runtime-min
             :runtime-max-version runtime-max
             :manifest-version manifest-version
             :depends-on depends-on
             :optional-dependencies optional-dependencies
             :version-requirements version-requirements
             :service-contracts service-contracts
             :permissions permissions
             :required-service-injections required-service-injections
             :optional-service-injections optional-service-injections
             :metadata metadata)
          (invalid-plugin-descriptor (condition)
            (error condition)))))))

(defun discover-plugin-descriptors (directory)
  "Discover plugin descriptors in immediate subdirectories of DIRECTORY.

Each immediate subdirectory containing a plugin.sexp file contributes one
descriptor. Return descriptors sorted by plugin id. Return NIL when DIRECTORY
does not exist or contains no descriptors."
  (let ((root (uiop:ensure-directory-pathname directory)))
    (if (probe-file root)
        (let ((manifests
                (loop for subdirectory in (uiop:subdirectories root)
                      for manifest = (merge-pathnames "plugin.sexp" subdirectory)
                      when (probe-file manifest)
                        collect manifest)))
          (sort (mapcar #'load-plugin-descriptor manifests)
                #'string<
                :key (lambda (descriptor)
                       (symbol-name (plugin-descriptor-id descriptor)))))
        '())))

(defclass plugin-catalog ()
  ((descriptors :initform (make-hash-table :test #'eq)
                :reader %catalog-descriptors)
   (order :initform '()
          :accessor %catalog-order))
  (:documentation "Registry of plugin descriptors keyed by plugin id, preserving registration order."))

(defun make-plugin-catalog (&key descriptors)
  "Create a plugin catalog containing DESCRIPTORS and return it."
  (check-type descriptors list)
  (let ((catalog (make-instance 'plugin-catalog)))
    (dolist (descriptor descriptors catalog)
      (catalog-register-descriptor catalog descriptor))))

(defun catalog-register-descriptor (catalog descriptor)
  "Register DESCRIPTOR in CATALOG and return DESCRIPTOR."
  (check-type catalog plugin-catalog)
  (check-type descriptor plugin-descriptor)
  (let ((id (plugin-descriptor-id descriptor)))
    (when (nth-value 1 (gethash id (%catalog-descriptors catalog)))
      (error 'duplicate-plugin-descriptor :plugin-id id))
    (setf (gethash id (%catalog-descriptors catalog)) descriptor)
    (setf (%catalog-order catalog)
          (append (%catalog-order catalog) (list descriptor)))
    descriptor))

(defun catalog-find-descriptor (catalog plugin-id)
  "Return the descriptor for PLUGIN-ID in CATALOG, or NIL."
  (check-type catalog plugin-catalog)
  (gethash plugin-id (%catalog-descriptors catalog)))

(defun catalog-descriptors (catalog)
  "Return CATALOG's descriptors in registration order."
  (check-type catalog plugin-catalog)
  (copy-list (%catalog-order catalog)))

(defun catalog-plugin-ids (catalog)
  "Return CATALOG's plugin ids in registration order."
  (mapcar #'plugin-descriptor-id (catalog-descriptors catalog)))

(defun load-plugin-system (descriptor)
  "Load the ASDF system named by DESCRIPTOR and return DESCRIPTOR.

Systems already loaded in the current image are not reloaded. Errors signaled
while resolving or loading the system are wrapped in PLUGIN-LOAD-ERROR."
  (check-type descriptor plugin-descriptor)
  (let ((system (plugin-descriptor-system descriptor)))
    (handler-case
        (unless (asdf:component-loaded-p system)
          (asdf:load-system system))
      (error (cause)
        (error 'plugin-load-error
               :plugin-id (plugin-descriptor-id descriptor)
               :system system
               :cause cause))))
  descriptor)

(defun catalog-load-plugin-system (catalog plugin-id)
  "Load the ASDF system for PLUGIN-ID from CATALOG and return its descriptor."
  (check-type catalog plugin-catalog)
  (let ((descriptor (catalog-find-descriptor catalog plugin-id)))
    (unless descriptor
      (error 'unknown-plugin-descriptor :plugin-id plugin-id))
    (load-plugin-system descriptor)))

(defun %resolve-plugin-factory (descriptor)
  (let ((factory (plugin-descriptor-factory descriptor)))
    (flet ((invalid (reason)
             (error 'invalid-plugin-descriptor
                    :source (plugin-descriptor-source descriptor)
                    :reason reason)))
      (cond
        ((functionp factory)
         factory)
        ((symbolp factory)
         (unless (fboundp factory)
           (invalid (format nil "Plugin factory ~S is not fbound." factory)))
         (symbol-function factory))
        ((stringp factory)
         (let ((symbol
                 (handler-case
                     (with-standard-io-syntax
                       (let ((*read-eval* nil))
                         (read-from-string factory)))
                   (error (cause)
                     (invalid (format nil "Invalid plugin factory ~S: ~A" factory cause))))))
           (unless (and symbol (symbolp symbol))
             (invalid (format nil "Plugin factory ~S does not name a symbol." factory)))
           (unless (fboundp symbol)
             (invalid (format nil "Plugin factory ~S is not fbound." symbol)))
           (symbol-function symbol)))
        (t
         (invalid "Plugin factory is not a function, symbol, or string."))))))

(defun catalog-load-plugin (catalog plugin-id &key kernel initargs trusted-p)
  "Load, instantiate, and optionally register a plugin from CATALOG.

The descriptor's ASDF system is loaded, its factory is resolved, and the
factory is called with INITARGS (a property list). The resulting instance must
be a PLUGIN whose id equals PLUGIN-ID. When KERNEL is supplied the plugin is
registered with it but never started automatically.

Return the new plugin instance."
  (check-type catalog plugin-catalog)
  (check-type initargs list)
  (let ((descriptor (catalog-find-descriptor catalog plugin-id)))
    (unless descriptor
      (error 'unknown-plugin-descriptor :plugin-id plugin-id))
    (validate-plugin-descriptor-compatibility descriptor)
    (when (or (plugin-descriptor-source descriptor)
              (eq (plugin-descriptor-source-type descriptor)
                  +plugin-source-type-built-in+))
      (validate-plugin-bundle descriptor))
    (load-plugin-system descriptor)
    (let* ((factory (%resolve-plugin-factory descriptor))
           (plugin (apply factory initargs)))
      (unless (typep plugin 'plugin)
        (error 'invalid-plugin-instance
               :plugin-id plugin-id
               :value plugin))
      (unless (eq (plugin-id plugin) plugin-id)
        (error 'plugin-id-mismatch :plugin plugin :expected-id plugin-id))
      (setf (slot-value plugin 'permissions)
            (copy-list (plugin-descriptor-permissions descriptor))
            (slot-value plugin 'source-type)
            (plugin-descriptor-source-type descriptor)
            (slot-value plugin 'trusted-p)
            (or (eq (plugin-descriptor-source-type descriptor)
                    +plugin-source-type-built-in+)
                (and trusted-p t)))
      (when kernel
        (check-type kernel kernel)
        (kernel-register-plugin kernel plugin))
      plugin)))
