(in-package #:lisp-harness.kernel)

(defclass <plugin-descriptor> ()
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
           :reader plugin-descriptor-source))
  (:documentation "Declarative description of a loadable plugin.

FACTORY may be a function, a symbol naming a function, or a string containing
a package-qualified symbol name resolved after the system is loaded."))

(defun make-plugin-descriptor (&key id system factory description source)
  "Create and validate a plugin descriptor.

ID must be a non-nil symbol, SYSTEM a non-empty string, and FACTORY a
function, non-nil symbol, or non-empty string. DESCRIPTION is NIL or a string."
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
    (make-instance '<plugin-descriptor>
                   :id id
                   :system system
                   :factory factory
                   :description description
                   :source source)))

(defun load-plugin-descriptor (pathname)
  "Read and validate a plugin descriptor from PATHNAME.

The file must contain exactly one property list using only the keys :ID,
:SYSTEM, :FACTORY, and optional :DESCRIPTION. Reading uses *READ-EVAL* NIL and
standard IO syntax; no code is evaluated."
  (let* ((source (merge-pathnames pathname))
         (form
           (handler-case
               (with-open-file (stream source :direction :input)
                 (with-standard-io-syntax
                   (let ((*read-eval* nil))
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
                       first))))
             (invalid-plugin-descriptor (condition)
               (error condition))
             (error (condition)
               (error 'invalid-plugin-descriptor
                      :source source
                      :reason (format nil "Could not read descriptor: ~A" condition))))))
    (flet ((invalid (reason)
             (error 'invalid-plugin-descriptor :source source :reason reason)))
      (unless (and (listp form) (evenp (length form)))
        (invalid "Descriptor must be a property list."))
      (let ((allowed '(:id :system :factory :description))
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
            (description (getf form :description)))
        (unless (and id (symbolp id))
          (invalid "Descriptor :ID must be a non-nil symbol."))
        (unless (and (stringp system) (plusp (length system)))
          (invalid "Descriptor :SYSTEM must be a non-empty string."))
        (unless (and (stringp factory) (plusp (length factory)))
          (invalid "Descriptor :FACTORY must be a non-empty string."))
        (unless (or (null description) (stringp description))
          (invalid "Descriptor :DESCRIPTION must be a string when present."))
        (make-plugin-descriptor :id id
                                :system system
                                :factory factory
                                :description description
                                :source source)))))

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

(defclass <plugin-catalog> ()
  ((descriptors :initform (make-hash-table :test #'eq)
                :reader %catalog-descriptors)
   (order :initform '()
          :accessor %catalog-order))
  (:documentation "Registry of plugin descriptors keyed by plugin id, preserving registration order."))

(defun make-plugin-catalog (&key descriptors)
  "Create a plugin catalog containing DESCRIPTORS and return it."
  (check-type descriptors list)
  (let ((catalog (make-instance '<plugin-catalog>)))
    (dolist (descriptor descriptors catalog)
      (catalog-register-descriptor catalog descriptor))))

(defun catalog-register-descriptor (catalog descriptor)
  "Register DESCRIPTOR in CATALOG and return DESCRIPTOR."
  (check-type catalog <plugin-catalog>)
  (check-type descriptor <plugin-descriptor>)
  (let ((id (plugin-descriptor-id descriptor)))
    (when (nth-value 1 (gethash id (%catalog-descriptors catalog)))
      (error 'duplicate-plugin-descriptor :plugin-id id))
    (setf (gethash id (%catalog-descriptors catalog)) descriptor)
    (setf (%catalog-order catalog)
          (append (%catalog-order catalog) (list descriptor)))
    descriptor))

(defun catalog-find-descriptor (catalog plugin-id)
  "Return the descriptor for PLUGIN-ID in CATALOG, or NIL."
  (check-type catalog <plugin-catalog>)
  (gethash plugin-id (%catalog-descriptors catalog)))

(defun catalog-descriptors (catalog)
  "Return CATALOG's descriptors in registration order."
  (check-type catalog <plugin-catalog>)
  (copy-list (%catalog-order catalog)))

(defun catalog-plugin-ids (catalog)
  "Return CATALOG's plugin ids in registration order."
  (mapcar #'plugin-descriptor-id (catalog-descriptors catalog)))

(defun load-plugin-system (descriptor)
  "Load the ASDF system named by DESCRIPTOR and return DESCRIPTOR.

Systems already loaded in the current image are not reloaded. Errors signaled
while resolving or loading the system are wrapped in PLUGIN-LOAD-ERROR."
  (check-type descriptor <plugin-descriptor>)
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
  (check-type catalog <plugin-catalog>)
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

(defun catalog-load-plugin (catalog plugin-id &key kernel initargs)
  "Load, instantiate, and optionally register a plugin from CATALOG.

The descriptor's ASDF system is loaded, its factory is resolved, and the
factory is called with INITARGS (a property list). The resulting instance must
be a <PLUGIN> whose id equals PLUGIN-ID. When KERNEL is supplied the plugin is
registered with it but never started automatically.

Return the new plugin instance."
  (check-type catalog <plugin-catalog>)
  (check-type initargs list)
  (let ((descriptor (catalog-find-descriptor catalog plugin-id)))
    (unless descriptor
      (error 'unknown-plugin-descriptor :plugin-id plugin-id))
    (load-plugin-system descriptor)
    (let* ((factory (%resolve-plugin-factory descriptor))
           (plugin (apply factory initargs)))
      (unless (typep plugin '<plugin>)
        (error 'invalid-plugin-instance
               :plugin-id plugin-id
               :value plugin))
      (unless (eq (plugin-id plugin) plugin-id)
        (error 'plugin-id-mismatch :plugin plugin :expected-id plugin-id))
      (when kernel
        (check-type kernel <kernel>)
        (kernel-register-plugin kernel plugin))
      plugin)))
