(in-package #:ailh-workflow)

;;; RFC-0021 workflow event contracts and service projection

(defparameter +workflow-event-types+
  '(:workflow/created
    :workflow/ready
    :workflow/started
    :workflow/waiting
    :workflow/paused
    :workflow/resumed
    :workflow/step-scheduled
    :workflow/step-started
    :workflow/step-completed
    :workflow/step-failed
    :workflow/step-retry-wait
    :workflow/step-indeterminate
    :workflow/completed
    :workflow/failed
    :workflow/cancelled
    :workflow/compensating
    :workflow/compensated
    :workflow/manual-intervention-required
    :workflow/timer-fired
    :workflow/signal-received
    :workflow/approval-requested
    :workflow/approval-decided
    :workflow/plan-revised
    :workflow/compensation-started
    :workflow/compensation-completed
    :workflow/recovery-started
    :workflow/recovery-completed
    :workflow/checkpoint-created
    :workflow/activity-dispatched)
  "Phase 2 and RFC-0021 durable workflow event contract types.")

(defparameter +workflow-event-payload-schema+
  '(:plist :allow-unknown-p t
    :fields ((:instance-id :any :required-p nil)
             (:workflow-id :any :required-p nil)
             (:run-id :any :required-p nil)
             (:definition-id :any :required-p nil)
             (:version :any :required-p nil)
             (:definition-hash :any :required-p nil)
             (:status :any :required-p nil)
             (:stop-reason :any :required-p nil)
             (:step-id :any :required-p nil)
             (:activity-id :any :required-p nil)
             (:activity-type :any :required-p nil)
             (:attempt :any :required-p nil)
             (:idempotency-key :any :required-p nil)
             (:state-version :any :required-p nil)
             (:input :any :required-p nil)
             (:output :any :required-p nil)
             (:prompt :any :required-p nil)
             (:condition-text :any :required-p nil)
             (:waiting-kind :any :required-p nil)
             (:waiting-for :any :required-p nil)
             (:resume-at :any :required-p nil)
             (:timer-id :any :required-p nil)
             (:signal-id :any :required-p nil)
             (:approval-id :any :required-p nil)
             (:approved-p :any :required-p nil)
             (:reason :any :required-p nil)
             (:correlation-id :any :required-p nil)
             (:timestamp :any :required-p nil)
             (:metadata :any :required-p nil)))
  "Permissive payload schema for RFC-0021 workflow domain events.")

(defun register-workflow-event-contracts
    (&optional (registry (current-event-catalog)))
  "Register RFC-0021 workflow event descriptors in REGISTRY."
  (dolist (type +workflow-event-types+)
    (register-event-type
     registry
     :type type
     :version 1
     :dispatch-mode :emit
     :payload-schema +workflow-event-payload-schema+
     :metadata (list :category :workflow-event
                     :owner :workflow
                     :description (format nil "RFC-0021 workflow event ~S." type))
     :replace t))
  registry)

(register-workflow-event-contracts)

