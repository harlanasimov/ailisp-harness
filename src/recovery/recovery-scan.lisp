(in-package #:ailh-recovery)

;;; Candidate scanning helpers

(defun %read-session-events (backend session-id)
  (handler-case
      (persistence-session-read-events backend session-id)
    (error () nil)))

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
    (:task (member status '(:blocked :created :queued :assigned :running
                            :waiting :paused)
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
       ((:created :queued :assigned)
        (let ((value (recovery-policy-value (recovery-manager-recovery-policy manager)
                                            :task :on-crash :requeue-if-unstarted)))
          (if (eq value :requeue-if-unstarted) :retry value)))
       ((:running :waiting :paused)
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
      (let* ((record (persistence-session-event-record event))
             (type (getf record :type)))
        (case type
          (:turn-start
           (setf (gethash (getf record :turn) open-turns) record))
          (:turn-end
           (remhash (getf record :turn) open-turns))
          (:step-start
           (setf (gethash (cons (getf record :turn) (getf record :step))
                          open-steps)
                 record))
          (:step-end
           (remhash (cons (getf record :turn) (getf record :step))
                    open-steps))
          (:tool-intent
           (setf (gethash (getf record :tool-call-id) open-tools) record))
          (:tool-result
           (remhash (getf record :tool-call-id) open-tools))
          (:approval
           (if (eq (getf record :phase) :requested)
               (setf (gethash (getf record :tool-call-id) pending-approvals)
                     record)
               (remhash (getf record :tool-call-id) pending-approvals)))
          (:extension
           (let ((kind (getf record :extension-kind))
                 (data (getf record :extension-data)))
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
                                 :tool-id (getf approval :tool-id)
                                 :turn (getf approval :turn)
                                 :step (getf approval :step)))))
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
               (status (getf task :status :created)))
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
        (let* ((record-p (typep entity 'persistent-record))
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
      (dolist (session-id (persistence-session-backend-ids (recovery-manager-session-backend manager)))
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
  (check-type manager recovery-manager)
  (%scan-kind manager :agent-run))

(defun scan-incomplete-tasks (manager)
  "Return unfinished task recovery candidates."
  (check-type manager recovery-manager)
  (%scan-kind manager :task))

(defun scan-incomplete-workflows (manager)
  "Return unfinished workflow recovery candidates."
  (check-type manager recovery-manager)
  (%scan-kind manager :workflow))

(defun scan-incomplete-approvals (manager)
  "Return pending approval recovery candidates."
  (check-type manager recovery-manager)
  (%scan-kind manager :approval))

(defun scan-incomplete-work (manager)
  "Return all unfinished work candidates across runs, tasks, workflows, and approvals."
  (check-type manager recovery-manager)
  (append (scan-incomplete-runs manager)
          (scan-incomplete-tasks manager)
          (scan-incomplete-workflows manager)
          (scan-incomplete-approvals manager)))

;;; Validation, checkpoint selection, restoration

(defun validate-recovery-candidate (manager candidate)
  "Validate CANDIDATE and return it, or signal RECOVERY-ERROR."
  (check-type manager recovery-manager)
  (check-type candidate recovery-candidate)
  (when (null (recovery-candidate-decision candidate))
    (setf (recovery-candidate-decision candidate)
          (%recovery-decision-for-status manager
                                         (recovery-candidate-kind candidate)
                                         (recovery-candidate-status candidate))))
  (unless (member (recovery-candidate-decision candidate)
                  +recovery-decisions+ :test #'eq)
    (%recovery-error
                       (format nil "Candidate ~S has invalid decision ~S."
                               (recovery-candidate-id candidate)
                               (recovery-candidate-decision candidate))))
  candidate)

(defun %candidate-run-id (run)
  (cond
    ((typep run 'recovery-candidate) (recovery-candidate-id run))
    ((%valid-id-p run) run)
    ((%proper-plist-p run) (or (getf run :run-id) (getf run :id)))
    ((typep run 'persistent-entity) (entity-id run))
    (t nil)))

(defun select-recovery-checkpoint (manager run)
  "Select the latest valid checkpoint for RUN, falling back to previous valid checkpoints."
  (check-type manager recovery-manager)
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
  (check-type manager recovery-manager)
  (let ((store (recovery-manager-checkpoint-store manager)))
    (unless store
      (%recovery-error "Recovery manager has no checkpoint store."))
    (let ((result (restore-checkpoint store run checkpoint)))
      (append (list :run-id (%candidate-run-id run))
              result))))
