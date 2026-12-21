(in-package #:lisp-harness.kernel)

(defun %layered-proper-plist-p (plist)
  (and (listp plist) (evenp (length plist))))

(defun %default-layer-priority (name)
  (let ((key (cond
               ((keywordp name) name)
               ((symbolp name) (intern (string-upcase (symbol-name name)) :keyword))
               ((stringp name) (intern (string-upcase name) :keyword))
               (t nil))))
    (case key
      (:defaults 0)
      (:bundle 10)
      (:profile 20)
      (:project 30)
      (:local 40)
      (otherwise 100))))

(defclass <config-layer> ()
  ((name :initarg :name
         :reader config-layer-name)
   (priority :initarg :priority
             :reader config-layer-priority)
   (values :initarg :values
           :reader %config-layer-values))
  (:documentation "One named configuration overlay layer with deterministic priority."))

(defun %validate-layer-name (name)
  (unless (or (and name (symbolp name))
              (and (stringp name) (plusp (length name))))
    (error 'invalid-config-layer
           :reason (format nil "Configuration layer name must be a non-nil symbol or non-empty string, got ~S."
                           name)))
  name)

(defun %validate-layer-values (values)
  (unless (%layered-proper-plist-p values)
    (error 'invalid-config-layer
           :reason (format nil "Configuration layer values must be an even-length property list, got ~S."
                           values)))
  (let ((seen '()))
    (loop for (key nil) on values by #'cddr
          do (unless (and key (symbolp key))
               (error 'invalid-config-layer
                      :reason (format nil "Configuration key ~S must be a non-nil symbol." key)))
             (when (member key seen :test #'eq)
               (error 'invalid-config-layer
                      :reason (format nil "Duplicate configuration key ~S in layer." key)))
             (push key seen)))
  (copy-list values))

(defun make-config-layer (&key name values (priority nil priority-supplied-p))
  "Create a validated <CONFIG-LAYER>.

NAME is a symbol/string. VALUES is a property list. PRIORITY defaults from
standard layer names (:defaults 0, :bundle 10, :profile 20, :project 30,
:local 40; unknown names 100)."
  (%validate-layer-name name)
  (let ((priority (if priority-supplied-p priority (%default-layer-priority name))))
    (unless (integerp priority)
      (error 'invalid-config-layer
             :reason (format nil "Configuration layer priority must be an integer, got ~S."
                             priority)))
    (make-instance '<config-layer>
                   :name name
                   :priority priority
                   :values (%validate-layer-values values))))

(defun config-layer-values (layer)
  "Return a fresh copy of LAYER's configuration plist."
  (check-type layer <config-layer>)
  (copy-list (%config-layer-values layer)))

(defclass <layered-config> ()
  ((layers :initform '()
           :accessor %layered-config-layers)
   (schema :initarg :schema
           :initform '()
           :reader %layered-config-schema))
  (:documentation "Ordered layered configuration with schema validation."))

(defun %normalize-layered-schema (schema)
  (unless (listp schema)
    (error 'invalid-config-schema
           :spec schema
           :reason "Configuration schema must be a list of entries."))
  (let ((normalized '())
        (seen '()))
    (dolist (raw schema (nreverse normalized))
      (flet ((invalid (reason)
               (error 'invalid-config-schema :spec raw :reason reason)))
        (unless (and (%layered-proper-plist-p raw) raw)
          (invalid "Schema entry must be a non-empty property list with :KEY."))
        (let ((allowed '(:key :type :default :default-supplied-p :required-p))
              (keys '()))
          (loop for (key nil) on raw by #'cddr
                do (unless (member key allowed :test #'eq)
                     (invalid (format nil "Unknown schema key ~S." key)))
                   (when (member key keys :test #'eq)
                     (invalid (format nil "Duplicate schema key ~S." key)))
                   (push key keys)))
        (let* ((key (getf raw :key))
               (type (getf raw :type))
               (required-p (let ((value (getf raw :required-p)))
                             (unless (member value '(t nil))
                               (invalid ":REQUIRED-P must be T or NIL."))
                             value))
               (default-supplied-p
                 (if (%plist-has-key-p raw :default-supplied-p)
                     (let ((value (getf raw :default-supplied-p)))
                       (unless (member value '(t nil))
                         (invalid ":DEFAULT-SUPPLIED-P must be T or NIL."))
                       value)
                     (%plist-has-key-p raw :default)))
               (default (getf raw :default)))
          (unless (and key (symbolp key))
            (invalid "Schema :KEY must be a non-nil symbol."))
          (when (member key seen :test #'eq)
            (invalid (format nil "Duplicate configuration key ~S in schema." key)))
          (when (and default-supplied-p type (not (typep default type)))
            (invalid (format nil "Default value ~S for key ~S does not match type ~S."
                             default key type)))
          (push key seen)
          (push (list :key key
                      :type type
                      :default default
                      :default-supplied-p default-supplied-p
                      :required-p (and required-p t))
                normalized))))))

(defun make-layered-config (&key layers schema)
  "Create a <LAYERED-CONFIG> from optional LAYERS and SCHEMA.

LAYERS is a list of <CONFIG-LAYER> objects applied through
LAYERED-CONFIG-SET-LAYER, so a later layer with the same name replaces an
earlier one."
  (check-type layers list)
  (let ((config (make-instance '<layered-config>
                               :schema (%normalize-layered-schema schema))))
    (dolist (layer layers config)
      (check-type layer <config-layer>)
      (layered-config-set-layer config layer))))

(defun layered-config-layers (config)
  "Return layers sorted from lowest to highest precedence as a fresh list."
  (check-type config <layered-config>)
  (copy-list (%layered-config-layers config)))

(defun layered-config-schema (config)
  "Return CONFIG's normalized schema entries as a fresh list."
  (check-type config <layered-config>)
  (copy-tree (%layered-config-schema config)))

(defun %config-schema-spec (config key)
  (find key (%layered-config-schema config)
        :key (lambda (spec) (getf spec :key))
        :test #'eq))

(defun %validate-layer-against-schema (config layer)
  (let ((schema (%layered-config-schema config)))
    (when schema
      (loop for (key value) on (%config-layer-values layer) by #'cddr
            for spec = (%config-schema-spec config key)
            do (unless spec
                 (error 'unknown-config-key
                        :key key
                        :reason (format nil "Unknown layered configuration key ~S." key)))
               (let ((type (getf spec :type)))
                 (when (and type (not (typep value type)))
                   (error 'invalid-config-value
                          :key key
                          :value value
                          :expected-type type
                          :reason (format nil "Value ~S for key ~S does not satisfy type ~S."
                                          value key type)))))))
  layer)

(defun layered-config-set-layer (config layer)
  "Insert or replace LAYER (matching by name), validate it, and return CONFIG.

Layers are ordered by priority ascending; layers with equal priority keep
insertion order (later layers win)."
  (check-type config <layered-config>)
  (check-type layer <config-layer>)
  (%validate-layer-against-schema config layer)
  (let* ((name (config-layer-name layer))
         (existing (find name (%layered-config-layers config)
                         :key #'config-layer-name :test #'equal)))
    (if existing
        (setf (nth (position existing (%layered-config-layers config) :test #'eq)
                   (%layered-config-layers config))
              layer)
        (setf (%layered-config-layers config)
              (append (%layered-config-layers config) (list layer))))
    (setf (%layered-config-layers config)
          (stable-sort (%layered-config-layers config) #'<
                       :key #'config-layer-priority))
    config))

(defun layered-config-set (config name values &key (priority nil priority-supplied-p))
  "Create a layer from NAME/VALUES and install it in CONFIG."
  (layered-config-set-layer
   config
   (apply #'make-config-layer :name name :values values
                             (when priority-supplied-p (list :priority priority)))))

(defun layered-config-layer (config name)
  "Return the layer named NAME in CONFIG, or NIL."
  (check-type config <layered-config>)
  (find name (%layered-config-layers config)
        :key #'config-layer-name :test #'equal))

(defun layered-config-remove-layer (config name)
  "Remove layer NAME from CONFIG and return CONFIG."
  (check-type config <layered-config>)
  (setf (%layered-config-layers config)
        (remove name (%layered-config-layers config)
                :key #'config-layer-name :test #'equal))
  config)

(defun effective-config (config)
  "Resolve CONFIG to a validated effective property list.

Schema defaults are applied first, then layers in ascending priority order
(later layers override earlier keys). Missing required keys signal
MISSING-CONFIG-KEY."
  (check-type config <layered-config>)
  (let ((schema (%layered-config-schema config))
        (effective '()))
    (dolist (spec schema)
      (when (getf spec :default-supplied-p)
        (setf effective (append effective
                                (list (getf spec :key) (getf spec :default))))))
    (dolist (layer (%layered-config-layers config))
      (loop for (key value) on (%config-layer-values layer) by #'cddr
            for spec = (%config-schema-spec config key)
            do (when (and spec (getf spec :type) (not (typep value (getf spec :type))))
                 (error 'invalid-config-value
                        :key key
                        :value value
                        :expected-type (getf spec :type)
                        :reason (format nil "Value ~S for key ~S does not satisfy type ~S."
                                        value key (getf spec :type))))
               (let ((tail (loop for candidate on effective by #'cddr
                                 when (eq (car candidate) key)
                                   return candidate)))
                 (if tail
                     (setf (cadr tail) value)
                     (setf effective (append effective (list key value)))))))
    (dolist (spec schema)
      (let ((key (getf spec :key)))
        (when (and (getf spec :required-p)
                   (not (getf spec :default-supplied-p))
                   (not (%plist-has-key-p effective key)))
          (error 'missing-config-key
                 :key key
                 :reason (format nil "Missing required configuration key ~S." key)))))
    effective))

(defun layered-config-schema-dump (config)
  "Return a deterministic, printable description of CONFIG's schema."
  (check-type config <layered-config>)
  (mapcar (lambda (spec)
            (let ((type (getf spec :type)))
              (list :key (getf spec :key)
                    :type (when type (prin1-to-string type))
                    :type-spec type
                    :required-p (and (getf spec :required-p) t)
                    :default-supplied-p (and (getf spec :default-supplied-p) t)
                    :default (getf spec :default))))
          (%layered-config-schema config)))

(defun layered-config-dump (config)
  "Return layers, effective values, and schema data for CONFIG as a plist."
  (check-type config <layered-config>)
  (list :layers (mapcar (lambda (layer)
                          (list :name (config-layer-name layer)
                                :priority (config-layer-priority layer)
                                :values (config-layer-values layer)))
                        (%layered-config-layers config))
        :effective (effective-config config)
        :schema (layered-config-schema-dump config)))

(defun render-config-schema (config &optional (stream nil))
  "Render CONFIG's schema as readable text, returning a string when STREAM is NIL."
  (let ((render (lambda (output)
                  (let ((schema (layered-config-schema-dump config)))
                    (if (null schema)
                        (format output "(no configuration schema)~%")
                        (dolist (entry schema)
                          (format output "~S type=~A required=~S default=~S~%"
                                  (getf entry :key)
                                  (or (getf entry :type) "any")
                                  (getf entry :required-p)
                                  (if (getf entry :default-supplied-p)
                                      (getf entry :default)
                                      :none))))))))
    (if stream
        (progn (funcall render stream) config)
        (with-output-to-string (output)
          (funcall render output)))))

(defun render-effective-config (config &optional (stream nil))
  "Render CONFIG's layers and effective values, returning a string when STREAM is NIL."
  (let ((render (lambda (output)
                  (let ((data (layered-config-dump config)))
                    (format output "Layers (~D):~%"
                            (length (getf data :layers)))
                    (if (null (getf data :layers))
                        (format output "  (none)~%")
                        (dolist (layer (getf data :layers))
                          (format output "  ~S priority=~D values=~S~%"
                                  (getf layer :name)
                                  (getf layer :priority)
                                  (getf layer :values))))
                    (format output "Effective: ~S~%" (getf data :effective))))))
    (if stream
        (progn (funcall render stream) config)
        (with-output-to-string (output)
          (funcall render output)))))
