(in-package #:lisp-harness.persistence)

;;; Recovery policy

(defparameter +recovery-decisions+
  '(:resume :replay :reconcile :retry :cancel :manual :abort))

(defun %default-policy-settings ()
  (list
   :agent-run
   (list :on-crash :checkpoint-resume
         :on-unknown-outcome :reconcile
         :on-incompatible-definition :manual)
   :task
   (list :on-crash :requeue-if-unstarted
         :on-running :reconcile
         :on-max-retries :manual)
   :workflow
   (list :on-crash :resume-from-checkpoint
         :on-unknown-step :reconcile)
   :approval
   (list :on-pending :manual)
   :external-execution
   (list :on-unknown-outcome :indeterminate
         :on-timeout :query-backend
         :on-unavailable-backend :manual)))

(defclass <recovery-policy> ()
  ((settings :initarg :settings :reader %recovery-policy-settings))
  (:documentation "Conservative recovery policy mapping crash/unknown-outcome states to recovery actions."))

(defun %merge-policy-section (defaults override)
  (let ((result (copy-list defaults)))
    (loop for (key value) on override by #'cddr
          do (setf (getf result key) value))
    result))

(defun make-recovery-policy (&key
                               agent-run
                               task
                               workflow
                               approval
                               external-execution
                               settings)
  "Create a <RECOVERY-POLICY>, optionally overriding section plists."
  (let* ((base (or settings (%default-policy-settings)))
         (merged
           (list :agent-run (if agent-run
                                (%merge-policy-section
                                 (getf base :agent-run) agent-run)
                                (copy-list (getf base :agent-run)))
                 :task (if task
                           (%merge-policy-section (getf base :task) task)
                           (copy-list (getf base :task)))
                 :workflow (if workflow
                               (%merge-policy-section
                                (getf base :workflow) workflow)
                               (copy-list (getf base :workflow)))
                 :approval (if approval
                               (%merge-policy-section
                                (getf base :approval) approval)
                               (copy-list (getf base :approval)))
                 :external-execution
                 (if external-execution
                     (%merge-policy-section
                      (getf base :external-execution) external-execution)
                     (copy-list (getf base :external-execution))))))
    (make-instance '<recovery-policy> :settings merged)))

(defun default-recovery-policy ()
  "Return a fresh default conservative recovery policy."
  (make-recovery-policy))

(defun recovery-policy-value (policy section key &optional default)
  "Return KEY from SECTION of POLICY, or DEFAULT."
  (check-type policy <recovery-policy>)
  (let ((section-data (getf (%recovery-policy-settings policy) section)))
    (if section-data (getf section-data key default) default)))

;;; Candidates and results

(defclass <recovery-candidate> ()
  ((kind :initarg :kind :reader recovery-candidate-kind)
   (id :initarg :id :reader recovery-candidate-id)
   (session-id :initarg :session-id :initform nil :reader recovery-candidate-session-id)
   (status :initarg :status :initform :incomplete :accessor recovery-candidate-status)
   (decision :initarg :decision :initform nil :accessor recovery-candidate-decision)
   (reason :initarg :reason :initform nil :accessor recovery-candidate-reason)
   (checkpoint-id :initarg :checkpoint-id :initform nil
                  :accessor recovery-candidate-checkpoint-id)
   (event-position :initarg :event-position :initform nil
                   :reader recovery-candidate-event-position)
   (metadata :initarg :metadata :initform nil
             :accessor recovery-candidate-metadata)
   (data :initarg :data :initform nil :accessor recovery-candidate-data))
  (:documentation "One unfinished unit of work discovered by recovery scanning."))

(defmethod initialize-instance :after ((candidate <recovery-candidate>) &key)
  (unless (member (recovery-candidate-kind candidate)
                  '(:agent-run :task :workflow :approval) :test #'eq)
    (%persistent-error 'recovery-error
                       (format nil "Invalid recovery candidate kind ~S."
                               (recovery-candidate-kind candidate))))
  (unless (%valid-id-p (recovery-candidate-id candidate))
    (%persistent-error 'recovery-error
                       "Recovery candidate id must be a non-empty id."))
  (when (recovery-candidate-session-id candidate)
    (unless (%valid-id-p (recovery-candidate-session-id candidate))
      (%persistent-error 'recovery-error
                         "Recovery candidate session-id must be NIL or a valid id.")))
  (when (recovery-candidate-decision candidate)
    (unless (member (recovery-candidate-decision candidate)
                    +recovery-decisions+ :test #'eq)
      (%persistent-error 'recovery-error
                         (format nil "Invalid recovery decision ~S."
                                 (recovery-candidate-decision candidate)))))
  (unless (or (null (recovery-candidate-metadata candidate))
              (%proper-plist-p (recovery-candidate-metadata candidate)))
    (%persistent-error 'recovery-error
                       "Recovery candidate metadata must be NIL or a property list."))
  (setf (slot-value candidate 'metadata)
        (copy-tree (recovery-candidate-metadata candidate))
        (slot-value candidate 'data)
        (copy-tree (recovery-candidate-data candidate))))

(defun make-recovery-candidate (&key kind id session-id (status :incomplete)
                                     decision reason checkpoint-id event-position
                                     metadata data)
  "Create a validated <RECOVERY-CANDIDATE>."
  (make-instance '<recovery-candidate>
                 :kind kind :id id :session-id session-id :status status
                 :decision decision :reason reason
                 :checkpoint-id checkpoint-id :event-position event-position
                 :metadata metadata :data data))

(defclass <recovery-result> ()
  ((kind :initarg :kind :reader recovery-result-kind)
   (id :initarg :id :reader recovery-result-id)
   (session-id :initarg :session-id :initform nil :reader recovery-result-session-id)
   (decision :initarg :decision :reader recovery-result-decision)
   (status :initarg :status :reader recovery-result-status)
   (reason :initarg :reason :initform nil :reader recovery-result-reason)
   (checkpoint-id :initarg :checkpoint-id :initform nil
                  :reader recovery-result-checkpoint-id)
   (metadata :initarg :metadata :initform nil
             :accessor recovery-result-metadata)
   (data :initarg :data :initform nil :accessor recovery-result-data))
  (:documentation "Result of recovering or classifying one recovery candidate."))

(defmethod initialize-instance :after ((result <recovery-result>) &key)
  (unless (member (recovery-result-kind result)
                  '(:agent-run :task :workflow :approval :external-execution)
                  :test #'eq)
    (%persistent-error 'recovery-error
                       (format nil "Invalid recovery result kind ~S."
                               (recovery-result-kind result))))
  (unless (member (recovery-result-status result)
                  '(:recovered :validated :ready-to-retry :ready-to-replay
                    :requires-reconciliation :manual :blocked :not-found)
                  :test #'eq)
    (%persistent-error 'recovery-error
                       (format nil "Invalid recovery result status ~S."
                               (recovery-result-status result))))
  (setf (slot-value result 'metadata)
        (copy-tree (recovery-result-metadata result))
        (slot-value result 'data)
        (copy-tree (recovery-result-data result))))

(defun make-recovery-result (&key kind id session-id decision status reason
                                   checkpoint-id metadata data)
  "Create a validated <RECOVERY-RESULT>."
  (make-instance '<recovery-result>
                 :kind kind :id id :session-id session-id :decision decision
                 :status status :reason reason :checkpoint-id checkpoint-id
                 :metadata metadata :data data))

;;; Recovery manager

(defclass <recovery-manager> ()
  ((runtime-id :initarg :runtime-id :reader recovery-manager-runtime-id)
   (owner :initarg :owner :initarg :owner :reader %recovery-manager-owner)
   (session-backend :initarg :session-backend :initform nil
                    :reader recovery-manager-session-backend)
   (event-store :initarg :event-store :initform nil
                :reader recovery-manager-event-store)
   (state-repository :initarg :state-repository :initform nil
                     :reader recovery-manager-state-repository)
   (checkpoint-store :initarg :checkpoint-store :initform nil
                     :reader recovery-manager-checkpoint-store)
   (definition-store :initarg :definition-store :initform nil
                     :reader recovery-manager-definition-store)
   (reconciliation-service :initarg :reconciliation-service :initform nil
                           :reader recovery-manager-reconciliation-service)
   (runtime-lease-store :initarg :runtime-lease-store :initform nil
                        :reader recovery-manager-runtime-lease-store)
   (recovery-policy :initarg :recovery-policy
                    :initform (make-recovery-policy)
                    :reader recovery-manager-recovery-policy)
   (lease-seconds :initarg :lease-seconds :initform 30
                  :reader %recovery-manager-lease-seconds)
   (runtime-epoch :initform nil :accessor %recovery-runtime-epoch)
   (lease :initform nil :accessor %recovery-lease)
   (state :initform :created :accessor %recovery-state)
   (attempts :initform '() :accessor %recovery-attempts)
   (last-report :initform nil :accessor %recovery-last-report)
   (lock :initform (%thread-lock "recovery-manager")
         :reader %recovery-lock))
  (:documentation "Startup recovery coordinator: scans work, validates candidates/checkpoints, reconciles uncertain effects, and records attempts."))

(defun make-recovery-manager (&key
                                (runtime-id (format nil "runtime-~A" (gensym "R-")))
                                owner
                                session-backend
                                event-store
                                state-repository
                                checkpoint-store
                                definition-store
                                reconciliation-service
                                runtime-lease-store
                                (recovery-policy (make-recovery-policy))
                                (lease-seconds 30))
  "Create a <RECOVERY-MANAGER> for startup recovery and lease ownership."
  (unless (or (null session-backend) (typep session-backend '<session-backend>))
    (%invalid-config "Recovery session-backend must be NIL or a <SESSION-BACKEND>."))
  (unless (or (null event-store) (typep event-store '<event-store>))
    (%invalid-config "Recovery event-store must be NIL or an <EVENT-STORE>."))
  (unless (or (null state-repository) (typep state-repository '<state-repository>))
    (%invalid-config "Recovery state-repository must be NIL or a <STATE-REPOSITORY>."))
  (unless (or (null checkpoint-store) (typep checkpoint-store '<checkpoint-store>))
    (%invalid-config "Recovery checkpoint-store must be NIL or a <CHECKPOINT-STORE>."))
  (unless (or (null definition-store)
              (typep definition-store '<definition-snapshot-store>))
    (%invalid-config "Recovery definition-store must be NIL or a <DEFINITION-SNAPSHOT-STORE>."))
  (unless (or (null reconciliation-service)
              (typep reconciliation-service '<reconciliation-service>))
    (%invalid-config "Recovery reconciliation-service must be NIL or a <RECONCILIATION-SERVICE>."))
  (unless (or (null runtime-lease-store)
              (typep runtime-lease-store '<runtime-lease-store>))
    (%invalid-config "Recovery runtime-lease-store must be NIL or a <RUNTIME-LEASE-STORE>."))
  (check-type recovery-policy <recovery-policy>)
  (unless (and (realp lease-seconds) (plusp lease-seconds))
    (%invalid-config "Recovery lease-seconds must be positive."))
  (make-instance '<recovery-manager>
                 :runtime-id runtime-id
                 :owner (or owner runtime-id)
                 :session-backend session-backend
                 :event-store event-store
                 :state-repository state-repository
                 :checkpoint-store checkpoint-store
                 :definition-store definition-store
                 :reconciliation-service reconciliation-service
                 :runtime-lease-store runtime-lease-store
                 :recovery-policy recovery-policy
                 :lease-seconds lease-seconds))

(defun recovery-runtime-epoch (manager)
  "Return MANAGER's acquired runtime lease epoch, or NIL."
  (check-type manager <recovery-manager>)
  (%recovery-runtime-epoch manager))

(defun recovery-lease (manager)
  "Return MANAGER's current runtime lease, or NIL."
  (check-type manager <recovery-manager>)
  (%recovery-lease manager))

(defun recovery-attempts (manager)
  "Return MANAGER's recorded recovery attempts in chronological order."
  (check-type manager <recovery-manager>)
  (copy-list (%recovery-attempts manager)))

(defun recovery-last-report (manager)
  "Return MANAGER's most recent recovery cycle report, or NIL."
  (check-type manager <recovery-manager>)
  (%recovery-last-report manager))

(defun initialize-recovery-manager (manager &key now lease-seconds)
  "Acquire a new runtime epoch lease and enter the recovery-ready state."
  (check-type manager <recovery-manager>)
  (let* ((now (or now (persistence-now)))
         (seconds (or lease-seconds (%recovery-manager-lease-seconds manager)))
         (store (recovery-manager-runtime-lease-store manager))
         (lease (when store
                  (acquire-runtime-lease store
                                         (recovery-manager-runtime-id manager)
                                         :owner (%recovery-manager-owner manager)
                                         :lease-seconds seconds
                                         :now now))))
    (with-lock ((%recovery-lock manager))
      (setf (%recovery-lease manager) lease
            (%recovery-runtime-epoch manager) (and lease (runtime-lease-epoch lease))
            (%recovery-state manager) :ready))
    manager))

(defun %ensure-active-lease (manager &key now)
  (let ((store (recovery-manager-runtime-lease-store manager))
        (lease (%recovery-lease manager)))
    (when store
      (let ((now (or now (persistence-now))))
        (unless (and lease
                     (runtime-lease-valid-p store
                                            (recovery-manager-runtime-id manager)
                                            (runtime-lease-epoch lease)
                                            :now now))
          (error 'runtime-lease-lost
                 :runtime-id (recovery-manager-runtime-id manager)
                 :reason "Recovery manager does not hold an active runtime lease.")))))
  manager)

;;; Candidate scanning helpers

(defun %append-candidate (candidates candidate)
  (if (find-if (lambda (existing)
                 (and (eq (recovery-candidate-kind existing)
                          (recovery-candidate-kind candidate))
                      (equal (recovery-candidate-id existing)
                             (recovery-candidate-id candidate))))
               candidates)
      candidates
      (append candidates (list candidate))))

(defun %unfinished-status-p (kind status)
  (case kind
    (:agent-run (member status '(:queued :running :waiting :paused :recovering
                                 :incomplete) :test #'eq))
    (:task (member status '(:pending :in_progress :blocked
                            :created :queued :assigned :running :waiting :paused)
                    :test #'eq))
    (:workflow (member status '(:running :paused :queued :interrupted
                                :incomplete) :test #'eq))
    (:approval (eq status :pending))
    (otherwise nil)))

(defun %recovery-decision-for-status (manager kind status &key open-tool-p)
  (case kind
    (:agent-run
     (if open-tool-p
         (let ((value (recovery-policy-value (recovery-manager-recovery-policy manager)
                                             :agent-run :on-unknown-outcome :reconcile)))
           (if (member value '(:reconcile :manual :abort) :test #'eq)
               value :reconcile))
         (let ((value (recovery-policy-value (recovery-manager-recovery-policy manager)
                                             :agent-run :on-crash :checkpoint-resume)))
           (case value
             (:checkpoint-resume :resume)
             ((:resume :replay :reconcile :retry :cancel :manual :abort) value)
             (otherwise :resume)))))
    (:task
     (case status
       ((:pending :created :queued :assigned)
        (let ((value (recovery-policy-value (recovery-manager-recovery-policy manager)
                                            :task :on-crash :requeue-if-unstarted)))
          (if (eq value :requeue-if-unstarted) :retry value)))
       ((:in_progress :running :waiting :paused)
        (let ((value (recovery-policy-value (recovery-manager-recovery-policy manager)
                                            :task :on-running :reconcile)))
          (if (member value '(:reconcile :manual :abort :retry) :test #'eq)
              value :reconcile)))
       (:blocked :manual)
       (otherwise :manual)))
    (:workflow
     (let ((value (recovery-policy-value (recovery-manager-recovery-policy manager)
                                         :workflow :on-crash :resume-from-checkpoint)))
       (case value
         (:resume-from-checkpoint :replay)
         ((:replay :resume :reconcile :retry :manual :abort) value)
         (otherwise :replay))))
    (:approval
     (let ((value (recovery-policy-value (recovery-manager-recovery-policy manager)
                                         :approval :on-pending :manual)))
       (if (member value +recovery-decisions+ :test #'eq) value :manual)))
    (otherwise :manual)))

(defun %scan-session-candidates (manager session-id)
  (let* ((backend (recovery-manager-session-backend manager))
         (events (%read-session-events backend session-id))
         (open-turns (make-hash-table :test #'equal))
         (open-steps (make-hash-table :test #'equal))
         (open-tools (make-hash-table :test #'equal))
         (pending-approvals (make-hash-table :test #'equal))
         (tasks (make-hash-table :test #'equal))
         (task-order '())
         (workflows (make-hash-table :test #'equal))
         (workflow-order '())
         (candidates '()))
    (dolist (event events)
      (let ((type (session-event-type event)))
        (case type
          (:turn-start
           (setf (gethash (session-event-turn event) open-turns) event))
          (:turn-end
           (remhash (session-event-turn event) open-turns))
          (:step-start
           (setf (gethash (cons (session-event-turn event) (session-event-step event))
                          open-steps)
                 event))
          (:step-end
           (remhash (cons (session-event-turn event) (session-event-step event))
                    open-steps))
          (:tool-intent
           (setf (gethash (tool-intent-event-tool-call-id event) open-tools) event))
          (:tool-result
           (remhash (tool-result-event-tool-call-id event) open-tools))
          (:approval
           (if (eq (approval-event-phase event) :requested)
               (setf (gethash (approval-event-tool-call-id event) pending-approvals)
                     event)
               (remhash (approval-event-tool-call-id event) pending-approvals)))
          (:extension
           (let ((kind (and (typep event '<extension-event>)
                            (extension-event-kind event)))
                 (data (and (typep event '<extension-event>)
                            (extension-event-data event))))
             (case kind
               (:task
                (let* ((task-plist (and (%proper-plist-p data)
                                        (or (getf data :task) data)))
                       (task-id (and (%proper-plist-p task-plist)
                                     (getf task-plist :id))))
                  (when (%valid-id-p task-id)
                    (unless (member task-id task-order :test #'equal)
                      (setf task-order (append task-order (list task-id))))
                    (setf (gethash task-id tasks) task-plist))))
               (:workflow
                (let ((run-id (and (%proper-plist-p data)
                                   (or (getf data :run-id) (getf data :id)))))
                  (when (%valid-id-p run-id)
                    (unless (member run-id workflow-order :test #'equal)
                      (setf workflow-order
                            (append workflow-order (list run-id))))
                    (setf (gethash run-id workflows)
                          (append (gethash run-id workflows) (list data))))))))))))
    (let* ((unknown-tools
             (loop for key being the hash-keys of open-tools collect key))
           (pending-list
             (loop for key being the hash-keys of pending-approvals
                   for approval = (gethash key pending-approvals)
                   collect (list :tool-call-id key
                                 :tool-id (approval-event-tool-id approval)
                                 :turn (session-event-turn approval)
                                 :step (session-event-step approval)))))
      (dolist (approval pending-list)
        (let* ((tool-call-id (getf approval :tool-call-id))
               (id (format nil "~A:approval:~A" session-id tool-call-id))
               (decision (%recovery-decision-for-status manager :approval :pending)))
          (setf candidates
                (append candidates
                        (list (make-recovery-candidate
                               :kind :approval
                               :id id
                               :session-id session-id
                               :status :pending
                               :decision decision
                               :reason "Pending approval was interrupted by a restart."
                               :metadata (append (list :session-id session-id)
                                                 approval)))))))
      (when (or (plusp (hash-table-count open-turns))
                (plusp (hash-table-count open-steps))
                (plusp (length unknown-tools)))
        (let* ((open-tool-p (plusp (length unknown-tools)))
               (decision (%recovery-decision-for-status
                          manager :agent-run :running :open-tool-p open-tool-p))
               (metadata
                 (list :open-turns
                       (loop for key being the hash-keys of open-turns collect key)
                       :open-steps
                       (loop for key being the hash-keys of open-steps
                             collect (cons (car key) (cdr key)))
                       :unknown-tool-calls unknown-tools
                       :pending-approvals
                       (mapcar (lambda (entry) (getf entry :tool-call-id))
                               pending-list))))
          (setf candidates
                (append candidates
                        (list (make-recovery-candidate
                               :kind :agent-run
                               :id session-id
                               :session-id session-id
                               :status :running
                               :decision decision
                               :reason (if open-tool-p
                                           "Agent run was interrupted with an uncertain tool side effect."
                                           "Agent run was interrupted before turn/step completion.")
                               :metadata metadata))))))
      (dolist (task-id task-order)
        (let* ((task (gethash task-id tasks))
               (status (getf task :status :pending)))
          (when (%unfinished-status-p :task status)
            (setf candidates
                  (append candidates
                          (list (make-recovery-candidate
                                 :kind :task
                                 :id task-id
                                 :session-id session-id
                                 :status status
                                 :decision (%recovery-decision-for-status
                                            manager :task status)
                                 :reason (format nil "Task ~S was ~(~A~) at restart."
                                                 task-id status)
                                 :metadata (list :task (copy-tree task)
                                                 :session-id session-id))))))))
      (dolist (run-id workflow-order)
        (let* ((events-for-run (gethash run-id workflows))
               (latest (car (last events-for-run)))
               (action (getf latest :action))
               (finished-p (eq action :run-finished))
               (open-step-p (eq action :step-started)))
          (unless finished-p
            (let ((decision
                    (if open-step-p
                        (let ((value (recovery-policy-value
                                      (recovery-manager-recovery-policy manager)
                                      :workflow :on-unknown-step :reconcile)))
                          (if (member value '(:reconcile :manual :abort) :test #'eq)
                              value
                              :reconcile))
                        (%recovery-decision-for-status manager :workflow :running))))
              (setf candidates
                    (append candidates
                            (list (make-recovery-candidate
                                   :kind :workflow
                                   :id run-id
                                   :session-id session-id
                                   :status (or (getf latest :status) :running)
                                   :decision decision
                                   :reason (format nil "Workflow ~S is incomplete (last action ~S)."
                                                   run-id action)
                                   :metadata
                                   (list :workflow-id (getf latest :workflow-id)
                                         :last-action action
                                         :next-step-index (getf latest :next-step-index)
                                         :session-id session-id
                                         :events (length events-for-run)))))))))))
    candidates))

(defun %scan-event-store-candidates (manager kind)
  (let ((store (recovery-manager-event-store manager))
        (candidates '()))
    (when store
      (let* ((events (query-events store :aggregate-type kind))
             (by-id (make-hash-table :test #'equal))
             (order '()))
        (dolist (event events)
          (let ((id (persistent-event-aggregate-id event)))
            (unless (member id order :test #'equal)
              (setf order (append order (list id))))
            (setf (gethash id by-id) event)))
        (dolist (id order)
          (let* ((event (gethash id by-id))
                 (payload (persistent-event-payload event))
                 (status (and (%proper-plist-p payload) (getf payload :status))))
            (when (or (%unfinished-status-p kind status)
                      (and (eq kind :agent-run)
                           (member (persistent-event-event-type event)
                                   '(:run-started :turn-started :step-started :tool-intent)
                                   :test #'eq)))
              (setf candidates
                    (append candidates
                            (list (make-recovery-candidate
                                   :kind kind
                                   :id id
                                   :session-id (and (%proper-plist-p payload)
                                                    (getf payload :session-id))
                                   :status (or status :running)
                                   :decision (%recovery-decision-for-status
                                              manager kind (or status :running)
                                              :open-tool-p
                                              (and (eq kind :agent-run)
                                                   (eq (persistent-event-event-type event)
                                                       :tool-intent)))
                                   :reason (format nil "Unfinished ~S aggregate ~S in event store."
                                                   kind id)
                                   :event-position (persistent-event-sequence event)
                                   :metadata (list :event-id (persistent-event-id event)
                                                   :event-type (persistent-event-event-type event)
                                                   :payload (copy-tree payload)
                                                   :unknown-tool-calls
                                                   (when (and (eq kind :agent-run)
                                                              (eq (persistent-event-event-type event)
                                                                  :tool-intent))
                                                     (list (or (and (%proper-plist-p payload)
                                                                    (getf payload :tool-call-id))
                                                               (persistent-event-id event))))))))))))))
      candidates))

(defun %scan-state-repository-candidates (manager kind)
  (let ((repository (recovery-manager-state-repository manager))
        (candidates '()))
    (when repository
      (dolist (entity (repository-list repository))
        (let* ((record-p (typep entity '<persistent-record>))
               (record-kind (when record-p (persistent-record-kind entity)))
               (payload (when record-p (persistent-record-payload entity)))
               (status (and (%proper-plist-p payload) (getf payload :status))))
          (when (and (eq record-kind kind)
                     (%unfinished-status-p kind status))
            (setf candidates
                  (append candidates
                          (list (make-recovery-candidate
                                 :kind kind
                                 :id (entity-id entity)
                                 :session-id (and (%proper-plist-p payload)
                                                  (getf payload :session-id))
                                 :status status
                                 :decision (%recovery-decision-for-status
                                            manager kind status)
                                 :reason (format nil "Unfinished ~S entity ~S in state repository."
                                                 kind (entity-id entity))
                                 :metadata (list :entity-version (entity-version entity)
                                                 :payload (copy-tree payload))))))))))
    candidates))

(defun %scan-kind (manager kind)
  (let ((candidates '()))
    (when (recovery-manager-session-backend manager)
      (dolist (session-id (session-backend-ids (recovery-manager-session-backend manager)))
        (dolist (candidate (%scan-session-candidates manager session-id))
          (when (eq kind (recovery-candidate-kind candidate))
            (setf candidates (%append-candidate candidates candidate))))))
    (dolist (candidate (%scan-event-store-candidates manager kind))
      (setf candidates (%append-candidate candidates candidate)))
    (dolist (candidate (%scan-state-repository-candidates manager kind))
      (setf candidates (%append-candidate candidates candidate)))
    candidates))

(defun scan-incomplete-runs (manager)
  "Return unfinished agent-run recovery candidates."
  (check-type manager <recovery-manager>)
  (%scan-kind manager :agent-run))

(defun scan-incomplete-tasks (manager)
  "Return unfinished task recovery candidates."
  (check-type manager <recovery-manager>)
  (%scan-kind manager :task))

(defun scan-incomplete-workflows (manager)
  "Return unfinished workflow recovery candidates."
  (check-type manager <recovery-manager>)
  (%scan-kind manager :workflow))

(defun scan-incomplete-approvals (manager)
  "Return pending approval recovery candidates."
  (check-type manager <recovery-manager>)
  (%scan-kind manager :approval))

(defun scan-incomplete-work (manager)
  "Return all unfinished work candidates across runs, tasks, workflows, and approvals."
  (check-type manager <recovery-manager>)
  (append (scan-incomplete-runs manager)
          (scan-incomplete-tasks manager)
          (scan-incomplete-workflows manager)
          (scan-incomplete-approvals manager)))

;;; Validation, checkpoint selection, restoration

(defun validate-recovery-candidate (manager candidate)
  "Validate CANDIDATE and return it, or signal RECOVERY-ERROR."
  (check-type manager <recovery-manager>)
  (check-type candidate <recovery-candidate>)
  (when (null (recovery-candidate-decision candidate))
    (setf (recovery-candidate-decision candidate)
          (%recovery-decision-for-status manager
                                         (recovery-candidate-kind candidate)
                                         (recovery-candidate-status candidate))))
  (unless (member (recovery-candidate-decision candidate)
                  +recovery-decisions+ :test #'eq)
    (%persistent-error 'recovery-error
                       (format nil "Candidate ~S has invalid decision ~S."
                               (recovery-candidate-id candidate)
                               (recovery-candidate-decision candidate))))
  candidate)

(defun %candidate-run-id (run)
  (cond
    ((typep run '<recovery-candidate>) (recovery-candidate-id run))
    ((%valid-id-p run) run)
    ((%proper-plist-p run) (or (getf run :run-id) (getf run :id)))
    ((typep run '<persistent-entity>) (entity-id run))
    (t nil)))

(defun select-recovery-checkpoint (manager run)
  "Select the latest valid checkpoint for RUN, falling back to previous valid checkpoints."
  (check-type manager <recovery-manager>)
  (let* ((store (recovery-manager-checkpoint-store manager))
         (run-id (%candidate-run-id run))
         (definition-store (recovery-manager-definition-store manager)))
    (when (and store run-id)
      (let ((checkpoints (sort (copy-list (checkpoint-store-list store :run-id run-id))
                               #'> :key #'checkpoint-sequence-no)))
        (dolist (checkpoint checkpoints)
          (let ((valid-p
                  (handler-case
                      (progn
                        (validate-checkpoint store checkpoint)
                        (when (and definition-store
                                   (checkpoint-definition-snapshot-id checkpoint))
                          (let ((snapshot
                                  (load-definition-snapshot
                                   definition-store
                                   (checkpoint-definition-snapshot-id checkpoint))))
                            (verify-definition-snapshot definition-store snapshot)))
                        t)
                    (checkpoint-invalid () nil)
                    (checkpoint-incompatible () nil)
                    (persistence-error () nil))))
            (when valid-p
              (return-from select-recovery-checkpoint checkpoint))))))
    nil))

(defun restore-agent-run (manager run checkpoint)
  "Validate CHECKPOINT and return its restorable context for RUN."
  (check-type manager <recovery-manager>)
  (let ((store (recovery-manager-checkpoint-store manager)))
    (unless store
      (%persistent-error 'recovery-error "Recovery manager has no checkpoint store."))
    (let ((result (restore-checkpoint store run checkpoint)))
      (append (list :run-id (%candidate-run-id run))
              result))))

;;; Applying recovery

(defun %record-attempt (manager candidate result &key now)
  (let ((attempt (list :kind (recovery-candidate-kind candidate)
                       :id (recovery-candidate-id candidate)
                       :decision (recovery-candidate-decision candidate)
                       :status (recovery-result-status result)
                       :timestamp (or now (persistence-now)))))
    (with-lock ((%recovery-lock manager))
      (setf (%recovery-attempts manager)
            (append (%recovery-attempts manager) (list attempt))))
    attempt))

(defun %append-recovery-event (manager kind id decision status &key metadata)
  (let ((store (recovery-manager-event-store manager)))
    (when store
      (handler-case
          (append-event
           store
           (make-persistent-event
            :aggregate-type :recovery
            :aggregate-id (recovery-manager-runtime-id manager)
            :event-type :recovery.action
            :payload (list :kind kind :target-id id :decision decision
                           :status status :metadata (copy-tree metadata))
            :metadata (list :runtime-id (recovery-manager-runtime-id manager)
                            :runtime-epoch (recovery-runtime-epoch manager))))
        (error () nil)))))

(defun %recover-session-agent-run (manager candidate)
  (let ((backend (recovery-manager-session-backend manager))
        (session-id (or (recovery-candidate-session-id candidate)
                        (recovery-candidate-id candidate))))
    (when (and backend session-id
               (session-backend-exists-p backend session-id))
      (let ((handle (open-session-handle backend session-id
                                         :mode :write
                                         :recover t)))
        (unwind-protect
             (prog1 (session-handle-recovered-p handle)
               (session-handle-close handle))
          (when (not (session-handle-closed-p handle))
            (ignore-errors (session-handle-close handle))))))))

(defun %track-unknown-side-effects (manager candidate)
  (let ((service (recovery-manager-reconciliation-service manager))
        (metadata (recovery-candidate-metadata candidate))
        (session-id (or (recovery-candidate-session-id candidate)
                        (recovery-candidate-id candidate))))
    (when service
      (dolist (tool-call-id (getf metadata :unknown-tool-calls))
        (record-side-effect-intent
         service
         :idempotency-key (format nil "~A:~A" session-id tool-call-id)
         :tool-call-id tool-call-id
         :session-id session-id
         :evidence (list :status :unknown
                         :session-id session-id
                         :tool-call-id tool-call-id))))))

(defun %result-status-for-decision (kind decision &key open-tool-p)
  (case kind
    (:agent-run (if open-tool-p :requires-reconciliation :recovered))
    (:task (case decision
             (:retry :ready-to-retry)
             (:reconcile :requires-reconciliation)
             (:manual :manual)
             (:abort :blocked)
             (otherwise :validated)))
    (:workflow (case decision
                 (:replay :ready-to-replay)
                 (:resume :ready-to-replay)
                 (:reconcile :requires-reconciliation)
                 (:manual :manual)
                 (:abort :blocked)
                 (otherwise :validated)))
    (:approval (case decision
                 (:manual :manual)
                 (:cancel :blocked)
                 (:abort :blocked)
                 (otherwise :validated)))
    (otherwise :validated)))

(defun %recover-candidate (manager candidate &key now)
  (validate-recovery-candidate manager candidate)
  (let* ((kind (recovery-candidate-kind candidate))
         (metadata (recovery-candidate-metadata candidate))
         (open-tool-p (not (null (getf metadata :unknown-tool-calls))))
         (decision (recovery-candidate-decision candidate))
         (checkpoint nil)
         (restored-p nil)
         (recovered-p nil))
    (when (eq kind :agent-run)
      (setf checkpoint (select-recovery-checkpoint manager candidate))
      (when checkpoint
        (setf (recovery-candidate-checkpoint-id candidate) (checkpoint-id checkpoint))
        (handler-case
            (setf restored-p
                  (not (null (restore-agent-run manager candidate checkpoint))))
          (persistence-error () nil)))
      (%track-unknown-side-effects manager candidate)
      (setf recovered-p (%recover-session-agent-run manager candidate)))
    (let* ((status (cond
                     ((eq kind :agent-run)
                      (if open-tool-p :requires-reconciliation
                          (if recovered-p :recovered :validated)))
                     (t (%result-status-for-decision kind decision
                                                     :open-tool-p open-tool-p))))
           (result (make-recovery-result
                    :kind kind
                    :id (recovery-candidate-id candidate)
                    :session-id (recovery-candidate-session-id candidate)
                    :decision decision
                    :status status
                    :reason (recovery-candidate-reason candidate)
                    :checkpoint-id (or (recovery-candidate-checkpoint-id candidate)
                                       (and checkpoint (checkpoint-id checkpoint)))
                    :metadata (append (list :recovered-p recovered-p
                                            :restored-p restored-p
                                            :checkpoint-selected-p (not (null checkpoint)))
                                      (copy-list metadata))
                    :data (copy-tree (recovery-candidate-data candidate)))))
      (%record-attempt manager candidate result :now now)
      (%append-recovery-event manager kind (recovery-candidate-id candidate)
                              decision status :metadata metadata)
      result)))

(defun recover-agent-run (manager run-id)
  "Recover unfinished agent run RUN-ID (session id) and return a recovery result or NIL."
  (check-type manager <recovery-manager>)
  (%ensure-active-lease manager)
  (let ((candidate (find-if (lambda (candidate)
                              (or (equal run-id (recovery-candidate-id candidate))
                                  (equal run-id (recovery-candidate-session-id candidate))))
                            (scan-incomplete-runs manager))))
    (when candidate
      (%recover-candidate manager candidate))))

(defun recover-task (manager task-id)
  "Recover unfinished task TASK-ID and return a recovery result or NIL."
  (check-type manager <recovery-manager>)
  (%ensure-active-lease manager)
  (let ((candidate (find-if (lambda (candidate)
                              (equal task-id (recovery-candidate-id candidate)))
                            (scan-incomplete-tasks manager))))
    (when candidate
      (%recover-candidate manager candidate))))

(defun recover-workflow (manager workflow-run-id)
  "Recover unfinished workflow run WORKFLOW-RUN-ID and return a recovery result or NIL."
  (check-type manager <recovery-manager>)
  (%ensure-active-lease manager)
  (let ((candidate (find-if (lambda (candidate)
                              (equal workflow-run-id (recovery-candidate-id candidate)))
                            (scan-incomplete-workflows manager))))
    (when candidate
      (%recover-candidate manager candidate))))

(defun recover-approval (manager approval-id)
  "Recover pending approval APPROVAL-ID and return a recovery result or NIL."
  (check-type manager <recovery-manager>)
  (%ensure-active-lease manager)
  (let ((candidate (find-if (lambda (candidate)
                              (equal approval-id (recovery-candidate-id candidate)))
                            (scan-incomplete-approvals manager))))
    (when candidate
      (%recover-candidate manager candidate))))

(defmethod reconcile-external-execution ((manager <recovery-manager>) execution-id)
  "Classify/reconcile side-effect EXECUTION-ID using MANAGER's reconciliation service."
  (let* ((service (recovery-manager-reconciliation-service manager))
         (record (and service (side-effect-record service execution-id))))
    (unless service
      (%persistent-error 'recovery-error "Recovery manager has no reconciliation service."))
    (unless record
      (return-from reconcile-external-execution
        (make-recovery-result
         :kind :external-execution
         :id execution-id
         :decision :manual
         :status :not-found
         :reason "No side-effect record found for external execution.")))
    (let* ((evidence (side-effect-record-evidence record))
           (decision (reconciliation-decision service execution-id :evidence evidence))
           (record (if evidence
                       (first (multiple-value-list
                               (reconcile-side-effect service execution-id evidence)))
                       record))
           (status (case decision
                     (:resume :recovered)
                     (:retry :ready-to-retry)
                     (:manual :manual)
                     (otherwise :requires-reconciliation))))
      (make-recovery-result
       :kind :external-execution
       :id execution-id
       :session-id (side-effect-record-session-id record)
       :decision decision
       :status status
       :reason (format nil "External side-effect status ~S." (side-effect-record-status record))
       :metadata (list :side-effect-status (side-effect-record-status record)
                       :evidence (copy-tree evidence))
       :data (side-effect-record-result record)))))

(defun run-recovery-cycle (manager &key now)
  "Run a full startup recovery cycle over runs, tasks, workflows, approvals, and external effects."
  (check-type manager <recovery-manager>)
  (let ((now (or now (persistence-now))))
    (when (null (%recovery-lease manager))
      (initialize-recovery-manager manager :now now))
    (%ensure-active-lease manager :now now)
    (with-lock ((%recovery-lock manager))
      (setf (%recovery-state manager) :scanning))
    (let* ((candidates (scan-incomplete-work manager))
           (results '()))
      (dolist (candidate candidates)
        (setf results
              (append results (list (%recover-candidate manager candidate :now now)))))
      ;; Include unresolved external side effects in the report.
      (let ((service (recovery-manager-reconciliation-service manager)))
        (when service
          (dolist (record (unresolved-side-effects service))
            (let* ((evidence (side-effect-record-evidence record))
                   (decision (reconciliation-decision
                              service (side-effect-record-id record)
                              :evidence evidence))
                   (status (case decision
                             (:resume :recovered)
                             (:retry :ready-to-retry)
                             (:manual :manual)
                             (otherwise :requires-reconciliation))))
              (setf results
                    (append results
                            (list (make-recovery-result
                                   :kind :external-execution
                                   :id (side-effect-record-id record)
                                   :session-id (side-effect-record-session-id record)
                                   :decision decision
                                   :status status
                                   :reason "Unresolved external side effect requires reconciliation."
                                   :metadata (list :side-effect-status
                                                   (side-effect-record-status record)
                                                   :evidence (copy-tree evidence))))))))))
      (let* ((report
               (list :status :completed
                     :runtime-id (recovery-manager-runtime-id manager)
                     :runtime-epoch (recovery-runtime-epoch manager)
                     :candidates (length candidates)
                     :results results
                     :recovered-count (count :recovered results
                                             :key #'recovery-result-status :test #'eq)
                     :manual-count (count :manual results
                                          :key #'recovery-result-status :test #'eq)
                     :reconciliation-count
                     (count :requires-reconciliation results
                            :key #'recovery-result-status :test #'eq)
                     :attempts (length (%recovery-attempts manager)))))
        (with-lock ((%recovery-lock manager))
          (setf (%recovery-last-report manager) report
                (%recovery-state manager) :completed))
        report))))

(defun recovery-status (manager)
  "Return a deterministic status plist for MANAGER."
  (check-type manager <recovery-manager>)
  (let ((store (recovery-manager-runtime-lease-store manager))
        (lease (%recovery-lease manager)))
    (list :state (%recovery-state manager)
          :runtime-id (recovery-manager-runtime-id manager)
          :runtime-epoch (recovery-runtime-epoch manager)
          :lease lease
          :lease-valid-p (if (and store lease)
                             (runtime-lease-valid-p
                              store
                              (recovery-manager-runtime-id manager)
                              (runtime-lease-epoch lease))
                             nil)
          :attempt-count (length (%recovery-attempts manager))
          :attempts (copy-list (%recovery-attempts manager))
          :last-report (%recovery-last-report manager))))
