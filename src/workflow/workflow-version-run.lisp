(in-package #:ailh-workflow)

(defun %wv-apply-result-map (results-map result)
  (setf (gethash (getf result :activity-id) results-map) result)
  results-map)

(defun %wv-activity-result-event (result)
  (list :action :activity-finished
        :run-id nil
        :activity-id (getf result :activity-id)
        :index (getf result :index)
        :kind (getf result :kind)
        :status (getf result :status)
        :attempts (getf result :attempts 1)
        :prompt (getf result :prompt)
        :output (%wv-safe-event-value (getf result :output))
        :structured-output (let ((structured (getf result :structured-output)))
                             (and structured
                                  (%wv-safe-event-value structured)))
        :condition-text (getf result :condition-text)))

(defun %wv-add-result (results-map workflow-version event-log run-id result
                                    &key missing-run-id)
  (declare (ignore workflow-version missing-run-id))
  (%wv-apply-result-map results-map result)
  (%wv-append event-log
              (let ((data (%wv-activity-result-event result)))
                (setf (getf data :run-id) run-id)
                data))
  result)

(defun %wv-compensate (workflow-version results-map completion-order event-log
                                        run-id input now stop-reason condition-text)
  (let ((compensations '()))
    (dolist (activity-id (reverse completion-order))
      (let* ((activity (workflow-version-activity workflow-version activity-id))
             (compensation (and activity
                                (workflow-activity-compensation activity)))
             (result (gethash activity-id results-map)))
        (when compensation
          (%wv-append event-log
                      (list :action :compensation-started
                            :run-id run-id
                            :activity-id activity-id))
          (let ((status :completed)
                (output nil)
                (error-text nil))
            (handler-case
                (setf output
                      (funcall compensation
                               (list :workflow-id (workflow-version-id workflow-version)
                                     :version (workflow-version-version workflow-version)
                                     :run-id run-id
                                     :activity-id activity-id
                                     :input input
                                     :output (and result (getf result :output))
                                     :stop-reason stop-reason
                                     :reason condition-text
                                     :now now)))
              (error (condition)
                (setf status :failed
                      error-text (princ-to-string condition))))
            (%wv-append event-log
                        (list :action :compensation-finished
                              :run-id run-id
                              :activity-id activity-id
                              :status status
                              :output (%wv-safe-event-value output)
                              :condition-text error-text))
            (push (list :activity-id activity-id
                        :status status
                        :output output
                        :condition-text error-text)
                  compensations)))))
    (nreverse compensations)))

(defun %wv-activity-result-object (workflow-version result)
  (let ((activity-id (getf result :activity-id)))
    (make-instance 'workflow-activity-result
                   :activity (workflow-version-activity workflow-version activity-id)
                   :activity-id activity-id
                   :index (getf result :index 0)
                   :kind (getf result :kind :agent)
                   :status (getf result :status)
                   :attempts (getf result :attempts 0)
                   :prompt (getf result :prompt)
                   :output (getf result :output)
                   :structured-output (getf result :structured-output)
                   :condition (getf result :condition)
                   :condition-text (getf result :condition-text)
                   :agent-run-result (getf result :agent-run-result)
                   :waiting-kind (getf result :waiting-kind)
                   :waiting-for (getf result :waiting-for))))

(defun %wv-make-result (workflow-version run-id results-map stop-reason
                                           condition waiting-kind waiting-for
                                           resume-at compensation-results)
  (multiple-value-bind (outputs previous final-output structured)
      (%wv-outputs-context workflow-version results-map)
    (declare (ignore previous))
    (let ((results (mapcar (lambda (result)
                             (%wv-activity-result-object workflow-version result))
                           (%wv-results-list workflow-version results-map))))
      (make-instance 'workflow-version-run-result
                     :workflow-id (workflow-version-id workflow-version)
                     :version (workflow-version-version workflow-version)
                     :definition-hash (workflow-version-content-hash workflow-version)
                     :run-id run-id
                     :stop-reason stop-reason
                     :activity-results results
                     :final-output final-output
                     :outputs outputs
                     :structured-outputs structured
                     :condition condition
                     :waiting-kind waiting-kind
                     :waiting-for waiting-for
                     :resume-at resume-at
                     :compensation-results compensation-results))))

(defun %wv-finish-failure (workflow-version results-map completion-order event-log
                                            run-id input now stop-reason status
                                            condition-text condition)
  (let ((compensations
          (%wv-compensate workflow-version results-map completion-order event-log
                          run-id input now stop-reason condition-text)))
    (%wv-append event-log
                (list :action :run-finished
                      :run-id run-id
                      :workflow-id (workflow-version-id workflow-version)
                      :version (workflow-version-version workflow-version)
                      :definition-hash (workflow-version-content-hash workflow-version)
                      :status status
                      :stop-reason stop-reason
                      :final-output (nth-value 2 (%wv-outputs-context
                                                  workflow-version results-map))
                      :condition-text condition-text))
    (%wv-make-result workflow-version run-id results-map stop-reason
                     condition nil nil nil compensations)))

(defun %wv-next-run-id (workflow-version event-log)
  (if event-log
      (let* ((runs (project-workflow-version-runs event-log))
             (count (count (workflow-version-id workflow-version) runs
                           :key (lambda (state) (getf state :workflow-id))
                           :test #'eq)))
        (format nil "~A-v~A-run-~D"
                (workflow-version-id workflow-version)
                (workflow-version-version workflow-version)
                (1+ count)))
      (format nil "~A-v~A-run-1"
              (workflow-version-id workflow-version)
              (workflow-version-version workflow-version))))

(defun %wv-coerce-workflow-version (value)
  (cond
    ((typep value 'workflow-version) value)
    ((typep value 'workflow-definition)
     (compile-workflow-definition value))
    ((typep value 'execution-plan)
     (compile-plan (make-plan-compiler) value))
    (t
     (error 'invalid-workflow-execution
            :reason (format nil "Expected a WORKFLOW-VERSION, WORKFLOW-DEFINITION, or EXECUTION-PLAN, got ~S."
                            value)))))

(defun %wv-check-budget (budget &key now)
  (if (typep budget 'workflow-budget)
      (check-workflow-budget budget :now now)
      (check-budget budget :now now)))

(defun %wv-validate-common (workflow-version input event-log run-id
                                           cancellation-token approval-hook now)
  (check-type workflow-version workflow-version)
  (unless (stringp input)
    (error 'invalid-workflow-execution
           :reason (format nil "Workflow input must be a string, got ~S." input)))
  (when (and event-log
             (not (or (typep event-log 'session-log)
                      (typep event-log 'session-handle))))
    (error 'invalid-workflow-execution
           :reason (format nil "Workflow event log must be NIL, a SESSION-LOG, or a SESSION-HANDLE, got ~S."
                           event-log)))
  (when (and run-id (not (%orchestration-non-empty-string-p run-id)))
    (error 'invalid-workflow-execution
           :reason (format nil "Workflow run id must be NIL or a non-empty string, got ~S."
                           run-id)))
  (when (and cancellation-token (not (typep cancellation-token 'cancellation-token)))
    (error 'invalid-workflow-execution
           :reason (format nil "Cancellation token must be NIL or a CANCELLATION-TOKEN, got ~S."
                           cancellation-token)))
  (when (and now (not (realp now)))
    (error 'invalid-workflow-execution
           :reason (format nil "Workflow now must be NIL or a real, got ~S." now)))
  (%wv-normalize-hook approval-hook))

(defun %wv-validate-resume-state (workflow-version state)
  (unless (eq (getf state :workflow-id) (workflow-version-id workflow-version))
    (error 'workflow-version-mismatch
           :expected (getf state :workflow-id)
           :actual (workflow-version-id workflow-version)))
  (unless (equal (getf state :version) (workflow-version-version workflow-version))
    (error 'workflow-version-mismatch
           :expected (getf state :version)
           :actual (workflow-version-version workflow-version)))
  (unless (equal (getf state :definition-hash)
                 (workflow-version-content-hash workflow-version))
    (error 'workflow-version-mismatch
           :expected (getf state :definition-hash)
           :actual (workflow-version-content-hash workflow-version))))

(defun %wv-execute (workflow-version &key input agent-factory skill-registry
                                         event-log run-id cancellation-token
                                         approval-hook security-manager
                                         security-pipeline principal
                                         now budget resume-state
                                         activity-dispatcher workflow-registry
                                         task-service task-context)
  (let* ((approval (%wv-normalize-hook approval-hook))
         (effective-now (or now (platform-monotonic-seconds)))
         (activities (workflow-version-activities workflow-version))
         (results-map (make-hash-table :test #'equal))
         (completion-order '())
         (approval-decisions (if event-log
                                 (%wv-approval-decisions event-log run-id)
                                 '()))
         (signal-values (if event-log
                            (%wv-signal-values event-log run-id)
                            '()))
         (input (if resume-state (or (getf resume-state :input) input) input))
         (workflow-deadline
           (or (workflow-version-deadline workflow-version)
               (and (workflow-version-timeout workflow-version)
                    (+ effective-now (workflow-version-timeout workflow-version)))))
         (parallel-limit (if (workflow-version-parallel-p workflow-version)
                             (workflow-version-max-parallel workflow-version)
                             1)))
    (when resume-state
      (%wv-validate-resume-state workflow-version resume-state)
      (dolist (result (getf resume-state :activity-results))
        (when (member (getf result :status) '(:completed :skipped) :test #'eq)
          (setf (gethash (getf result :activity-id) results-map)
                (%copy-data result))
          (when (eq (getf result :status) :completed)
            (setf completion-order
                  (append completion-order (list (getf result :activity-id)))))))
      (%wv-append event-log
                  (list :action :run-resumed
                        :run-id run-id
                        :workflow-id (workflow-version-id workflow-version)
                        :version (workflow-version-version workflow-version)
                        :definition-hash (workflow-version-content-hash workflow-version))))
    (loop
      (when (%wv-cancelled-token-p cancellation-token)
        (let* ((condition (%workflow-cancelled-condition cancellation-token))
               (text (princ-to-string condition)))
          (return-from %wv-execute
            (%wv-finish-failure workflow-version results-map completion-order
                                event-log run-id input effective-now
                                :cancelled :cancelled text condition))))
      (let ((current-now (if now now (platform-monotonic-seconds))))
        (when (and workflow-deadline (>= current-now workflow-deadline))
          (let ((condition
                  (make-condition 'workflow-deadline-exceeded
                                  :workflow-id (workflow-version-id workflow-version)
                                  :deadline workflow-deadline
                                  :now current-now
                                  :reason "Workflow deadline exceeded.")))
            (return-from %wv-execute
              (%wv-finish-failure workflow-version results-map completion-order
                                  event-log run-id input current-now
                                  :timed-out :failed
                                  (princ-to-string condition) condition)))))
      (when budget
        (handler-case (%wv-check-budget budget :now effective-now)
          (orchestration-budget-exceeded (condition)
            (return-from %wv-execute
              (%wv-finish-failure workflow-version results-map completion-order
                                  event-log run-id input effective-now
                                  :budget-exceeded :failed
                                  (princ-to-string condition) condition)))))
      ;; Propagate skipped status through dependencies first.
      (let ((changed nil))
        (dolist (activity activities)
          (let ((id (workflow-activity-id activity)))
            (unless (gethash id results-map)
              (let ((deps (workflow-activity-depends-on activity)))
                (when (and (some (lambda (dependency)
                                   (let ((dep-result (gethash dependency results-map)))
                                     (and dep-result
                                          (eq (getf dep-result :status) :skipped))))
                                 deps)
                           (not (workflow-activity-run-after-skip-p activity)))
                  (let ((result
                          (list :activity-id id
                                :index (1+ (position activity activities
                                                     :test #'eq))
                                :kind (workflow-activity-kind activity)
                                :status :skipped
                                :attempts 0
                                :prompt nil
                                :output nil
                                :structured-output nil
                                :condition-text "Skipped because a dependency was skipped."
                                :waiting-kind nil
                                :waiting-for nil)))
                    (%wv-add-result results-map workflow-version event-log
                                    run-id result)
                    (setf changed t)))))))
        (unless changed
          ;; Evaluate branch conditions for ready activities.
          (let ((pending
                  (loop for activity in activities
                        unless (gethash (workflow-activity-id activity) results-map)
                          collect activity)))
            (when (null pending)
              (%wv-append event-log
                          (list :action :run-finished
                                :run-id run-id
                                :workflow-id (workflow-version-id workflow-version)
                                :version (workflow-version-version workflow-version)
                                :definition-hash
                                (workflow-version-content-hash workflow-version)
                                :status :completed
                                :stop-reason :completed
                                :final-output
                                (nth-value 2 (%wv-outputs-context
                                              workflow-version results-map))
                                :condition-text nil))
              (return-from %wv-execute
                (%wv-make-result workflow-version run-id results-map
                                 :completed nil nil nil nil nil)))
            (let* ((outputs-and-previous
                     (multiple-value-list
                      (%wv-outputs-context workflow-version results-map)))
                   (outputs (first outputs-and-previous))
                   (previous (second outputs-and-previous))
                   (ready
                     (loop for activity in activities
                           for index from 1
                           unless (gethash (workflow-activity-id activity) results-map)
                           when (every (lambda (dependency)
                                         (let ((dep-result (gethash dependency results-map)))
                                           (and dep-result
                                                (or (eq (getf dep-result :status) :completed)
                                                    (and (eq (getf dep-result :status) :skipped)
                                                         (workflow-activity-run-after-skip-p
                                                          activity))))))
                                       (workflow-activity-depends-on activity))
                             collect (cons index activity)))
                   (dispatch '()))
              (dolist (entry ready)
                (let* ((index (car entry))
                       (activity (cdr entry))
                       (id (workflow-activity-id activity))
                       (context
                         (%wv-activity-context
                          workflow-version activity index run-id input previous
                          outputs nil effective-now budget cancellation-token 1)))
                  (handler-case
                      (if (%wv-condition-accepts-p activity context)
                          (push (cons index activity) dispatch)
                          (let ((result
                                  (list :activity-id id
                                        :index index
                                        :kind (workflow-activity-kind activity)
                                        :status :skipped
                                        :attempts 0
                                        :prompt nil
                                        :output nil
                                        :structured-output nil
                                        :condition-text "Branch condition was false."
                                        :waiting-kind nil
                                        :waiting-for nil)))
                            (%wv-add-result results-map workflow-version event-log
                                            run-id result)))
                    (error (condition)
                      (let ((result
                              (list :activity-id id
                                    :index index
                                    :kind (workflow-activity-kind activity)
                                    :status :failed
                                    :attempts 0
                                    :prompt nil
                                    :output nil
                                    :structured-output nil
                                    :condition-text (princ-to-string condition)
                                    :waiting-kind nil
                                    :waiting-for nil)))
                        (%wv-add-result results-map workflow-version event-log
                                        run-id result)
                        (return-from %wv-execute
                          (%wv-finish-failure
                           workflow-version results-map completion-order
                           event-log run-id input effective-now
                           :failed :failed (princ-to-string condition) condition)))))))
              (setf dispatch (nreverse dispatch))
              (when (null dispatch)
                ;; Loop again: branch skips may have been appended.
                (setf changed t))
              (when dispatch
                (let* ((rendered '()))
                  (dolist (entry dispatch)
                    (let* ((index (car entry))
                           (activity (cdr entry))
                           (id (workflow-activity-id activity)))
                      (handler-case
                          (let ((prompt
                                  (%wv-render-activity-prompt
                                   activity workflow-version input previous outputs
                                   skill-registry)))
                            (push (list index activity prompt) rendered)
                            (%wv-append event-log
                                        (list :action :activity-started
                                              :run-id run-id
                                              :activity-id id
                                              :index index
                                              :kind (workflow-activity-kind activity)
                                              :prompt prompt)))
                        (error (condition)
                          (let ((result
                                  (list :activity-id id
                                        :index index
                                        :kind (workflow-activity-kind activity)
                                        :status :failed
                                        :attempts 0
                                        :prompt nil
                                        :output nil
                                        :structured-output nil
                                        :condition-text (princ-to-string condition)
                                        :waiting-kind nil
                                        :waiting-for nil)))
                            (%wv-add-result results-map workflow-version event-log
                                            run-id result)
                            (return-from %wv-execute
                              (%wv-finish-failure
                               workflow-version results-map completion-order
                               event-log run-id input effective-now
                               :failed :failed (princ-to-string condition)
                               condition)))))))
                  (setf rendered (nreverse rendered))
                  (let* ((callables
                           (mapcar
                            (lambda (entry)
                              (destructuring-bind (index activity prompt) entry
                                (lambda ()
                                  (%wv-run-activity
                                   workflow-version activity index run-id input
                                   previous outputs prompt skill-registry
                                   agent-factory approval security-manager
                                   principal approval-decisions
                                   signal-values effective-now budget
                                   cancellation-token security-pipeline
                                   :activity-dispatcher activity-dispatcher
                                   :workflow-registry workflow-registry
                                   :event-log event-log
                                   :task-service task-service
                                   :task-context task-context))))
                            rendered))
                         (outcomes
                           (if (and (> parallel-limit 1)
                                    (> (length callables) 1)
                                    (platform-threading-supported-p))
                               (%call-with-workflow-fibers callables)
                               (mapcar #'funcall callables))))
                    (dolist (outcome outcomes)
                      (dolist (event (getf outcome :events))
                        (%wv-append event-log event))
                      (let ((status (getf outcome :status)))
                        (cond
                          ((eq status :waiting)
                           (let ((result
                                   (list :activity-id (getf outcome :activity-id)
                                         :index (getf outcome :index)
                                         :kind (getf outcome :kind)
                                         :status :waiting
                                         :attempts (getf outcome :attempts)
                                         :prompt (getf outcome :prompt)
                                         :output nil
                                         :structured-output nil
                                         :condition (getf outcome :condition)
                                         :condition-text nil
                                         :waiting-kind (getf outcome :waiting-kind)
                                         :waiting-for (getf outcome :waiting-for)
                                         :resume-at (getf outcome :resume-at))))
                             (%wv-apply-result-map results-map result)
                             (%wv-append event-log
                                         (list :action :activity-waiting
                                               :run-id run-id
                                               :activity-id (getf outcome :activity-id)
                                               :index (getf outcome :index)
                                               :kind (getf outcome :kind)
                                               :attempts (getf outcome :attempts)
                                               :prompt (getf outcome :prompt)
                                               :waiting-kind (getf outcome :waiting-kind)
                                               :waiting-for (getf outcome :waiting-for)
                                               :resume-at (getf outcome :resume-at)))
                             (%wv-append event-log
                                         (list :action :run-waiting
                                               :run-id run-id
                                               :workflow-id (workflow-version-id workflow-version)
                                               :version (workflow-version-version workflow-version)
                                               :definition-hash
                                               (workflow-version-content-hash workflow-version)
                                               :status :waiting
                                               :stop-reason :waiting
                                               :waiting-kind (getf outcome :waiting-kind)
                                               :waiting-for (getf outcome :waiting-for)
                                               :resume-at (getf outcome :resume-at)
                                               :final-output previous))
                             (return-from %wv-execute
                               (%wv-make-result
                                workflow-version run-id results-map
                                :waiting nil
                                (getf outcome :waiting-kind)
                                (getf outcome :waiting-for)
                                (getf outcome :resume-at)
                                nil))))
                          ((eq status :budget-exceeded)
                           (let ((result
                                   (list :activity-id (getf outcome :activity-id)
                                         :index (getf outcome :index)
                                         :kind (getf outcome :kind)
                                         :status :failed
                                         :attempts (getf outcome :attempts)
                                         :prompt (getf outcome :prompt)
                                         :output nil
                                         :structured-output nil
                                         :condition (getf outcome :condition)
                                         :condition-text (getf outcome :condition-text)
                                         :waiting-kind nil
                                         :waiting-for nil)))
                             (%wv-add-result results-map workflow-version event-log
                                             run-id result)
                             (return-from %wv-execute
                               (%wv-finish-failure
                                workflow-version results-map completion-order
                                event-log run-id input effective-now
                                :budget-exceeded :failed
                                (or (getf outcome :condition-text)
                                    "Orchestration budget exceeded.")
                                (getf outcome :condition)))))
                          ((eq status :approval-denied)
                           (let ((result
                                   (list :activity-id (getf outcome :activity-id)
                                         :index (getf outcome :index)
                                         :kind (getf outcome :kind)
                                         :status :denied
                                         :attempts (getf outcome :attempts)
                                         :prompt (getf outcome :prompt)
                                         :output nil
                                         :structured-output nil
                                         :condition (getf outcome :condition)
                                         :condition-text (getf outcome :condition-text)
                                         :waiting-kind nil
                                         :waiting-for nil)))
                             (%wv-add-result results-map workflow-version event-log
                                             run-id result)
                             (return-from %wv-execute
                               (%wv-finish-failure
                                workflow-version results-map completion-order
                                event-log run-id input effective-now
                                :approval-denied :approval-denied
                                (or (getf outcome :condition-text)
                                    "Approval denied.")
                                (getf outcome :condition)))))
                          ((eq status :cancelled)
                           (let ((result
                                   (list :activity-id (getf outcome :activity-id)
                                         :index (getf outcome :index)
                                         :kind (getf outcome :kind)
                                         :status :cancelled
                                         :attempts (getf outcome :attempts)
                                         :prompt (getf outcome :prompt)
                                         :output nil
                                         :structured-output nil
                                         :condition (getf outcome :condition)
                                         :condition-text (getf outcome :condition-text)
                                         :waiting-kind nil
                                         :waiting-for nil)))
                             (%wv-add-result results-map workflow-version event-log
                                             run-id result)
                             (return-from %wv-execute
                               (%wv-finish-failure
                                workflow-version results-map completion-order
                                event-log run-id input effective-now
                                :cancelled :cancelled
                                (or (getf outcome :condition-text)
                                    "Workflow cancelled.")
                                (getf outcome :condition)))))
                          ((eq status :completed)
                           (let ((result
                                   (list :activity-id (getf outcome :activity-id)
                                         :index (getf outcome :index)
                                         :kind (getf outcome :kind)
                                         :status :completed
                                         :attempts (getf outcome :attempts)
                                         :prompt (getf outcome :prompt)
                                         :output (getf outcome :output)
                                         :structured-output
                                         (getf outcome :structured-output)
                                         :condition nil
                                         :condition-text nil
                                         :agent-run-result
                                         (getf outcome :agent-run-result)
                                         :waiting-kind nil
                                         :waiting-for nil)))
                             (%wv-add-result results-map workflow-version event-log
                                             run-id result)
                             (setf completion-order
                                   (append completion-order
                                           (list (getf outcome :activity-id))))))
                          ((eq status :indeterminate)
                           (let* ((condition
                                    (or (getf outcome :condition)
                                        (make-condition
                                         'workflow-activity-indeterminate
                                         :workflow-id (workflow-version-id workflow-version)
                                         :activity-id (getf outcome :activity-id)
                                         :reason (or (getf outcome :condition-text)
                                                     "Activity outcome is indeterminate."))))
                                  (result
                                    (list :activity-id (getf outcome :activity-id)
                                          :index (getf outcome :index)
                                          :kind (getf outcome :kind)
                                          :status :indeterminate
                                          :attempts (getf outcome :attempts)
                                          :prompt (getf outcome :prompt)
                                          :output nil
                                          :structured-output nil
                                          :condition condition
                                          :condition-text (or (getf outcome :condition-text)
                                                              (princ-to-string condition))
                                          :waiting-kind nil
                                          :waiting-for nil)))
                             (%wv-add-result results-map workflow-version event-log
                                             run-id result)
                             (return-from %wv-execute
                               (%wv-finish-failure
                                workflow-version results-map completion-order
                                event-log run-id input effective-now
                                :indeterminate :failed
                                (getf result :condition-text) condition))))
                          ((eq status :denied)
                           (let* ((condition
                                    (or (getf outcome :condition)
                                        (make-condition
                                         'workflow-security-denied
                                         :workflow-id (workflow-version-id workflow-version)
                                         :step-id (getf outcome :activity-id)
                                         :reason (or (getf outcome :condition-text)
                                                     "Workflow activity denied."))))
                                  (result
                                    (list :activity-id (getf outcome :activity-id)
                                          :index (getf outcome :index)
                                          :kind (getf outcome :kind)
                                          :status :denied
                                          :attempts (getf outcome :attempts)
                                          :prompt (getf outcome :prompt)
                                          :output nil
                                          :structured-output nil
                                          :condition condition
                                          :condition-text (or (getf outcome :condition-text)
                                                              (princ-to-string condition))
                                          :waiting-kind nil
                                          :waiting-for nil)))
                             (%wv-add-result results-map workflow-version event-log
                                             run-id result)
                             (return-from %wv-execute
                               (%wv-finish-failure
                                workflow-version results-map completion-order
                                event-log run-id input effective-now
                                :security-denied :failed
                                (getf result :condition-text) condition))))
                          ((eq status :timed-out)
                           (let* ((condition
                                    (or (getf outcome :condition)
                                        (make-condition
                                         'workflow-deadline-exceeded
                                         :workflow-id (workflow-version-id workflow-version)
                                         :reason (or (getf outcome :condition-text)
                                                     "Workflow activity timed out."))))
                                  (result
                                    (list :activity-id (getf outcome :activity-id)
                                          :index (getf outcome :index)
                                          :kind (getf outcome :kind)
                                          :status :timed-out
                                          :attempts (getf outcome :attempts)
                                          :prompt (getf outcome :prompt)
                                          :output nil
                                          :structured-output nil
                                          :condition condition
                                          :condition-text (or (getf outcome :condition-text)
                                                              (princ-to-string condition))
                                          :waiting-kind nil
                                          :waiting-for nil)))
                             (%wv-add-result results-map workflow-version event-log
                                             run-id result)
                             (return-from %wv-execute
                               (%wv-finish-failure
                                workflow-version results-map completion-order
                                event-log run-id input effective-now
                                :timed-out :failed
                                (getf result :condition-text) condition))))
                          (t
                           (let ((result
                                   (list :activity-id (getf outcome :activity-id)
                                         :index (getf outcome :index)
                                         :kind (getf outcome :kind)
                                         :status :failed
                                         :attempts (getf outcome :attempts)
                                         :prompt (getf outcome :prompt)
                                         :output nil
                                         :structured-output nil
                                         :condition (getf outcome :condition)
                                         :condition-text (getf outcome :condition-text)
                                         :waiting-kind nil
                                         :waiting-for nil)))
                             (%wv-add-result results-map workflow-version event-log
                                             run-id result)
                             (return-from %wv-execute
                               (%wv-finish-failure
                                workflow-version results-map completion-order
                                event-log run-id input effective-now
                                :failed :failed
                                (or (getf outcome :condition-text)
                                    "Activity failed.")
                                (getf outcome :condition))))))))))))))))))

(defun run-workflow-version (workflow-version
                             &key (input "") agent-factory skill-registry event-log
                                  run-id cancellation-token approval-hook
                                  security-manager security-pipeline principal
                                  now budget activity-dispatcher workflow-registry
                                  task-service task-context)
  "Execute a versioned DAG workflow and return a WORKFLOW-VERSION-RUN-RESULT."
  (setf workflow-version (%wv-coerce-workflow-version workflow-version))
  (let ((effective-run-id (or run-id (%wv-next-run-id workflow-version event-log))))
    (%wv-validate-common workflow-version input event-log effective-run-id
                         cancellation-token approval-hook now)
    (when (and skill-registry (not (typep skill-registry 'skill-registry)))
      (error 'invalid-workflow-execution
             :reason (format nil "Skill registry must be NIL or SKILL-REGISTRY, got ~S."
                             skill-registry)))
    (when (and budget (not (typep budget 'orchestration-budget)))
      (error 'invalid-workflow-execution
             :reason (format nil "Workflow budget must be NIL or ORCHESTRATION-BUDGET, got ~S."
                             budget)))
    (%wv-append event-log
                (list :action :run-started
                      :run-id effective-run-id
                      :workflow-id (workflow-version-id workflow-version)
                      :version (workflow-version-version workflow-version)
                      :definition-hash (workflow-version-content-hash workflow-version)
                      :input input
                      :status :running))
    (%wv-execute workflow-version
                 :input input
                 :agent-factory agent-factory
                 :skill-registry skill-registry
                 :event-log event-log
                 :run-id effective-run-id
                 :cancellation-token cancellation-token
                 :approval-hook approval-hook
                 :security-manager security-manager
                 :security-pipeline security-pipeline
                 :principal principal
                 :now now
                 :budget budget
                 :resume-state nil
                 :activity-dispatcher activity-dispatcher
                 :workflow-registry workflow-registry
                 :task-service task-service
                 :task-context task-context)))

(defun resume-workflow-version (workflow-version
                                &key run-id event-log agent-factory skill-registry
                                     cancellation-token approval-hook
                                     security-manager security-pipeline principal
                                     now budget activity-dispatcher workflow-registry
                                     task-service task-context)
  "Resume a durable versioned workflow run after waiting, failure, or cancellation.

The workflow version and content hash must match the pinned definition recorded
when the run started."
  (setf workflow-version (%wv-coerce-workflow-version workflow-version))
  (unless event-log
    (error 'invalid-workflow-execution
           :reason "RESUME-WORKFLOW-VERSION requires :EVENT-LOG."))
  (unless (%orchestration-non-empty-string-p run-id)
    (error 'invalid-workflow-execution
           :reason "RESUME-WORKFLOW-VERSION requires a non-empty :RUN-ID."))
  (when (and skill-registry (not (typep skill-registry 'skill-registry)))
    (error 'invalid-workflow-execution
           :reason (format nil "Skill registry must be NIL or SKILL-REGISTRY, got ~S."
                           skill-registry)))
  (when (and budget (not (typep budget 'orchestration-budget)))
    (error 'invalid-workflow-execution
           :reason (format nil "Workflow budget must be NIL or ORCHESTRATION-BUDGET, got ~S."
                           budget)))
  (let ((state (project-workflow-version-run event-log run-id)))
    (unless state
      (error 'invalid-workflow-execution
             :reason (format nil "Cannot resume unknown workflow-version run ~S." run-id)))
    (%wv-validate-resume-state workflow-version state)
    (when (eq (getf state :status) :completed)
      (error 'invalid-workflow-execution
             :reason (format nil "Workflow-version run ~S is already completed." run-id)))
    (%wv-validate-common workflow-version (getf state :input "") event-log run-id
                         cancellation-token approval-hook now)
    (%wv-execute workflow-version
                 :input (getf state :input "")
                 :agent-factory agent-factory
                 :skill-registry skill-registry
                 :event-log event-log
                 :run-id run-id
                 :cancellation-token cancellation-token
                 :approval-hook approval-hook
                 :security-manager security-manager
                 :security-pipeline security-pipeline
                 :principal principal
                 :now now
                 :budget budget
                 :resume-state state
                 :activity-dispatcher activity-dispatcher
                 :workflow-registry workflow-registry
                 :task-service task-service
                 :task-context task-context)))
