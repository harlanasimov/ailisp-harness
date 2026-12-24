(in-package #:ailh-kernel)

(defclass plugin ()
  ((id :initarg :id
       :reader plugin-id)
   (name :initarg :name
         :reader %plugin-name)
   (version :initarg :version
            :initform +ailisp-harness-version+
            :reader plugin-version)
   (depends-on :initarg :depends-on
               :initform '()
               :reader plugin-depends-on)
   (optional-dependencies :initarg :optional-dependencies
                          :initform '()
                          :reader plugin-optional-dependencies)
   (version-requirements :initarg :version-requirements
                         :initform '()
                         :reader plugin-version-requirements)
   (runtime-min-version :initarg :runtime-min-version
                        :initform nil
                        :reader plugin-runtime-min-version)
   (runtime-max-version :initarg :runtime-max-version
                        :initform nil
                        :reader plugin-runtime-max-version)
   (manifest-version :initarg :manifest-version
                     :initform 1
                     :reader plugin-manifest-version)
   (service-contracts :initarg :service-contracts
                      :initform '()
                      :reader plugin-service-contracts)
   (permissions :initarg :permissions
                :initform nil
                :reader %plugin-permissions)
   (source-type :initarg :source-type
                :initform :external
                :reader %plugin-source-type)
   (trusted-p :initarg :trusted-p
              :initform nil
              :reader %plugin-trusted-p)
   (required-service-injections :initarg :required-service-injections
                                :initform '()
                                :reader plugin-required-service-injections)
   (optional-service-injections :initarg :optional-service-injections
                                :initform '()
                                :reader plugin-optional-service-injections)
   (config :initarg :config
           :initform nil
           :accessor %plugin-config)
   (status :initform :new
           :accessor plugin-status)
   (failure-condition :initform nil
                      :accessor %plugin-failure-condition))
  (:documentation "Base class for harness plugins.

Subclasses specialize PLUGIN-CONFIG-SPEC, PLUGIN-INITIALIZE, PLUGIN-START,
and PLUGIN-STOP as needed. Lifecycle status is managed exclusively by the
kernel."))

(defmethod initialize-instance :after ((plugin plugin) &key)
  (let ((id (plugin-id plugin))
        (version (plugin-version plugin)))
    (check-type id (and symbol (not null)))
    (check-type version string)
    (%validate-version-string version))
  (dolist (dependency (plugin-depends-on plugin))
    (check-type dependency (and symbol (not null))))
  (dolist (dependency (plugin-optional-dependencies plugin))
    (check-type dependency (and symbol (not null))))
  (dolist (version (list (plugin-runtime-min-version plugin)
                         (plugin-runtime-max-version plugin)))
    (when version
      (unless (stringp version)
        (error 'invalid-plugin-configuration
               :plugin plugin
               :configuration (plugin-config plugin)
               :reason "Runtime compatibility versions must be strings."))
      (%validate-version-string version)))
  (unless (and (integerp (plugin-manifest-version plugin))
               (plusp (plugin-manifest-version plugin)))
    (error 'invalid-plugin-configuration
           :plugin plugin
           :configuration (plugin-config plugin)
           :reason "Manifest version must be a positive integer."))
  (dolist (contract (plugin-service-contracts plugin))
    (unless (and (listp contract) (evenp (length contract)))
      (error 'invalid-plugin-configuration
             :plugin plugin
             :configuration (plugin-config plugin)
             :reason "Service contracts must be property lists.")))
  (multiple-value-bind (required-injections optional-injections)
      (%normalize-plugin-service-injections
       (plugin-required-service-injections plugin)
       (plugin-optional-service-injections plugin)
       (%plugin-provided-service-ids (plugin-service-contracts plugin))
       (lambda (reason)
         (error 'invalid-plugin-configuration
                :plugin plugin
                :configuration (plugin-config plugin)
                :reason reason)))
    (setf (slot-value plugin 'required-service-injections) required-injections
          (slot-value plugin 'optional-service-injections) optional-injections))
  (setf (%plugin-config plugin)
        (%validate-plugin-config plugin (%plugin-config plugin)))
  (%validate-plugin-version-requirements plugin))

(defmethod plugin-name ((plugin plugin))
  "Return the human-readable name of PLUGIN, defaulting to its id string."
  (let ((name (when (slot-boundp plugin 'name)
                (%plugin-name plugin))))
    (or name (symbol-name (plugin-id plugin)))))

(defmethod plugin-config ((plugin plugin))
  "Return a copy of the validated configuration plist of PLUGIN."
  (copy-list (%plugin-config plugin)))

(defmethod plugin-config-spec ((plugin plugin))
  (declare (ignore plugin))
  nil)

(defun plugin-config-value (plugin key &optional (default nil default-supplied-p))
  "Return the configuration value for KEY from PLUGIN.

If KEY is absent and DEFAULT was supplied, return DEFAULT. Otherwise signal
MISSING-PLUGIN-CONFIG-KEY."
  (check-type plugin plugin)
  (check-type key (and symbol (not null)))
  (let ((config (plugin-config plugin)))
    (loop for (candidate value) on config by #'cddr
          when (eq candidate key)
            do (return-from plugin-config-value value))
    (if default-supplied-p
        default
        (error 'missing-plugin-config-key :plugin plugin :key key))))

(defmethod plugin-initialize ((plugin plugin) context)
  (declare (ignore context))
  plugin)

(defmethod plugin-start ((plugin plugin) context)
  (declare (ignore context))
  plugin)

(defmethod plugin-stop ((plugin plugin) context)
  (declare (ignore context))
  plugin)

(defmethod plugin-resolve ((plugin plugin) resolver)
  (declare (ignore resolver))
  t)

(defmethod plugin-install-resources ((plugin plugin) context)
  (declare (ignore context))
  plugin)

(defmethod plugin-dispose ((plugin plugin) context)
  (declare (ignore context))
  plugin)

(defmethod plugin-health ((plugin plugin) context)
  (declare (ignore plugin context))
  :healthy)

(defgeneric plugin-deprecation-diagnostics (plugin)
  (:documentation "Return structured deprecation warning plists for PLUGIN.

Each warning is a property list with at least :CODE, :ISSUE, :SEVERITY,
:STATUS, :MESSAGE, :REPLACEMENT, and :REMOVAL-TASK. Implementations report
legacy compatibility adapters without signaling errors during normal
lifecycle operations.")
  (:method ((plugin plugin))
    (declare (ignore plugin))
    nil))

(defmethod plugin-migrate ((plugin plugin) from-version context)
  (declare (ignore plugin from-version context))
  t)

(defmethod plugin-upgrade-instance ((plugin plugin) from-version context)
  (plugin-migrate plugin from-version context)
  plugin)
