(in-package #:ailh-orchestration)

;;; Blackboard coordination strategy

;;; Blackboard strategy

(defun %coordination-blackboard (strategy context plan)
  (or (getf context :blackboard)
      (getf plan :blackboard)
      (%blackboard-strategy-blackboard strategy)
      (create-shared-context
       (or (getf context :group-id) (format nil "group-~A" (gensym "G-"))))))

(defmethod plan-coordination ((strategy blackboard-coordination-strategy) task context)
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

(defmethod dispatch-coordination ((strategy blackboard-coordination-strategy)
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
