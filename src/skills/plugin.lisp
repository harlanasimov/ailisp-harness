(in-package #:ailh-skills)

;;; Skills core plugin and service contract

(defparameter +skill-service-contract-version+ "1.0"
  "Contract version for the :SKILL-REGISTRY service.")

(defun %skills-plugin-layer-name (base index)
  (if (zerop index)
      base
      (intern (format nil "~A-~D" (symbol-name base) (1+ index)) :keyword)))

(defun %skills-plugin-layers (plugin)
  (let ((layers (slot-value plugin 'layers))
        (directories (plugin-config-value plugin :skill-directories))
        (base-name (plugin-config-value plugin :layer-name))
        (priority (plugin-config-value plugin :priority)))
    (if layers
        (copy-list layers)
        (loop for directory in directories
              for index from 0
              collect (make-skill-layer
                       :name (%skills-plugin-layer-name base-name index)
                       :directory directory
                       :priority (+ priority index))))))

(defclass skills-plugin (plugin)
  ((catalog :initarg :catalog :initform nil :accessor skills-plugin-catalog)
   (registry :initarg :registry :initform nil :accessor skills-plugin-registry)
   (layers :initarg :layers :initform nil :reader skills-plugin-layers))
  (:documentation "Core skills plugin providing the :SKILL-REGISTRY service.

The plugin builds a layered skill catalog from validated config specs, attaches
it to the plugin scope, installs the registry into the kernel context, and
publishes the :SKILL-REGISTRY service with scope-owned cleanup and diagnostics."))

(defmethod plugin-config-spec ((plugin skills-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :skill-directories
                          :type 'list
                          :default nil)
        (make-config-spec :layer-name
                          :type 'symbol
                          :default :plugin)
        (make-config-spec :priority
                          :type 'integer
                          :default 100)))

(defun make-skills-core-plugin
    (&key (id :core/skills) (version +ailisp-harness-version+)
          (skill-directories nil skill-directories-supplied-p)
          (layer-name nil layer-name-supplied-p)
          (priority nil priority-supplied-p)
          layers)
  "Create the built-in core skills plugin."
  (when (and layers (not (listp layers)))
    (error 'invalid-skill-layer
           :reason "Skills plugin :LAYERS must be a list of SKILL-LAYER objects."))
  (dolist (layer layers)
    (unless (typep layer 'skill-layer)
      (error 'invalid-skill-layer
             :reason (format nil "Skills plugin :LAYERS entry must be a SKILL-LAYER, got ~S."
                             layer))))
  (make-instance 'skills-plugin
                 :id id
                 :name "Core skills plugin"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :layers (copy-list layers)
                 :service-contracts
                 (list (list :id :skill-registry
                             :version +skill-service-contract-version+))
                 :config
                 (append
                  (when skill-directories-supplied-p
                    (list :skill-directories (copy-tree skill-directories)))
                  (when layer-name-supplied-p
                    (list :layer-name layer-name))
                  (when priority-supplied-p
                    (list :priority priority)))))

(defmethod plugin-initialize ((plugin skills-plugin) context)
  (declare (ignore context))
  (let* ((scope (current-plugin-scope))
         (catalog (make-skill-catalog
                   :layers (%skills-plugin-layers plugin)
                   :scope scope)))
    (setf (skills-plugin-catalog plugin) catalog
          (skills-plugin-registry plugin) (skill-catalog-registry catalog)))
  plugin)

(defmethod plugin-start ((plugin skills-plugin) context)
  (unless (skills-plugin-catalog plugin)
    (plugin-initialize plugin context))
  (let* ((catalog (skills-plugin-catalog plugin))
         (registry (skills-plugin-registry plugin)))
    (plugin-register-effect
     (lambda ()
       (when (eq (context-get context +skill-registry-context-key+ nil)
                 registry)
         (context-remove context +skill-registry-context-key+)))
     :description "remove skill registry from kernel context")
    (plugin-register-effect
     (lambda ()
       (when (eq (context-get context +skill-catalog-context-key+ nil)
                 catalog)
         (context-remove context +skill-catalog-context-key+)))
     :description "remove skill catalog from kernel context")
    (install-skill-registry context registry)
    (context-set context +skill-catalog-context-key+ catalog)
    (plugin-provide-service :skill-registry
                            :value registry
                            :scope :singleton
                            :contract-version +skill-service-contract-version+)
    (diagnostics-emit context :info
                      (format nil "Skills core plugin ~S started." (plugin-id plugin))
                      :data (list :plugin-id (plugin-id plugin)
                                  :service-id :skill-registry
                                  :layers (mapcar #'skill-layer-name
                                                  (skill-catalog-layers catalog))
                                  :skill-ids (mapcar #'skill-id
                                                     (skill-catalog-skills catalog))))
    plugin))

(defmethod plugin-stop ((plugin skills-plugin) context)
  (let ((registry (skills-plugin-registry plugin)))
    (when registry
      (when (eq (context-get context +skill-registry-context-key+ nil)
                registry)
        (context-remove context +skill-registry-context-key+))
      (when (eq (context-get context +skill-catalog-context-key+ nil)
                (skills-plugin-catalog plugin))
        (context-remove context +skill-catalog-context-key+))
      (diagnostics-emit context :info
                        (format nil "Skills core plugin ~S stopped." (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :skill-registry))))
  (setf (skills-plugin-catalog plugin) nil
        (skills-plugin-registry plugin) nil)
  plugin)

(defmethod plugin-dispose ((plugin skills-plugin) context)
  (declare (ignore context))
  (setf (skills-plugin-catalog plugin) nil
        (skills-plugin-registry plugin) nil)
  plugin)

(defmethod plugin-health ((plugin skills-plugin) context)
  (let ((registry (skills-plugin-registry plugin)))
    (if (and registry
             (context-has-p context +skill-registry-context-key+)
             (eq (context-get context +skill-registry-context-key+ nil)
                 registry))
        :healthy
        :degraded)))
