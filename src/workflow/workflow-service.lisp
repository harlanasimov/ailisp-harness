(in-package #:ailh-workflow)

;;; RFC-0021 workflow service lifecycle, durable state mapping, scheduling, and compensation

(defun %workflow-service-context-plist (context)
  (cond
    ((%plist-p context) context)
    ((typep context 'context)
     (let ((metadata (handler-case (context-metadata context)
                       (error () nil))))
       (if (%plist-p metadata) metadata nil)))
    (t nil)))

(defun %workflow-service-context-value (context key &optional default)
  (let ((plist (%workflow-service-context-plist context)))
    (if (or (%plist-p context) (and plist (member key plist)))
        (if (member key plist) (getf plist key) default)
        (if (and (typep context 'context)
                 (member key (context-metadata context)))
            (getf (context-metadata context) key)
            default))))

(defun %workflow-service-step-id-for-activity (instance activity-id)
  (format nil "~A:~A"
          (workflow-instance-key-string (workflow-id instance))
          (workflow-instance-key-string activity-id)))

(defun %workflow-service-make-step-instance (instance activity)
  (let* ((activity-id (workflow-activity-id activity))
         (step-id (%workflow-service-step-id-for-activity instance activity-id)))
    (make-workflow-step-instance
     :id step-id
     :workflow-id (workflow-id instance)
     :definition-step-id activity-id
     :status :pending
     :attempt 0
     :idempotency-key (workflow-idempotency-key (workflow-id instance) activity-id)
     :metadata (list :kind (workflow-activity-kind activity)))))

(defmethod workflow-create-instance ((service workflow-service)
                                     definition-id input context)
  (let* ((plist-context (%workflow-service-context-plist context))
         (version (cond
                    ((typep definition-id 'workflow-version) definition-id)
                    ((typep definition-id 'workflow-definition)
                     (compile-workflow-definition definition-id))
                    ((typep definition-id 'execution-plan)
                     (compile-plan (workflow-service-compiler service) definition-id))
                    (t (workflow-service-resolve-version
                        service definition-id
                        (or (getf plist-context :definition-version)
                            (getf plist-context :version))))))
         (instance-id (or (getf plist-context :run-id)
                          (getf plist-context :instance-id)
                          (workflow-service-next-instance-id
                           service (workflow-version-id version))))
         (metadata (getf plist-context :metadata))
         (instance
           (make-workflow-instance
            :id instance-id
            :definition-id (workflow-version-id version)
            :definition-version (workflow-version-version version)
            :definition-hash (workflow-version-content-hash version)
            :status :created
            :current-state :created
            :input input
            :output nil
            :deadline (or (getf plist-context :deadline)
                          (workflow-version-deadline version)
                          (and (workflow-version-timeout version)
                               (let ((now (or (getf plist-context :now)
                                              (platform-monotonic-seconds))))
                                 (+ now (workflow-version-timeout version)))))
            :created-at (or (getf plist-context :now)
                            (platform-monotonic-seconds))
            :correlation-id (or (getf plist-context :correlation-id) instance-id)
            :metadata metadata
            :state-version 1
            :initiating-principal (getf plist-context :principal)
            :execution-principal (getf plist-context :principal)
            :delegation-chain (getf plist-context :delegation-chain)
            :tenant-id (getf plist-context :tenant-id)
            :step-instances nil
            :definition version)))
    (dolist (activity (workflow-version-activities version))
      (setf (workflow-step-instance instance (workflow-activity-id activity))
            (%workflow-service-make-step-instance instance activity)))
    (when (workflow-service-instance service instance-id)
      (error 'invalid-workflow-execution
             :reason (format nil "Workflow instance ~S already exists." instance-id)))
    (%workflow-service-store-instance service instance)
    (when (%workflow-service-task-enabled-p service)
      (handler-case
          (%workflow-task-create-or-find
           service
           (%workflow-task-safe-id instance-id)
           (%workflow-service-objective "Workflow" (list :workflow-id instance-id
                                                         :step-id :workflow))
           (list :workflow-id instance-id
                 :step-id :workflow
                 :activity-id :workflow
                 :activity-type :workflow
                 :metadata (list :workflow-id (workflow-definition-id-of instance)
                                 :definition-version (workflow-version-of instance)))
           context)
        (error (condition)
          (error 'invalid-workflow-execution
                 :reason (format nil "Failed to create workflow Task: ~A" condition)))))
    (workflow-service-append-event
     service :workflow/created
     (list :instance-id instance-id
           :workflow-id instance-id
           :definition-id (workflow-definition-id-of instance)
           :version (workflow-version-of instance)
           :definition-hash (workflow-definition-hash instance)
           :input (%copy-data input)
           :state-version (workflow-state-version instance)
           :correlation-id (workflow-correlation-id instance)
           :metadata (workflow-metadata instance))
     :context context)
    instance))

(defun %workflow-service-advance-step (service step target &key reason
                                                       output condition-text
                                                       waiting-kind waiting-for
                                                       resume-at attempt)
  (declare (ignore service))
  (let ((current (step-instance-status step)))
    (unless (eq current target)
      (labels ((transition (to)
                 (workflow-transition-step-state step to :reason reason)))
        (cond
          ((valid-workflow-step-state-transition-p current target)
           (transition target))
          (t
           (let ((path (cond
                         ((eq target :skipped)
                          (list :skipped))
                         ((eq target :ready)
                          (list :ready))
                         ((eq target :scheduled)
                          (list :ready :scheduled))
                         ((eq target :running)
                          (list :ready :scheduled :running))
                         (t (list :ready :scheduled :running target)))))
             (dolist (to path)
               (when (valid-workflow-step-state-transition-p
                      (step-instance-status step) to)
                 (transition to))))))))
  (when attempt
    (setf (step-instance-attempt step) attempt))
  (when output
    (setf (step-instance-output step) output))
  (when condition-text
    (setf (step-instance-error step) condition-text))
  (when waiting-kind
    (setf (step-instance-waiting-kind step) waiting-kind))
  (when waiting-for
    (setf (step-instance-waiting-for step) waiting-for))
  (when resume-at
    (setf (step-instance-resume-at step) resume-at))
  step))

(defun %workflow-service-step-result-status (activity-result)
  (workflow-activity-result-status activity-result))

(defun %workflow-service-map-activity-results (service instance activity-results)
  (dolist (activity-result activity-results)
    (let* ((activity-id (workflow-activity-result-activity-id activity-result))
           (status (workflow-activity-result-status activity-result))
           (step (workflow-step-instance instance activity-id))
           (event-action nil))
      (unless step
        (setf step (make-workflow-step-instance
                    :id (%workflow-service-step-id-for-activity
                         instance activity-id)
                    :workflow-id (workflow-id instance)
                    :definition-step-id activity-id
                    :status :pending
                    :idempotency-key (workflow-idempotency-key
                                      (workflow-id instance) activity-id))
              (workflow-step-instance instance activity-id) step))
      (let ((attempts (workflow-activity-result-attempts activity-result))
            (output (workflow-activity-result-output activity-result))
            (condition-text (workflow-activity-result-condition-text
                             activity-result)))
        (case status
          (:completed
           (%workflow-service-advance-step service step :completed
                                            :attempt attempts :output output)
           (setf event-action :workflow/step-completed))
          (:skipped
           (%workflow-service-advance-step service step :skipped
                                            :attempt attempts)
           (setf event-action :workflow/step-completed))
          (:waiting
           (%workflow-service-advance-step
            service step :waiting :attempt attempts
            :waiting-kind (workflow-activity-result-waiting-kind activity-result)
            :waiting-for (workflow-activity-result-waiting-for activity-result))
           (setf event-action nil))
          (:failed
           (%workflow-service-advance-step service step :failed
                                            :attempt attempts
                                            :condition-text condition-text)
           (setf event-action :workflow/step-failed))
          (:budget-exceeded
           (%workflow-service-advance-step service step :failed
                                            :attempt attempts
                                            :condition-text condition-text)
           (setf event-action :workflow/step-failed))
          (:denied
           (%workflow-service-advance-step service step :failed
                                            :attempt attempts
                                            :condition-text condition-text)
           (setf event-action :workflow/step-failed))
          (:cancelled
           (%workflow-service-advance-step service step :cancelled
                                            :attempt attempts
                                            :condition-text condition-text)
           (setf event-action :workflow/step-failed))
          (:indeterminate
           (%workflow-service-advance-step service step :indeterminate
                                            :attempt attempts
                                            :condition-text condition-text)
           (setf event-action :workflow/step-indeterminate))
          (otherwise nil))
        (when event-action
          (workflow-service-append-event
           service event-action
           (list :instance-id (workflow-id instance)
                 :workflow-id (workflow-id instance)
                 :step-id activity-id
                 :activity-id activity-id
                 :status status
                 :attempt (workflow-activity-result-attempts activity-result)
                 :output (and (%safe-data-p output) (%copy-data output))
                 :condition-text (workflow-activity-result-condition-text
                                  activity-result)
                 :waiting-kind (workflow-activity-result-waiting-kind activity-result)
                 :waiting-for (workflow-activity-result-waiting-for activity-result))))))))

(defun %workflow-service-result-event-data (service instance result)
  (let ((error-value
          (let ((condition (workflow-version-run-result-condition result)))
            (and condition (princ-to-string condition)))))
    (list :instance-id (workflow-id instance)
          :workflow-id (workflow-id instance)
          :definition-id (workflow-definition-id-of instance)
          :version (workflow-version-of instance)
          :definition-hash (workflow-definition-hash instance)
          :status (workflow-status instance)
          :stop-reason (workflow-version-run-result-stop-reason result)
          :output (workflow-version-run-result-final-output result)
          :condition-text (or error-value
                              (and (workflow-service-event-log service)
                                   (handler-case
                                       (getf (project-workflow-version-run
                                              (workflow-service-event-log service)
                                              (workflow-id instance))
                                             :condition-text)
                                     (error () nil))))
          :waiting-kind (workflow-version-run-result-waiting-kind result)
          :waiting-for (workflow-version-run-result-waiting-for result)
          :resume-at (workflow-version-run-result-resume-at result)
          :state-version (workflow-state-version instance))))

(defun %workflow-service-apply-result (service instance result context)
  (let ((stop-reason (workflow-version-run-result-stop-reason result)))
    (setf (workflow-instance-result instance) result)
    (%workflow-service-map-activity-results
     service instance (workflow-version-run-result-activity-results result))
    (let ((event-action nil)
          (transition-reason
            (or (and (workflow-version-run-result-condition result)
                     (princ-to-string (workflow-version-run-result-condition result)))
                (and (eq stop-reason :approval-denied) "Workflow approval denied.")
                (and (eq stop-reason :budget-exceeded) "Workflow budget exceeded.")
                (and (eq stop-reason :cancelled) "Workflow cancelled."))))
      (case stop-reason
        (:completed
         (unless (eq (workflow-status instance) :completed)
           (workflow-transition-state instance :completed :reason "Workflow completed."))
         (setf (workflow-output instance)
               (workflow-version-run-result-final-output result)
               (workflow-waiting-kind instance) nil
               (workflow-waiting-for instance) nil
               (workflow-resume-at instance) nil)
         (setf event-action :workflow/completed))
        (:waiting
         (unless (eq (workflow-status instance) :waiting)
           (workflow-transition-state instance :waiting :reason "Workflow waiting."))
         (setf (workflow-waiting-kind instance)
               (workflow-version-run-result-waiting-kind result)
               (workflow-waiting-for instance)
               (workflow-version-run-result-waiting-for result)
               (workflow-resume-at instance)
               (workflow-version-run-result-resume-at result))
         (setf event-action :workflow/waiting))
        (:cancelled
         (unless (eq (workflow-status instance) :cancelled)
           (workflow-transition-state instance :cancelled :reason transition-reason))
         (setf event-action :workflow/cancelled))
        ((:failed :budget-exceeded :approval-denied)
         (unless (eq (workflow-status instance) :failed)
           (workflow-transition-state instance :failed :reason transition-reason))
         (setf event-action :workflow/failed))
        (:indeterminate
         (unless (member (workflow-status instance)
                         '(:manual-intervention-required :failed) :test #'eq)
           (workflow-transition-state instance :manual-intervention-required
                                      :reason "Workflow requires activity reconciliation."))
         (setf event-action :workflow/manual-intervention-required))
        (:timed-out
         (unless (eq (workflow-status instance) :timed-out)
           (workflow-transition-state instance :timed-out :reason transition-reason))
         (setf event-action :workflow/failed))
        (otherwise
         (unless (eq (workflow-status instance) :failed)
           (workflow-transition-state instance :failed :reason transition-reason))
         (setf event-action :workflow/failed)))
      (when event-action
        (workflow-service-append-event
         service event-action
         (%workflow-service-result-event-data service instance result)
         :context context)))
    (when (%workflow-service-task-enabled-p service)
      (let* ((task-id (%workflow-task-safe-id (workflow-id instance)))
             (task-service (workflow-service-task-service service))
             (task (handler-case (find-task task-service task-id context)
                     (error () nil))))
        (when task
          (handler-case
              (case (workflow-status instance)
                (:completed
                 (%workflow-task-complete-if-needed
                  service task-id
                  (list :workflow-id (workflow-id instance)
                        :step-id :workflow
                        :activity-id :workflow)
                  (workflow-output instance)
                  context))
                ((:failed :timed-out)
                 (%workflow-task-fail-if-needed
                  service task-id
                  (list :workflow-id (workflow-id instance)
                        :step-id :workflow
                        :activity-id :workflow)
                  (or (workflow-condition-text instance) "Workflow failed.")
                  context))
                (:cancelled
                 (when (eq (task-state task) :running)
                   (task-cancel task-service task-id
                                (or (workflow-condition-text instance)
                                    "Workflow cancelled.")
                                context)))
                (otherwise nil))
            (error () nil)))))
    instance))

(defun %workflow-service-activity-dispatcher (service instance context)
  (lambda (activity activity-context)
    (let* ((merged-context
             (append (list :workflow-id (workflow-id instance)
                           :run-id (workflow-id instance)
                           :principal (workflow-execution-principal instance)
                           :cancellation-token (getf activity-context :cancellation-token))
                     activity-context
                     (list :metadata (or (getf activity-context :metadata)
                                         (workflow-activity-metadata activity)))))
           (effective-context (if (typep context 'context)
                                  context
                                  (getf activity-context :kernel-context))))
      (workflow-execute-activity service activity
                                 (if effective-context
                                     (append (list :kernel-context effective-context)
                                             merged-context)
                                     merged-context)))))

(defun %workflow-service-run-instance (service instance context &key resume)
  (let* ((version (or (workflow-instance-definition instance)
                      (workflow-service-resolve-version
                       service
                       (workflow-definition-id-of instance)
                       (workflow-version-of instance))))
         (plist-context (%workflow-service-context-plist context))
         (input-data (workflow-input instance))
         (input-string (cond
                         ((stringp input-data) input-data)
                         ((null input-data) "")
                         (t (format nil "~A" input-data))))
         (event-log (or (getf plist-context :event-log)
                        (workflow-service-event-log service)))
         (agent-factory (or (getf plist-context :agent-factory)
                            (workflow-service-agent-factory service)))
         (skill-registry (or (getf plist-context :skill-registry)
                             (workflow-service-skill-registry service)))
         (approval-hook (or (getf plist-context :approval-hook)
                            (workflow-service-approval-hook service)))
         (security-manager (or (getf plist-context :security-manager)
                               (workflow-service-security-manager service)))
         (security-pipeline (or (getf plist-context :security-pipeline)
                                (workflow-service-security-pipeline service)))
         (principal (or (getf plist-context :principal)
                        (workflow-execution-principal instance)))
         (now (getf plist-context :now))
         (budget (or (getf plist-context :budget)
                     (workflow-version-budget version)))
         (cancellation-token (getf plist-context :cancellation-token))
         (dispatcher (%workflow-service-activity-dispatcher service instance context))
         (result
           (if resume
               (resume-workflow-version
                version
                :run-id (workflow-id instance)
                :event-log event-log
                :agent-factory agent-factory
                :skill-registry skill-registry
                :cancellation-token cancellation-token
                :approval-hook approval-hook
                :security-manager security-manager
                :security-pipeline security-pipeline
                :principal principal
                :now now
                :budget budget
                :activity-dispatcher dispatcher)
               (run-workflow-version
                version
                :input input-string
                :run-id (workflow-id instance)
                :event-log event-log
                :agent-factory agent-factory
                :skill-registry skill-registry
                :cancellation-token cancellation-token
                :approval-hook approval-hook
                :security-manager security-manager
                :security-pipeline security-pipeline
                :principal principal
                :now now
                :budget budget
                :activity-dispatcher dispatcher))))
    (%workflow-service-apply-result service instance result context)
    instance))

(defmethod workflow-start ((service workflow-service) workflow-id context)
  (let ((instance (%workflow-service-resolve-instance service workflow-id)))
    (case (workflow-status instance)
      (:created
       (workflow-transition-state instance :validating
                                  :reason "Validating workflow instance.")
       (workflow-transition-state instance :ready
                                  :reason "Workflow ready.")
       (workflow-service-append-event
        service :workflow/ready
        (list :instance-id (workflow-id instance)
              :workflow-id (workflow-id instance)
              :state-version (workflow-state-version instance))
        :context context)
       (workflow-transition-state instance :running :reason "Workflow started.")
       (unless (workflow-started-at instance)
         (setf (slot-value instance 'started-at)
               (or (getf (%workflow-service-context-plist context) :now)
                   (platform-monotonic-seconds))))
       (workflow-service-append-event
        service :workflow/started
        (list :instance-id (workflow-id instance)
              :workflow-id (workflow-id instance)
              :definition-id (workflow-definition-id-of instance)
              :version (workflow-version-of instance)
              :definition-hash (workflow-definition-hash instance)
              :state-version (workflow-state-version instance))
        :context context))
      (:ready
       (workflow-transition-state instance :running :reason "Workflow started.")
       (unless (workflow-started-at instance)
         (setf (slot-value instance 'started-at) (platform-monotonic-seconds)))
       (workflow-service-append-event
        service :workflow/started
        (list :instance-id (workflow-id instance)
              :workflow-id (workflow-id instance)
              :definition-id (workflow-definition-id-of instance)
              :version (workflow-version-of instance)
              :definition-hash (workflow-definition-hash instance)
              :state-version (workflow-state-version instance))
        :context context))
      ((:waiting :paused :failed :cancelled)
       (return-from workflow-start (workflow-resume service workflow-id context)))
      (:running
       (return-from workflow-start instance))
      (otherwise
       (error 'workflow-state-conflict
              :workflow-id (workflow-id instance)
              :from (workflow-status instance)
              :to :running
              :reason "Workflow instance cannot be started from its current state.")))
    (when (%workflow-service-task-enabled-p service)
      (let ((task-id (%workflow-task-safe-id (workflow-id instance))))
        (%workflow-task-start-if-needed
         service task-id
         (list :workflow-id (workflow-id instance)
               :step-id :workflow
               :activity-id :workflow)
         context)))
    (%workflow-service-run-instance service instance context :resume nil)))

(defmethod workflow-pause ((service workflow-service) workflow-id reason context)
  (let ((instance (%workflow-service-resolve-instance service workflow-id)))
    (unless (member (workflow-status instance) '(:running :waiting) :test #'eq)
      (error 'workflow-state-conflict
             :workflow-id (workflow-id instance)
             :from (workflow-status instance)
             :to :paused
             :reason "Only running or waiting workflows may be paused."))
    (workflow-transition-state instance :paused :reason reason)
    (workflow-service-append-event
     service :workflow/paused
     (list :instance-id (workflow-id instance)
           :workflow-id (workflow-id instance)
           :reason reason
           :state-version (workflow-state-version instance))
     :context context)
    instance))

(defmethod workflow-resume ((service workflow-service) workflow-id context)
  (let* ((instance (%workflow-service-resolve-instance service workflow-id))
         (status (workflow-status instance)))
    (when (member status '(:completed :compensated :timed-out
                           :manual-intervention-required)
                  :test #'eq)
      (error 'invalid-workflow-execution
             :reason (format nil "Workflow instance ~S is terminal (~S)."
                             (workflow-id instance) status)))
    (when (eq status :cancelled)
      (error 'invalid-workflow-execution
             :reason (format nil "Workflow instance ~S was cancelled."
                             (workflow-id instance))))
    (when (eq status :created)
      (return-from workflow-resume (workflow-start service workflow-id context)))
    (when (eq status :ready)
      (return-from workflow-resume (workflow-start service workflow-id context)))
    (when (eq status :paused)
      (workflow-transition-state instance :running
                                 :reason "Workflow resumed from pause."))
    (when (member status '(:waiting :failed) :test #'eq)
      (workflow-transition-state instance :running
                                 :reason "Workflow resumed from durable state."))
    (workflow-service-append-event
     service :workflow/resumed
     (list :instance-id (workflow-id instance)
           :workflow-id (workflow-id instance)
           :definition-id (workflow-definition-id-of instance)
           :version (workflow-version-of instance)
           :definition-hash (workflow-definition-hash instance)
           :state-version (workflow-state-version instance))
     :context context)
    (when (%workflow-service-task-enabled-p service)
      (%workflow-task-start-if-needed
       service (%workflow-task-safe-id (workflow-id instance))
       (list :workflow-id (workflow-id instance)
             :step-id :workflow
             :activity-id :workflow)
       context))
    (%workflow-service-run-instance service instance context :resume t)))

(defmethod workflow-cancel ((service workflow-service) workflow-id reason context)
  (let ((instance (%workflow-service-resolve-instance service workflow-id)))
    (when (member (workflow-status instance)
                  '(:completed :compensated :timed-out
                    :manual-intervention-required)
                  :test #'eq)
      (error 'workflow-state-conflict
             :workflow-id (workflow-id instance)
             :from (workflow-status instance)
             :to :cancelled
             :reason "Terminal workflow instance cannot be cancelled."))
    (unless (eq (workflow-status instance) :cancelled)
      (workflow-transition-state instance :cancelled
                                 :reason (or reason "Workflow cancelled.")))
    (dolist (step (workflow-step-instances instance))
      (unless (workflow-step-terminal-state-p (step-instance-status step))
        (%workflow-service-advance-step service step :cancelled
                                        :reason (or reason "Workflow cancelled."))))
    (workflow-service-append-event
     service :workflow/cancelled
     (list :instance-id (workflow-id instance)
           :workflow-id (workflow-id instance)
           :stop-reason :cancelled
           :reason reason
           :condition-text reason
           :state-version (workflow-state-version instance))
     :context context)
    (when (%workflow-service-task-enabled-p service)
      (%workflow-task-cancel-if-needed
       service (%workflow-task-safe-id (workflow-id instance))
       (or reason "Workflow cancelled.") context))
    instance))

(defun %workflow-service-step-ready-p (instance step version)
  (let* ((activity-id (step-instance-definition-step-id step))
         (activity (workflow-version-activity version activity-id))
         (deps (and activity (workflow-activity-depends-on activity)))
         (run-after-skip (and activity
                              (workflow-activity-run-after-skip-p activity))))
    (and (eq (step-instance-status step) :pending)
         (every (lambda (dependency)
                  (let ((dep (workflow-step-instance instance dependency)))
                    (and dep
                         (or (eq (step-instance-status dep) :completed)
                             (and (eq (step-instance-status dep) :skipped)
                                  run-after-skip)))))
                deps))))

(defmethod workflow-schedule-ready-steps ((service workflow-service)
                                          workflow-id context)
  (let* ((instance (%workflow-service-resolve-instance service workflow-id))
         (version (or (workflow-instance-definition instance)
                      (workflow-service-resolve-version
                       service
                       (workflow-definition-id-of instance)
                       (workflow-version-of instance))))
         (scheduled '()))
    (dolist (step (workflow-step-instances instance))
      (when (%workflow-service-step-ready-p instance step version)
        (%workflow-service-advance-step service step :scheduled)
        (setf scheduled (append scheduled (list step)))
        (workflow-service-append-event
         service :workflow/step-scheduled
         (list :instance-id (workflow-id instance)
               :workflow-id (workflow-id instance)
               :step-id (step-instance-definition-step-id step)
               :attempt (step-instance-attempt step)
               :idempotency-key (step-instance-idempotency-key step)
               :state-version (step-instance-state-version step))
         :context context)))
    scheduled))

(defmethod workflow-dispatch-step ((service workflow-service) step context)
  (let* ((step-instance (cond
                          ((typep step 'workflow-step-instance) step)
                          (t nil)))
         (context (if step-instance
                      (append (list :workflow-id (step-instance-workflow-id step-instance)
                                    :step-id (step-instance-definition-step-id step-instance)
                                    :attempt (step-instance-attempt step-instance))
                              (if (%plist-p context) context nil))
                      context)))
    (when step-instance
      (unless (member (step-instance-status step-instance)
                      '(:scheduled :ready :retry-wait)
                      :test #'eq)
        (error 'workflow-state-conflict
               :workflow-id (step-instance-workflow-id step-instance)
               :from (step-instance-status step-instance)
               :to :running
               :reason "Step must be scheduled or ready before dispatch."))
      (%workflow-service-advance-step service step-instance :running)
      (workflow-service-append-event
       service :workflow/step-started
       (list :instance-id (step-instance-workflow-id step-instance)
             :workflow-id (step-instance-workflow-id step-instance)
             :step-id (step-instance-definition-step-id step-instance)
             :attempt (step-instance-attempt step-instance)
             :idempotency-key (step-instance-idempotency-key step-instance))
       :context context))
    (let ((result (workflow-execute-activity service step context)))
      (when step-instance
        (let ((status (workflow-activity-result-status result))
              (activity-id (step-instance-definition-step-id step-instance)))
          (case status
            (:completed
             (%workflow-service-advance-step
              service step-instance :completed
              :attempt (workflow-activity-result-attempts result)
              :output (workflow-activity-result-output result)))
            (:waiting
             (%workflow-service-advance-step
              service step-instance :waiting
              :waiting-kind (workflow-activity-result-waiting-kind result)
              :waiting-for (workflow-activity-result-waiting-for result)))
            (:cancelled
             (%workflow-service-advance-step service step-instance :cancelled
                                              :condition-text "Activity cancelled."))
            (:indeterminate
             (%workflow-service-advance-step service step-instance :indeterminate
                                              :condition-text
                                              (workflow-activity-result-condition-text result)))
            (otherwise
             (%workflow-service-advance-step
              service step-instance :failed
              :attempt (workflow-activity-result-attempts result)
              :condition-text (or (workflow-activity-result-condition-text result)
                                  (format nil "Activity ended with status ~S." status)))))
          (workflow-service-append-event
           service (case status
                     (:completed :workflow/step-completed)
                     (:indeterminate :workflow/step-indeterminate)
                     (otherwise :workflow/step-failed))
           (list :instance-id (step-instance-workflow-id step-instance)
                 :workflow-id (step-instance-workflow-id step-instance)
                 :step-id activity-id
                 :activity-id activity-id
                 :status status
                 :attempt (workflow-activity-result-attempts result)
                 :output (and (%safe-data-p (workflow-activity-result-output result))
                              (%copy-data (workflow-activity-result-output result)))
                 :condition-text (workflow-activity-result-condition-text result))
           :context context)))
      result)))

(defmethod workflow-compensate ((service workflow-service) workflow-id reason context)
  (let* ((instance (%workflow-service-resolve-instance service workflow-id))
         (version (or (workflow-instance-definition instance)
                      (workflow-service-resolve-version
                       service
                       (workflow-definition-id-of instance)
                       (workflow-version-of instance))))
         (compensable
           (remove-if-not
            (lambda (step)
              (and (eq (step-instance-status step) :completed)
                   (let ((activity (workflow-version-activity
                                    version
                                    (step-instance-definition-step-id step))))
                     (and activity (workflow-activity-compensation activity)))))
            (workflow-step-instances instance)))
         (ordered (reverse (sort (copy-list compensable)
                                 #'< :key (lambda (step)
                                            (or (step-instance-completed-at step)
                                                0)))))
         (results '())
         (failed-p nil))
    (unless (eq (workflow-status instance) :compensating)
      (when (valid-workflow-state-transition-p
             (workflow-status instance) :compensating)
        (workflow-transition-state instance :compensating
                                   :reason (or reason "Compensating workflow."))))
    (workflow-service-append-event
     service :workflow/compensating
     (list :instance-id (workflow-id instance)
           :workflow-id (workflow-id instance)
           :reason reason
           :state-version (workflow-state-version instance))
     :context context)
    (dolist (step ordered)
      (let* ((activity-id (step-instance-definition-step-id step))
             (activity (workflow-version-activity version activity-id))
             (compensation (workflow-activity-compensation activity))
             (compensation-activity
               (make-workflow-activity
                :id (intern (format nil "COMPENSATE-~A"
                                    (workflow-instance-key-string activity-id))
                            :keyword)
                :kind :compensation
                :handler compensation
                :metadata (list :compensated-activity-id activity-id)))
             (result
               (workflow-execute-activity
                service compensation-activity
                (append (list :workflow-id (workflow-id instance)
                              :step-id activity-id
                              :activity-id activity-id
                              :input (workflow-input instance)
                              :output (step-instance-output step)
                              :reason reason
                              :context reason)
                        (if (%plist-p context) context nil))))
             (status (workflow-activity-result-status result))
             (condition-text (workflow-activity-result-condition-text result)))
        (workflow-service-append-event
         service :workflow/compensation-started
         (list :instance-id (workflow-id instance)
               :workflow-id (workflow-id instance)
               :step-id activity-id
               :activity-id activity-id)
         :context context)
        (workflow-service-append-event
         service :workflow/compensation-completed
         (list :instance-id (workflow-id instance)
               :workflow-id (workflow-id instance)
               :step-id activity-id
               :activity-id activity-id
               :status status
               :output (and (%safe-data-p (workflow-activity-result-output result))
                            (%copy-data (workflow-activity-result-output result)))
               :condition-text condition-text)
         :context context)
        (when (not (eq status :completed))
          (setf failed-p t))
        (push (list :activity-id activity-id
                    :status status
                    :output (workflow-activity-result-output result)
                    :condition-text condition-text)
              results)))
    (let ((final-results (nreverse results))
          (final-status (if failed-p :manual-intervention-required :compensated)))
      (when (valid-workflow-state-transition-p
             (workflow-status instance) final-status)
        (workflow-transition-state instance final-status
                                   :reason (if failed-p
                                               "Compensation failed."
                                               "Workflow compensated.")))
      (workflow-service-append-event
       service (if failed-p
                   :workflow/manual-intervention-required
                   :workflow/compensated)
       (list :instance-id (workflow-id instance)
             :workflow-id (workflow-id instance)
             :status (workflow-status instance)
             :reason reason
             :state-version (workflow-state-version instance))
       :context context)
      final-results)))
