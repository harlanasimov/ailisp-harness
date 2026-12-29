(in-package #:ailh-workflow)

;;; RFC-0021 workflow service model, registry operations, and shared helpers

(defgeneric workflow-register-definition (registry definition)
  (:documentation "Register an RFC-0021 workflow definition, version, or plan in REGISTRY."))

(defgeneric workflow-find-definition (registry workflow-id version)
  (:documentation "Find a registered workflow definition by id and optional version."))

(defmethod workflow-register-definition ((registry workflow-version-registry) definition)
  (check-type definition workflow-version)
  (workflow-version-register registry definition))

(defmethod workflow-register-definition ((registry workflow-registry) definition)
  (check-type definition workflow)
  (workflow-registry-register registry definition))

(defmethod workflow-find-definition ((registry workflow-version-registry)
                                     workflow-id version)
  (workflow-version-find registry workflow-id :version version))

(defmethod workflow-find-definition ((registry workflow-registry)
                                     workflow-id version)
  (unless version
    (workflow-registry-find registry workflow-id)))

(defclass workflow-service ()
  ((id :initarg :id :initform :workflow-service :reader workflow-service-id)
   (version-registry :initarg :version-registry :initform nil
                     :reader workflow-service-version-registry)
   (legacy-registry :initarg :legacy-registry :initform nil
                    :reader workflow-service-legacy-registry)
   (definitions :initform (make-hash-table :test #'equal)
                :reader %workflow-service-definitions)
   (definition-order :initform nil :accessor %workflow-service-definition-order)
   (instances :initform (make-hash-table :test #'equal)
              :reader %workflow-service-instances)
   (instance-order :initform nil :accessor %workflow-service-instance-order)
   (plans :initform (make-hash-table :test #'equal)
          :reader %workflow-service-plans)
   (plan-revisions :initform (make-hash-table :test #'equal)
                   :reader %workflow-service-plan-revisions)
   (activity-handlers :initarg :activity-handlers :initform nil
                      :accessor workflow-service-activity-handlers)
   (activity-records :initform (make-hash-table :test #'equal)
                     :reader %workflow-service-activity-records)
   (activity-record-order :initform nil
                          :accessor %workflow-service-activity-record-order)
   (checkpoints :initform (make-hash-table :test #'equal)
                :reader %workflow-service-checkpoints)
   (checkpoint-order :initform nil
                     :accessor %workflow-service-checkpoint-order)
   (step-leases :initarg :step-leases :initform nil
                :reader workflow-service-step-leases)
   (approval-manager :initarg :approval-manager :initform nil
                     :reader workflow-service-approval-manager)
   (timer-service :initarg :timer-service :initform nil
                  :reader workflow-service-timer-service)
   (signal-service :initarg :signal-service :initform nil
                   :reader workflow-service-signal-service)
   (event-log :initarg :event-log :initform nil
              :reader workflow-service-event-log)
   (event-sink :initarg :event-sink :initform nil
               :reader workflow-service-event-sink)
   (task-service :initarg :task-service :initform nil
                 :reader workflow-service-task-service)
   (security-manager :initarg :security-manager :initform nil
                     :reader workflow-service-security-manager)
   (security-pipeline :initarg :security-pipeline :initform nil
                      :reader workflow-service-security-pipeline)
   (approval-hook :initarg :approval-hook :initform nil
                  :reader workflow-service-approval-hook)
   (agent-factory :initarg :agent-factory :initform nil
                  :reader workflow-service-agent-factory)
   (skill-registry :initarg :skill-registry :initform nil
                   :reader workflow-service-skill-registry)
   (effect-pipeline :initarg :effect-pipeline :initform nil
                    :accessor workflow-service-effect-pipeline)
   (activity-effect-handler :initform nil
                            :accessor workflow-service-activity-effect-handler)
   (planner :initarg :planner :initform nil :reader workflow-service-planner)
   (validator :initarg :validator :initform nil :reader workflow-service-validator)
   (optimizer :initarg :optimizer :initform nil :reader workflow-service-optimizer)
   (compiler :initarg :compiler :initform nil :reader workflow-service-compiler)
   (reconciler :initarg :reconciler :initform nil :reader workflow-service-reconciler)
   (lock :initform (make-lock :name "workflow-service")
         :reader %workflow-service-lock)
   (counter :initform 0 :accessor %workflow-service-counter))
  (:documentation "RFC-0021 durable workflow service owning definitions, instances, steps, activities, approvals, waits, checkpoints, and recovery."))

(defun make-workflow-service
    (&key (id :workflow-service) registry version-registry legacy-registry
          definitions event-log event-sink task-service security-manager
          security-pipeline approval-hook agent-factory skill-registry
          effect-pipeline planner validator optimizer compiler reconciler
          approval-manager timer-service signal-service step-leases
          activity-handlers)
  "Create a WORKFLOW-SERVICE with optional injected dependencies."
  (let* ((legacy (or legacy-registry
                     (and (typep registry 'workflow-registry) registry)))
         (versions (or version-registry
                       (and (typep registry 'workflow-version-registry) registry)
                       (make-workflow-version-registry)))
         (service
           (make-instance
            'workflow-service
            :id id
            :version-registry versions
            :legacy-registry legacy
            :event-log event-log
            :event-sink event-sink
            :task-service task-service
            :security-manager security-manager
            :security-pipeline security-pipeline
            :approval-hook approval-hook
            :agent-factory agent-factory
            :skill-registry skill-registry
            :effect-pipeline effect-pipeline
            :planner (or planner (make-deterministic-planner))
            :validator (or validator (make-plan-validator))
            :optimizer (or optimizer (make-plan-optimizer))
            :compiler (or compiler (make-plan-compiler))
            :reconciler reconciler
            :approval-manager (or approval-manager
                                  (make-approval-manager :event-log event-log))
            :timer-service (or timer-service
                               (make-workflow-timer-service :event-log event-log))
            :signal-service (or signal-service
                                (make-workflow-signal-service :event-log event-log))
            :step-leases (or step-leases (make-workflow-step-lease-store))
            :activity-handlers activity-handlers)))
    (when definitions
      (dolist (definition definitions)
        (workflow-register-definition service definition)))
    service))

(defun workflow-service-definition-key (id version)
  (list id version))

(defun workflow-service-register-compiled-definition (service definition)
  (check-type service workflow-service)
  (when (typep definition 'workflow-version)
    (workflow-version-register (workflow-service-version-registry service)
                               definition))
  definition)

(defun workflow-service-store-definition (service definition)
  (let* ((id (cond
               ((typep definition 'workflow-definition) (workflow-definition-id definition))
               ((typep definition 'workflow-version) (workflow-version-id definition))
               ((typep definition 'workflow) (workflow-id definition))
               (t (error 'workflow-definition-invalid
                         :reason (format nil "Unsupported workflow definition ~S." definition)))))
         (version (cond
                    ((typep definition 'workflow-definition) (workflow-definition-version definition))
                    ((typep definition 'workflow-version) (workflow-version-version definition))
                    ((typep definition 'workflow) +definition-default-version+)
                    (t nil)))
         (key (workflow-service-definition-key id version)))
    (with-lock ((%workflow-service-lock service))
      (setf (gethash key (%workflow-service-definitions service)) definition)
      (unless (member key (%workflow-service-definition-order service) :test #'equal)
        (setf (%workflow-service-definition-order service)
              (append (%workflow-service-definition-order service) (list key)))))
    definition))

(defmethod workflow-register-definition ((service workflow-service) definition)
  (cond
    ((typep definition 'workflow-version)
     (workflow-service-register-compiled-definition service definition)
     (workflow-service-store-definition service definition))
    ((typep definition 'workflow-definition)
     (let ((compiled (compile-workflow-definition definition)))
       (workflow-service-register-compiled-definition service compiled)
       (workflow-service-store-definition service definition)))
    ((typep definition 'execution-plan)
     (let ((compiled (compile-plan (workflow-service-compiler service) definition)))
       (workflow-service-register-compiled-definition service compiled)
       (workflow-service-store-definition service compiled)))
    ((typep definition 'workflow)
     (when (workflow-service-legacy-registry service)
       (workflow-registry-register (workflow-service-legacy-registry service)
                                   definition))
     (workflow-service-store-definition service definition))
    (t
     (error 'workflow-definition-invalid
            :reason (format nil "Unsupported workflow definition ~S." definition)))))

(defun %workflow-service-definition-entry (service id version)
  (let* ((keys (remove-if-not
                (lambda (key)
                  (and (equal id (first key))
                       (or (null version) (equal version (second key)))))
                (%workflow-service-definition-order service))))
    (when keys
      (let ((key (if version
                     (first keys)
                     (car (last keys)))))
        (gethash key (%workflow-service-definitions service))))))

(defun %workflow-service-latest-version-for (registry id)
  (let ((versions (workflow-version-registry-versions registry id)))
    (and versions
         (or (workflow-version-find registry id)
             (workflow-version-find registry id :version
                                    (car (last versions)))))))

(defmethod workflow-find-definition ((service workflow-service)
                                     workflow-id version)
  (or (%workflow-service-definition-entry service workflow-id version)
      (let ((registry (workflow-service-version-registry service)))
        (if version
            (workflow-version-find registry workflow-id :version version)
            (or (%workflow-service-latest-version-for registry workflow-id)
                (and (workflow-service-legacy-registry service)
                     (workflow-registry-find
                      (workflow-service-legacy-registry service)
                      workflow-id)))))))

(defun workflow-service-resolve-version (service workflow-id version)
  "Return the immutable WORKFLOW-VERSION for WORKFLOW-ID and VERSION."
  (let ((definition (workflow-find-definition service workflow-id version)))
    (cond
      ((typep definition 'workflow-version) definition)
      ((typep definition 'workflow-definition)
       (let ((compiled (compile-workflow-definition definition)))
         (workflow-version-register (workflow-service-version-registry service)
                                    compiled)
         compiled))
      ((typep definition 'execution-plan)
       (let ((compiled (compile-plan (workflow-service-compiler service) definition)))
         (workflow-version-register (workflow-service-version-registry service)
                                    compiled)
         compiled))
      ((typep definition 'workflow)
       (%legacy-workflow-to-version definition))
      (t
       (error 'workflow-definition-invalid
              :reason (format nil "Unknown workflow definition ~S~@[ version ~S~]."
                              workflow-id version))))))

(defun %legacy-workflow-to-version (workflow)
  (let ((activities
          (loop for step in (workflow-steps workflow)
                for index from 1
                collect (make-workflow-activity
                         :id (workflow-step-id step)
                         :description (workflow-step-description step)
                         :kind :agent
                         :prompt (workflow-step-prompt step)
                         :depends-on (if (> index 1)
                                         (list (workflow-step-id
                                                (nth (- index 2)
                                                     (workflow-steps workflow))))
                                         nil)
                         :skill-id (workflow-step-skill-id step)
                         :max-turns (workflow-step-max-turns step)
                         :metadata (workflow-step-metadata step)))))
    (make-workflow-version
     :id (workflow-id workflow)
     :description (workflow-description workflow)
     :activities activities
     :metadata (workflow-metadata workflow)
     :max-turns (workflow-max-turns workflow))))

(defun workflow-service-instance (service instance-id)
  "Return the workflow instance INSTANCE-ID from SERVICE, or NIL."
  (check-type service workflow-service)
  (with-lock ((%workflow-service-lock service))
    (gethash instance-id (%workflow-service-instances service))))

(defun workflow-service-instances (service)
  "Return all workflow instances in SERVICE in creation order."
  (check-type service workflow-service)
  (with-lock ((%workflow-service-lock service))
    (loop for id in (%workflow-service-instance-order service)
          for instance = (gethash id (%workflow-service-instances service))
          when instance collect instance)))

(defun %workflow-service-store-instance (service instance)
  (with-lock ((%workflow-service-lock service))
    (let ((id (workflow-id instance)))
      (setf (gethash id (%workflow-service-instances service)) instance)
      (unless (member id (%workflow-service-instance-order service) :test #'equal)
        (setf (%workflow-service-instance-order service)
              (append (%workflow-service-instance-order service) (list id))))))
  instance)

(defun %workflow-service-resolve-instance (service designator)
  (check-type service workflow-service)
  (let ((instance (workflow-service-instance service designator)))
    (when instance
      (return-from %workflow-service-resolve-instance instance))
    (let ((matches
            (remove-if-not
             (lambda (candidate)
               (or (equal (workflow-definition-id-of candidate) designator)
                   (and (symbolp designator)
                        (eq (workflow-definition-id-of candidate) designator))))
             (workflow-service-instances service))))
      (when matches
        (return-from %workflow-service-resolve-instance (car (last matches)))))
    (error 'invalid-workflow-execution
           :reason (format nil "Unknown workflow instance ~S." designator))))

(defun workflow-service-next-instance-id (service workflow-id)
  (with-lock ((%workflow-service-lock service))
    (incf (%workflow-service-counter service))
    (loop for candidate = (format nil "~A-run-~D"
                                  (workflow-instance-key-string workflow-id)
                                  (%workflow-service-counter service))
          unless (nth-value 1 (gethash candidate
                                       (%workflow-service-instances service)))
            return candidate)))

(defun %workflow-service-context-kernel (context)
  (or (and (typep context 'context) (context-kernel context))
      (current-kernel)))

(defun workflow-service-append-event (service action data &key context)
  "Append a durable RFC-0021 workflow event and optionally emit it to Kernel."
  (check-type service workflow-service)
  (let ((payload (append (list :action action
                               :timestamp (platform-monotonic-seconds))
                         (copy-tree data))))
    (when (workflow-service-event-log service)
      (handler-case
          (%append-extension (workflow-service-event-log service)
                             :workflow payload
                             :source "workflow-service"
                             :flush t)
        (error (condition)
          (error 'invalid-workflow-execution
                 :reason (format nil "Failed to append workflow event ~S: ~A"
                                 action condition)))))
    (when (workflow-service-event-sink service)
      (funcall (workflow-service-event-sink service) action payload))
    (let ((kernel (%workflow-service-context-kernel context)))
      (when kernel
        (handler-case
            (ailh-kernel:kernel-emit-event
             kernel action
             :data payload
             :source :workflow-service
             :correlation-id (or (getf data :instance-id)
                                 (getf data :workflow-id)))
          (error () nil))))
    payload))

(defun workflow-service-report (service)
  "Return a safe diagnostic plist describing SERVICE."
  (check-type service workflow-service)
  (list :service-id :workflow-service
        :instance-count (length (workflow-service-instances service))
        :definition-count (hash-table-count (%workflow-service-definitions service))
        :version-count (length (workflow-version-registry-ids
                                (workflow-service-version-registry service)))
        :activity-record-count
        (length (%workflow-service-activity-record-order service))
        :checkpoint-count (length (%workflow-service-checkpoint-order service))
        :approval-count (length (approval-manager-requests
                                 (workflow-service-approval-manager service)))
        :effect-handler-p (not (null (workflow-service-activity-effect-handler
                                      service)))))

(defgeneric workflow-service-execute-effect-activity
    (service payload &key context cancellation-token effect)
  (:documentation "Execute one :WORKFLOW/ACTIVITY-DISPATCH payload through SERVICE."))

(defun workflow-service-health (service &optional context)
  "Return :HEALTHY, :DEGRADED, or :UNHEALTHY for SERVICE."
  (declare (ignore context))
  (if (typep service 'workflow-service)
      (if (and (typep (workflow-service-version-registry service)
                      'workflow-version-registry)
               (typep (workflow-service-approval-manager service)
                      'approval-manager))
          :healthy
          :degraded)
      :unhealthy))

;;; RFC-0021 Phase 2 service generic contract

(defgeneric workflow-create-instance (service definition-id input context)
  (:documentation "Create a durable workflow instance bound to an immutable definition version."))

(defgeneric workflow-start (service workflow-id context)
  (:documentation "Start a created/ready workflow instance."))

(defgeneric workflow-pause (service workflow-id reason context)
  (:documentation "Pause a running or waiting workflow instance."))

(defgeneric workflow-resume (service workflow-id context)
  (:documentation "Resume a paused, waiting, or failed workflow instance from durable state."))

(defgeneric workflow-cancel (service workflow-id reason context)
  (:documentation "Cancel a non-terminal workflow instance."))

(defgeneric workflow-schedule-ready-steps (service workflow-id context)
  (:documentation "Schedule currently ready workflow steps."))

(defgeneric workflow-dispatch-step (service step context)
  (:documentation "Dispatch a workflow step through the guarded activity boundary."))

(defgeneric workflow-compensate (service workflow-id reason context)
  (:documentation "Compensate completed workflow activities in reverse completion order."))

(defgeneric workflow-classify-recovery (service workflow recovery-context)
  (:documentation "Classify the recovery action for a workflow instance/state."))

(defgeneric workflow-reconcile (service workflow recovery-context)
  (:documentation "Reconcile indeterminate or externally uncertain workflow activities."))

(defgeneric workflow-recover (service workflow-id recovery-context)
  (:documentation "Recover a workflow instance using classification and reconciliation."))

(defgeneric create-workflow-checkpoint (manager workflow &key metadata)
  (:documentation "Create a durable checkpoint for a workflow instance."))

(defgeneric revise-workflow-plan (planner workflow new-plan)
  (:documentation "Create and validate a plan revision for a workflow."))
