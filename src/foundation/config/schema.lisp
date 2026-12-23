(in-package #:ailh-config)

(defparameter +config-schema-version+ 1)

(defclass config-field ()
  ((key :initarg :key :reader config-field-key)
   (type :initarg :type :initform :any :reader config-field-type)
   (type-label :initarg :type-label :initform nil :reader %config-field-type-label)
   (default :initarg :default :initform nil :reader config-field-default)
   (default-supplied-p :initarg :default-supplied-p :initform nil
                       :reader config-field-default-supplied-p)
   (description :initarg :description :initform nil :reader config-field-description)
   (required-p :initarg :required-p :initform nil :reader config-field-required-p)
   (secret-p :initarg :secret-p :initform nil :reader config-field-secret-p)
   (secret-reference-p :initarg :secret-reference-p :initform nil
                       :reader config-field-secret-reference-p)
   (control-p :initarg :control-p :initform nil :reader config-field-control-p)
   (choices :initarg :choices :initform nil :reader config-field-choices)
   (minimum :initarg :minimum :initform nil :reader config-field-minimum)
   (maximum :initarg :maximum :initform nil :reader config-field-maximum)
   (minimum-exclusive-p :initarg :minimum-exclusive-p :initform nil
                        :reader config-field-minimum-exclusive-p)
   (maximum-exclusive-p :initarg :maximum-exclusive-p :initform nil
                        :reader config-field-maximum-exclusive-p)
   (min-length :initarg :min-length :initform nil :reader %config-field-min-length)
   (max-length :initarg :max-length :initform nil :reader %config-field-max-length)
   (element-type :initarg :element-type :initform nil
                 :reader config-field-element-type)
   (child-domain :initarg :child-domain :initform nil
                 :reader config-field-child-domain)
   (item-domain :initarg :item-domain :initform nil
                :reader config-field-item-domain)
   (normalizer :initarg :normalizer :initform nil
               :reader config-field-normalizer)
   (validator :initarg :validator :initform nil
              :reader %config-field-validator)
   (merge-policy :initarg :merge-policy :initform :replace
                 :reader config-field-merge-policy)
   (allow-nil-p :initarg :allow-nil-p :initform nil
                :reader config-field-allow-nil-p))
  (:documentation "Declarative metadata and normalization rules for one configuration key."))

(defclass config-domain ()
  ((name :initarg :name :reader config-domain-name)
   (description :initarg :description :initform nil :reader config-domain-description)
   (fields :initarg :fields :initform '() :reader %config-domain-own-fields)
   (extends :initarg :extends :initform '() :reader config-domain-extends)
   (registry :initarg :registry :initform nil :reader %config-domain-registry))
  (:documentation "Named configuration domain with fields and optional parent domains."))

(defclass config-schema-registry ()
  ((domains :initform (make-hash-table :test #'eq) :reader %config-registry-domains)
   (order :initform '() :accessor %config-registry-order))
  (:documentation "Registry of named declarative configuration domains."))

(defun make-config-schema-registry ()
  "Create an empty configuration schema registry."
  (make-instance 'config-schema-registry))

(defun %plist-has-key-p (plist key)
  (loop for (candidate nil) on plist by #'cddr
        thereis (eq candidate key)))

(defun %proper-list-p (value)
  (handler-case
      (progn (length value) t)
    (error () nil)))

(defun %proper-plist-p (value)
  (and (listp value)
       (%proper-list-p value)
       (evenp (length value))))

(defun %schema-invalid (condition-type &rest initargs)
  (apply #'error condition-type initargs))

(defun %field-spec-allowed-keys ()
  '(:key :type :type-label :default :description :required-p :secret-p
    :secret-reference-p :control-p :choices :minimum :maximum
    :minimum-exclusive-p :maximum-exclusive-p :min-length :max-length
    :element-type :child-domain :item-domain :normalizer :validator
    :merge-policy :allow-nil))

(defun %bool-spec (value description condition-type &rest initargs)
  (unless (member value '(t nil) :test #'eq)
    (apply #'%schema-invalid condition-type
           :reason (format nil "~A must be T or NIL, got ~S." description value)
           initargs))
  value)

(defun %normalize-field-spec (raw domain)
  (unless (and (%proper-plist-p raw) (%plist-has-key-p raw :key))
    (%schema-invalid 'invalid-config-field
                     :domain domain :key nil
                     :reason "Configuration field spec must be a plist with :KEY."))
  (let ((seen '()))
    (loop for (key nil) on raw by #'cddr
          do (unless (member key (%field-spec-allowed-keys) :test #'eq)
               (%schema-invalid 'invalid-config-field
                                :domain domain :key (getf raw :key)
                                :reason (format nil "Unknown field spec key ~S." key)))
             (when (member key seen :test #'eq)
               (%schema-invalid 'invalid-config-field
                                :domain domain :key (getf raw :key)
                                :reason (format nil "Duplicate field spec key ~S." key)))
             (push key seen)))
  (let* ((key (getf raw :key))
         (type (getf raw :type :any))
         (choices (getf raw :choices))
         (minimum (getf raw :minimum))
         (maximum (getf raw :maximum))
         (min-length (getf raw :min-length))
         (max-length (getf raw :max-length))
         (element-type (getf raw :element-type))
         (child-domain (getf raw :child-domain))
         (item-domain (getf raw :item-domain))
         (normalizer (getf raw :normalizer))
         (validator (getf raw :validator))
         (merge-policy (getf raw :merge-policy :replace))
         (default-supplied-p (%plist-has-key-p raw :default))
         (default (getf raw :default)))
    (unless (keywordp key)
      (%schema-invalid 'invalid-config-field
                       :domain domain :key key
                       :reason "Configuration field :KEY must be a keyword."))
    (unless (keywordp type)
      (%schema-invalid 'invalid-config-field
                       :domain domain :key key
                       :reason (format nil "Configuration field :TYPE must be a keyword, got ~S." type)))
    (when (and choices (not (%proper-list-p choices)))
      (%schema-invalid 'invalid-config-field
                       :domain domain :key key
                       :reason "Configuration field :CHOICES must be a list."))
    (dolist (limit (list minimum maximum min-length max-length))
      (when (and limit (not (realp limit)))
        (%schema-invalid 'invalid-config-field
                         :domain domain :key key
                         :reason (format nil "Configuration field bound ~S must be a real number." limit))))
    (when (and child-domain (not (keywordp child-domain)))
      (%schema-invalid 'invalid-config-field
                       :domain domain :key key
                       :reason "Configuration field :CHILD-DOMAIN must be a keyword."))
    (when (and item-domain (not (keywordp item-domain)))
      (%schema-invalid 'invalid-config-field
                       :domain domain :key key
                       :reason "Configuration field :ITEM-DOMAIN must be a keyword."))
    (unless (member merge-policy '(:replace :deep-merge) :test #'eq)
      (%schema-invalid 'invalid-config-field
                       :domain domain :key key
                       :reason "Configuration field :MERGE-POLICY must be :REPLACE or :DEEP-MERGE."))
    (when (and default-supplied-p
               (not (or (null default) (member type '(:any :plist) :test #'eq)
                        (eq type :list)
                        (eq type :string-list)))
               (not (config-type-accepts-p type default)))
      (%schema-invalid 'invalid-config-field
                       :domain domain :key key
                       :reason (format nil "Default value ~S does not satisfy type ~S." default type)))
    (make-instance 'config-field
                   :key key
                   :type type
                   :type-label (getf raw :type-label)
                   :default default
                   :default-supplied-p default-supplied-p
                   :description (getf raw :description)
                   :required-p (%bool-spec (getf raw :required-p nil)
                                           ":REQUIRED-P" 'invalid-config-field
                                           :domain domain :key key)
                   :secret-p (%bool-spec (getf raw :secret-p nil)
                                         ":SECRET-P" 'invalid-config-field
                                         :domain domain :key key)
                   :secret-reference-p
                   (%bool-spec (getf raw :secret-reference-p nil)
                               ":SECRET-REFERENCE-P" 'invalid-config-field
                               :domain domain :key key)
                   :control-p (%bool-spec (getf raw :control-p nil)
                                          ":CONTROL-P" 'invalid-config-field
                                          :domain domain :key key)
                   :choices choices
                   :minimum minimum
                   :maximum maximum
                   :minimum-exclusive-p (getf raw :minimum-exclusive-p nil)
                   :maximum-exclusive-p (getf raw :maximum-exclusive-p nil)
                   :min-length min-length
                   :max-length max-length
                   :element-type element-type
                   :child-domain child-domain
                   :item-domain item-domain
                   :normalizer normalizer
                   :validator validator
                   :merge-policy merge-policy
                   :allow-nil-p (%bool-spec (getf raw :allow-nil nil)
                                            ":ALLOW-NIL" 'invalid-config-field
                                            :domain domain :key key))))

(defun %validate-extends (registry extends domain)
  (unless (or (null extends) (%proper-list-p extends))
    (%schema-invalid 'invalid-config-domain :domain domain
                     :reason ":EXTENDS must be a list of domain keywords."))
  (dolist (parent extends)
    (unless (keywordp parent)
      (%schema-invalid 'invalid-config-domain :domain domain
                       :reason (format nil "Extended domain ~S must be a keyword." parent)))
    (unless (gethash parent (%config-registry-domains registry))
      (%schema-invalid 'invalid-config-domain :domain domain
                       :reason (format nil "Extended domain ~S is not registered." parent))))
  extends)

(defun %effective-domain-fields (registry name &optional seen)
  (let ((domain (gethash name (%config-registry-domains registry))))
    (unless domain
      (%schema-invalid 'invalid-config-domain :domain name
                       :reason "Configuration domain is not registered."))
    (when (member name seen :test #'eq)
      (%schema-invalid 'invalid-config-domain :domain name
                       :reason "Cyclic configuration domain inheritance."))
    (let ((fields '())
          (keys (make-hash-table :test #'eq)))
      (labels ((add-field (field source)
                 (let ((key (config-field-key field)))
                   (when (gethash key keys)
                     (%schema-invalid 'invalid-config-field
                                      :domain name :key key
                                      :reason (format nil "Duplicate field inherited from ~S." source)))
                   (setf (gethash key keys) field)
                   (setf fields (append fields (list field))))))
        (dolist (field (%config-domain-own-fields domain))
          (add-field field name))
        (dolist (parent (config-domain-extends domain))
          (dolist (field (%effective-domain-fields registry parent (cons name seen)))
            (add-field field parent))))
      fields)))

(defun register-config-domain (registry name &key description fields extends)
  "Register or replace configuration domain NAME in REGISTRY.

FIELDS is a list of field spec plists. EXTENDS names already-registered
domains whose fields are inherited after this domain's own fields. Duplicate
keys within the domain or inherited from parents fail closed."
  (check-type registry config-schema-registry)
  (unless (keywordp name)
    (%schema-invalid 'invalid-config-domain :domain name
                     :reason "Configuration domain name must be a keyword."))
  (let* ((extends (%validate-extends registry extends name))
         (normalized-fields
           (mapcar (lambda (raw) (%normalize-field-spec raw name)) fields))
         (keys (make-hash-table :test #'eq)))
    (dolist (field normalized-fields)
      (when (gethash (config-field-key field) keys)
        (%schema-invalid 'invalid-config-field
                         :domain name :key (config-field-key field)
                         :reason "Duplicate configuration field key."))
      (setf (gethash (config-field-key field) keys) field))
    (let ((domain (make-instance 'config-domain
                                 :name name
                                 :description description
                                 :fields normalized-fields
                                 :extends extends
                                 :registry registry)))
      (setf (gethash name (%config-registry-domains registry)) domain)
      (unless (member name (%config-registry-order registry) :test #'eq)
        (setf (%config-registry-order registry)
              (append (%config-registry-order registry) (list name))))
      (%effective-domain-fields registry name)
      domain)))

(defun config-schema-domain (registry name)
  "Return the registered configuration domain NAME in REGISTRY."
  (check-type registry config-schema-registry)
  (or (gethash name (%config-registry-domains registry))
      (%schema-invalid 'invalid-config-domain :domain name
                       :reason "Configuration domain is not registered.")))

(defun config-schema-domains (registry)
  "Return domains in registration order."
  (check-type registry config-schema-registry)
  (mapcar (lambda (name) (config-schema-domain registry name))
          (copy-list (%config-registry-order registry))))

(defun config-schema-domain-names (registry)
  "Return the registered configuration domain names."
  (mapcar #'config-domain-name (config-schema-domains registry)))

(defun config-domain-fields (domain &optional registry)
  "Return the effective ordered fields of DOMAIN, including inherited fields."
  (check-type domain config-domain)
  (let ((registry (or registry (%config-domain-registry domain))))
    (if registry
        (%effective-domain-fields registry (config-domain-name domain))
        (%config-domain-own-fields domain))))

(defun config-domain-keys (domain &key registry)
  "Return the ordered list of keys accepted by DOMAIN, including inherited keys."
  (mapcar #'config-field-key (config-domain-fields domain registry)))

(defun config-schema-domain-keys (registry domain)
  "Return ordered keys for DOMAIN in REGISTRY."
  (config-domain-keys (config-schema-domain registry domain) :registry registry))

(defun config-domain-field (domain key &optional registry)
  "Return the field descriptor for KEY in DOMAIN, or NIL."
  (find key (config-domain-fields domain registry)
        :key #'config-field-key :test #'eq))

(defun config-field-type-label (field)
  "Return a human-readable type label for FIELD."
  (check-type field config-field)
  (or (%config-field-type-label field)
      (let ((type (config-field-type field))
            (minimum (config-field-minimum field))
            (maximum (config-field-maximum field))
            (minimum-exclusive-p (config-field-minimum-exclusive-p field))
            (maximum-exclusive-p (config-field-maximum-exclusive-p field))
            (choices (config-field-choices field))
            (element-type (config-field-element-type field))
            (child-domain (config-field-child-domain field))
            (item-domain (config-field-item-domain field)))
        (flet ((range (name)
                 (cond
                   ((and minimum maximum)
                    (format nil "~A in ~A~D, ~D~A"
                            name
                            (if minimum-exclusive-p "(" "[")
                            minimum maximum
                            (if maximum-exclusive-p ")" "]")))
                   (minimum (format nil "~A ~A ~D" name
                                    (if minimum-exclusive-p ">" ">=") minimum))
                   (maximum (format nil "~A ~A ~D" name
                                    (if maximum-exclusive-p "<" "<=") maximum))
                   (t name))))
          (case type
            (:any "any")
            (:boolean "boolean")
            (:integer (range "integer"))
            (:positive-integer "positive integer")
            (:non-negative-integer "non-negative integer")
            (:real (range "real"))
            (:string "string")
            (:keyword "keyword")
            (:symbol "symbol")
            (:enum (if choices
                       (format nil "~{~A~^ | ~}"
                               (mapcar (lambda (choice)
                                         (if (keywordp choice)
                                             (format nil ":~A"
                                                     (string-upcase (symbol-name choice)))
                                             (format nil "~S" choice)))
                                       choices))
                       "choice"))
            (:path "path")
            (:directory "directory path")
            (:list (cond
                     (item-domain (format nil "list of ~(~A~) entries" item-domain))
                     (element-type (format nil "list of ~(~A~)" element-type))
                     (t "list")))
            (:string-list "list of strings")
            (:keyword-list "list of keywords")
            (:plist (if child-domain
                        (format nil "plist (~A domain)" child-domain)
                        "plist"))
            (otherwise (string-downcase (symbol-name type))))))))

(defun config-field-dump (field)
  "Return a deterministic safe plist description of FIELD."
  (check-type field config-field)
  (append
   (list :key (config-field-key field)
         :type (config-field-type field)
         :type-label (config-field-type-label field)
         :required-p (and (config-field-required-p field) t)
         :default-supplied-p (and (config-field-default-supplied-p field) t))
   (when (config-field-default-supplied-p field)
     (list :default (copy-tree (config-field-default field))))
   (when (config-field-description field)
     (list :description (config-field-description field)))
   (when (config-field-secret-p field)
     (list :secret-p t))
   (when (config-field-secret-reference-p field)
     (list :secret-reference-p t))
   (when (config-field-control-p field)
     (list :control-p t))
   (when (config-field-choices field)
     (list :choices (copy-list (config-field-choices field))))
   (when (config-field-minimum field)
     (list :minimum (config-field-minimum field)))
   (when (config-field-maximum field)
     (list :maximum (config-field-maximum field)))
   (when (config-field-minimum-exclusive-p field)
     (list :minimum-exclusive-p t))
   (when (config-field-maximum-exclusive-p field)
     (list :maximum-exclusive-p t))
   (when (config-field-element-type field)
     (list :element-type (config-field-element-type field)))
   (when (config-field-child-domain field)
     (list :child-domain (config-field-child-domain field)))
   (when (config-field-item-domain field)
     (list :item-domain (config-field-item-domain field)))
   (when (config-field-normalizer field)
     (list :normalizer (if (symbolp (config-field-normalizer field))
                           (config-field-normalizer field)
                           :function)))
   (when (config-field-allow-nil-p field)
     (list :allow-nil t))
   (unless (eq (config-field-merge-policy field) :replace)
     (list :merge-policy (config-field-merge-policy field)))))

(defun config-field-schema-plist (field)
  "Return a compact schema plist compatible with the CLI schema dump."
  (check-type field config-field)
  (append
   (list :key (config-field-key field)
         :type (config-field-type-label field))
   (when (config-field-default-supplied-p field)
     (list :default (copy-tree (config-field-default field))))
   (when (config-field-description field)
     (list :description (config-field-description field)))
   (when (config-field-required-p field)
     (list :required-p t))
   (when (config-field-secret-p field)
     (list :secret-p t))
   (when (config-field-secret-reference-p field)
     (list :secret-reference-p t))
   (when (config-field-control-p field)
     (list :control-p t))
   (unless (eq (config-field-merge-policy field) :replace)
     (list :merge-policy (config-field-merge-policy field)))))

(defun config-domain-schema-plists (domain &key registry)
  "Return compact schema plists for DOMAIN's effective fields."
  (mapcar #'config-field-schema-plist (config-domain-fields domain registry)))

(defun config-schema-domain-plists (registry domain)
  "Return compact schema plists for DOMAIN in REGISTRY."
  (config-domain-schema-plists (config-schema-domain registry domain)
                               :registry registry))

(defun config-domain-dump (domain &key registry)
  "Return a safe data dump of config DOMAIN."
  (check-type domain config-domain)
  (list :name (config-domain-name domain)
        :description (config-domain-description domain)
        :extends (copy-list (config-domain-extends domain))
        :keys (config-domain-keys domain :registry registry)
        :fields (mapcar #'config-field-dump
                        (config-domain-fields domain registry))))

(defun config-schema-dump (registry &key domain)
  "Return a deterministic printable schema dump for REGISTRY or one DOMAIN."
  (check-type registry config-schema-registry)
  (if domain
      (config-domain-dump (config-schema-domain registry domain) :registry registry)
      (list :version +config-schema-version+
            :domains (mapcar (lambda (item)
                               (config-domain-dump item :registry registry))
                             (config-schema-domains registry)))))

(defun config-default-value (registry domain key)
  "Return (values default supplied-p) for DOMAIN's KEY."
  (let* ((dom (config-schema-domain registry domain))
         (field (config-domain-field dom key registry)))
    (unless field
      (%schema-invalid 'invalid-config-field
                       :domain domain :key key
                       :reason "Configuration field is not registered."))
    (values (config-field-default field)
            (config-field-default-supplied-p field))))

(defun config-type-accepts-p (type value)
  (case type
    (:any t)
    (:boolean (member value '(t nil) :test #'eq))
    ((:integer :positive-integer :non-negative-integer) (integerp value))
    (:real (realp value))
    (:string (stringp value))
    (:keyword (keywordp value))
    (:symbol (and value (symbolp value)))
    (:enum (not (null value)))
    (:path (or (stringp value) (pathnamep value)))
    (:directory (or (stringp value) (pathnamep value)))
    (:list (%proper-list-p value))
    (:string-list (and (%proper-list-p value) (every #'stringp value)))
    (:keyword-list (and (%proper-list-p value) (every #'keywordp value)))
    (:plist (%proper-plist-p value))
    (otherwise t)))
