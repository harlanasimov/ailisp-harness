(in-package #:ailh-orchestration)

;;; Dynamic collaboration strategy and high-level execution

;;; Dynamic collaboration strategy

(defun %coordination-normalize-adjustments (adjustments)
  (cond
    ((null adjustments) nil)
    ((and (%plist-p adjustments)
          (%plist-has-key-p adjustments :action))
     (list adjustments))
    ((%proper-list-p adjustments) adjustments)
    (t (%coordination-invalid
        (format nil "Dynamic adjustments must be NIL, a plist, or a list of plists, got ~S."
                adjustments)))))

(defun %coordination-apply-adjustment (adjustment plan context remaining)
  (unless (%plist-p adjustment)
    (%coordination-invalid
     (format nil "Dynamic adjustment must be a plist, got ~S." adjustment)))
  (let ((action (getf adjustment :action)))
    (unless (member action
                    '(:add-agent :remove-agent :reassign-task :raise-priority
                      :request-human-approval :change-aggregation-policy)
                    :test #'eq)
      (%coordination-invalid
       (format nil "Unknown dynamic adjustment action ~S." action)))
    (cond
      ((eq action :add-agent)
       (let ((agent-id (getf adjustment :agent-id)))
         (%validate-coordination-id agent-id "Dynamic add-agent id")
         (let ((agents (getf plan :dynamic-agents)))
           (unless (member agent-id agents :test #'equal)
             (setf plan (%coordination-set-plan-key
                         plan :dynamic-agents
                         (append (copy-list agents) (list agent-id))))))
         (values plan remaining
                 (list :action :add-agent :agent-id agent-id
                       :reason (getf adjustment :reason)))))
      ((eq action :remove-agent)
       (let ((agent-id (getf adjustment :agent-id))
             (removed '()))
         (%validate-coordination-id agent-id "Dynamic remove-agent id")
         (let ((kept '()))
           (dolist (assignment remaining)
             (if (equal (getf assignment :agent-id) agent-id)
                 (setf removed (append removed
                                       (list (getf assignment :assignment-id))))
                 (setf kept (append kept (list assignment)))))
           (values plan kept
                   (list :action :remove-agent :agent-id agent-id
                         :removed-assignment-ids removed
                         :reason (getf adjustment :reason))))))
      ((eq action :reassign-task)
       (let ((task-id (getf adjustment :task-id))
             (agent-id (getf adjustment :agent-id))
             (found nil))
         (%validate-coordination-id task-id "Dynamic reassign task-id")
         (%validate-coordination-id agent-id "Dynamic reassign agent-id")
         (dolist (assignment remaining)
           (when (equal (getf assignment :task-id) task-id)
             (setf found t)
             (setf (getf assignment :agent-id) agent-id)))
         (unless found
           (%coordination-invalid
            (format nil "Cannot reassign task ~S: no pending assignment." task-id)))
         (values plan remaining
                 (list :action :reassign-task :task-id task-id
                       :agent-id agent-id :reason (getf adjustment :reason)))))
      ((eq action :raise-priority)
       (let ((task-id (getf adjustment :task-id))
             (priority (getf adjustment :priority))
             (found nil))
         (%validate-coordination-id task-id "Dynamic raise-priority task-id")
         (unless (realp priority)
           (%coordination-invalid "Dynamic :RAISE-PRIORITY requires a numeric :PRIORITY."))
         (dolist (assignment remaining)
           (when (equal (getf assignment :task-id) task-id)
             (setf found t)
             (setf (getf assignment :priority) priority)))
         (unless found
           (%coordination-invalid
            (format nil "Cannot raise priority for task ~S: no pending assignment."
                    task-id)))
         (values plan remaining
                 (list :action :raise-priority :task-id task-id
                       :priority priority :reason (getf adjustment :reason)))))
      ((eq action :request-human-approval)
       (let ((callback (or (getf context :human-approval)
                           (getf context :human-approval-callback))))
         (if (null callback)
             (values (%coordination-set-plan-key plan :human-approval-requested t)
                     remaining
                     (list :action :request-human-approval
                           :status :pending
                           :reason (getf adjustment :reason)))
             (let ((approved (funcall callback
                                      (list :adjustment adjustment :plan plan)
                                      context)))
               (if approved
                   (values plan remaining
                           (list :action :request-human-approval
                                 :status :approved
                                 :reason (getf adjustment :reason)))
                   (values (%coordination-set-plan-key plan :human-approval-requested t)
                           remaining
                           (list :action :request-human-approval
                                 :status :rejected
                                 :reason (getf adjustment :reason))))))))
      ((eq action :change-aggregation-policy)
       (let ((override (copy-list (or (getf plan :aggregation-override) '()))))
         (when (getf adjustment :aggregator)
           (setf override (%coordination-plist-put
                           override :aggregator (getf adjustment :aggregator))))
         (when (getf adjustment :conflict-policy)
           (setf override (%coordination-plist-put
                           override :conflict-policy
                           (getf adjustment :conflict-policy))))
         (values (%coordination-set-plan-key plan :aggregation-override override)
                 remaining
                 (list :action :change-aggregation-policy
                       :aggregator (getf adjustment :aggregator)
                       :conflict-policy (getf adjustment :conflict-policy)
                       :reason (getf adjustment :reason)))))
      (t
       (%coordination-invalid
        (format nil "Unhandled dynamic adjustment action ~S." action))))))

(defmethod plan-coordination ((strategy dynamic-coordination-strategy) task context)
  (let ((assignments (%coordination-build-assignments
                      strategy task context :phase :execute
                      :assignment-prefix "dynamic")))
    (%coordination-plan strategy :dynamic assignments
                        :extra (list :audit nil
                                     :dynamic-agents
                                     (mapcar (lambda (member) (getf member :agent-id))
                                             (%coordination-member-list context))))))

(defmethod dispatch-coordination ((strategy dynamic-coordination-strategy) plan context)
  (let* ((planner (or (getf context :dynamic-planner)
                      (getf context :adjust-plan)))
         (results '())
         (audit '())
         (remaining (copy-list (getf plan :assignments)))
         (waiting-for-approval nil))
    (setf plan (%coordination-set-plan-key plan :dynamic-agents
                                           (copy-list (getf plan :dynamic-agents))))
    (loop while (and remaining (not waiting-for-approval))
          do (let* ((assignment (pop remaining))
                    (result (%coordination-run-assignment
                             assignment context (reverse results))))
               (setf results (append results (list result)))
               (when planner
                 (let* ((state (list :plan plan
                                     :results results
                                     :remaining remaining
                                     :audit audit))
                        (adjustments
                          (%coordination-normalize-adjustments
                           (funcall planner state context))))
                   (dolist (adjustment adjustments)
                     (multiple-value-bind (updated-plan updated-remaining entry)
                         (%coordination-apply-adjustment
                          adjustment plan context remaining)
                       (setf plan updated-plan
                             remaining updated-remaining
                             audit (append audit (list entry)))
                       (when (and (eq (getf entry :action) :request-human-approval)
                                  (not (eq (getf entry :status) :approved)))
                         (setf waiting-for-approval t))))))))
    (let ((final
            (%coordination-set-plan-key
             (%coordination-plan-with-results
              plan results :skipped
              (mapcar (lambda (assignment) (getf assignment :assignment-id))
                      remaining))
             :audit audit)))
      (if waiting-for-approval
          (%coordination-set-plan-key final :status :waiting-approval)
          final))))

;;; High-level strategy execution

(defun run-coordination-strategy (strategy task &optional context)
  "Run all phases of STRATEGY for TASK and return a deterministic result plist.

When the context provides :EVENT-LOG/:TARGET/:LOG/:HANDLE, :COORDINATION-RUN
extension events are appended at plan, dispatch, and finalize phases."
  (check-type strategy coordination-strategy)
  (let* ((initial-context (initialize-coordination strategy context))
         (run-id (or (getf initial-context :run-id)
                     (format nil "coord-run-~A" (gensym "RUN-"))))
         (kind (coordination-strategy-kind strategy))
         (name (coordination-strategy-name strategy))
         (plan (plan-coordination strategy task initial-context)))
    (%persist-coordination-run-event
     initial-context run-id :planned
     :plan plan :task task :status :planned
     :strategy-name name :kind kind)
    (let* ((dispatched (dispatch-coordination strategy plan initial-context))
           (results (collect-coordination-results strategy dispatched initial-context))
           (aggregation-context
             (%coordination-context-put
              (%coordination-context-put initial-context
                                         :coordination-plan dispatched)
              :coordination-results results))
           (aggregated
             (aggregate-coordination-results strategy results aggregation-context))
           (finalized (finalize-coordination strategy aggregation-context))
           (waiting-approval-p (eq (getf dispatched :status) :waiting-approval))
           (budget-exceeded-p (and (getf dispatched :budget-exceeded-p) t))
           (status (cond
                     (waiting-approval-p :waiting-approval)
                     (budget-exceeded-p :budget-exceeded)
                     ((typep aggregated 'agent-result)
                      (agent-result-status aggregated))
                     (t :failed))))
      (%persist-coordination-run-event
       initial-context run-id :dispatched
       :plan dispatched :results results
       :status (or (getf dispatched :status) :dispatched)
       :task task :strategy-name name :kind kind
       :budget-exceeded-p budget-exceeded-p
       :waiting-approval-p waiting-approval-p)
      (%persist-coordination-run-event
       initial-context run-id :finalized
       :plan dispatched :results results :aggregated aggregated
       :finalized finalized :status status :task task
       :strategy-name name :kind kind
       :budget-exceeded-p budget-exceeded-p
       :waiting-approval-p waiting-approval-p)
      (list :id run-id
            :strategy strategy
            :name name
            :kind kind
            :plan dispatched
            :results results
            :aggregated aggregated
            :finalized finalized
            :status status))))
