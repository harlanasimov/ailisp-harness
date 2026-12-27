(in-package #:ailh-boot)

;;; Declarative descriptor metadata to plugin row config composition

(defparameter +plugin-runtime-config-binding-keys+
  '(:config-key :source :constant :omit-nil))

(defparameter +plugin-runtime-config-variant-keys+
  '(:source :plugin-id))

(defun %plugin-runtime-config-invalid (descriptor reason)
  (if (and descriptor
           (not (eq (plugin-descriptor-source-type descriptor)
                    +plugin-source-type-built-in+)))
      (error 'invalid-plugin-descriptor
             :source (plugin-descriptor-source descriptor)
             :reason reason)
      (error 'invalid-core-plugin-catalog
             :plugin-id (and descriptor (plugin-descriptor-id descriptor))
             :reason reason)))

(defun %plugin-runtime-config-metadata (descriptor)
  (let ((metadata (plugin-descriptor-metadata descriptor)))
    (getf metadata :runtime-config)))

(defun %plugin-runtime-config-metadata-valid-p (value)
  (config-proper-plist-p value))

(defun %validate-plugin-runtime-config-binding (descriptor binding)
  (unless (and (config-proper-plist-p binding) binding)
    (%plugin-runtime-config-invalid
     descriptor
     (format nil "Runtime config binding must be a non-empty property list, got ~S."
             binding)))
  (let ((seen '()))
    (loop for (key nil) on binding by #'cddr
          do (unless (member key +plugin-runtime-config-binding-keys+ :test #'eq)
               (%plugin-runtime-config-invalid
                descriptor
                (format nil "Unknown runtime config binding key ~S." key)))
             (when (member key seen :test #'eq)
               (%plugin-runtime-config-invalid
                descriptor
                (format nil "Duplicate runtime config binding key ~S." key)))
             (push key seen)))
  (let ((config-key (getf binding :config-key))
        (source-supplied-p (config-plist-key-p binding :source))
        (constant-supplied-p (config-plist-key-p binding :constant))
        (omit-nil (getf binding :omit-nil)))
    (unless (and config-key (keywordp config-key))
      (%plugin-runtime-config-invalid
       descriptor
       (format nil "Runtime config binding :CONFIG-KEY must be a keyword, got ~S."
               config-key)))
    (unless (or source-supplied-p constant-supplied-p)
      (%plugin-runtime-config-invalid
       descriptor
       (format nil "Runtime config binding for ~S requires :SOURCE or :CONSTANT."
               config-key)))
    (when (and source-supplied-p constant-supplied-p)
      (%plugin-runtime-config-invalid
       descriptor
       (format nil "Runtime config binding for ~S cannot specify both :SOURCE and :CONSTANT."
               config-key)))
    (when (and source-supplied-p
               (not (and (getf binding :source)
                         (keywordp (getf binding :source)))))
      (%plugin-runtime-config-invalid
       descriptor
       (format nil "Runtime config binding :SOURCE for ~S must be a keyword, got ~S."
               config-key (getf binding :source))))
    (unless (member omit-nil '(nil t) :test #'eq)
      (%plugin-runtime-config-invalid
       descriptor
       (format nil "Runtime config binding :OMIT-NIL for ~S must be T or NIL, got ~S."
               config-key omit-nil)))))

(defun %validate-plugin-runtime-config-variant (descriptor variant)
  (unless (and (config-proper-plist-p variant) variant)
    (%plugin-runtime-config-invalid
     descriptor
     (format nil "Runtime plugin variant must be a non-empty property list, got ~S."
             variant)))
  (loop for (key nil) on variant by #'cddr
        do (unless (member key +plugin-runtime-config-variant-keys+ :test #'eq)
             (%plugin-runtime-config-invalid
              descriptor
              (format nil "Unknown runtime plugin variant key ~S." key))))
  (let ((source (getf variant :source))
        (plugin-id (getf variant :plugin-id)))
    (unless (and source (keywordp source))
      (%plugin-runtime-config-invalid
       descriptor
       (format nil "Runtime plugin variant :SOURCE must be a keyword, got ~S."
               source)))
    (unless (and plugin-id (symbolp plugin-id))
      (%plugin-runtime-config-invalid
       descriptor
       (format nil "Runtime plugin variant :PLUGIN-ID must be a non-nil symbol, got ~S."
               plugin-id)))))

(defun %validate-plugin-runtime-config-metadata (descriptor metadata)
  (unless (%plugin-runtime-config-metadata-valid-p metadata)
    (%plugin-runtime-config-invalid
     descriptor
     (format nil "Descriptor :RUNTIME-CONFIG metadata must be a property list, got ~S."
             metadata)))
  (loop for (key nil) on metadata by #'cddr
        do (unless (member key '(:bindings :variant) :test #'eq)
             (%plugin-runtime-config-invalid
              descriptor
              (format nil "Unknown runtime config metadata key ~S." key))))
  (let ((bindings (getf metadata :bindings))
        (variant (getf metadata :variant))
        (seen-keys '()))
    (unless (or (null bindings) (listp bindings))
      (%plugin-runtime-config-invalid
       descriptor "Runtime config metadata :BINDINGS must be NIL or a list."))
    (dolist (binding bindings)
      (%validate-plugin-runtime-config-binding descriptor binding)
      (let ((config-key (getf binding :config-key)))
        (when (member config-key seen-keys :test #'eq)
          (%plugin-runtime-config-invalid
           descriptor
           (format nil "Duplicate runtime config binding for ~S." config-key)))
        (push config-key seen-keys)))
    (when variant
      (%validate-plugin-runtime-config-variant descriptor variant)))
  metadata)

(defun plugin-descriptor-runtime-config-variant (descriptor values)
  "Return the runtime-selected plugin id declared by DESCRIPTOR, or NIL.

VALUES is a runtime projection plist; a descriptor :VARIANT declaration
replaces its row plugin id when the named source value is non-NIL."
  (when descriptor
    (let ((metadata (%plugin-runtime-config-metadata descriptor)))
      (when metadata
        (%validate-plugin-runtime-config-metadata descriptor metadata)
        (let ((variant (getf metadata :variant)))
          (when (and variant (getf values (getf variant :source)))
            (getf variant :plugin-id)))))))

(defun plugin-descriptor-runtime-config-defaults (descriptor values)
  "Return runtime-derived row config defaults declared by DESCRIPTOR.

VALUES is a runtime projection plist. Each binding resolves either a source
keyword in VALUE or a constant. Bindings with :OMIT-NIL T are omitted when the
source value is NIL. Returns a fresh property list."
  (when descriptor
    (let ((metadata (%plugin-runtime-config-metadata descriptor)))
      (when metadata
        (%validate-plugin-runtime-config-metadata descriptor metadata)
        (let ((result '()))
          (dolist (binding (getf metadata :bindings) result)
            (let* ((config-key (getf binding :config-key))
                   (source-supplied-p (config-plist-key-p binding :source))
                   (omit-nil (getf binding :omit-nil))
                   (value (if source-supplied-p
                              (getf values (getf binding :source))
                              (getf binding :constant))))
              (unless (and source-supplied-p omit-nil (null value))
                (setf result (append result
                                     (list config-key (copy-tree value))))))))))))

(defun %merge-plugin-config-defaults (generated existing &key override-runtime-keys-p)
  "Merge GENERATED defaults with explicit EXISTING row config.

Explicit row configuration wins over runtime-derived defaults unless
OVERRIDE-RUNTIME-KEYS-P is true, in which case generated runtime-derived
keys replace existing values while other row configuration is preserved."
  (cond
    ((null generated) (copy-tree existing))
    ((null existing) (copy-tree generated))
    ((and (listp generated) (listp existing)
          (evenp (length generated)) (evenp (length existing)))
     (let ((result (copy-tree existing)))
       (loop for (key value) on generated by #'cddr
             do (if (config-plist-key-p result key)
                    (when override-runtime-keys-p
                      (setf result (config-plist-set
                                    result key (copy-tree value))))
                    (setf result (append result
                                         (list key (copy-tree value))))))
       result))
    (t (copy-tree existing))))

(defun compose-plugin-tree-config-defaults
    (tree values &key descriptor-resolver override-runtime-keys-p)
  "Apply descriptor-declared runtime config defaults to plugin TREE rows.

VALUES is a runtime projection property list. DESCRIPTOR-RESOLVER maps a
plugin id to a PLUGIN-DESCRIPTOR; descriptors without :RUNTIME-CONFIG metadata
leave their row unchanged. Explicit row :CONFIG keys take precedence over
runtime-derived defaults. Rows are not added or removed."
  (let* ((effective-tree (if (listp tree)
                             (copy-tree tree)
                             (list :rows nil :trusted-plugins nil)))
         (rows
           (mapcar
            (lambda (row)
              (let* ((copy (copy-tree row))
                     (plugin-id (getf copy :plugin))
                     (disabled (getf copy :disabled)))
                (when (and plugin-id (not disabled))
                  (let* ((descriptor
                           (and descriptor-resolver
                                (funcall descriptor-resolver plugin-id)))
                         (variant-id
                           (plugin-descriptor-runtime-config-variant
                            descriptor values))
                         (effective-plugin-id (or variant-id plugin-id))
                         (effective-descriptor
                           (if (eq effective-plugin-id plugin-id)
                               descriptor
                               (and descriptor-resolver
                                    (funcall descriptor-resolver
                                             effective-plugin-id))))
                         (generated
                           (plugin-descriptor-runtime-config-defaults
                            effective-descriptor values)))
                    (setf (getf copy :plugin) effective-plugin-id
                          (getf copy :config)
                          (%merge-plugin-config-defaults
                           generated (getf copy :config)
                           :override-runtime-keys-p override-runtime-keys-p))))
                copy))
            (bootstrap-plugin-tree-rows effective-tree))))
    (setf (getf effective-tree :rows) rows)
    effective-tree))
