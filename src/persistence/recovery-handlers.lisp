(in-package #:ailh-persistence)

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
               (persistence-session-backend-exists-p backend session-id))
      (persistence-session-recover-backend backend session-id))))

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
  (check-type manager recovery-manager)
  (%ensure-active-lease manager)
  (let ((candidate (find-if (lambda (candidate)
                              (or (equal run-id (recovery-candidate-id candidate))
                                  (equal run-id (recovery-candidate-session-id candidate))))
                            (scan-incomplete-runs manager))))
    (when candidate
      (%recover-candidate manager candidate))))

(defun recover-task (manager task-id)
  "Recover unfinished task TASK-ID and return a recovery result or NIL."
  (check-type manager recovery-manager)
  (%ensure-active-lease manager)
  (let ((candidate (find-if (lambda (candidate)
                              (equal task-id (recovery-candidate-id candidate)))
                            (scan-incomplete-tasks manager))))
    (when candidate
      (%recover-candidate manager candidate))))

(defun recover-workflow (manager workflow-run-id)
  "Recover unfinished workflow run WORKFLOW-RUN-ID and return a recovery result or NIL."
  (check-type manager recovery-manager)
  (%ensure-active-lease manager)
  (let ((candidate (find-if (lambda (candidate)
                              (equal workflow-run-id (recovery-candidate-id candidate)))
                            (scan-incomplete-workflows manager))))
    (when candidate
      (%recover-candidate manager candidate))))

(defun recover-approval (manager approval-id)
  "Recover pending approval APPROVAL-ID and return a recovery result or NIL."
  (check-type manager recovery-manager)
  (%ensure-active-lease manager)
  (let ((candidate (find-if (lambda (candidate)
                              (equal approval-id (recovery-candidate-id candidate)))
                            (scan-incomplete-approvals manager))))
    (when candidate
      (%recover-candidate manager candidate))))

(defmethod reconcile-external-execution ((manager recovery-manager) execution-id)
  "Classify/reconcile side-effect EXECUTION-ID using MANAGER's reconciliation service."
  (let* ((service (recovery-manager-reconciliation-service manager))
         (record (and service (find-side-effect-record service execution-id))))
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
  (check-type manager recovery-manager)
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
