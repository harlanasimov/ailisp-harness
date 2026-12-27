(in-package #:ailh-kernel)

(defun plugin-bundle-report (descriptor)
  "Return bundle structure/compatibility report for DESCRIPTOR."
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
                         "Plugin bundle is incompatible with the kernel."
                         "Plugin bundle manifest is missing.")))
    descriptor))

(defun load-plugin-descriptor (pathname &key (max-bytes +plugin-manifest-max-bytes+))
  "Read and validate a plugin manifest from PATHNAME.

The file must contain exactly one property list using the R2 manifest fields:
:ID, :SYSTEM, :FACTORY, :DESCRIPTION, :VERSION, :KERNEL-COMPATIBILITY,
:MANIFEST-VERSION, :DEPENDENCIES, :LIFECYCLE, :PROVIDES, :CONSUMES,
:CONFIGURATION, :CAPABILITIES, :PERMISSIONS, and :METADATA. Reading uses
*READ-EVAL* NIL and standard IO syntax; no code is evaluated. MAX-BYTES bounds
the manifest file size (default one MiB), and nested/cyclic/shared/oversized
values are rejected before descriptor validation."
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
      (unless (and (%plugin-manifest-proper-plist-p form) form)
        (invalid "Descriptor must be a non-empty property list."))
      (let ((allowed '(:id :system :factory :description :version
                       :kernel-compatibility :manifest-version :dependencies
                       :lifecycle :provides :consumes :configuration
                       :capabilities :permissions :metadata))
            (seen '()))
        (loop for (key nil) on form by #'cddr
              do (unless (member key allowed :test #'eq)
                   (invalid (format nil "Unknown descriptor key ~S." key)))
                 (when (member key seen :test #'eq)
                   (invalid (format nil "Duplicate plugin manifest field ~S." key)))
                 (push key seen)))
      (let ((id (getf form :id))
            (system (getf form :system))
            (factory (getf form :factory))
            (description (getf form :description))
            (version (getf form :version +ailisp-harness-version+))
            (kernel-compatibility (getf form :kernel-compatibility))
            (manifest-version (getf form :manifest-version
                                    +supported-plugin-manifest-version+))
            (dependencies (getf form :dependencies))
            (lifecycle (getf form :lifecycle))
            (provides (getf form :provides))
            (consumes (getf form :consumes))
            (configuration (getf form :configuration))
            (capabilities (getf form :capabilities))
            (permissions (getf form :permissions))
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
             :kernel-compatibility kernel-compatibility
             :manifest-version manifest-version
             :dependencies dependencies
             :lifecycle lifecycle
             :provides provides
             :consumes consumes
             :configuration configuration
             :capabilities capabilities
             :permissions permissions
             :metadata metadata)
          (invalid-plugin-descriptor (condition)
            (error condition)))))))

