(in-package #:ailh-orchestration)

;;; Debate / review coordination strategy

;;; Debate / review strategy

(defun %coordination-reviewer-id (context members)
  (or (getf context :reviewer-agent-id)
      (loop for member in members
            when (member (getf member :role) '(:reviewer :judge) :test #'eq)
              return (getf member :agent-id))))

(defmethod plan-coordination ((strategy debate-review-coordination-strategy)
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
                                      :required-dependencies (getf normalized-task :blocked-by)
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
                               :required-dependencies nil
                               :parent-agent-id nil
                               :task review-task))))))))
    (%coordination-plan strategy :debate-review assignments
                        :extra (list :reviewer-id reviewer
                                     :proposer-agent-ids
                                     (mapcar (lambda (member) (getf member :agent-id))
                                             proposer-members)))))

(defmethod dispatch-coordination ((strategy debate-review-coordination-strategy)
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
                           (callables
                             (mapcar
                              (lambda (assignment)
                                (let ((assignment assignment))
                                  (lambda ()
                                    (handler-case
                                        (%coordination-run-assignment
                                         assignment context prior)
                                      (error (condition)
                                        (%coordination-failed-result
                                         assignment condition))))))
                              chunk)))
                      (setf collected
                            (append collected
                                    (call-with-orchestration-fibers
                                     callables
                                     :context context
                                     :name "debate-proposer")))))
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

(defmethod aggregate-coordination-results ((strategy debate-review-coordination-strategy)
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
