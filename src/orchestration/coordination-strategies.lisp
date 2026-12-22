(in-package #:lisp-harness.orchestration)

;;; Sequential strategy

(defmethod plan-coordination ((strategy <sequential-coordination-strategy>) task context)
  (let ((assignments (%coordination-build-assignments
                      strategy task context :phase :execute)))
    (%coordination-plan strategy :sequential assignments)))

(defmethod dispatch-coordination ((strategy <sequential-coordination-strategy>) plan context)
  (%coordination-dispatch-sequential-plan
   plan context
   :stop-on-error (%coordination-stop-on-error-p strategy context t)))

;;; Parallel strategy

(defmethod plan-coordination ((strategy <parallel-coordination-strategy>) task context)
  (let* ((assignments (%coordination-build-assignments
                       strategy task context :phase :execute))
         (max-concurrency (%coordination-max-concurrency
                           strategy context 2)))
    (%coordination-plan strategy :parallel assignments
                        :extra (list :max-concurrency max-concurrency))))

(defmethod dispatch-coordination ((strategy <parallel-coordination-strategy>) plan context)
  (let ((max-concurrency (or (getf plan :max-concurrency)
                             (%coordination-max-concurrency strategy context 2))))
    (%coordination-dispatch-parallel-plan plan context max-concurrency)))

;;; Hierarchical strategy

(defun %coordination-hierarchy-parent-map (hierarchy)
  (when hierarchy
    (unless (%plist-p hierarchy)
      (%coordination-invalid "Coordination :HIERARCHY must be a plist mapping leads to workers."))
    (let ((map (make-hash-table :test #'equal)))
      (loop for (lead workers) on hierarchy by #'cddr
            do (%validate-coordination-id lead "Hierarchy lead id")
               (unless (and (%proper-list-p workers)
                            (every #'%coordination-id-p workers))
                 (%coordination-invalid
                  (format nil "Hierarchy workers for ~S must be a list of ids." lead)))
               (dolist (worker workers)
                 (setf (gethash worker map) lead)))
      map)))

(defun %coordination-sort-assignments (assignments key-function)
  (stable-sort (copy-list assignments)
               (lambda (left right)
                 (< (funcall key-function left) (funcall key-function right)))))

(defmethod plan-coordination ((strategy <hierarchical-coordination-strategy>) task context)
  (let* ((assignments (%coordination-build-assignments
                       strategy task context :phase :execute))
         (hierarchy (getf context :hierarchy))
         (parent-map (%coordination-hierarchy-parent-map hierarchy))
         (coordinator (getf context :coordinator nil))
         (enriched
           (mapcar
            (lambda (assignment)
              (let ((agent-id (getf assignment :agent-id)))
                (%coordination-plist-put
                 (%coordination-plist-put
                  assignment
                  :parent-agent-id
                  (or (gethash agent-id parent-map) coordinator))
                 :level
                 (cond
                   ((equal agent-id coordinator) 0)
                   ((or (eq (getf assignment :role) :coordinator)
                        (eq (getf assignment :role) :lead))
                    1)
                   (t 2)))))
            assignments))
         (ordered (%coordination-sort-assignments
                   enriched (lambda (assignment) (getf assignment :level)))))
    (%coordination-plan strategy :hierarchical ordered
                        :extra (list :hierarchy (and hierarchy (%copy-data hierarchy))
                                     :coordinator coordinator))))

(defmethod dispatch-coordination ((strategy <hierarchical-coordination-strategy>)
                                  plan context)
  (%coordination-dispatch-sequential-plan
   plan context
   :stop-on-error (%coordination-stop-on-error-p strategy context t)))

;;; Supervisor-worker strategy

(defun %coordination-worker-members (context)
  (let* ((all (%coordination-member-list context))
         (workers
           (remove-if (lambda (member)
                        (member (getf member :role)
                                '(:supervisor :coordinator :reviewer :judge :lead)
                                :test #'eq))
                      all)))
    (or workers all)))

(defun %coordination-supervisor-id (context)
  (or (getf context :supervisor)
      (getf context :coordinator)
      (let ((members (%coordination-member-list context)))
        (loop for member in members
              when (member (getf member :role)
                           '(:supervisor :coordinator) :test #'eq)
                return (getf member :agent-id)))))

(defmethod plan-coordination ((strategy <supervisor-worker-coordination-strategy>)
                              task context)
  (let* ((workers (%coordination-worker-members context))
         (assignments (%coordination-build-assignments
                       strategy task context
                       :members workers
                       :members-supplied-p t
                       :phase :execute
                       :assignment-prefix "worker"))
         (supervisor (%coordination-supervisor-id context)))
    (%coordination-plan strategy :supervisor-worker assignments
                        :extra (list :supervisor-id supervisor
                                     :supervisor-decisions nil))))

(defun %coordination-alternate-worker (assignment context)
  (let* ((members (%coordination-worker-members context))
         (task (getf assignment :task))
         (current (getf assignment :agent-id)))
    (loop for member in members
          for agent-id = (getf member :agent-id)
          when (and (not (equal agent-id current))
                    (%coordination-member-assignable-p member task context))
            return agent-id)))

(defmethod dispatch-coordination ((strategy <supervisor-worker-coordination-strategy>)
                                  plan context)
  (let* ((policy (coordination-strategy-policy strategy))
         (reassign (if (%plist-has-key-p policy :reassign-failed-p)
                       (getf policy :reassign-failed-p)
                       t))
         (results '())
         (decisions '())
         (remaining (copy-list (getf plan :assignments)))
         (skipped '()))
    (loop while remaining
          do (let* ((assignment (pop remaining))
                    (result (%coordination-run-assignment assignment context (reverse results))))
               (when (and reassign
                          (not (agent-result-completed-p result)))
                 (let ((alternate (%coordination-alternate-worker assignment context)))
                   (when alternate
                     (let* ((old-agent (getf assignment :agent-id))
                            (retried-assignment
                              (%coordination-plist-put assignment :agent-id alternate))
                            (retry-result
                              (%coordination-run-assignment
                               retried-assignment context (reverse results))))
                       (setf decisions
                             (append decisions
                                     (list (list :action :reassign
                                                 :task-id (getf assignment :task-id)
                                                 :from old-agent
                                                 :to alternate
                                                 :reason (getf (agent-result-metadata result)
                                                               :error-type)))))
                       (setf result retry-result)))))
               (setf results (append results (list result)))))
    (%coordination-plan-with-results
     (%coordination-set-plan-key plan :supervisor-decisions decisions)
     results :skipped skipped)))

;;; Debate / review strategy

(defun %coordination-reviewer-id (context members)
  (or (getf context :reviewer-agent-id)
      (loop for member in members
            when (member (getf member :role) '(:reviewer :judge) :test #'eq)
              return (getf member :agent-id))))

(defmethod plan-coordination ((strategy <debate-review-coordination-strategy>)
                              task context)
  (let* ((tasks (%coordination-task-list task context))
         (members (%coordination-member-list context))
         (reviewer (%coordination-reviewer-id context members))
         (proposers
           (let ((explicit (getf context :proposer-agent-ids)))
             (if explicit
                 (mapcar #'coordination-member-data explicit)
                 (remove-if (lambda (member)
                              (or (member (getf member :role)
                                          '(:reviewer :judge) :test #'eq)
                                  (equal (getf member :agent-id) reviewer)))
                            members))))
         (proposer-members (if proposers proposers members))
         (assignments '()))
    (unless proposer-members
      (%coordination-invalid "Debate/review coordination requires proposer agents."))
    (dolist (normalized-task tasks)
      (let ((base-id (getf normalized-task :id)))
        (loop for member in proposer-members
              for index from 1
              do (let* ((agent-id (getf member :agent-id))
                        (proposal-task
                          (%coordination-plist-put
                           (%coordination-plist-put
                            normalized-task :role :proposer)
                           :phase :proposal)))
                   (setf assignments
                         (append
                          assignments
                          (list (list :assignment-id
                                      (format nil "debate-~A-proposal-~D-~A"
                                              base-id index agent-id)
                                      :task-id
                                      (format nil "~A:proposal:~D:~A"
                                              base-id index agent-id)
                                      :result-task-id base-id
                                      :agent-id agent-id
                                      :role :proposer
                                      :phase :proposal
                                      :priority (if (realp (getf normalized-task :priority))
                                                    (getf normalized-task :priority)
                                                    0)
                                      :depends-on (getf normalized-task :blocked-by)
                                      :parent-agent-id reviewer
                                      :task proposal-task))))))
        (when reviewer
          (let ((review-task
                  (%coordination-plist-put
                   (%coordination-plist-put normalized-task :role :reviewer)
                   :phase :review)))
            (setf assignments
                  (append
                   assignments
                   (list (list :assignment-id (format nil "debate-~A-review" base-id)
                               :task-id (format nil "~A:review" base-id)
                               :result-task-id base-id
                               :agent-id reviewer
                               :role :reviewer
                               :phase :review
                               :priority 0
                               :depends-on nil
                               :parent-agent-id nil
                               :task review-task))))))))
    (%coordination-plan strategy :debate-review assignments
                        :extra (list :reviewer-id reviewer
                                     :proposer-agent-ids
                                     (mapcar (lambda (member) (getf member :agent-id))
                                             proposer-members)))))

(defmethod dispatch-coordination ((strategy <debate-review-coordination-strategy>)
                                  plan context)
  (let* ((policy (coordination-strategy-policy strategy))
         (parallel-proposals
           (if (%plist-has-key-p context :parallel-proposals)
               (getf context :parallel-proposals)
               (getf policy :parallel-proposals t)))
         (assignments (copy-list (getf plan :assignments)))
         (proposals (remove-if-not (lambda (assignment)
                                     (eq (getf assignment :phase) :proposal))
                                   assignments))
         (reviews (remove-if-not (lambda (assignment)
                                   (eq (getf assignment :phase) :review))
                                 assignments))
         (results '()))
    (let ((proposal-results
            (if (and parallel-proposals
                     (platform-threading-supported-p)
                     (> (length proposals) 1))
                (let* ((max-concurrency
                         (%coordination-max-concurrency strategy context 2))
                       (chunks
                         (loop for remaining = proposals then (nthcdr max-concurrency remaining)
                               while remaining
                               collect (subseq remaining 0
                                               (min max-concurrency (length remaining)))))
                       (collected '()))
                  (dolist (chunk chunks)
                    (let* ((prior (reverse collected))
                           (threads
                             (mapcar
                              (lambda (assignment)
                                (let ((assignment assignment))
                                  (spawn-thread
                                   (lambda ()
                                     (handler-case
                                         (%coordination-run-assignment
                                          assignment context prior)
                                       (error (condition)
                                         (%coordination-failed-result
                                          assignment condition))))
                                   :name "debate-proposer")))
                              chunk)))
                      (setf collected (append collected (mapcar #'join-thread threads)))))
                  collected)
                (mapcar (lambda (assignment)
                          (%coordination-run-assignment
                           assignment context (reverse results)))
                        proposals))))
      (setf results (append results proposal-results))
      (dolist (review reviews)
        (let* ((base-task-id (getf review :result-task-id))
               (proposal-results-for-task
                 (remove-if-not (lambda (result)
                                  (equal (agent-result-task-id result) base-task-id))
                                proposal-results))
               (review-context
                 (%coordination-context-put
                  (%coordination-context-put context
                                             :proposals proposal-results-for-task)
                  :proposal-results proposal-results-for-task))
               (result (%coordination-run-assignment review review-context
                                                     (reverse results))))
          (setf results (append results (list result))))))
    (%coordination-plan-with-results plan results :skipped nil)))

(defun %aggregate-status-from-review (selected-entries results)
  (cond
    ((null selected-entries) :failed)
    ((every (lambda (entry) (member (getf entry :source) '(:reviewer :proposals)))
            selected-entries)
     (if (some (lambda (result) (not (agent-result-completed-p result))) results)
         :partial
         :completed))
    (t :partial)))

(defmethod aggregate-coordination-results ((strategy <debate-review-coordination-strategy>)
                                          results context)
  (let* ((plan (getf context :coordination-plan))
         (reviewer-id (and (%plist-p plan) (getf plan :reviewer-id)))
         (base-ids
           (let ((seen '()) (ids '()))
             (dolist (result results)
               (let ((task-id (or (getf (agent-result-metadata result)
                                        :coordination-task-id)
                                  (agent-result-task-id result))))
                 (unless (member task-id seen :test #'equal)
                   (setf seen (append seen (list task-id)))
                   (setf ids (append ids (list task-id))))))
             ids))
         (selected-entries '())
         (unresolved nil))
    (dolist (base-id base-ids)
      (let* ((task-results
               (remove-if-not
                (lambda (result)
                  (equal (or (getf (agent-result-metadata result)
                                   :coordination-task-id)
                             (agent-result-task-id result))
                         base-id))
                results))
             (review-result
               (find-if (lambda (result)
                          (and (eq (getf (agent-result-metadata result)
                                         :coordination-phase)
                                   :review)
                               (or (null reviewer-id)
                                   (equal (agent-result-agent-id result) reviewer-id))))
                        task-results))
             (proposal-results
               (remove-if (lambda (result)
                            (eq (getf (agent-result-metadata result)
                                      :coordination-phase)
                                :review))
                          task-results)))
        (cond
          ((and review-result (agent-result-completed-p review-result))
           (setf selected-entries
                 (append selected-entries
                         (list (list :task-id base-id
                                     :result-id (agent-result-id review-result)
                                     :agent-id (agent-result-agent-id review-result)
                                     :output (agent-result-output review-result)
                                     :source :reviewer)))))
          (review-result
           (setf unresolved t))
          (proposal-results
           (let ((conflict-resolution
                   (resolve-result-conflicts
                    proposal-results
                    :policy (or (getf context :conflict-policy)
                                (getf (coordination-strategy-policy strategy)
                                      :conflict-policy)
                                :consensus)
                    :context context)))
             (if (eq (getf conflict-resolution :status) :resolved)
                 (let ((selected (first (getf conflict-resolution :selected-results))))
                   (when selected
                     (setf selected-entries
                           (append selected-entries
                                   (list (list :task-id base-id
                                               :result-id (agent-result-id selected)
                                               :agent-id (agent-result-agent-id selected)
                                               :output (agent-result-output selected)
                                               :source :proposals))))))
                 (setf unresolved t))))
          (t (setf unresolved t)))))
    (if unresolved
        (make-agent-result
         :task-id (if (= (length base-ids) 1) (first base-ids) :aggregate)
         :agent-id :coordinator
         :status :conflict
         :output nil
         :provenance (list :aggregation :debate-review
                           :source-result-ids (mapcar #'agent-result-id results))
         :metadata (list :reviewer-id reviewer-id
                         :source-result-ids (mapcar #'agent-result-id results)
                         :unresolved-p t))
        (make-agent-result
         :task-id (if (= (length base-ids) 1) (first base-ids) :aggregate)
         :agent-id :coordinator
         :status (%aggregate-status-from-review selected-entries results)
         :output (if (= (length selected-entries) 1)
                     (getf (first selected-entries) :output)
                     (mapcar (lambda (entry) (getf entry :output)) selected-entries))
         :artifacts (%union-artifacts (%completed-agent-results results))
         :provenance (list :aggregation :debate-review
                           :reviewer-id reviewer-id
                           :source-result-ids (mapcar #'agent-result-id results))
         :metadata (list :reviewer-id reviewer-id
                         :task-outputs selected-entries
                         :source-result-ids (mapcar #'agent-result-id results))))))



;;; Blackboard strategy

(defun %coordination-blackboard (strategy context plan)
  (or (getf context :blackboard)
      (getf plan :blackboard)
      (%blackboard-strategy-blackboard strategy)
      (create-shared-context
       (or (getf context :group-id) (format nil "group-~A" (gensym "G-"))))))

(defmethod plan-coordination ((strategy <blackboard-coordination-strategy>) task context)
  (let* ((assignments (%coordination-build-assignments
                       strategy task context :phase :execute
                       :assignment-prefix "blackboard"))
         (board (or (getf context :blackboard)
                    (%blackboard-strategy-blackboard strategy)
                    (create-shared-context
                     (or (getf context :group-id)
                         (format nil "group-~A" (gensym "G-")))))))
    (%coordination-plan strategy :blackboard assignments
                        :extra (list :blackboard board
                                     :blackboard-id (blackboard-id board)
                                     :blackboard-artifact-ids nil))))

(defmethod dispatch-coordination ((strategy <blackboard-coordination-strategy>)
                                  plan context)
  (let* ((board (%coordination-blackboard strategy context plan))
         (results '())
         (artifact-ids '())
         (remaining (copy-list (getf plan :assignments))))
    (loop while remaining
          do (let* ((assignment (pop remaining))
                    (input-artifact
                      (publish-task-artifact
                       board
                       (getf assignment :task-id)
                       (list :assignment-id (getf assignment :assignment-id)
                             :task (getf assignment :task))
                       :owner "coordinator"))
                    (execution-context
                      (%coordination-context-put
                       (%coordination-context-put
                        (%coordination-context-put context
                                                   :blackboard board)
                        :blackboard-snapshot (blackboard-snapshot board))
                       :assignment assignment))
                    (result (%coordination-run-assignment
                             assignment execution-context (reverse results))))
               (setf artifact-ids
                     (append artifact-ids
                             (list (shared-artifact-id input-artifact))))
               (let ((output-artifact
                       (publish-task-artifact
                        board
                        (getf assignment :task-id)
                        (list :result-id (agent-result-id result)
                              :status (agent-result-status result)
                              :output (agent-result-output result)
                              :artifacts (agent-result-artifacts result))
                        :owner (getf assignment :agent-id)
                        :provenance (list :source-agent (getf assignment :agent-id)
                                          :assignment-id
                                          (getf assignment :assignment-id)
                                          :trust-level :untrusted)
                        :trust-level :untrusted)))
                 (setf artifact-ids
                       (append artifact-ids
                               (list (shared-artifact-id output-artifact)))))
               (setf results (append results (list result)))))
    (%coordination-set-plan-key
     (%coordination-set-plan-key
      (%coordination-plan-with-results plan results :skipped nil)
      :blackboard board)
     :blackboard-artifact-ids artifact-ids)))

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

(defmethod plan-coordination ((strategy <dynamic-coordination-strategy>) task context)
  (let ((assignments (%coordination-build-assignments
                      strategy task context :phase :execute
                      :assignment-prefix "dynamic")))
    (%coordination-plan strategy :dynamic assignments
                        :extra (list :audit nil
                                     :dynamic-agents
                                     (mapcar (lambda (member) (getf member :agent-id))
                                             (%coordination-member-list context))))))

(defmethod dispatch-coordination ((strategy <dynamic-coordination-strategy>) plan context)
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
  (check-type strategy <coordination-strategy>)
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
                     ((typep aggregated '<agent-result>)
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