(defun discover-plugin-descriptors (directory)
  "Discover plugin manifests in immediate subdirectories of DIRECTORY.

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
          (let ((descriptors
                  (sort (mapcar #'load-plugin-descriptor manifests)
                        #'string<
                        :key (lambda (descriptor)
                               (symbol-name (plugin-descriptor-id descriptor)))))
                (seen (make-hash-table :test #'eq)))
            (dolist (descriptor descriptors descriptors)
              (let ((id (plugin-descriptor-id descriptor)))
                (when (nth-value 1 (gethash id seen))
                  (error 'duplicate-plugin-descriptor :plugin-id id))
                (setf (gethash id seen) t)))))
        '())))

(defclass plugin-catalog ()
  ((descriptors :initform (make-hash-table :test #'eq)
                :reader %catalog-descriptors)
   (order :initform '()
          :accessor %catalog-order))
  (:documentation "Registry of plugin manifests keyed by plugin id, preserving registration order."))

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

(defun load-plugin-system (descriptor &key kernel)
  "Load the ASDF system named by DESCRIPTOR and return DESCRIPTOR.

When KERNEL is supplied, KERNEL's governance hook authorizes :PLUGIN/LOAD
before ASDF loads the system. Systems already loaded in the current image are
not reloaded. Errors signaled while resolving or loading the system are
wrapped in PLUGIN-LOAD-ERROR."
  (check-type descriptor plugin-descriptor)
  (when kernel
    (check-type kernel kernel)
    (kernel-authorize kernel :plugin/load
                      :plugin-id (plugin-descriptor-id descriptor)
                      :descriptor descriptor
                      :system (plugin-descriptor-system descriptor)
                      :source-type (plugin-descriptor-source-type descriptor)
                      :source :load-plugin-system))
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

(defun catalog-load-plugin-system (catalog plugin-id &key kernel)
  "Load the ASDF system for PLUGIN-ID from CATALOG and return its descriptor.

When KERNEL is supplied, governance authorizes :PLUGIN/LOAD before loading."
  (check-type catalog plugin-catalog)
  (let ((descriptor (catalog-find-descriptor catalog plugin-id)))
    (unless descriptor
      (error 'unknown-plugin-descriptor :plugin-id plugin-id))
    (load-plugin-system descriptor :kernel kernel)))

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
             (invalid (format nil "Plugin factory ~S is not fbound." factory)))
           (symbol-function symbol)))
        (t
         (invalid "Plugin factory is not a function, symbol, or string."))))))

(defun catalog-load-plugin (catalog plugin-id &key kernel governance-kernel
                                                      initargs trusted-p)
  "Load, instantiate, and optionally register a plugin from CATALOG.

The manifest's ASDF system is loaded, its factory is resolved, and the factory
is called with INITARGS (a property list). The resulting instance must be a
PLUGIN whose id equals PLUGIN-ID. The manifest metadata is applied to the
instance. When KERNEL is supplied the plugin is registered with its plugin
manager; registration never activates the plugin automatically.
GOVERNANCE-KERNEL may be supplied for load-only/replacement flows to enforce
the same pre-load and pre-instantiation governance checks without registering.
When KERNEL or GOVERNANCE-KERNEL is present, :PLUGIN/LOAD authorization runs
before ASDF loads the system and :PLUGIN/INSTANTIATE before the factory runs.

Return the new plugin instance."
  (check-type catalog plugin-catalog)
  (check-type initargs list)
  (when kernel (check-type kernel kernel))
  (when governance-kernel (check-type governance-kernel kernel))
  (let* ((descriptor (catalog-find-descriptor catalog plugin-id))
         (authorization-kernel (or kernel governance-kernel)))
    (unless descriptor
      (error 'unknown-plugin-descriptor :plugin-id plugin-id))
    (validate-plugin-descriptor-compatibility descriptor)
    (when (or (plugin-descriptor-source descriptor)
              (eq (plugin-descriptor-source-type descriptor)
                  +plugin-source-type-built-in+))
      (validate-plugin-bundle descriptor))
    (load-plugin-system descriptor :kernel authorization-kernel)
    (when authorization-kernel
      (kernel-authorize authorization-kernel :plugin/instantiate
                        :plugin-id plugin-id
                        :descriptor descriptor
                        :system (plugin-descriptor-system descriptor)
                        :source-type (plugin-descriptor-source-type descriptor)
                        :source :catalog-load-plugin))
    (let* ((factory (%resolve-plugin-factory descriptor))
           (plugin (apply factory initargs)))
      (unless (typep plugin 'plugin)
        (error 'invalid-plugin-instance
               :plugin-id plugin-id
               :value plugin))
      (unless (eq (plugin-id plugin) plugin-id)
        (error 'plugin-id-mismatch :plugin plugin :expected-id plugin-id))
      (%copy-plugin-descriptor-to-plugin plugin descriptor)
      (setf (slot-value plugin 'trusted-p)
            (or (eq (plugin-descriptor-source-type descriptor)
                    +plugin-source-type-built-in+)
                (and trusted-p t)))
      (when kernel
        (let ((manager (kernel-plugin-manager kernel)))
          (plugin-manager-register manager plugin)))
      plugin)))
