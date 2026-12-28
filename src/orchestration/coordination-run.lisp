(in-package #:ailh-orchestration)

;;; Durable coordination run events, projections, and crash recovery

(defun %coordination-event-target (context)
  (or (getf context :event-log)
      (getf context :target)
      (getf context :log)
      (getf context :handle)))

(defun %coordination-result-data (result)
  (check-type result agent-result)
  (let ((schema (agent-result-output-schema result)))
    (%require-safe-data
     (list :id (agent-result-id result)
           :task-id (agent-result-task-id result)
           :agent-id (agent-result-agent-id result)
           :run-id (agent-result-run-id result)
           :status (agent-result-status result)
           :output (agent-result-output result)
           :output-schema (when (%safe-data-p schema) (%copy-data schema))
           :artifacts (agent-result-artifacts result)
           :provenance (agent-result-provenance result)
           :confidence (agent-result-confidence result)
           :created-at (agent-result-created-at result)
           :metadata (agent-result-metadata result))
     "Coordination result event data"
     (lambda (reason) (%coordination-invalid reason)))))

(defun %coordination-safe-value (value)
  (if (%safe-data-p value)
      (%copy-data value)
      nil))

(defun %coordination-plan-data (plan)
  (unless (or (null plan) (%plist-p plan))
    (%coordination-invalid
     (format nil "Coordination plan must be NIL or a plist, got ~S." plan)))
  (let ((result '()))
    (loop for (key value) on plan by #'cddr
          do (cond
               ((eq key :blackboard)
                nil)
               ((eq key :results)
                (cond
                  ((null value) nil)
                  ((and (%proper-list-p value)
                        (every (lambda (item) (typep item 'agent-result)) value))
                   (setf result
                         (append result
                                 (list key
                                       (mapcar #'%coordination-result-data value)))))
                  (t
                   (setf result
                         (append result
                                 (list key (%coordination-safe-value value)))))))
               ((and value (typep value 'blackboard))
                (setf result
                      (append result (list key (list :id (blackboard-id value))))))
               (t
                (setf result
                      (append result
                              (list key (%coordination-safe-value value)))))))
    (%require-safe-data result "Coordination plan event data"
                        (lambda (reason) (%coordination-invalid reason)))))

(defun %coordination-finalized-data (finalized)
  (if (%safe-data-p finalized)
      (%copy-data finalized)
      nil))

(defun %persist-coordination-run-event (context run-id action
                                        &key plan results aggregated finalized
                                             status task strategy-name kind
                                             budget-exceeded-p waiting-approval-p)
  (let ((target (%coordination-event-target context)))
    (when target
      (let ((data
              (%require-safe-data
               (list :run-id (%validate-coordination-id run-id "Coordination run id")
                     :action action
                     :status status
                     :strategy-name strategy-name
                     :kind kind
                     :plan (and plan (%coordination-plan-data plan))
                     :results (when results
                                (mapcar #'%coordination-result-data results))
                     :aggregated (and aggregated
                                      (%coordination-result-data aggregated))
                     :finalized (%coordination-finalized-data finalized)
                     :task (%coordination-safe-value task)
                     :budget-exceeded-p (and budget-exceeded-p t)
                     :waiting-approval-p (and waiting-approval-p t))
               "Coordination run event data"
               (lambda (reason) (%coordination-invalid reason)))))
        (%append-extension target :coordination-run data)
        data))))

(defun coordination-run-extension-events (target &key run-id)
  "Return durable :COORDINATION-RUN extension events from TARGET, optionally filtered by RUN-ID."
  (remove-if-not
   (lambda (event)
     (or (null run-id)
         (equal run-id (getf (%copy-extension-data event) :run-id))))
   (%extension-events target :kind :coordination-run)))

(defun project-coordination-runs (target)
  "Project durable coordination run states from TARGET extension events."
  (let ((by-id (make-hash-table :test #'equal))
        (order '()))
    (dolist (event (coordination-run-extension-events target))
      (let* ((data (%copy-extension-data event))
             (run-id (getf data :run-id))
             (action (getf data :action)))
        (when run-id
          (unless (nth-value 1 (gethash run-id by-id))
            (setf order (append order (list run-id)))
            (setf (gethash run-id by-id)
                  (list :run-id run-id
                        :strategy-name nil
                        :kind nil
                        :status :planned
                        :last-action nil
                        :plan nil
                        :results nil
                        :aggregated nil
                        :finalized nil
                        :task nil
                        :budget-exceeded-p nil
                        :waiting-approval-p nil
                        :event-count 0)))
          (let ((state (gethash run-id by-id)))
            (setf (getf state :event-count)
                  (1+ (getf state :event-count 0))
                  (getf state :last-action) action
                  (getf state :strategy-name)
                  (or (getf data :strategy-name)
                      (getf state :strategy-name))
                  (getf state :kind)
                  (or (getf data :kind) (getf state :kind))
                  (getf state :status)
                  (case action
                    (:planned :planned)
                    (:dispatched :dispatched)
                    (:suspended :suspended)
                    (:resumed :running)
                    (:cancelled :cancelled)
                    (:finalized (or (getf data :status)
                                    (getf state :status)))
                    (otherwise (or (getf data :status)
                                   (getf state :status))))
                  (getf state :plan)
                  (or (getf data :plan) (getf state :plan))
                  (getf state :results)
                  (or (getf data :results) (getf state :results))
                  (getf state :aggregated)
                  (or (getf data :aggregated) (getf state :aggregated))
                  (getf state :finalized)
                  (or (getf data :finalized) (getf state :finalized))
                  (getf state :task)
                  (or (getf data :task) (getf state :task))
                  (getf state :budget-exceeded-p)
                  (or (getf data :budget-exceeded-p)
                      (getf state :budget-exceeded-p))
                  (getf state :waiting-approval-p)
                  (or (getf data :waiting-approval-p)
                      (getf state :waiting-approval-p)))
            (setf (gethash run-id by-id) state)))))
    (mapcar (lambda (run-id) (gethash run-id by-id)) order)))

(defun project-coordination-run (target run-id)
  "Project a durable coordination run plist for RUN-ID, or NIL."
  (%validate-coordination-id run-id "Coordination run id")
  (find run-id (project-coordination-runs target)
        :key (lambda (run) (getf run :run-id))
        :test #'equal))

(defun restore-coordination-run (target run-id)
  "Restore RUN-ID state from TARGET.

Runs that have only :PLANNED or :DISPATCHED events are marked :INTERRUPTED
with :INTERRUPTED-P/:RECOVERABLE-P true to model crash recovery."
  (let ((run (project-coordination-run target run-id)))
    (unless run
      (%coordination-invalid
       (format nil "No durable coordination run data for ~S." run-id)))
    (let* ((status (getf run :status))
           (last-action (getf run :last-action))
           (interrupted
             (and (not (eq last-action :finalized))
                  (not (eq last-action :cancelled))))
           (restored (copy-list run)))
      (setf (getf restored :restored-p) t
            (getf restored :interrupted-p) (and interrupted t)
            (getf restored :recoverable-p) (and interrupted t)
            (getf restored :status) (cond
                                      (interrupted :interrupted)
                                      ((eq last-action :cancelled) :cancelled)
                                      (t status)))
      restored)))

(defun restore-coordination-runs (target)
  "Restore all projected coordination runs from TARGET."
  (mapcar (lambda (run)
            (restore-coordination-run target (getf run :run-id)))
          (project-coordination-runs target)))