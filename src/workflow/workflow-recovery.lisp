(in-package #:ailh-workflow)

;;; RFC-0021 checkpoints, instance serialization, recovery classification, reconciliation, and plan revision

(defun workflow-step-instance-data (step)
  "Return a portable plist representation of STEP."
  (check-type step workflow-step-instance)
  (list :id (step-instance-id step)
        :workflow-id (step-instance-workflow-id step)
        :definition-step-id (step-instance-definition-step-id step)
        :status (step-instance-status step)
        :attempt (step-instance-attempt step)
        :input (%copy-data (step-instance-input step))
        :output (%copy-data (step-instance-output step))
        :error (step-instance-error step)
        :started-at (step-instance-started-at step)
        :completed-at (step-instance-completed-at step)
        :execution-reference (%copy-data (step-instance-execution-reference step))
        :state-version (step-instance-state-version step)
        :idempotency-key (step-instance-idempotency-key step)
        :waiting-kind (step-instance-waiting-kind step)
        :waiting-for (step-instance-waiting-for step)
        :resume-at (step-instance-resume-at step)
        :metadata (%copy-data (step-instance-metadata step))))

(defun workflow-step-instance-from-data (data)
  "Build a WORKFLOW-STEP-INSTANCE from portable DATA."
  (unless (%plist-p data)
    (error 'invalid-workflow-execution
           :reason "Step instance data must be a property list."))
  (apply #'make-workflow-step-instance data))

(defun workflow-instance-data (instance)
  "Return a portable plist representation of INSTANCE."
  (check-type instance workflow-instance)
  (list :id (workflow-id instance)
        :definition-id (workflow-definition-id-of instance)
        :definition-version (workflow-version-of instance)
        :definition-hash (workflow-definition-hash instance)
        :status (workflow-status instance)
        :current-state (workflow-current-state instance)
        :input (%copy-data (workflow-input instance))
        :output (%copy-data (workflow-output instance))
        :deadline (workflow-deadline instance)
        :started-at (workflow-started-at instance)
        :completed-at (workflow-completed-at instance)
        :correlation-id (workflow-correlation-id instance)
        :metadata (workflow-metadata instance)
        :state-version (workflow-state-version instance)
        :created-at (workflow-created-at instance)
        :waiting-kind (workflow-waiting-kind instance)
        :waiting-for (workflow-waiting-for instance)
        :resume-at (workflow-resume-at instance)
        :condition-text (workflow-condition-text instance)
        :initiating-principal (workflow-initiating-principal instance)
        :execution-principal (workflow-execution-principal instance)
        :delegation-chain (workflow-delegation-chain instance)
        :tenant-id (workflow-tenant-id instance)
        :step-instances (mapcar #'workflow-step-instance-data
                                (workflow-step-instances instance))
        :result (and (workflow-instance-result instance) :present)))

(defun workflow-instance-from-data (data)
  "Build a WORKFLOW-INSTANCE from portable DATA."
  (unless (%plist-p data)
    (error 'invalid-workflow-execution
           :reason "Workflow instance data must be a property list."))
  (make-workflow-instance
   :id (getf data :id)
   :definition-id (getf data :definition-id)
   :definition-version (getf data :definition-version)
   :definition-hash (getf data :definition-hash)
   :status (getf data :status :created)
   :current-state (getf data :current-state (getf data :status :created))
   :input (getf data :input)
   :output (getf data :output)
   :deadline (getf data :deadline)
   :started-at (getf data :started-at)
   :completed-at (getf data :completed-at)
   :correlation-id (getf data :correlation-id)
   :metadata (getf data :metadata)
   :state-version (getf data :state-version 1)
   :created-at (getf data :created-at)
   :waiting-kind (getf data :waiting-kind)
   :waiting-for (getf data :waiting-for)
   :resume-at (getf data :resume-at)
   :condition-text (getf data :condition-text)
   :initiating-principal (getf data :initiating-principal)
   :execution-principal (getf data :execution-principal)
   :delegation-chain (getf data :delegation-chain)
   :tenant-id (getf data :tenant-id)
   :step-instances (mapcar #'workflow-step-instance-from-data
                           (getf data :step-instances))))

(defun workflow-service-checkpoints (service &key workflow-id)
  "Return checkpoints in SERVICE optionally filtered by WORKFLOW-ID."
  (check-type service workflow-service)
  (with-lock ((%workflow-service-lock service))
    (loop for key in (%workflow-service-checkpoint-order service)
          for checkpoint = (gethash key (%workflow-service-checkpoints service))
          when (and checkpoint
                    (or (null workflow-id)
                        (equal workflow-id (checkpoint-workflow-id checkpoint))))
            collect checkpoint)))

(defun workflow-service-checkpoint (service checkpoint-id)
  "Return checkpoint CHECKPOINT-ID from SERVICE, or NIL."
  (check-type service workflow-service)
  (with-lock ((%workflow-service-lock service))
    (gethash checkpoint-id (%workflow-service-checkpoints service))))

(defmethod create-workflow-checkpoint ((service workflow-service) workflow
                                       &key metadata)
  (let* ((instance (cond
                     ((typep workflow 'workflow-instance) workflow)
                     ((typep workflow 'workflow-step-instance)
                      (%workflow-service-resolve-instance
                       service (step-instance-workflow-id workflow)))
                     (t (%workflow-service-resolve-instance service workflow))))
         (existing (workflow-service-checkpoints service
                                                 :workflow-id (workflow-id instance)))
         (sequence (1+ (length existing)))
         (activity-records
           (remove-if-not
            (lambda (record)
              (equal (activity-workflow-id record) (workflow-id instance)))
            (workflow-service-activity-records service)))
         (state-reference
           (list :instance (workflow-instance-data instance)
                 :activity-records (mapcar #'activity-record-data activity-records)))
         (event-position
           (and (workflow-service-event-log service)
                (length (%extension-events (workflow-service-event-log service)
                                           :kind :workflow))))
         (checkpoint
           (make-workflow-checkpoint
            :id (format nil "~A-checkpoint-~D"
                        (workflow-instance-key-string (workflow-id instance))
                        sequence)
            :workflow-id (workflow-id instance)
            :sequence sequence
            :state-reference state-reference
            :definition-hash (workflow-definition-hash instance)
            :event-position event-position
            :created-at (platform-monotonic-seconds)
            :metadata metadata)))
    (with-lock ((%workflow-service-lock service))
      (setf (gethash (checkpoint-id checkpoint)
                     (%workflow-service-checkpoints service))
            checkpoint)
      (unless (member (checkpoint-id checkpoint)
                      (%workflow-service-checkpoint-order service)
                      :test #'equal)
        (setf (%workflow-service-checkpoint-order service)
              (append (%workflow-service-checkpoint-order service)
                      (list (checkpoint-id checkpoint))))))
    (workflow-service-append-event
     service :workflow/checkpoint-created
     (list :instance-id (workflow-id instance)
           :workflow-id (workflow-id instance)
           :checkpoint (workflow-checkpoint-data checkpoint)
           :sequence sequence
           :definition-hash (checkpoint-definition-hash checkpoint))
     :context nil)
    checkpoint))

(defun restore-workflow-checkpoint (checkpoint)
  "Restore the WORKFLOW-INSTANCE snapshot carried by CHECKPOINT."
  (check-type checkpoint workflow-checkpoint)
  (let* ((reference (checkpoint-state-reference checkpoint))
         (instance-data (or (and (%plist-p reference) (getf reference :instance))
                            reference)))
    (workflow-instance-from-data instance-data)))

(defun %workflow-state-from-target (service workflow)
  (cond
    ((typep workflow 'workflow-instance)
     (list :instance workflow
           :workflow-id (workflow-id workflow)
           :status (workflow-status workflow)
           :waiting-kind (workflow-waiting-kind workflow)
           :resume-at (workflow-resume-at workflow)
           :steps (workflow-step-instances workflow)
           :definition-id (workflow-definition-id-of workflow)
           :version (workflow-version-of workflow)
           :definition-hash (workflow-definition-hash workflow)
           :principal (workflow-execution-principal workflow)
           :tenant-id (workflow-tenant-id workflow)))
    ((%plist-p workflow)
     (list :instance nil
           :workflow-id (or (getf workflow :workflow-id) (getf workflow :instance-id))
           :status (or (getf workflow :status) (getf workflow :current-state))
           :waiting-kind (getf workflow :waiting-kind)
           :resume-at (getf workflow :resume-at)
           :steps (getf workflow :step-results)
           :definition-id (getf workflow :definition-id)
           :version (getf workflow :version)
           :definition-hash (getf workflow :definition-hash)
           :principal nil
           :tenant-id nil))
    (t
     (let ((instance (workflow-service-instance service workflow)))
       (cond
         (instance (%workflow-state-from-target service instance))
         ((workflow-service-event-log service)
          (let ((projection (project-workflow-instance
                             (workflow-service-event-log service) workflow)))
            (if projection
                (%workflow-state-from-target service projection)
                (error 'invalid-workflow-execution
                       :reason (format nil "Unknown workflow ~S." workflow)))))
         (t
          (error 'invalid-workflow-execution
                 :reason (format nil "Unknown workflow ~S." workflow))))))))

(defun %workflow-recovery-security-allowed-p (service state recovery-context)
  (let* ((context (if (%plist-p recovery-context) recovery-context nil))
         (authorize (getf context :authorize))
         (security-manager (or (getf context :security-manager)
                               (workflow-service-security-manager service)))
         (security-pipeline (or (getf context :security-pipeline)
                                (workflow-service-security-pipeline service)))
         (principal (or (getf context :principal)
                        (getf state :principal)))
         (workflow-id (getf state :workflow-id)))
    (cond
      (authorize
       (handler-case
           (and (funcall authorize :workflow-recovery
                         (list :workflow-id workflow-id
                               :principal principal))
                t)
         (error () nil)))
      ((or security-manager security-pipeline)
       (let ((result
               (%workflow-authorize-approval
                security-manager principal nil :defer
                (lambda (request)
                  (declare (ignore request))
                  (list :workflow-id workflow-id :action :workflow-recovery))
                :action :workflow-recovery
                :resource workflow-id
                :requires-approval-p nil
                :metadata (list :component :workflow
                                :workflow-id workflow-id
                                :correlation-id workflow-id)
                :security-pipeline security-pipeline)))
         (handler-case (security-decision-result-allowed-p result)
           (error () nil))))
      (t t))))

(defun %workflow-state-indeterminate-p (state)
  (or (some (lambda (step)
              (and (%plist-p step)
                   (eq (getf step :status) :indeterminate)))
            (getf state :steps))
      (and (getf state :status) (eq (getf state :status) :indeterminate))))

(defun %workflow-state-retryable-p (service state)
  (let* ((steps (getf state :steps))
         (instance (getf state :instance))
         (version (and instance (workflow-instance-definition instance))))
    (or
     (some
      (lambda (step)
        (and (%plist-p step)
             (eq (getf step :status) :failed)
             (let ((activity (and version
                                  (workflow-version-activity
                                   version (getf step :step-id)))))
               (or (and activity
                        (> (or (workflow-activity-max-attempts activity) 1)
                           (or (getf step :attempts) 1)))
                   (and activity (workflow-activity-retry-policy activity))))))
      steps)
     (some (lambda (record)
             (and (equal (activity-workflow-id record)
                         (getf state :workflow-id))
                  (eq (activity-status record) :failed)))
           (workflow-service-activity-records service)))))

(defun %workflow-recovery-plist (context)
  (cond
    ((null context) nil)
    ((%plist-p context) context)
    ((typep context 'context)
     (let ((metadata (handler-case (context-metadata context)
                       (error () nil))))
       (if (%plist-p metadata) metadata nil)))
    (t nil)))

(defun %workflow-classify-recovery-state (service state recovery-context)
  (let* ((context (%workflow-recovery-plist recovery-context))
         (status (getf state :status)))
    (cond
      ((not (%workflow-recovery-security-allowed-p service state recovery-context))
       :manual-intervention-required)
      ((eq status :manual-intervention-required)
       :manual-intervention-required)
      ((or (%workflow-state-indeterminate-p state)
           (some (lambda (record)
                   (and (equal (activity-workflow-id record)
                               (getf state :workflow-id))
                        (eq (activity-status record) :indeterminate)))
                 (workflow-service-activity-records service)))
       :reconcile-required)
      ((eq status :waiting)
       (let ((kind (getf state :waiting-kind))
             (now (or (getf context :now)
                      (platform-monotonic-seconds))))
         (cond
           ((member kind '(:signal :approval :human-task) :test #'eq)
            :wait-for-signal)
           ((eq kind :timer)
            (let ((resume-at (getf state :resume-at)))
              (if (or (null resume-at) (<= resume-at now))
                  :safe-to-resume
                  :wait-for-signal)))
           (t :wait-for-signal))))
      ((eq status :failed)
       (if (%workflow-state-retryable-p service state)
           :safe-to-retry
           :terminal-failure))
      ((member status '(:completed :cancelled :timed-out :compensated)
               :test #'eq)
       :terminal-failure)
      (t :safe-to-resume))))

(defmethod workflow-classify-recovery ((service workflow-service)
                                       workflow recovery-context)
  (let ((state (%workflow-state-from-target service workflow)))
    (%workflow-classify-recovery-state service state recovery-context)))

(defun classify-workflow-recovery (workflow recovery-context)
  "Classify recovery for WORKFLOW using an ephemeral workflow service or state plist."
  (if (typep workflow 'workflow-service)
      (error 'invalid-workflow-execution
             :reason "CLASSIFY-WORKFLOW-RECOVERY expects a workflow instance or state plist.")
      (let* ((service (make-workflow-service))
             (state (cond
                      ((typep workflow 'workflow-instance)
                       (%workflow-state-from-target service workflow))
                      ((%plist-p workflow)
                       (%workflow-state-from-target service workflow))
                      (t (error 'invalid-workflow-execution
                                :reason (format nil "Unsupported workflow state ~S."
                                                workflow))))))
        (%workflow-classify-recovery-state service state recovery-context))))

(defmethod workflow-reconcile ((service workflow-service) workflow recovery-context)
  (let* ((state (%workflow-state-from-target service workflow))
         (workflow-id (getf state :workflow-id))
         (context (if (%plist-p recovery-context) recovery-context nil))
         (reconciler (or (getf context :reconcile)
                         (getf context :reconcile-activity)
                         (getf context :reconciler)
                         (workflow-service-reconciler service)))
         (records
           (remove-if-not
            (lambda (record)
              (and (equal (activity-workflow-id record) workflow-id)
                   (eq (activity-status record) :indeterminate)))
            (workflow-service-activity-records service)))
         (results '())
         (unresolved-p nil))
    (dolist (record records)
      (let* ((context-with-reconciler
               (if reconciler
                   (append (list :reconcile reconciler) context)
                   context))
             (outcome (reconcile-activity record context-with-reconciler))
             (status (getf outcome :status)))
        (setf (activity-status record)
              (case status
                (:completed :completed)
                (:failed :failed)
                (:running :executing)
                (:not-started :pending)
                (:manual-review :manual-review)
                (otherwise :indeterminate))
              (activity-completed-at record)
              (when (member status '(:completed :failed) :test #'eq)
                (platform-monotonic-seconds)))
        (when (getf outcome :result)
          (setf (activity-result-reference record)
                (let ((result (getf outcome :result)))
                  (if (%safe-data-p result) (%copy-data result)
                      (format nil "~A" result)))))
        (unless (member status '(:completed :failed) :test #'eq)
          (setf unresolved-p t))
        (push (list :activity-id (activity-id record)
                    :status status
                    :outcome outcome)
              results)))
    (let* ((results (nreverse results))
           (decision (cond
                       (unresolved-p :manual-intervention-required)
                       ((some (lambda (item) (eq (getf item :status) :failed))
                              results)
                        :safe-to-retry)
                       (t :safe-to-resume))))
      (list :workflow-id workflow-id
            :decision decision
            :results results))))

(defun reconcile-workflow (workflow recovery-context)
  "Reconcile WORKFLOW using contextual service or recoverable activity records."
  (let ((service (or (and (%plist-p recovery-context)
                          (getf recovery-context :workflow-service))
                     (make-workflow-service))))
    (workflow-reconcile service workflow recovery-context)))

(defmethod workflow-recover ((service workflow-service) workflow-id recovery-context)
  (let* ((instance (%workflow-service-resolve-instance service workflow-id))
         (context (if (%plist-p recovery-context) recovery-context nil)))
    (workflow-service-append-event
     service :workflow/recovery-started
     (list :instance-id (workflow-id instance)
           :workflow-id (workflow-id instance)
           :state-version (workflow-state-version instance))
     :context (getf context :context))
    (let* ((decision (workflow-classify-recovery service instance context))
           (reconciliation nil)
           (final-decision decision))
      (when (eq decision :reconcile-required)
        (setf reconciliation (workflow-reconcile service instance context)
              final-decision (getf reconciliation :decision)))
      (case final-decision
        ((:safe-to-resume :safe-to-retry)
         (if (and (eq final-decision :safe-to-retry)
                  (eq (workflow-status instance) :failed))
             (progn
               (workflow-transition-state instance :running
                                          :reason "Workflow recovery retry.")
               (workflow-service-append-event
                service :workflow/resumed
                (list :instance-id (workflow-id instance)
                      :workflow-id (workflow-id instance)
                      :state-version (workflow-state-version instance))
                :context (getf context :context))
               (%workflow-service-run-instance service instance
                                               (or (getf context :context) context)
                                               :resume t))
             (workflow-resume service workflow-id
                              (or (getf context :context) context))))
        (:manual-intervention-required
         (unless (eq (workflow-status instance) :manual-intervention-required)
           (when (valid-workflow-state-transition-p
                  (workflow-status instance) :manual-intervention-required)
             (workflow-transition-state instance :manual-intervention-required
                                        :reason "Workflow requires manual intervention.")))
         (workflow-service-append-event
          service :workflow/manual-intervention-required
          (list :instance-id (workflow-id instance)
                :workflow-id (workflow-id instance)
                :reason "Workflow requires manual intervention."
                :state-version (workflow-state-version instance))
          :context (getf context :context)))
        ((:wait-for-signal :terminal-failure)
         nil))
      (workflow-service-append-event
       service :workflow/recovery-completed
       (list :instance-id (workflow-id instance)
             :workflow-id (workflow-id instance)
             :decision final-decision
             :reconciliation reconciliation
             :status (workflow-status instance)
             :state-version (workflow-state-version instance))
       :context (getf context :context))
      (list :workflow-id (workflow-id instance)
            :decision final-decision
            :instance instance
            :reconciliation reconciliation))))

(defun recover-workflow (workflow recovery-context)
  "Recover WORKFLOW using the contextual workflow service."
  (let* ((service (or (and (%plist-p recovery-context)
                           (getf recovery-context :workflow-service))
                      (make-workflow-service)))
         (workflow-id (cond
                        ((typep workflow 'workflow-instance) (workflow-id workflow))
                        (t workflow))))
    (workflow-recover service workflow-id recovery-context)))

(defun workflow-require-manual-intervention (instance reason &key context)
  "Transition INSTANCE to :manual-intervention-required when valid."
  (check-type instance workflow-instance)
  (unless (eq (workflow-status instance) :manual-intervention-required)
    (workflow-transition-state instance :manual-intervention-required
                               :reason reason))
  (when (typep context 'workflow-service)
    (workflow-service-append-event
     context :workflow/manual-intervention-required
     (list :instance-id (workflow-id instance)
           :workflow-id (workflow-id instance)
           :reason reason
           :state-version (workflow-state-version instance))))
  instance)

(defmethod revise-workflow-plan ((service workflow-service) workflow new-plan)
  (let* ((instance (cond
                     ((typep workflow 'workflow-instance) workflow)
                     (t (workflow-service-instance service workflow))))
         (workflow-id (if instance (workflow-id instance) workflow))
         (plan (cond
                 ((typep new-plan 'execution-plan) new-plan)
                 ((%plist-p new-plan) (execution-plan-from-data new-plan))
                 (t (error 'workflow-plan-invalid
                           :reason (format nil "New plan must be an EXECUTION-PLAN or plist, got ~S."
                                           new-plan)))))
         (revision (make-plan-revision
                    :workflow-id workflow-id
                    :base-revision (and instance
                                        (or (workflow-definition-id-of instance) :initial))
                    :new-plan plan
                    :change-summary "Revised workflow plan"
                    :status :draft)))
    (validate-plan-revision revision)
    (let ((compiled (activate-plan-revision revision)))
      (workflow-version-register (workflow-service-version-registry service)
                                 compiled)
      (workflow-service-append-event
       service :workflow/plan-revised
       (list :instance-id workflow-id
             :workflow-id workflow-id
             :revision-id (plan-revision-id revision)
             :version (workflow-version-version compiled)
             :definition-hash (workflow-version-content-hash compiled))
       :context nil))
    revision))
