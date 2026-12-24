(in-package #:ailh-context-bridge)

;;; Context controller core plugin

(defparameter +context-controller-service-contract-version+ "1.0"
  "Contract version for the :CONTEXT-CONTROLLER service.")

(defconstant +context-controller-context-key+
  :ailh-context/context-controller
  "Context key under which the context core plugin installs its controller.")

(defun %context-core-plugin-install-context-binding
    (context key value description)
  (let ((previous (context-get context key nil))
        (previous-present-p (context-has-p context key)))
    (plugin-register-effect
     (lambda ()
       (if previous-present-p
           (context-set context key previous)
           (when (eq (context-get context key nil) value)
             (context-remove context key))))
     :description description)
    (context-set context key value)))

(defun %context-core-plugin-resolve-service (context service-id)
  (let* ((kernel (current-kernel))
         (registry (and kernel (kernel-service-registry kernel))))
    (unless registry
      (error 'invalid-context-budget
             :reason (format nil "Context core plugin requires kernel service registry to resolve ~S."
                             service-id)))
    (handler-case
        (service-registry-resolve registry service-id :context context)
      (error (condition)
        (error 'invalid-context-budget
               :reason (format nil "Could not resolve required context service ~S: ~A"
                               service-id condition))))))

(defclass context-core-plugin (plugin)
  ((controller :initarg :controller :initform nil
               :accessor context-core-plugin-controller))
  (:documentation "Core plugin providing the :CONTEXT-CONTROLLER service.

The plugin composes the configured :CONTEXT-BUDGETS registry,
:CONTEXT-COMPACTION and :CONTEXT-SPILL policies, and :CONTENT-STORE into a
CONTEXT-GOVERNOR exposed as :CONTEXT-CONTROLLER with context binding, health,
diagnostics, and scope-owned cleanup."))

(defmethod plugin-config-spec ((plugin context-core-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :model :type 'string :default "default")))

(defun make-context-core-plugin
    (&key (id :core/context)
          (version +ailisp-harness-version+)
          controller
          (model nil model-supplied-p))
  "Create the built-in core context controller plugin."
  (make-instance 'context-core-plugin
                 :id id
                 :name "Core context plugin"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :controller controller
                 :config (list :model (if model-supplied-p model "default"))
                 :required-service-injections
                 '((:id :context-budgets :contract-version "1.0")
                   (:id :context-compaction :contract-version "1.0")
                   (:id :context-spill :contract-version "1.0")
                   (:id :content-store :contract-version "1.0"))
                 :service-contracts
                 (list (list :id :context-controller
                             :version
                             +context-controller-service-contract-version+))))

(defmethod plugin-initialize ((plugin context-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-start ((plugin context-core-plugin) context)
  (let* ((supplied (context-core-plugin-controller plugin))
         (controller
           (or supplied
               (let* ((budgets
                        (%context-core-plugin-resolve-service
                         context :context-budgets))
                      (compaction
                        (%context-core-plugin-resolve-service
                         context :context-compaction))
                      (spill
                        (%context-core-plugin-resolve-service
                         context :context-spill))
                      (store
                        (%context-core-plugin-resolve-service
                         context :content-store))
                      (model (plugin-config-value plugin :model)))
                 (unless (typep budgets 'context-budget-registry)
                   (error 'invalid-context-budget
                          :reason (format nil "Service :CONTEXT-BUDGETS must be a CONTEXT-BUDGET-REGISTRY, got ~S."
                                          budgets)))
                 (unless (typep compaction 'compaction-policy)
                   (error 'invalid-context-budget
                          :reason (format nil "Service :CONTEXT-COMPACTION must be a COMPACTION-POLICY, got ~S."
                                          compaction)))
                 (unless (typep spill 'spill-policy)
                   (error 'invalid-context-budget
                          :reason (format nil "Service :CONTEXT-SPILL must be a SPILL-POLICY, got ~S."
                                          spill)))
                 (unless (typep store 'content-store)
                   (error 'invalid-content-store
                          :reason (format nil "Service :CONTENT-STORE must be a CONTENT-STORE, got ~S."
                                          store)))
                 (make-context-governor
                  :token-meter
                  (make-token-meter
                   :model model
                   :budget (context-budget-for-model budgets model))
                  :compaction-policy compaction
                  :spill-policy spill
                  :content-store store)))))
    (unless (typep controller 'context-controller)
      (error 'invalid-context-budget
             :reason (format nil "Context core plugin requires a CONTEXT-CONTROLLER, got ~S."
                             controller)))
    (setf (context-core-plugin-controller plugin) controller)
    (%context-core-plugin-install-context-binding
     context +context-controller-context-key+ controller
     "restore context controller context binding")
    (plugin-provide-service :context-controller
                            :value controller
                            :scope :singleton
                            :contract-version
                            +context-controller-service-contract-version+)
    (diagnostics-emit context :info
                      (format nil "Context core plugin ~S started."
                              (plugin-id plugin))
                      :data
                      (list :plugin-id (plugin-id plugin)
                            :service-id :context-controller
                            :model (plugin-config-value plugin :model)
                            :controller-type (type-of controller)))
    plugin))

(defmethod plugin-stop ((plugin context-core-plugin) context)
  (let ((controller (context-core-plugin-controller plugin)))
    (when controller
      (when (eq (context-get context +context-controller-context-key+ nil)
                controller)
        (context-remove context +context-controller-context-key+))
      (diagnostics-emit context :info
                        (format nil "Context core plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :context-controller)))
    (setf (context-core-plugin-controller plugin) nil)
    plugin))

(defmethod plugin-dispose ((plugin context-core-plugin) context)
  (declare (ignore context))
  (setf (context-core-plugin-controller plugin) nil)
  plugin)

(defmethod plugin-health ((plugin context-core-plugin) context)
  (let ((controller (context-core-plugin-controller plugin)))
    (if (and controller
             (context-has-p context +context-controller-context-key+)
             (eq (context-get context +context-controller-context-key+ nil)
                 controller))
        :healthy
        :degraded)))
