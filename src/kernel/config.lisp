(in-package #:lisp-harness.kernel)

(defun make-config-spec (key &key type (default nil default-supplied-p) required-p)
  "Build a plugin configuration specification entry for KEY.

TYPE, when non-NIL, is a Common Lisp type specifier checked with TYPEP.
DEFAULT, when supplied, is used if KEY is absent from the configuration.
REQUIRED-P, when true, makes KEY mandatory unless a default was supplied."
  (check-type key (and symbol (not null)))
  (check-type required-p (member t nil))
  (list :key key
        :type type
        :default default
        :default-supplied-p default-supplied-p
        :required-p required-p))

(defun %plist-has-key-p (plist key)
  (loop for (candidate nil) on plist by #'cddr
        thereis (eq candidate key)))

(defun %ensure-proper-plist (plist &key (allow-nil t))
  (and (listp plist)
       (or allow-nil (not (null plist)))
       (evenp (length plist))))

(defun %normalize-config-specs (plugin specs)
  "Validate raw configuration spec entries for PLUGIN and return normalized entries."
  (unless (listp specs)
    (error 'invalid-plugin-config-spec
           :plugin plugin
           :spec specs
           :reason "Configuration spec must be a list of entries."))
  (let ((normalized '())
        (seen-keys '()))
    (dolist (raw specs (nreverse normalized))
      (flet ((invalid (reason)
               (error 'invalid-plugin-config-spec
                      :plugin plugin
                      :spec raw
                      :reason reason)))
        (unless (and (%ensure-proper-plist raw :allow-nil nil)
                     (%plist-has-key-p raw :key))
          (invalid "Spec entry must be a non-empty property list with :KEY."))
        (let ((allowed '(:key :type :default :default-supplied-p :required-p))
              (entry-keys '()))
          (loop for (key nil) on raw by #'cddr
                do (unless (member key allowed :test #'eq)
                     (invalid (format nil "Unknown spec key ~S." key)))
                   (when (member key entry-keys :test #'eq)
                     (invalid (format nil "Duplicate spec key ~S." key)))
                   (push key entry-keys)))
        (let* ((key (getf raw :key))
               (type (getf raw :type))
               (required-p (let ((value (getf raw :required-p)))
                             (unless (member value '(t nil))
                               (invalid ":REQUIRED-P must be T or NIL."))
                             value))
               (default-supplied-p (if (%plist-has-key-p raw :default-supplied-p)
                                       (let ((value (getf raw :default-supplied-p)))
                                         (unless (member value '(t nil))
                                           (invalid ":DEFAULT-SUPPLIED-P must be T or NIL."))
                                         value)
                                       (%plist-has-key-p raw :default)))
               (default (getf raw :default)))
          (unless (and key (symbolp key))
            (invalid "Spec :KEY must be a non-nil symbol."))
          (when (member key seen-keys :test #'eq)
            (invalid (format nil "Duplicate configuration key ~S in spec." key)))
          (when (and default-supplied-p type (not (typep default type)))
            (invalid (format nil "Default value ~S for key ~S does not match type ~S."
                             default key type)))
          (push key seen-keys)
          (push (list :key key
                      :type type
                      :default default
                      :default-supplied-p default-supplied-p
                      :required-p (and required-p t))
                normalized))))))

(defun %validate-plugin-config (plugin raw-config)
  "Validate RAW-CONFIG against PLUGIN's config spec and return a normalized plist."
  (flet ((invalid (reason)
           (error 'invalid-plugin-configuration
                  :plugin plugin
                  :configuration raw-config
                  :reason reason)))
    (unless (or (null raw-config)
                (and (listp raw-config)
                     (evenp (length raw-config))))
      (invalid "Configuration must be a property list."))
    (let ((config-keys '()))
      (loop for (key nil) on raw-config by #'cddr
            do (unless (and key (symbolp key))
                 (invalid (format nil "Configuration key ~S must be a non-nil symbol." key)))
               (when (member key config-keys :test #'eq)
                 (invalid (format nil "Duplicate configuration key ~S." key)))
               (push key config-keys))
      (let* ((specs (%normalize-config-specs plugin (plugin-config-spec plugin)))
             (spec-keys (mapcar (lambda (spec) (getf spec :key)) specs)))
        (dolist (key config-keys)
          (unless (member key spec-keys :test #'eq)
            (error 'unknown-plugin-config-key :plugin plugin :key key)))
        (let ((normalized '()))
          (dolist (spec specs (nreverse normalized))
            (let* ((key (getf spec :key))
                   (type (getf spec :type))
                   (present (%plist-has-key-p raw-config key)))
              (cond
                (present
                 (let ((value (getf raw-config key)))
                   (when (and type (not (typep value type)))
                     (error 'invalid-plugin-config-value
                            :plugin plugin
                            :key key
                            :value value
                            :expected-type type))
                   (push key normalized)
                   (push value normalized)))
                ((getf spec :default-supplied-p)
                 (push key normalized)
                 (push (getf spec :default) normalized))
                ((getf spec :required-p)
                 (error 'missing-plugin-config-key :plugin plugin :key key))
                (t nil)))))))))