(defun workflow-service-event-p (event)
  (let ((data (and (typep event 'extension-event)
                   (%copy-extension-data event))))
    (and data
         (member (getf data :action) +workflow-event-types+ :test #'eq)
         (or (getf data :instance-id) (getf data :workflow-id)))))

(defun %workflow-projection-step-update (state data status)
  (let* ((step-id (getf data :step-id))
         (entry (list :step-id step-id
                      :activity-id (or (getf data :activity-id) step-id)
                      :status status
                      :attempt (getf data :attempt)
                      :output (getf data :output)
                      :structured-output (getf data :structured-output)
                      :prompt (getf data :prompt)
                      :condition-text (getf data :condition-text)
                      :waiting-kind (getf data :waiting-kind)
                      :waiting-for (getf data :waiting-for)
                      :resume-at (getf data :resume-at)
                      :idempotency-key (getf data :idempotency-key)))
         (steps (getf state :step-results))
         (existing (find step-id steps
                         :key (lambda (item) (getf item :step-id))
                         :test #'equal)))
    (setf (getf state :step-results)
          (if existing
              (mapcar (lambda (item)
                        (if (equal step-id (getf item :step-id)) entry item))
                      steps)
              (append steps (list entry))))))

(defun %workflow-projection-append-list (state key value)
  (setf (getf state key)
        (append (getf state key) (list value))))

(defun %workflow-project-service-states (target)
  (let ((states (make-hash-table :test #'equal))
        (order '()))
    (dolist (event (%extension-events target :kind :workflow))
      (let* ((data (%copy-extension-data event))
             (action (getf data :action))
             (instance-id (or (getf data :instance-id) (getf data :workflow-id))))
        (when (and (member action +workflow-event-types+ :test #'eq)
                   instance-id)
          (let ((state (gethash instance-id states)))
            (case action
              (:workflow/created
               (unless state
                 (setf order (append order (list instance-id))))
               (setf state
                     (list :workflow-id instance-id
                           :instance-id instance-id
                           :definition-id (getf data :definition-id)
                           :version (getf data :version)
                           :definition-hash (getf data :definition-hash)
                           :input (getf data :input)
                           :status :created
                           :current-state :created
                           :stop-reason nil
                           :output nil
                           :condition-text nil
                           :state-version (getf data :state-version 1)
                           :waiting-kind nil
                           :waiting-for nil
                           :resume-at nil
                           :correlation-id (getf data :correlation-id)
                           :started-at nil
                           :completed-at nil
                           :step-results '()
                           :compensations '()
                           :checkpoints '()
                           :approvals '()
                           :metadata (getf data :metadata))))
              (otherwise
               (unless state
                 (unless (member instance-id order :test #'equal)
                   (setf order (append order (list instance-id))))
                 (setf state
                       (list :workflow-id instance-id
                             :instance-id instance-id
                             :status :created
                             :current-state :created
                             :step-results '()
                             :compensations '()
                             :checkpoints '()
                             :approvals '()
                             :state-version 1)))
               (cond
                 ((eq action :workflow/ready)
                  (setf (getf state :status) :ready
                        (getf state :current-state) :ready))
                 ((eq action :workflow/started)
                  (setf (getf state :status) :running
                        (getf state :current-state) :running
                        (getf state :started-at) (getf data :timestamp)))
                 ((eq action :workflow/waiting)
                  (setf (getf state :status) :waiting
                        (getf state :current-state) :waiting
                        (getf state :waiting-kind) (getf data :waiting-kind)
                        (getf state :waiting-for) (getf data :waiting-for)
                        (getf state :resume-at) (getf data :resume-at)))
                 ((eq action :workflow/paused)
                  (setf (getf state :status) :paused
                        (getf state :current-state) :paused))
                 ((eq action :workflow/resumed)
                  (setf (getf state :status) :running
                        (getf state :current-state) :running
                        (getf state :waiting-kind) nil
                        (getf state :waiting-for) nil
                        (getf state :resume-at) nil))
                 ((eq action :workflow/step-scheduled)
                  (%workflow-projection-step-update state data :scheduled))
                 ((eq action :workflow/step-started)
                  (%workflow-projection-step-update state data :running))
                 ((eq action :workflow/step-completed)
                  (%workflow-projection-step-update state data :completed)
                  (when (getf data :output)
                    (setf (getf state :output) (getf data :output))))
                 ((eq action :workflow/step-failed)
                  (%workflow-projection-step-update state data :failed))
                 ((eq action :workflow/step-retry-wait)
                  (%workflow-projection-step-update state data :retry-wait))
                 ((eq action :workflow/step-indeterminate)
                  (%workflow-projection-step-update state data :indeterminate))
                 ((eq action :workflow/compensating)
                  (setf (getf state :status) :compensating
                        (getf state :current-state) :compensating))
                 ((eq action :workflow/compensation-completed)
                  (%workflow-projection-append-list
                   state :compensations
                   (list :activity-id (getf data :activity-id)
                         :status (getf data :status :completed)
                         :output (getf data :output)
                         :condition-text (getf data :condition-text))))
                 ((eq action :workflow/checkpoint-created)
                  (%workflow-projection-append-list
                   state :checkpoints (getf data :checkpoint)))
                 ((member action '(:workflow/approval-requested
                                   :workflow/approval-decided)
                          :test #'eq)
                  (%workflow-projection-append-list
                   state :approvals
                   (list :action action
                         :approval-id (getf data :approval-id)
                         :step-id (getf data :step-id)
                         :approved-p (getf data :approved-p)
                         :reason (getf data :reason))))
                 ((member action '(:workflow/completed :workflow/failed
                                   :workflow/cancelled :workflow/compensated
                                   :workflow/manual-intervention-required)
                          :test #'eq)
                  (let ((status (case action
                                  (:workflow/completed :completed)
                                  (:workflow/failed :failed)
                                  (:workflow/cancelled :cancelled)
                                  (:workflow/compensated :compensated)
                                  (:workflow/manual-intervention-required
                                   :manual-intervention-required))))
                    (setf (getf state :status) status
                          (getf state :current-state) status
                          (getf state :stop-reason)
                          (or (getf data :stop-reason) status)
                          (getf state :output)
                          (or (getf data :output) (getf state :output))
                          (getf state :condition-text)
                          (or (getf data :condition-text)
                              (getf state :condition-text))
                          (getf state :completed-at)
                          (or (getf data :timestamp) (getf state :completed-at)))))
                 ((member action '(:workflow/timer-fired
                                   :workflow/signal-received)
                          :test #'eq)
                  nil))
               (when (getf data :state-version)
                 (setf (getf state :state-version) (getf data :state-version)))
               (setf (gethash instance-id states) state)))))
    (mapcar (lambda (id)
              (let ((state (gethash id states)))
                (copy-tree state)))
            order)))))

(defun project-workflow-instances (target)
  "Return projected workflow-service instance states from TARGET."
  (%workflow-project-service-states target))

(defun project-workflow-instance (target instance-id)
  "Return projected workflow-service state for INSTANCE-ID, or NIL."
  (find instance-id (project-workflow-instances target)
        :key (lambda (state) (getf state :workflow-id))
        :test #'equal))

(defun project-workflow (target instance-id)
  "Compatibility alias for PROJECT-WORKFLOW-INSTANCE."
  (project-workflow-instance target instance-id))
