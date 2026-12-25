(in-package #:ailh-tests)

(in-suite :ailh-orchestration-conformance)

(defun %r406-system-dependencies (name)
  (mapcar (lambda (dependency)
            (cond
              ((stringp dependency) dependency)
              ((typep dependency 'asdf:system)
               (asdf:component-name dependency))
              (t (princ-to-string dependency))))
          (asdf:system-depends-on (asdf:find-system name))))

(defun %r406-directory-files (relative)
  (directory (merge-pathnames relative
                              (asdf:system-source-directory "ailh"))))

(test r406-orchestration-task-dag-validation-and-deterministic-scheduling
  ;; DAG validation, transition legality, CAS conflicts, and readiness.
  (let* ((log (make-session-log))
         (store (make-task-store :log log)))
    (let ((root (task-store-create store :id "root" :title "Root"))
          (child (task-store-create store :id "child" :title "Child"
                                    :blocked-by '("root"))))
      (is (eq :pending (task-status root)))
      (is (equal '("root")
                 (mapcar #'task-id (task-store-query store :ready-only t))))
      (is (equal '("root") (task-blocked-by child)))
      (is (valid-task-transition-p :created :queued))
      (is (not (valid-task-transition-p :queued :running)))
      (is (not (valid-task-transition-p :completed :running)))
      (signals duplicate-task
        (task-store-create store :id "root" :title "Duplicate"))
      (signals unknown-task
        (task-store-create store :id "missing-blocker" :title "Bad"
                           :blocked-by '("missing")))
      (signals task-dependency-cycle
        (task-store-create store :id "self" :title "Self"
                           :blocked-by '("self")))
      (signals task-dependency-cycle
        (task-store-update store "root" :expected-revision 1
                           :blocked-by '("child")))
      (let ((updated (task-store-update store "root" :expected-revision 1
                                        :status :completed :result "done")))
        (is (= 2 (task-revision updated)))
        (is (eq :completed (task-status updated)))
        (is (equal '("child")
                   (mapcar #'task-id (task-store-query store :ready-only t))))
        (signals task-revision-conflict
          (task-store-update store "root" :expected-revision 1 :title "stale"))
        (signals unknown-task
          (task-store-update store "missing" :expected-revision 1 :title "x"))
        (is (= 2 (task-revision (task-store-find store "root")))))))
  ;; Deterministic scheduler plans, wave order, and graph completion.
  (flet ((run-scenario (policy)
           (let* ((log (make-session-log))
                  (store (make-task-store :log log))
                  (scheduler (make-orchestration-scheduler
                              :max-concurrent 1 :policy policy)))
             (task-store-create store :id "a" :title "A"
                                :metadata (list :priority 1))
             (task-store-create store :id "b" :title "B"
                                :blocked-by '("a"))
             (task-store-create store :id "c" :title "C"
                                :metadata (list :priority 10))
             (let ((plan (mapcar #'task-id (scheduler-plan scheduler store)))
                   (limited (mapcar #'task-id
                                    (scheduler-plan scheduler store :limit 1)))
                   (summary
                     (scheduler-run-task-graph
                      scheduler store
                      (lambda (task context)
                        (declare (ignore context))
                        (task-id task)))))
               (list :plan plan
                     :limited limited
                     :waves (getf summary :waves)
                     :status (getf summary :status)
                     :remaining (getf summary :remaining)
                     :results (mapcar (lambda (entry)
                                        (getf entry :result))
                                      (getf summary :results))
                     :tasks (mapcar (lambda (task)
                                      (list (task-id task)
                                            (task-status task)
                                            (task-revision task)))
                                    (task-store-tasks store))
                     :history (length (scheduler-history scheduler)))))))
    (let ((priority-1 (run-scenario :priority))
          (priority-2 (run-scenario :priority))
          (fifo (run-scenario :fifo)))
      (is (equal '("c" "a") (getf priority-1 :plan)))
      (is (equal '("c") (getf priority-1 :limited)))
      (is (= 3 (getf priority-1 :waves)))
      (is (eq :completed (getf priority-1 :status)))
      (is (null (getf priority-1 :remaining)))
      (is (equal '("c" "a" "b") (getf priority-1 :results)))
      (is (equal '("a" "c") (getf fifo :plan)))
      (is (equal '("a" "b" "c") (getf fifo :results)))
      (is (equal (getf priority-1 :tasks) (getf priority-2 :tasks)))
      (is (equal (getf priority-1 :results) (getf priority-2 :results)))
      (is (= (getf priority-1 :history) (getf priority-2 :history)))
      (is (equal priority-1 priority-2)))))

(test r406-workflow-dag-validation-and-deterministic-execution
  (signals duplicate-workflow-step
    (make-workflow-version
     :id :duplicate
     :activities
     (list (make-workflow-activity :id :a :kind :handler :handler #'identity)
           (make-workflow-activity :id :a :kind :handler :handler #'identity))))
  (signals invalid-workflow
    (make-workflow-version
     :id :missing-dependency
     :activities
     (list (make-workflow-activity :id :a :kind :handler :handler #'identity
                                   :depends-on '(:missing)))))
  (signals workflow-activity-cycle
    (make-workflow-version
     :id :cycle
     :activities
     (list (make-workflow-activity :id :a :kind :handler :handler #'identity
                                   :depends-on '(:b))
           (make-workflow-activity :id :b :kind :handler :handler #'identity
                                   :depends-on '(:a)))))
  (signals invalid-workflow-activity
    (make-workflow-activity :id :bad :kind :handler :handler #'identity
                            :max-attempts 0))
  (let* ((activity (make-workflow-activity
                    :id :root :kind :handler
                    :handler (lambda (context)
                               (declare (ignore context))
                               "root")))
         (v1 (make-workflow-version :id :graph :version "1.0.0"
                                    :description "V1"
                                    :activities (list activity)))
         (v1b (make-workflow-version :id :graph :version "1.0.0"
                                     :description "V1"
                                     :activities (list activity)))
         (v2 (make-workflow-version :id :graph :version "1.1.0"
                                    :description "V2"
                                    :activities (list activity))))
    (is (workflow-version-valid-p v1))
    (is (string= (workflow-version-content-hash v1)
                 (workflow-version-content-hash v1b)))
    (is (not (string= (workflow-version-content-hash v1)
                      (workflow-version-content-hash v2))))
    (let* ((restored (workflow-version-from-data (workflow-version-data v1))))
      (is (string= (workflow-version-content-hash v1)
                   (workflow-version-content-hash restored)))
      (is (workflow-version-valid-p restored)))
    (let ((tampered (copy-tree (workflow-version-data v1))))
      (setf (getf tampered :description) "tampered")
      (signals workflow-version-mismatch
        (workflow-version-from-data tampered))))
  ;; DAG execution order, skipped branch propagation, and repeated determinism.
  (flet ((run-dag (run-id)
           (let* ((log (make-session-log))
                  (workflow
                    (make-workflow-version
                     :id :dag :version "1.0.0"
                     :activities
                     (list
                      (make-workflow-activity
                       :id :root :kind :handler
                       :handler (lambda (context)
                                  (declare (ignore context))
                                  "root"))
                      (make-workflow-activity
                       :id :left :kind :handler :depends-on '(:root)
                       :output-parser (lambda (activity output)
                                        (declare (ignore activity))
                                        (list :value output))
                       :handler (lambda (context)
                                  (format nil "L-~A" (getf context :previous))))
                      (make-workflow-activity
                       :id :skip :kind :handler :depends-on '(:root)
                       :condition (lambda (context)
                                    (declare (ignore context))
                                    nil)
                       :handler (lambda (context)
                                  (declare (ignore context))
                                  "never"))
                      (make-workflow-activity
                       :id :join :kind :handler :depends-on '(:left :skip)
                       :run-after-skip-p t
                       :handler (lambda (context)
                                  (format nil "J-~A" (getf context :previous)))))))
                  (result (run-workflow-version workflow :input "input"
                                                 :event-log log
                                                 :run-id run-id :security-manager (default-security-manager))))
             (list :stop (workflow-version-run-result-stop-reason result)
                   :final (workflow-version-run-result-final-output result)
                   :outputs (workflow-version-run-result-outputs result)
                   :activity-statuses
                   (mapcar #'workflow-activity-result-status
                           (workflow-version-run-result-activity-results result))
                   :projection (project-workflow-version-run log run-id)))))
    (let ((first (run-dag "dag-conformance-1"))
          (second (run-dag "dag-conformance-2")))
      (is (eq :completed (getf first :stop)))
      (is (string= "J-L-root" (getf first :final)))
      (is (equal '((:root . "root")
                   (:left . "L-root")
                   (:join . "J-L-root"))
                 (getf first :outputs)))
      (is (equal '(:completed :completed :skipped :completed)
                 (getf first :activity-statuses)))
      (is (equal (getf first :outputs) (getf second :outputs)))
      (is (equal (getf first :activity-statuses)
                 (getf second :activity-statuses)))
      (is (equal (getf first :final) (getf second :final)))
      (is (eq :completed (getf (getf first :projection) :status)))
      (is (equal (getf (getf first :projection) :outputs)
                 (getf (getf second :projection) :outputs)))
      (is (equal (getf (getf first :projection) :activity-results)
                 (getf (getf second :projection) :activity-results))))))

(test r406-orchestration-and-workflow-durable-recovery
  ;; Task DAG projection and continued writes after session-log roundtrip.
  (let* ((log (make-session-log))
         (store (make-task-store :log log)))
    (task-store-create store :id "a" :title "A" :owner "alice")
    (task-store-create store :id "b" :title "B" :blocked-by '("a"))
    (task-store-create store :id "c" :title "C" :blocked-by '("b"))
    (task-store-update store "a" :expected-revision 1
                       :status :completed :result "done")
    (let* ((before (task-projection log))
           (decoded (decode-session-log (encode-session-log log)))
           (after (task-projection decoded)))
      (is (equal before after))
      (is (= 3 (length after)))
      (is (eq :completed (getf (first after) :status)))
      (is (equal '("a") (getf (second after) :blocked-by)))
      (let ((restored-store (make-task-store :log decoded)))
        (is (eq :completed (task-status (task-store-find restored-store "a"))))
        (let ((updated (task-store-update restored-store "b"
                                          :expected-revision 1
                                          :status :completed
                                          :result "b-done")))
          (is (= 2 (task-revision updated))))
        (is (equal '("c")
                   (mapcar #'task-id
                           (task-store-query restored-store :ready-only t)))))))
  ;; Durable versioned workflow timer wait survives log serialization and resumes.
  (let* ((workflow
           (make-workflow-version
            :id :timer-recovery :version "1.0.0"
            :activities
            (list (make-workflow-activity
                   :id :wait :kind :timer :due-at 100 :output "tick"))))
         (log (make-session-log))
         (waiting (run-workflow-version workflow :event-log log
                                        :run-id "timer-recovery-run" :now 90 :security-manager (default-security-manager))))
    (is (eq :waiting (workflow-version-run-result-stop-reason waiting)))
    (is (eq :timer (workflow-version-run-result-waiting-kind waiting)))
    (is (= 100 (workflow-version-run-result-resume-at waiting)))
    (let* ((before (project-workflow-version-run log "timer-recovery-run"))
           (decoded (decode-session-log (encode-session-log log)))
           (after (project-workflow-version-run decoded "timer-recovery-run")))
      (is (equal before after))
      (is (eq :waiting (getf after :status)))
      (let ((still (resume-workflow-version workflow
                                            :run-id "timer-recovery-run"
                                            :event-log decoded :now 99 :security-manager (default-security-manager))))
        (is (eq :waiting (workflow-version-run-result-stop-reason still))))
      (let ((done (resume-workflow-version workflow
                                           :run-id "timer-recovery-run"
                                           :event-log decoded :now 100 :security-manager (default-security-manager))))
        (is (eq :completed (workflow-version-run-result-stop-reason done)))
        (is (string= "tick" (workflow-version-run-result-final-output done)))
        (is (eq :completed
                (getf (project-workflow-version-run decoded
                                                    "timer-recovery-run")
                      :status)))))))

(test r406-workflow-approval-boundary-conformance
  ;; Durable approval wait, approve, decision persistence, and resume.
  (let* ((workflow
           (make-workflow-version
            :id :approval-flow :version "1.0.0"
            :activities
            (list (make-workflow-activity
                   :id :gate :kind :approval :approval-id :release))))
         (log (make-session-log))
         (waiting (run-workflow-version workflow :event-log log
                                        :run-id "approval-conformance" :security-manager (default-security-manager))))
    (is (eq :waiting (workflow-version-run-result-stop-reason waiting)))
    (is (eq :approval (workflow-version-run-result-waiting-kind waiting)))
    (is (eq :release (workflow-version-run-result-waiting-for waiting)))
    (is (null (workflow-version-approval-decision
               log "approval-conformance" :release)))
    (workflow-version-decide log "approval-conformance" :release t
                             :reason "ship it")
    (let* ((decision (workflow-version-approval-decision
                      log "approval-conformance" :release))
           (decoded (decode-session-log (encode-session-log log))))
      (is (eq t (getf decision :approved-p)))
      (is (string= "ship it" (getf decision :reason)))
      (is (equal decision
                 (workflow-version-approval-decision
                  decoded "approval-conformance" :release)))
      (let ((done (resume-workflow-version workflow
                                           :run-id "approval-conformance"
                                           :event-log decoded :security-manager (default-security-manager))))
        (is (eq :completed (workflow-version-run-result-stop-reason done)))
        (is (string= "ship it"
                     (workflow-version-run-result-final-output done)))
        (is (eq :completed
                (getf (project-workflow-version-run decoded
                                                    "approval-conformance")
                      :status)))
        (signals invalid-workflow-execution
          (resume-workflow-version workflow
                                   :run-id "approval-conformance"
                                   :event-log decoded :security-manager (default-security-manager))))))
  ;; Durable approval denial.
  (let* ((workflow
           (make-workflow-version
            :id :approval-denied-flow :version "1.0.0"
            :activities
            (list (make-workflow-activity
                   :id :gate :kind :approval :approval-id :release))))
         (log (make-session-log))
         (waiting (run-workflow-version workflow :event-log log
                                        :run-id "deny-conformance" :security-manager (default-security-manager))))
    (declare (ignore waiting))
    (workflow-version-decide log "deny-conformance" :release nil
                             :reason "no go")
    (let ((result (resume-workflow-version workflow
                                           :run-id "deny-conformance"
                                           :event-log log :security-manager (default-security-manager))))
      (is (eq :approval-denied
              (workflow-version-run-result-stop-reason result)))
      (is (eq :denied
              (workflow-activity-result-status
               (first (workflow-version-run-result-activity-results result)))))
      (is (eq :approval-denied
              (getf (project-workflow-version-run log "deny-conformance")
                    :status)))
      (is (string= "no go"
                   (getf (project-workflow-version-run log "deny-conformance")
                         :condition-text)))))
  ;; Immediate approval hook approve and deny decisions.
  (let* ((workflow
           (make-workflow-version
            :id :approval-hook :version "1.0.0"
            :activities
            (list (make-workflow-activity
                   :id :gate :kind :approval :approval-id :release))))
         (log (make-session-log))
         (result (run-workflow-version
                  workflow :event-log log :run-id "hook-approve"
                  :approval-hook
                  (lambda (info)
                    (is (eq :approval-hook (getf info :workflow-id)))
                    (is (eq :gate (getf info :activity-id)))
                    (values t "hook ok")) :security-manager (default-security-manager))))
    (is (eq :completed (workflow-version-run-result-stop-reason result)))
    (is (string= "hook ok"
                 (workflow-version-run-result-final-output result)))
    (let ((decision (workflow-version-approval-decision
                     log "hook-approve" :release)))
      (is (eq t (getf decision :approved-p)))
      (is (string= "hook ok" (getf decision :reason)))))
  (let* ((workflow
           (make-workflow-version
            :id :approval-hook-deny :version "1.0.0"
            :activities
            (list (make-workflow-activity
                   :id :gate :kind :approval :approval-id :release))))
         (log (make-session-log))
         (result (run-workflow-version
                  workflow :event-log log :run-id "hook-deny"
                  :approval-hook
                  (lambda (info)
                    (declare (ignore info))
                    (values nil "hook rejected")) :security-manager (default-security-manager))))
    (is (eq :approval-denied
            (workflow-version-run-result-stop-reason result)))
    (is (eq :denied
            (workflow-activity-result-status
             (first (workflow-version-run-result-activity-results result)))))
    (is (string= "hook rejected"
                 (getf (project-workflow-version-run log "hook-deny")
                       :condition-text)))))

(test r406-skill-selection-conformance
  (let* ((code-review
           (make-skill :id :code-review :name "Code Review"
                       :description "Review code changes."
                       :instructions "Review carefully."
                       :keywords '(:review :code)))
         (debugging
           (make-skill :id :debug :name "Debugging"
                       :description "Trace failures."
                       :instructions "Trace failures."
                       :keywords '(:debug :trace)))
         (documentation
           (make-skill :id :docs :name "Documentation"
                       :description "Write docs."
                       :instructions "Write documentation."
                       :keywords '(:docs :documentation)))
         (common-first
           (make-skill :id :common-first :name "Common First"
                       :instructions "First common."
                       :keywords '(:common)))
         (common-second
           (make-skill :id :common-second :name "Common Second"
                       :instructions "Second common."
                       :keywords '(:common)))
         (unmatched
           (make-skill :id :unmatched :instructions "No keywords."))
         (registry
           (make-skill-registry
            :skills (list code-review debugging documentation
                          common-first common-second unmatched))))
    (is (equal '(:code-review :debug :docs
                 :common-first :common-second :unmatched)
               (skill-registry-ids registry)))
    (is (eq code-review (select-skill registry "review this code")))
    (is (eq debugging (select-skill registry "debug the failing trace")))
    (is (eq documentation (select-skill registry "write documentation")))
    (is (null (select-skill registry "unrelated request")))
    (is (equal '(:code-review :debug)
               (mapcar #'skill-id
                       (select-skills registry "debug and review code"))))
    (is (equal '(:code-review :debug)
               (mapcar #'skill-id
                       (select-skills registry "debug and review code"
                                      :limit 2))))
    (is (equal '(:code-review)
               (mapcar #'skill-id
                       (select-skills registry "debug and review code"
                                      :limit 1))))
    (is (equal '(:common-first :common-second)
               (mapcar #'skill-id
                       (select-skills registry "common task"))))
    (is (null (select-skills registry "unrelated request")))
    (signals invalid-skill-selection (select-skill registry 42))
    (signals invalid-skill-selection (select-skills registry "x" :limit 0))
    (signals invalid-skill-selection (select-skills registry "x" :limit -1))
    (signals invalid-skill-selection (select-skills registry "x" :limit :one))
    (signals duplicate-skill
      (skill-registry-register
       registry (make-skill :id :debug :instructions "Duplicate.")))
    (signals unknown-skill (resolve-skill registry :missing))
    (let ((rendered (render-skill-prompt code-review "Please review.")))
      (is (search "Skill: Code Review" rendered))
      (is (search "Review carefully." rendered))
      (is (search "Please review." rendered))))
  ;; Scoped skill contributions override local skills deterministically.
  (let* ((scope (make-scope :name :r406-skill-selection-scope))
         (local (make-skill :id :review :name "Review"
                            :instructions "Local review."
                            :keywords '(:review)))
         (override (make-skill :id :review :name "Review"
                               :instructions "Scoped review."
                               :keywords '(:review)))
         (registry (make-skill-registry :skills (list local) :scope scope)))
    (scope-register scope :skill :review override)
    (let ((selected (select-skill registry "please review")))
      (is (eq override selected))
      (is (string= "Scoped review." (skill-instructions selected)))
      (is (eq override (resolve-skill registry :review))))))

(test r406-orchestration-workflow-skills-dependency-boundaries
  (let ((orchestration-deps (%r406-system-dependencies "ailh-orchestration"))
        (workflow-deps (%r406-system-dependencies "ailh-workflow"))
        (skills-deps (%r406-system-dependencies "ailh-skills")))
    (dolist (required '("ailh-agent" "ailh-session" "ailh-security"
                        "ailh-persistence"))
      (is (member required orchestration-deps :test #'string=)))
    (dolist (forbidden '("ailh-workflow" "ailh-skills" "ailh-control"
                         "ailh-runtime" "ailh-services"
                         "ailh-product-adapter" "ailh-cli"))
      (is (not (member forbidden orchestration-deps :test #'string=))))
    (dolist (required '("ailh-orchestration" "ailh-skills"))
      (is (member required workflow-deps :test #'string=)))
    (dolist (forbidden '("ailh-control" "ailh-runtime" "ailh-services"
                         "ailh-product-adapter" "ailh-cli"))
      (is (not (member forbidden workflow-deps :test #'string=))))
    (dolist (required '("ailh-kernel" "ailh-tools" "ailh-agent" "ailh-session"))
      (is (member required skills-deps :test #'string=)))
    (dolist (forbidden '("ailh-orchestration" "ailh-workflow" "ailh-control"
                         "ailh-runtime" "ailh-services"
                         "ailh-product-adapter" "ailh-cli"))
      (is (not (member forbidden skills-deps :test #'string=)))))
  (dolist (pathname (%r406-directory-files "src/orchestration/*.lisp"))
    (let ((source (string-downcase (uiop:read-file-string pathname))))
      (dolist (forbidden '("ailh-workflow" "ailh-skills" "ailh-control"
                           "ailh-runtime" "ailh-services"
                           "ailh-product-adapter" "ailh-cli"))
        (is (not (search forbidden source))
            "orchestration source ~A references ~A"
            (file-namestring pathname) forbidden))))
  (dolist (pathname (%r406-directory-files "src/workflow/*.lisp"))
    (let ((source (string-downcase (uiop:read-file-string pathname))))
      (dolist (forbidden '("ailh-orchestration::" "ailh-skills::"
                           "ailh-control" "ailh-runtime" "ailh-services"
                           "ailh-product-adapter" "ailh-cli"))
        (is (not (search forbidden source))
            "workflow source ~A references ~A"
            (file-namestring pathname) forbidden))))
  (dolist (pathname (%r406-directory-files "src/skills/*.lisp"))
    (let ((source (string-downcase (uiop:read-file-string pathname))))
      (dolist (forbidden '("ailh-orchestration:" "#:ailh-orchestration"
                           "ailh-workflow:" "#:ailh-workflow"
                           "ailh-control:" "#:ailh-control"
                           "ailh-runtime:" "#:ailh-runtime"
                           "ailh-services:" "#:ailh-services"
                           "ailh-product-adapter:" "#:ailh-product-adapter"
                           "ailh-cli:" "#:ailh-cli"))
        (is (not (search forbidden source))
            "skills source ~A references ~A"
            (file-namestring pathname) forbidden))))
  (dolist (entry (list (cons :ailh-orchestration "MAKE-TASK-STORE")
                       (cons :ailh-orchestration "SCHEDULER-RUN-TASK-GRAPH")
                       (cons :ailh-workflow "RUN-WORKFLOW-VERSION")
                       (cons :ailh-workflow "RESUME-WORKFLOW-VERSION")
                       (cons :ailh-skills "SELECT-SKILL")
                       (cons :ailh-skills "SELECT-SKILLS")))
    (multiple-value-bind (symbol status) (find-symbol (cdr entry) (car entry))
      (is (symbolp symbol))
      (is (eq :external status)
          "~A must be exported from ~A" (cdr entry) (car entry)))))
