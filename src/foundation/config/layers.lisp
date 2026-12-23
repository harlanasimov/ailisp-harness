(in-package #:ailh-config)

;;; Shared config normalization helpers, safe readers, and layered resolution

(defun config-field-spec (key type &rest options)
  "Build one declarative configuration field spec plist."
  (append (list :key key :type type) options))

(defun config-plist-key-p (plist key)
  "Return true when PLIST contains KEY."
  (loop for (candidate nil) on plist by #'cddr
        thereis (eq candidate key)))

(defun config-proper-list-p (value)
  "Return true when VALUE is a proper, non-circular list."
  (integerp (handler-case (list-length value)
              (error () nil))))

(defun config-proper-plist-p (value)
  "Return true when VALUE is an even-length proper list."
  (and (config-proper-list-p value)
       (evenp (length value))))

(defun config-normalize-boolean (value &key (description "Value"))
  "Validate VALUE as T or NIL and return it."
  (unless (member value '(t nil) :test #'eq)
    (error 'invalid-configuration
           :reason (format nil "~A must be T or NIL, got ~S." description value)))
  value)

(defun config-resolve-pathname (value base &key directory)
  "Resolve VALUE against BASE, optionally ensuring a directory pathname."
  (unless (or (stringp value) (pathnamep value))
    (error 'invalid-configuration
           :reason (format nil "Path must be a string or pathname, got ~S." value)))
  (handler-case
      (let* ((raw (if (pathnamep value) value (pathname value)))
             (base-directory (uiop:ensure-directory-pathname base))
             (merged (if (eq :absolute (first (pathname-directory raw)))
                         raw
                         (merge-pathnames raw base-directory))))
        (if directory
            (uiop:ensure-directory-pathname merged)
            merged))
    (invalid-configuration (condition) (error condition))
    (error (condition)
      (error 'invalid-configuration
             :reason (format nil "Invalid path ~S: ~A" value condition)))))

(defun config-safe-value-p (value &key (max-depth 32) (max-string-length 1048576))
  "Return true when VALUE is a safe bounded configuration datum."
  (let ((seen (make-hash-table :test #'eq)))
    (labels ((walk (node depth)
               (when (> depth max-depth) (return-from walk nil))
               (cond
                 ((or (null node) (eq node t)) t)
                 ((keywordp node) t)
                 ((stringp node) (<= (length node) max-string-length))
                 ((numberp node) (realp node))
                 ((pathnamep node) t)
                 ((consp node)
                  (let ((current node))
                    (loop
                      (cond
                        ((not (consp current))
                         (return (walk current depth)))
                        ((> depth max-depth) (return nil))
                        ((gethash current seen) (return nil))
                        (t
                         (setf (gethash current seen) t)
                         (unless (walk (car current) (1+ depth))
                           (return nil))
                         (setf current (cdr current)))))))
                 (t nil))))
      (walk value 0))))

(defun read-safe-config-sexp-file (pathname
                                   &key (package '#:common-lisp-user)
                                     (max-bytes (* 8 1024 1024)))
  "Read one safe S-expression from PATHNAME without evaluation.

The file size is bounded by MAX-BYTES, *READ-EVAL* is disabled, trailing data
is rejected, and the result is checked with CONFIG-SAFE-VALUE-P."
  (let ((source (merge-pathnames pathname)))
    (handler-case
        (with-open-file (stream source :direction :input :external-format :utf-8)
          (let ((length (file-length stream)))
            (when (and (integerp length) (> length max-bytes))
              (error 'invalid-configuration
                     :source (namestring source)
                     :reason (format nil "Configuration file ~A exceeds ~D bytes."
                                     source max-bytes))))
          (with-standard-io-syntax
            (let ((*read-eval* nil)
                  (*package* (or (and package (find-package package))
                                 (find-package '#:common-lisp-user)))
                  (*readtable* (copy-readtable nil))
                  (eof (gensym "EOF")))
              (let ((form (read stream nil eof)))
                (when (eq form eof)
                  (error 'invalid-configuration
                         :source (namestring source)
                         :reason (format nil "Configuration file ~A is empty." source)))
                (unless (eq (read stream nil eof) eof)
                  (error 'invalid-configuration
                         :source (namestring source)
                         :reason (format nil "Configuration file ~A contains trailing data."
                                         source)))
                (unless (config-safe-value-p form)
                  (error 'invalid-configuration
                         :source (namestring source)
                         :reason (format nil "Configuration file ~A contains an unsafe value."
                                         source)))
                form))))
      (invalid-configuration (condition) (error condition))
      (error (condition)
        (error 'invalid-configuration
               :source (namestring source)
               :reason (format nil "Could not read configuration file ~A: ~A"
                               source condition))))))

(defclass config-layer ()
  ((name :initarg :name :reader config-layer-name)
   (priority :initarg :priority :initform 0 :reader config-layer-priority)
   (source :initarg :source :initform nil :reader config-layer-source)
   (values :initarg :values :initform '() :reader %config-layer-values))
  (:documentation "One ordered configuration layer with provenance."))

(defun make-config-layer (name values &key (priority 0) source)
  "Create a CONFIG-LAYER named NAME with VALUES and provenance."
  (unless (and name (symbolp name))
    (error 'invalid-configuration
           :layer name :source source
           :reason (format nil "Configuration layer name must be a symbol, got ~S." name)))
  (unless (config-proper-plist-p values)
    (error 'invalid-configuration
           :layer name :source source
           :reason (format nil "Configuration layer values must be a property list, got ~S."
                           values)))
  (make-instance 'config-layer
                 :name name :priority priority :source source
                 :values (copy-tree values)))

(defun config-layer-values (layer)
  "Return a fresh copy of LAYER's values plist."
  (check-type layer config-layer)
  (copy-tree (%config-layer-values layer)))

(defun config-plist-set (plist key value)
  "Return a copy of PLIST with KEY set to VALUE."
  (let ((copied (copy-list plist)))
    (loop for tail on copied by #'cddr
          when (eq (car tail) key)
            do (setf (cadr tail) value)
               (return-from config-plist-set copied))
    (append copied (list key value))))

(defun %config-merge-plists (base overlay)
  (let ((result (copy-list base)))
    (loop for (key value) on overlay by #'cddr
          do (let ((existing (when (config-plist-key-p result key)
                               (getf result key))))
               (setf result
                     (config-plist-set
                      result key
                      (if (and existing value
                               (config-proper-plist-p existing)
                               (config-proper-plist-p value))
                          (%config-merge-plists existing value)
                          (copy-tree value))))))
    result))

(defun config-merge-values (registry domain base overlay)
  "Merge OVERLAY onto BASE for DOMAIN using field merge policy metadata."
  (check-type registry config-schema-registry)
  (let* ((dom (config-schema-domain registry domain))
         (result (copy-list base)))
    (loop for (key value) on overlay by #'cddr
          do (let* ((field (config-domain-field dom key registry))
                    (merge-policy (if field
                                      (config-field-merge-policy field)
                                      :replace))
                    (existing (when (config-plist-key-p result key)
                                (getf result key)))
                    (merged
                      (if (and (eq merge-policy :deep-merge)
                               existing value
                               (config-proper-plist-p existing)
                               (config-proper-plist-p value))
                          (%config-merge-plists existing value)
                          (copy-tree value))))
               (setf result (config-plist-set result key merged))))
    result))

(defun resolve-config-layers (registry domain layers
                              &key error-function (allow-control-p t)
                                (validate-children t) (include-defaults nil)
                                (base-directory nil) description
                                (effective-source "effective configuration"))
  "Resolve ordered LAYERS for DOMAIN into normalized effective values.

Layers are sorted by CONFIG-LAYER-PRIORITY, validated individually with layer
and source attribution, merged using schema merge-policy metadata, and the
effective plist is validated last. Returns (values EFFECTIVE NORMALIZED-LAYERS)."
  (check-type registry config-schema-registry)
  (unless (config-proper-list-p layers)
    (error 'invalid-configuration
           :domain domain
           :reason (format nil "Configuration layers must be a proper list, got ~S."
                           layers)))
  (dolist (layer layers)
    (unless (typep layer 'config-layer)
      (error 'invalid-configuration
             :domain domain
             :layer (if (typep layer 'config-layer)
                        (config-layer-name layer)
                        layer)
             :reason (format nil "Configuration layer must be a CONFIG-LAYER, got ~S."
                             layer))))
  (let* ((ordered (stable-sort (copy-list layers) #'<
                               :key #'config-layer-priority))
         (effective '())
         (normalized-layers '()))
    (dolist (layer ordered)
      (let* ((name (config-layer-name layer))
             (source (config-layer-source layer))
             (normalized
               (normalize-config-plist
                registry domain (config-layer-values layer)
                :error-function error-function
                :allow-control-p allow-control-p
                :validate-children validate-children
                :include-defaults nil
                :base-directory base-directory
                :description description
                :layer name
                :source source)))
        (setf effective (config-merge-values registry domain effective normalized))
        (push (make-instance 'config-layer
                             :name name
                             :priority (config-layer-priority layer)
                             :source source
                             :values (copy-tree normalized))
              normalized-layers)))
    (setf normalized-layers (nreverse normalized-layers))
    (let ((effective-values
            (if include-defaults
                (config-effective-values
                 registry domain effective
                 :error-function error-function
                 :allow-control-p allow-control-p
                 :base-directory base-directory
                 :layer :effective
                 :source effective-source)
                (validate-config-plist
                 registry domain effective
                 :error-function error-function
                 :allow-control-p allow-control-p
                 :validate-children validate-children
                 :base-directory base-directory
                 :description description
                 :layer :effective
                 :source effective-source))))
      (values effective-values normalized-layers))))
