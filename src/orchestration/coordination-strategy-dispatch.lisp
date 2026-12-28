(in-package #:ailh-orchestration)

;;; Coordination planning, dispatch, and default lifecycle methods

(defun %coordination-build-assignments (strategy task context
                                        &key members members-supplied-p
                                             (phase :execute)
                                             (assignment-prefix "coord"))
  (let* ((tasks (%coordination-task-list task context))
         (effective-members (if members-supplied-p
                                members
                                (%coordination-member-list context)))
         (base-feedback (%selection-context-feedback context))
         (planning-context
           (if base-feedback
               (%coordination-context-put context :budget-feedback
                                          (%selection-clone-feedback base-feedback))
               context))
         (assignments '()))
    (loop for normalized-task in tasks
          for index from 1
          do (let ((task-id (getf normalized-task :id)))
               (multiple-value-bind (agent-id security-decision)
                   (%coordination-select-agent
                    strategy normalized-task effective-members planning-context)
                 (when base-feedback
                   (coordination-budget-feedback-record-usage
                    (%selection-context-feedback planning-context)
                    agent-id (list :turns 1) :load-delta 1))
                 (let ((assignment
                         (append
                        (list :assignment-id
                              (format nil "~A-~D-~A" assignment-prefix index task-id)
                              :task-id task-id
                              :result-task-id task-id
                              :agent-id agent-id
                              :role (or (getf normalized-task :role) :worker)
                              :phase (or (getf normalized-task :phase) phase)
                              :priority (let ((priority (getf normalized-task :priority)))
                                          (if (realp priority) priority 0))
                              :required-dependencies (getf normalized-task :blocked-by)
                              :parent-agent-id nil
                              :task normalized-task)
                          (when security-decision
                            (list :security-decision
                                  (policy-decision-data security-decision))))))
                   (setf assignments (append assignments (list assignment)))))))
    assignments))

(defun %coordination-plan (strategy kind assignments &key extra)
  (let ((policy (coordination-strategy-policy strategy)))
    (append
     (list :kind kind
           :strategy-name (coordination-strategy-name strategy)
           :assignments assignments
           :order (mapcar (lambda (assignment) (getf assignment :task-id))
                          assignments)
           :task-ids (mapcar (lambda (assignment) (getf assignment :result-task-id))
                             assignments)
           :policy policy
           :status :planned
           :dispatched-p nil
           :results nil
           :audit nil
           :skipped-assignment-ids nil
           :metadata nil)
     extra)))

(defun %coordination-failed-result (assignment condition &key budget-exceeded-p)
  (let ((task-id (getf assignment :result-task-id))
        (agent-id (getf assignment :agent-id)))
    (make-agent-result
     :task-id task-id
     :agent-id agent-id
     :status :failed
     :output nil
     :provenance (list :source :coordination-executor
                       :assignment-id (getf assignment :assignment-id))
     :metadata (append
                (list :coordination-assignment-id (getf assignment :assignment-id)
                      :coordination-task-id task-id
                      :coordination-phase (getf assignment :phase)
                      :coordination-role (getf assignment :role)
                      :error-type (if budget-exceeded-p
                                      :orchestration-budget-exceeded
                                      (type-of condition))
                      :error-message (princ-to-string condition))
                (when budget-exceeded-p
                  (list :budget-exceeded-p t
                        :coordination-budget-exceeded t
                        :orchestration-budget-exceeded t))))))

(defun %coordination-result-plist-p (value)
  (and (%plist-p value)
       (or (%plist-has-key-p value :output)
           (and (%plist-has-key-p value :status)
                (member (getf value :status)
                        '(:completed :success :failed :cancelled :rejected
                          :conflict :partial :ok)
                        :test #'eq)))))

(defun %coordination-copy-result-with-tags (result assignment)
  (let* ((tags (list :coordination-assignment-id (getf assignment :assignment-id)
                     :coordination-task-id (getf assignment :result-task-id)
                     :coordination-phase (getf assignment :phase)
                     :coordination-role (getf assignment :role)))
         (metadata (getf result :metadata)))
    (make-agent-result
     :id (getf result :id)
     :task-id (getf result :task-id)
     :agent-id (getf result :agent-id)
     :run-id (getf result :run-id)
     :status (getf result :status)
     :output (getf result :output)
     :output-schema (getf result :output-schema)
     :artifacts (getf result :artifacts)
     :provenance (getf result :provenance)
     :confidence (getf result :confidence)
     :created-at (getf result :created-at)
     :metadata (append tags (copy-list metadata)))))

(defun %coordination-agent-result-from-value (assignment result-task-id agent-id value)
  (let* ((tags (list :coordination-assignment-id (getf assignment :assignment-id)
                     :coordination-task-id result-task-id
                     :coordination-phase (getf assignment :phase)
                     :coordination-role (getf assignment :role)))
         (result
           (cond
             ((typep value 'agent-result)
              (validate-agent-result value
                                     :expected-task-id result-task-id
                                     :expected-agent-id agent-id)
              (%coordination-copy-result-with-tags
               (agent-result-to-plist value)
               assignment))
             ((%coordination-result-plist-p value)
              (make-agent-result
               :id (getf value :id nil)
               :task-id result-task-id
               :agent-id agent-id
               :run-id (getf value :run-id nil)
               :status (getf value :status :completed)
               :output (getf value :output nil)
               :output-schema (getf value :output-schema nil)
               :artifacts (getf value :artifacts nil)
               :provenance (getf value :provenance nil)
               :confidence (getf value :confidence nil)
               :created-at (getf value :created-at nil)
               :metadata (append tags (copy-list (getf value :metadata nil)))))
             (t
              (make-agent-result
               :task-id result-task-id
               :agent-id agent-id
               :status :completed
               :output value
               :provenance (list :source :coordination-executor
                                 :assignment-id (getf assignment :assignment-id))
               :metadata tags)))))
    result))

(defun %coordination-executor (context)
  (let ((executor (or (getf context :agent-executor)
                      (getf context :executor)))
        (run-manager (getf context :run-manager)))
    (cond
      (executor
       (or (%normalize-callable
            executor "Coordination agent executor"
            (lambda (reason) (%coordination-invalid reason)))
           (%coordination-invalid
            "Coordination requires :AGENT-EXECUTOR or :EXECUTOR in context.")))
      (run-manager
       (unless (typep run-manager 'ailh-agent-runtime:run-manager)
         (%coordination-invalid
          (format nil "Coordination :RUN-MANAGER must be an AILH-AGENT-RUNTIME:RUN-MANAGER, got ~S."
                  run-manager)))
       (make-run-manager-agent-executor
        run-manager
        :registry (getf context :agent-registry)
        :context (getf context :kernel-context)))
      (t
       (%coordination-invalid
        "Coordination requires :AGENT-EXECUTOR, :EXECUTOR, or :RUN-MANAGER in context.")))))

(defun %coordination-run-assignment (assignment context previous-results)
  (let* ((executor (%coordination-executor context))
         (task (getf assignment :task))
         (agent-id (getf assignment :agent-id))
         (result-task-id (or (getf assignment :result-task-id)
                             (getf assignment :task-id)))
         (budget (%selection-root-budget context))
         (execution-context
           (%coordination-context-put
            (%coordination-context-put
             (%coordination-context-put context
                                        :previous-results previous-results)
             :assignment assignment)
            :coordination-task-id result-task-id)))
    (when budget
      (handler-case
          (progn
            (%selection-assert-budget-available context)
            (charge-budget budget :turns :amount 1))
        (orchestration-budget-exceeded (condition)
          (return-from %coordination-run-assignment
            (%coordination-failed-result
             assignment condition :budget-exceeded-p t)))))
    (multiple-value-bind (value failure)
        (handler-case
            (values (funcall executor agent-id task execution-context) nil)
          (error (condition)
            (values nil condition)))
      (let* ((result
               (if failure
                   (%coordination-failed-result assignment failure)
                   (%coordination-agent-result-from-value
                    assignment result-task-id agent-id value)))
             (usage (coordination-result-usage result)))
        (%selection-record-result-feedback context agent-id result)
        (when budget
          (handler-case
              (%selection-charge-result-usage budget usage :turn-already-charged 1)
            (orchestration-budget-exceeded (condition)
              (return-from %coordination-run-assignment
                (%coordination-failed-result
                 assignment condition :budget-exceeded-p t)))))
        result))))

(defun %coordination-status (results)
  (let ((completed (count-if #'agent-result-completed-p results))
        (total (length results)))
    (cond
      ((zerop total) :failed)
      ((= completed total) :completed)
      ((zerop completed) :failed)
      (t :partial))))

(defun %coordination-set-plan-key (plan key value)
  (let ((copy (copy-list plan)))
    (let ((tail (loop for candidate on copy by #'cddr
                      when (eq (car candidate) key)
                        return candidate)))
      (if tail
          (progn (setf (cadr tail) value) copy)
          (append copy (list key value))))))

(defun %coordination-plan-with-results (plan results &key skipped)
  (let* ((budget-exceeded
           (some #'coordination-result-budget-exceeded-p results))
         (updated (%coordination-set-plan-key (copy-list plan) :results results))
         (updated (%coordination-set-plan-key updated :dispatched-p t))
         (updated (%coordination-set-plan-key updated :budget-exceeded-p budget-exceeded))
         (updated (%coordination-set-plan-key
                   updated :status
                   (if budget-exceeded
                       :budget-exceeded
                       (%coordination-status results)))))
    (%coordination-set-plan-key updated :skipped-assignment-ids skipped)))

(defun %coordination-stop-on-error-p (strategy context default)
  (let* ((policy (coordination-strategy-policy strategy))
         (value (if (%plist-has-key-p context :stop-on-error)
                    (getf context :stop-on-error)
                    (getf policy :stop-on-error default))))
    (and value t)))

(defun %coordination-dispatch-sequential-plan (plan context &key (stop-on-error nil))
  (let ((results '())
        (skipped '())
        (remaining (copy-list (getf plan :assignments)))
        (stopped nil))
    (loop while remaining
          do (let ((assignment (pop remaining)))
               (if stopped
                   (setf skipped (append skipped
                                         (list (getf assignment :assignment-id))))
                   (let ((result (%coordination-run-assignment
                                  assignment context (reverse results))))
                     (setf results (append results (list result)))
                     (when (or (and stop-on-error
                                    (not (agent-result-completed-p result)))
                               (coordination-result-budget-exceeded-p result))
                       (setf stopped t))))))
    (%coordination-plan-with-results plan results :skipped skipped)))

(defun %coordination-dispatch-parallel-plan (plan context max-concurrency)
  (unless (and (integerp max-concurrency) (plusp max-concurrency))
    (%coordination-invalid
     (format nil "Parallel max-concurrency must be a positive integer, got ~S."
             max-concurrency)))
  (let ((assignments (copy-list (getf plan :assignments)))
        (results '())
        (skipped '()))
    (if (and (platform-threading-supported-p)
             (> max-concurrency 1)
             (> (length assignments) 1))
        (loop while assignments
              for chunk-size = (min max-concurrency (length assignments))
              for chunk = (subseq assignments 0 chunk-size)
              do (setf assignments (nthcdr chunk-size assignments))
                 (let* ((prior (reverse results))
                        (callables
                          (mapcar
                           (lambda (assignment)
                             (let ((assignment assignment))
                               (lambda ()
                                 (handler-case
                                     (%coordination-run-assignment assignment
                                                                    context prior)
                                   (error (condition)
                                     (%coordination-failed-result assignment condition))))))
                           chunk))
                        (chunk-results
                          (call-with-orchestration-fibers
                           callables
                           :context context
                           :name "coordination-worker")))
                   (setf results (append results chunk-results))
                   (when (some #'coordination-result-budget-exceeded-p
                               chunk-results)
                     (setf skipped
                           (append skipped
                                   (mapcar (lambda (assignment)
                                             (getf assignment :assignment-id))
                                           assignments)))
                     (setf assignments nil))))
        (loop while assignments
              do (let ((assignment (pop assignments)))
                   (let ((result
                           (handler-case
                               (%coordination-run-assignment
                                assignment context (reverse results))
                             (error (condition)
                               (%coordination-failed-result
                                assignment condition)))))
                     (setf results (append results (list result)))
                     (when (coordination-result-budget-exceeded-p result)
                       (setf skipped
                             (append skipped
                                     (mapcar (lambda (remaining)
                                               (getf remaining :assignment-id))
                                             assignments)))
                       (setf assignments nil))))))
    (%coordination-plan-with-results plan results :skipped skipped)))

(defun %coordination-max-concurrency (strategy context default)
  (let* ((policy (coordination-strategy-policy strategy))
         (value (or (getf context :max-concurrency)
                    (getf policy :max-concurrency)
                    default)))
    (unless (and (integerp value) (plusp value))
      (%coordination-invalid
       (format nil "Max concurrency must be a positive integer, got ~S." value)))
    value))

(defmethod initialize-coordination ((strategy coordination-strategy) context)
  (check-type strategy coordination-strategy)
  (cond
    ((null context)
     (list :strategy-policy (coordination-strategy-policy strategy)
           :coordination-strategy strategy))
    ((%plist-p context)
     (%coordination-context-put
      (%coordination-context-put context
                                 :strategy-policy
                                 (coordination-strategy-policy strategy))
      :coordination-strategy strategy))
    (t (%coordination-invalid
        (format nil "Coordination context must be NIL or a plist, got ~S." context)))))

(defmethod collect-coordination-results ((strategy coordination-strategy) plan context)
  (check-type strategy coordination-strategy)
  (cond
    ((and (%plist-p plan) (%plist-has-key-p plan :results))
     (copy-list (getf plan :results)))
    ((and (%plist-p plan) (%plist-has-key-p plan :plan))
     (collect-coordination-results strategy (getf plan :plan) context))
    ((getf context :results) (copy-list (getf context :results)))
    (t nil)))

(defmethod aggregate-coordination-results ((strategy coordination-strategy)
                                          results context)
  (check-type strategy coordination-strategy)
  (let* ((plan (getf context :coordination-plan))
         (override (and (%plist-p plan) (getf plan :aggregation-override)))
         (policy (coordination-strategy-policy strategy))
         (aggregator (or (getf context :aggregator)
                         (and (%plist-p override) (getf override :aggregator))
                         (getf policy :aggregator)
                         :concatenate))
         (conflict-policy (or (getf context :conflict-policy)
                              (and (%plist-p override) (getf override :conflict-policy))
                              (getf policy :conflict-policy)))
         (effective-context
           (if conflict-policy
               (%coordination-context-put context :conflict-policy conflict-policy)
               context)))
    (aggregate-results aggregator results effective-context)))

(defmethod finalize-coordination ((strategy coordination-strategy) context)
  (declare (ignore context))
  (check-type strategy coordination-strategy)
  (list :name (coordination-strategy-name strategy)
        :kind (coordination-strategy-kind strategy)
        :policy (coordination-strategy-policy strategy)
        :status :finalized))
