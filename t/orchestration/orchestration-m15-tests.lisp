(in-package #:ailh-tests)

(in-suite :ailh-orchestration-m15)

(defun m15-write-skill (directory id content &key name keywords)
  (let ((path (merge-pathnames (make-pathname :name "skill" :type "sexp")
                               (uiop:ensure-directory-pathname
                                (merge-pathnames (format nil "~A/" id)
                                                 (uiop:ensure-directory-pathname directory))))))
    (orchestration-test-write-file
     path
     (with-output-to-string (out)
       (format out "(:id :~A :name ~S :description ~S :instructions ~S :keywords ~S)~%"
               id (or name (string-upcase id)) (format nil "~A skill." id)
               content keywords)))
    path))

(test m15-layered-skill-catalog-and-lazy-loader
  (orchestration-with-temp-dir (root)
    (dolist (layer '("bundled" "user" "local" "project"))
      (m15-write-skill (merge-pathnames (format nil "~A/" layer) root)
                       "shared" (format nil "~A_INSTRUCTIONS" (string-upcase layer)))
      (m15-write-skill (merge-pathnames (format nil "~A/" layer) root)
                       (format nil "~A-only" layer)
                       (format nil "Only in ~A." layer)))
    (let* ((layers (list
                    (make-skill-layer :name :project
                                      :directory (merge-pathnames "project/" root))
                    (make-skill-layer :name :bundled
                                      :directory (merge-pathnames "bundled/" root))
                    (make-skill-layer :name :local
                                      :directory (merge-pathnames "local/" root))
                    (make-skill-layer :name :user
                                      :directory (merge-pathnames "user/" root))))
           (catalog (make-skill-catalog :layers layers))
           (log (make-session-log)))
      (is (equal '(:bundled :user :local :project)
                 (mapcar #'skill-layer-name (skill-catalog-layers catalog))))
      (is (eq :project (ailh-skills::skill-catalog-layer-of catalog :shared)))
      (is (string= "PROJECT_INSTRUCTIONS"
                   (skill-instructions (skill-catalog-find catalog :shared))))
      (is (member :bundled-only (skill-catalog-ids catalog)))
      (is (member :project-only (skill-catalog-ids catalog)))
      (is (= 5 (length (skill-catalog-ids catalog))))
      (let ((revision (skill-catalog-revision catalog)))
        (ailh-skills::skill-catalog-remove-layer catalog :project)
        (is (> (skill-catalog-revision catalog) revision))
        (skill-catalog-reload catalog)
        (is (eq :local (ailh-skills::skill-catalog-layer-of catalog :shared)))
        (is (string= "LOCAL_INSTRUCTIONS"
                     (skill-instructions (skill-catalog-find catalog :shared)))))
      (let* ((first-event (inject-skill-catalog catalog log))
             (rendered (render-skill-catalog catalog)))
        (is (typep first-event 'instruction-event))
        (is (search "Available skills" rendered))
        (is (search "SHARED" rendered))
        (is (not (search "LOCAL_INSTRUCTIONS" rendered)))
        (is (ailh-skills::skill-catalog-injected-p catalog log))
        (is (= 1 (session-log-length log)))
        (is (eq first-event (inject-skill-catalog catalog log)))
        (is (= 1 (session-log-length log)))
        (is (some (lambda (message)
                    (and (stringp (message-content message))
                         (search "Available skills" (message-content message))))
                  (session-log-model-messages log)))
        (let ((second-event (ailh-skills::invalidate-skill-catalog-visibility catalog log)))
          (is (= 2 (session-log-length log)))
          (is (typep second-event 'instruction-event))
          (is (equal (list (session-event-sequence first-event))
                     (instruction-event-supersedes second-event)))
          (is (ailh-skills::skill-catalog-injected-p catalog log))
          (is (= 1 (count-if (lambda (message)
                               (and (stringp (message-content message))
                                    (search "Available skills" (message-content message))))
                             (session-log-model-messages log))))))
      (let* ((definition (skill-loader-tool-definition))
             (registry (make-tool-registry))
             (executor
               (make-standalone-tool-executor
                :handlers (list :skill
                                (ailh-skills::skill-loader-handler catalog)))))
        (is (eq :skill (tool-definition-id definition)))
        (install-skill-loader catalog registry)
        (is (eq :skill (tool-definition-id (tool-registry-find registry :skill))))
        (let* ((call (make-tool-call :id "t1" :name :skill
                                     :arguments (list :id "shared")))
               (context (make-tool-execution-context :definition definition))
               (result (execute-tool-call executor call context)))
          (is (search "LOCAL_INSTRUCTIONS" result)))
        (signals unknown-skill
          (execute-tool-call
           executor
           (make-tool-call :id "t2" :name :skill
                           :arguments (list :id "missing"))
           (make-tool-execution-context :definition definition)))
        (signals invalid-tool-arguments
          (execute-tool-call
           executor
           (make-tool-call :id "t3" :name :skill :arguments nil)
           (make-tool-execution-context :definition definition)))))))

(test m15-skill-catalog-duplicates-priorities-and-scoping
  (orchestration-with-temp-dir (root)
    (let ((layer-dir (merge-pathnames "layer/" root)))
      (m15-write-skill layer-dir "dup" "first")
      (orchestration-test-write-file
       (merge-pathnames "other/skill.sexp" (uiop:ensure-directory-pathname layer-dir))
       "(:id :dup :name \"Other\" :instructions \"second\")")
      (signals duplicate-skill
        (make-skill-catalog
         :layers (list (make-skill-layer :name :project :directory layer-dir))))))
  (let* ((scope (make-scope :name :catalog-scope))
         (catalog (make-skill-catalog :scope scope)))
    (is (eq scope (skill-registry-scope (skill-catalog-registry catalog))))
    (is (null (skill-catalog-find catalog :missing)))
    (signals invalid-skill-layer
      (make-skill-layer :name nil :directory "."))
    (signals invalid-skill-layer
      (make-skill-layer :name :project :directory ""))
    (signals invalid-skill-layer
      (make-skill-layer :name :project :directory "." :priority "high"))
    (is (= 100 (skill-layer-priority
                (make-skill-layer :name :custom :directory "."))))
    (is (= 30 (skill-layer-priority
               (make-skill-layer :name :project :directory "."))))
    (let ((scoped (make-skill :id :shared :instructions "Scoped instructions.")))
      (scope-register scope :skill :shared scoped)
      (is (eq scoped (skill-catalog-find catalog :shared))))))

(test m15-task-dag-cas-projections-and-tools
  (let* ((backend (make-memory-session-backend))
         (handle (open-session-handle backend "task-session" :mode :write))
         (store (make-task-store :handle handle)))
    (let ((a (task-store-create store :id "a" :title "Design"
                                :description "Design task" :owner "alice"
                                :write-scopes '("docs/" "src/")
                                :metadata '(:priority 1)))
          (b (task-store-create store :id "b" :title "Implement"
                                :blocked-by '("a") :owner "bob"
                                :write-scopes '("src/")))
          (c (task-store-create store :id "c" :title "Verify"
                                :blocked-by '("b"))))
      (is (eq :created (task-status a)))
      (is (= 1 (task-revision a)))
      (is (equal '("docs/" "src/") (task-write-scopes a)))
      (is (equal '(:priority 1) (task-metadata a)))
      (is (equal '("a") (task-blocked-by b)))
      (is (equal '("b") (task-blocked-by c)))
      (is (equal '("a" "b" "c")
                 (mapcar #'task-id (task-store-tasks store))))
      (is (equal '("a")
                 (mapcar #'task-id (task-store-query store :ready-only t))))
      (let* ((queued (task-store-queue store "a"))
             (assigned (task-store-assign store "a" :agent-id :test
                                          :expected-revision (task-revision queued)))
             (running (task-store-start store "a"
                                        :expected-revision (task-revision assigned)))
             (updated (task-store-complete
                       store "a" "done"
                       :expected-revision (task-revision running))))
        (is (= 5 (task-revision updated)))
        (is (eq :completed (task-status updated))))
      (is (equal '("b")
                 (mapcar #'task-id (task-store-query store :ready-only t))))
      (signals task-revision-conflict
        (task-store-update store "a" :expected-revision 1 :title "stale"))
      (signals task-dependency-cycle
        (task-store-create store :id "self" :title "Self" :blocked-by '("self")))
      (signals task-dependency-cycle
        (task-store-update store "a"
                           :expected-revision (task-revision (task-store-find store "a"))
                           :blocked-by '("c")))
      (signals unknown-task
        (task-store-create store :id "bad" :title "Bad" :blocked-by '("missing")))
      (signals duplicate-task
        (task-store-create store :id "a" :title "Duplicate"))
      (signals unknown-task
        (task-store-update store "missing" :expected-revision 1 :title "x"))
      (let* ((in-progress (task-store-update store "b" :expected-revision 1
                                                          :status :assigned
                                                          :owner "carol"))
             (projection (task-projection handle)))
        (is (= 2 (task-revision in-progress)))
        (is (eq :assigned (task-status in-progress)))
        (is (string= "carol" (task-owner in-progress)))
        (is (= 3 (length projection)))
        (is (equal projection (task-projection handle)))
        (let* ((encoded (encode-session-log (session-handle-log handle)))
               (decoded (decode-session-log encoded)))
          (is (equal projection (task-projection decoded)))
          (is (equal (task-projection handle) (task-projection decoded)))))
      ;; Model tools
      (let* ((executor
               (make-standalone-tool-executor
                :handlers (ailh-orchestration-runtime::task-tool-handlers store)))
             (defs (ailh-orchestration-runtime::task-tool-definitions))
             (by-id (lambda (id) (find id defs :key #'tool-definition-id))))
        (is (equal '(:task_create :task_update :task_query)
                   (mapcar #'tool-definition-id defs)))
        (let* ((definition (funcall by-id :task_create))
               (context (make-tool-execution-context :definition definition))
               (result (execute-tool-call
                        executor
                        (make-tool-call
                         :id "tc" :name :task_create
                         :arguments (list :id "d" :title "Tool task"
                                          :blocked_by (list "c")
                                          :owner "dave"
                                          :write_scopes (list "tmp/")))
                        context)))
          (is (search "d" result))
          (is (string= "dave" (task-owner (task-store-find store "d")))))
        (let* ((definition (funcall by-id :task_update))
               (context (make-tool-execution-context :definition definition)))
          (is (search "ASSIGNED"
                      (execute-tool-call
                       executor
                       (make-tool-call
                        :id "tu" :name :task_update
                        :arguments (list :id "d" :expected_revision 1
                                         :status "assigned"))
                       context)))
          (is (eq :assigned (task-status (task-store-find store "d")))))
        (let* ((definition (funcall by-id :task_query))
               (context (make-tool-execution-context :definition definition)))
          (is (search "c" (execute-tool-call
                           executor
                           (make-tool-call
                            :id "tq" :name :task_query
                            :arguments (list :ready_only nil))
                           context))))
        (let ((final-projection (task-projection handle)))
          (session-handle-close handle)
          (let ((reader (open-session-handle backend "task-session" :mode :read)))
            (is (equal final-projection (task-projection reader)))
            (session-handle-close reader)))))))

(test m15-planning-todos-plan-mode-goals-and-jobs
  (let* ((log (make-session-log))
         (items (list (make-todo-item :id "1" :content "Write tests" :status :pending)
                      (make-todo-item :id "2" :content "Run checks" :status :completed))))
    (write-todos log items)
    (is (equal items (project-todos log)))
    (write-todos log (list (make-todo-item :content "Only item")))
    (is (= 1 (length (project-todos log))))
    (signals invalid-planning-state
      (write-todos log (list (list :content ""))))
    (let* ((definitions (ailh-orchestration-runtime::planning-tool-definitions))
           (executor (make-standalone-tool-executor
                      :handlers (ailh-orchestration-runtime::planning-tool-handlers log)))
           (todo-def (find :todo_write definitions :key #'tool-definition-id))
           (exit-def (find :exit_plan definitions :key #'tool-definition-id)))
      (is (equal '(:todo_write :exit_plan)
                 (mapcar #'tool-definition-id definitions)))
      (execute-tool-call
       executor
       (make-tool-call :id "todo1" :name :todo_write
                       :arguments (list :items (list (list :content "Tool todo"))))
       (make-tool-execution-context :definition todo-def))
      (is (equal '("Tool todo")
                 (mapcar (lambda (item) (getf item :content))
                         (project-todos log))))
      (is (null (plan-mode-p log)))
      (enter-plan-mode log :reason "plan first")
      (is (plan-mode-p log))
      (is (string= "plan first" (getf (plan-mode-state log) :reason)))
      (execute-tool-call
       executor
       (make-tool-call :id "exit1" :name :exit_plan
                       :arguments (list :summary "ready"))
       (make-tool-execution-context :definition exit-def))
      (is (not (plan-mode-p log)))
      (is (string= "ready" (getf (plan-mode-state log) :summary)))
      (is (null (project-todos (make-session-log)))))
    (let ((goal (set-session-goal log "Ship M15")))
      (is (string= "goal" (getf goal :id)))
      (is (eq :active (getf goal :status)))
      (is (= 0 (getf goal :continuations)))
      (is (search "Ship M15" (goal-continuation-message goal)))
      (let ((continued (continue-session-goal log :reason "next turn")))
        (is (= 1 (getf continued :continuations)))
        (is (string= "next turn" (getf continued :last-reason))))
      (let ((completed (complete-session-goal log :summary "done")))
        (is (eq :completed (getf completed :status)))
        (is (string= "done" (getf completed :summary))))
      (signals invalid-planning-state
        (continue-session-goal log :reason "after complete"))
      (set-session-goal log "Another goal")
      (is (eq :cancelled
              (getf (cancel-session-goal log :reason "obsolete") :status)))))
  (let* ((log (make-session-log))
         (manager (make-job-manager :log log))
         (job (job-manager-register
               manager "j1"
               (lambda (job)
                 (job-emit-output job "line-1")
                 (job-emit-output job "line-2")
                 (job-emit-output job "line-3")
                 :done)
               :output-limit 2)))
    (is (eq :registered (job-status job)))
    (is (null (job-manager-find manager "missing")))
    (signals duplicate-job
      (job-manager-register manager "j1" (lambda (job) (declare (ignore job)) nil)))
    (is (eq job (job-manager-run-job manager "j1")))
    (is (eq :settled (job-status job)))
    (is (eq :done (job-result job)))
    (is (not (job-failed-p job)))
    (is (equal '("line-2" "line-3") (job-output-ring job)))
    (signals invalid-job (job-manager-run-job manager "j1"))
    (signals unknown-job (job-manager-run-job manager "missing"))
    (let ((failed (job-manager-register
                   manager "j-fail"
                   (lambda (job)
                     (declare (ignore job))
                     (error "job exploded")))))
      (job-manager-run-job manager "j-fail")
      (is (eq :settled (job-status failed)))
      (is (job-failed-p failed))
      (is (typep (job-condition failed) 'simple-error)))
    (let ((scheduled (job-manager-register
                      manager "j-sched"
                      (lambda (job)
                        (declare (ignore job))
                        :scheduled))))
      (is (null (job-manager-run-due-jobs manager :now 9)))
      (is (eq :registered (job-status scheduled)))
      (let ((schedule (job-manager-schedule manager "j-sched" :due-at 10)))
        (is (string= "j-sched"
                     (job-schedule-job-id (first (job-manager-schedules manager)))))
        (is (string= "j-sched" (job-schedule-job-id schedule)))
        (is (= 10 (job-schedule-due-at schedule)))
        (is (null (job-manager-run-due-jobs manager :now 9)))
        (is (= 1 (length (job-manager-run-due-jobs manager :now 10))))
        (is (eq :settled (job-status scheduled)))
        (is (null (job-manager-run-due-jobs manager :now 11)))))
    (let ((repeat (job-manager-register
                   manager "j-repeat"
                   (lambda (job)
                     (job-emit-output job "tick")
                     :tick)
                   :output-limit 5)))
      (job-manager-schedule manager "j-repeat" :due-at 20 :interval 5)
      (is (= 1 (length (job-manager-run-due-jobs manager :now 20))))
      (is (eq :registered (job-status repeat)))
      (is (= 1 (length (job-output-ring repeat))))
      (is (null (job-manager-run-due-jobs manager :now 24)))
      (is (= 1 (length (job-output-ring repeat))))
      (is (= 1 (length (job-manager-run-due-jobs manager :now 25))))
      (is (= 2 (length (job-output-ring repeat))))
      (is (null (job-manager-run-due-jobs manager :now 26))))
    (let* ((definitions (ailh-orchestration-runtime::job-tool-definitions))
           (executor (make-standalone-tool-executor :handlers (ailh-orchestration-runtime::job-tool-handlers manager)))
           (list-def (find :job_list definitions :key #'tool-definition-id))
           (run-def (find :job_run definitions :key #'tool-definition-id)))
      (is (equal '(:job_list :job_status :job_run)
                 (mapcar #'tool-definition-id definitions)))
      (let ((listed (execute-tool-call
                     executor
                     (make-tool-call :id "jl" :name :job_list :arguments nil)
                     (make-tool-execution-context :definition list-def))))
        (is (search "j1" listed))
        (is (search "j-sched" listed)))
      (job-manager-register manager "j3" (lambda (job) (declare (ignore job)) :ok))
      (let ((ran (execute-tool-call
                  executor
                  (make-tool-call :id "jr" :name :job_run
                                  :arguments (list :id "j3"))
                  (make-tool-execution-context :definition run-def))))
        (is (search "SETTLED" ran))))
    (let ((events (remove-if-not (lambda (event)
                                   (and (typep event 'extension-event)
                                        (eq :job (extension-event-kind event))))
                                 (session-log-events log))))
      (is (>= (length events) 5))
      (is (some (lambda (event)
                  (eq :registered (getf (extension-event-data event) :action)))
                events))
      (is (some (lambda (event)
                  (eq :settled (getf (extension-event-data event) :action)))
                events)))))

(test m15-managed-subagents-fork-capacity-depth-cancel-and-messaging
  (let* ((context (orchestration-test-echo-context))
         (manager (make-subagent-manager :max-active-subagents 4 :max-depth 1))
         (spec (make-standalone-subagent :id :worker :provider-id :echo :model "echo-model")))
    (is (equal '(:local :fork)
               (subagent-provider-ids (subagent-manager-providers manager))))
    (signals unknown-subagent-provider
      (subagent-manager-spawn manager "bad" "task" spec
                              :provider :missing :parent-context context))
    (let* ((handle (subagent-manager-spawn manager "alpha" "hello" spec
                                           :parent-context context
                                           :session-id "alpha-session"))
           (result (subagent-wait handle)))
      (is (eq handle (subagent-manager-find manager "alpha")))
      (is (eq handle (subagent-manager-find manager "alpha-session")))
      (is (equal '("alpha") (subagent-manager-names manager)))
      (is (equal '("alpha-session") (subagent-manager-session-ids manager)))
      (is (eq :settled (subagent-status handle)))
      (is (eq :ok (subagent-run-result-status result)))
      (is (string= "hello" (subagent-run-result-output result)))
      (is (string= "alpha" (subagent-run-result-name result)))
      (is (string= "alpha-session" (subagent-run-result-session-id result)))
      (is (= 0 (subagent-run-result-depth result)))
      (is (not (subagent-run-result-forked-p result)))
      (is (session-handle-closed-p (managed-subagent-session-handle handle)))
      (is (not (null (subagent-manager-find manager "alpha"))))
      (is (= 0 (subagent-manager-active-count manager)))
      (is (session-backend-exists-p (subagent-manager-backend manager)
                                    "alpha-session"))
      (let ((reader (open-session-handle (subagent-manager-backend manager)
                                         "alpha-session" :mode :read)))
        (is (string= "alpha"
                     (getf (session-handle-metadata reader) :subagent-name)))
        (is (some (lambda (event)
                    (and (stringp (message-content event))
                         (string= "hello" (message-content event))))
                  (session-log-model-messages (session-handle-log reader))))
        (session-handle-close reader)))
    (let* ((slow-context (make-effect-context))
           (provider (make-fake-provider
                      :id :echo
                      :responses (list '(:content "slow" :delay 0.15))))
           (handle (progn
                     (install-provider-registry
                      slow-context
                      (make-provider-registry :providers (list provider)))
                     (install-default-model-gateway slow-context)
                     (subagent-manager-spawn manager "message-target" "work" spec
                                             :parent-context slow-context)))
           (message (subagent-send-message handle "steer now" :delivery :steer))
           (result (subagent-wait handle)))
      (is (string= "steer now" (message-content message)))
      (is (eq :ok (subagent-run-result-status result)))
      (let ((reader (open-session-handle (subagent-manager-backend manager)
                                         (managed-subagent-session-id handle)
                                         :mode :read)))
        (is (some (lambda (event)
                    (and (typep event 'message-event)
                         (string= "steer now"
                                  (message-content (message-event-message event)))
                         (eq :steer (message-event-delivery event))))
                  (session-log-events (session-handle-log reader))))
        (session-handle-close reader)))
    (let* ((slow-context (make-effect-context))
           (provider (make-fake-provider
                      :id :echo
                      :responses (list '(:content "late" :delay 0.15)))))
      (install-provider-registry
       slow-context
       (make-provider-registry :providers (list provider)))
      (install-default-model-gateway slow-context)
      (let ((handle (subagent-manager-spawn manager "cancel-me" "late" spec
                                            :parent-context slow-context)))
        (subagent-cancel handle "stop now")
        (let ((result (subagent-wait handle)))
          (is (eq :cancelled (subagent-run-result-status result)))
          (is (typep (subagent-run-result-condition result) 'agent-cancelled))
          (is (eq :settled (subagent-status handle)))))
      (let ((handle (subagent-manager-spawn manager "interrupt-me" "late" spec
                                            :parent-context slow-context)))
        (subagent-interrupt handle "interrupt now")
        (is (managed-subagent-interrupted-p handle))
        (is (eq :cancelled (subagent-run-result-status (subagent-wait handle))))))
    (let ((child (subagent-manager-spawn manager "depth-1" "child" spec
                                         :parent-context context :parent-name "alpha")))
      (is (= 1 (managed-subagent-depth child)))
      (is (eq :ok (subagent-run-result-status (subagent-wait child))))
      (is (string= "alpha" (managed-subagent-parent-name child)))
      (signals subagent-depth-exceeded
        (subagent-manager-spawn manager "depth-2" "grand" spec
                                :parent-context context :parent-name "depth-1")))
    (signals duplicate-managed-subagent
      (subagent-manager-spawn manager "alpha" "dup" spec
                              :parent-context context)))
  (let* ((context (make-effect-context))
         (provider (make-fake-provider
                    :id :fake :responses (list '(:content "slow" :delay 0.15) "fast"))))
    (install-provider-registry
     context
     (make-provider-registry :providers (list provider)))
    (install-default-model-gateway context)
    (let* ((manager (make-subagent-manager :max-active-subagents 1 :max-depth 2))
           (spec (make-standalone-subagent :id :worker :provider-id :fake :model "test-model"))
           (first (subagent-manager-spawn manager "first" "one" spec
                                          :parent-context context)))
      (signals subagent-capacity-exceeded
        (subagent-manager-spawn manager "second" "two" spec
                                :parent-context context))
      (is (eq :ok (subagent-run-result-status (subagent-wait first))))
      (is (= 0 (subagent-manager-active-count manager)))
      (let ((second (subagent-manager-spawn manager "second" "two" spec
                                            :parent-context context)))
        (is (eq :ok (subagent-run-result-status (subagent-wait second)))))))
  ;; Fork history inheritance and independent session
  (let* ((backend (make-memory-session-backend))
         (parent (open-session-handle backend "parent-session" :mode :write)))
    (session-handle-append-event
     parent (make-message-event :message (make-user-message "parent question")))
    (session-handle-append-event
     parent (make-message-event :message (make-assistant-message "parent answer")))
    (session-handle-flush parent)
    (session-handle-close parent)
    (let* ((context (make-effect-context))
           (provider (make-fake-provider :id :fake :responses (list "forked reply")))
           (manager (make-subagent-manager :backend backend))
           (spec (make-standalone-subagent :id :forked-worker :provider-id :fake
                                :model "test-model")))
      (install-provider-registry
       context
       (make-provider-registry :providers (list provider)))
      (install-default-model-gateway context)
      (let* ((handle (subagent-manager-fork
                      manager "forked" "follow up" spec "parent-session"
                      :session-id "fork-session" :parent-context context))
             (result (subagent-wait handle)))
        (is (eq :ok (subagent-run-result-status result)))
        (is (string= "forked reply" (subagent-run-result-output result)))
        (is (subagent-run-result-forked-p result))
        (is (string= "parent-session"
                     (managed-subagent-forked-from handle)))
        (let ((fork-reader (open-session-handle backend "fork-session" :mode :read))
              (parent-reader (open-session-handle backend "parent-session" :mode :read)))
          (let ((lineage (session-lineage fork-reader)))
            (is (string= "parent-session" (getf lineage :forked-from)))
            (is (= 2 (getf lineage :fork-sequence))))
          (let ((fork-messages
                  (mapcar #'message-content
                          (session-log-model-messages (session-handle-log fork-reader))))
                (parent-messages
                  (mapcar #'message-content
                          (session-log-model-messages (session-handle-log parent-reader)))))
            (is (equal '("parent question" "parent answer" "follow up" "forked reply")
                       fork-messages))
            (is (equal '("parent question" "parent answer") parent-messages)))
          (session-handle-close fork-reader)
          (session-handle-close parent-reader))
        (signals invalid-subagent-execution
          (subagent-manager-fork manager "bad-fork" "x" spec "parent-session"
                                 :provider :local :session-id "bad-fork-session"
                                 :parent-context context)))))
  (let* ((context (make-effect-context))
         (provider (make-fake-provider :id :fake :responses (list '(:content "slow" :delay 0.15) "fast")))
         (manager (make-subagent-manager :max-active-subagents 4))
         (spec (make-standalone-subagent :id :worker :provider-id :fake :model "m")))
    (install-provider-registry
     context
     (make-provider-registry :providers (list provider)))
    (install-default-model-gateway context)
    (let ((handle (subagent-manager-spawn manager "unique" "task" spec
                                          :parent-context context
                                          :session-id "unique-session")))
      (signals duplicate-managed-subagent
        (subagent-manager-spawn manager "unique" "task" spec
                                :parent-context context))
      (signals duplicate-managed-subagent
        (subagent-manager-spawn manager "other" "task" spec
                                :parent-context context
                                :session-id "unique-session"))
      (subagent-wait handle))))

(test m15-workflow-durable-cancel-approval-and-resume
  (let* ((context (orchestration-test-echo-context))
         (log (make-session-log))
         (workflow (make-workflow
                    :id :durable-flow
                    :steps
                    (list
                     (make-workflow-step
                      :id :first :prompt "One {{input}}"
                      :output-parser (lambda (step output)
                                       (declare (ignore step))
                                       (list :length (length output))))
                     (make-workflow-step :id :second :prompt "Two {{previous}}"))))
         (factory (lambda (step prompt)
                    (declare (ignore step prompt))
                    (make-standalone-agent :context context
                                :provider-id :echo
                                :model "echo-model"))))
    (let* ((result (run-workflow workflow
                                 :input "alpha"
                                 :agent-factory factory
                                 :event-log log
                                 :run-id "durable-1"))
           (projected (project-workflow-run log "durable-1")))
      (is (eq :completed (workflow-run-result-stop-reason result)))
      (is (string= "durable-1" (workflow-run-result-run-id result)))
      (is (= 2 (length (workflow-run-result-step-results result))))
      (is (equal '(:length 9)
                 (workflow-step-result-structured-output
                  (first (workflow-run-result-step-results result)))))
      (is (equal '(:length 9)
                 (cdr (assoc :first (workflow-run-result-structured-outputs result)))))
      (is (eq :completed (getf projected :status)))
      (is (= 2 (length (getf projected :step-results))))
      (is (= 3 (getf projected :next-step-index)))
      (is (>= (length (ailh-workflow::workflow-extension-events log :run-id "durable-1")) 6))
      (let* ((encoded (encode-session-log log))
             (decoded (decode-session-log encoded)))
        (is (equal (project-workflow-runs log) (project-workflow-runs decoded)))
        (is (equal (project-workflow-runs log)
                   (project-workflow-runs decoded))))))
  ;; Cancellation after first step and durable resume
  (let* ((context (orchestration-test-echo-context))
         (log (make-session-log))
         (token (make-cancellation-token))
         (factory-calls 0)
         (factory (lambda (step prompt)
                    (declare (ignore step prompt))
                    (incf factory-calls)
                    (make-standalone-agent :context context
                                :provider-id :echo
                                :model "echo-model")))
         (workflow (make-workflow
                    :id :resume-flow
                    :steps
                    (list
                     (make-workflow-step
                      :id :one :prompt "First {{input}}"
                      :output-parser (lambda (step output)
                                       (declare (ignore step output))
                                       (cancel-cancellation-token token "stop after first")
                                       :cancel-now))
                     (make-workflow-step :id :two :prompt "Second {{previous}}"))))
         (cancelled (run-workflow workflow
                                  :input "start"
                                  :agent-factory factory
                                  :event-log log
                                  :run-id "resume-1"
                                  :cancellation-token token)))
    (is (eq :cancelled (workflow-run-result-stop-reason cancelled)))
    (is (typep (workflow-run-result-condition cancelled) 'workflow-cancelled))
    (is (= 1 (length (workflow-run-result-step-results cancelled))))
    (is (= 1 factory-calls))
    (let ((projected (project-workflow-run log "resume-1")))
      (is (eq :cancelled (getf projected :status)))
      (is (= 2 (getf projected :next-step-index))))
    (let* ((resumed (resume-workflow workflow
                                     :run-id "resume-1"
                                     :event-log log
                                     :agent-factory factory)))
      (is (eq :completed (workflow-run-result-stop-reason resumed)))
      (is (= 2 factory-calls))
      (let ((results (workflow-run-result-step-results resumed)))
        (is (= 2 (length results)))
        (is (equal '(:ok :ok) (mapcar #'workflow-step-result-status results)))
        (is (string= "First start"
                     (workflow-step-result-output (first results)))))
      (let ((projected (project-workflow-run log "resume-1")))
        (is (eq :completed (getf projected :status)))
        (is (= 3 (getf projected :next-step-index))))))
  ;; Approval boundary and resume
  (let* ((context (orchestration-test-echo-context))
         (log (make-session-log))
         (factory-calls 0)
         (factory (lambda (step prompt)
                    (declare (ignore step prompt))
                    (incf factory-calls)
                    (make-standalone-agent :context context
                                :provider-id :echo
                                :model "echo-model")))
         (workflow (make-workflow
                    :id :approval-flow
                    :steps
                    (list (make-workflow-step :id :first :prompt "First {{input}}")
                          (make-workflow-step :id :second :prompt "Second {{previous}}"))))
         (denied (run-workflow
                  workflow
                  :input "x"
                  :agent-factory factory
                  :event-log log
                  :run-id "approval-1"
                  :security-manager (default-security-manager)
                  :approval-hook (lambda (info)
                                   (values (not (eq :second (getf info :step-id)))
                                           "needs review")))))
    (is (eq :approval-denied (workflow-run-result-stop-reason denied)))
    (is (typep (workflow-run-result-condition denied)
               'workflow-approval-denied))
    (let ((results (workflow-run-result-step-results denied)))
      (is (= 2 (length results)))
      (is (equal '(:ok :denied) (mapcar #'workflow-step-result-status results)))
      (is (string= "needs review"
                   (workflow-approval-denied-reason
                    (workflow-step-result-condition (second results))))))
    (is (= 1 factory-calls))
    (is (eq :approval-denied
            (getf (project-workflow-run log "approval-1") :status)))
    (let ((resumed (resume-workflow
                    workflow
                    :run-id "approval-1"
                    :event-log log
                    :agent-factory factory
                    :security-manager (default-security-manager)
                    :approval-hook (lambda (info)
                                     (declare (ignore info))
                                     t))))
      (is (eq :completed (workflow-run-result-stop-reason resumed)))
      (is (= 2 factory-calls))
      (is (equal '(:ok :ok)
                 (mapcar #'workflow-step-result-status
                         (workflow-run-result-step-results resumed)))))))

(defclass m15-test-custom-tool-registry (tool-registry)
  ((scoped-count :initform 0
                 :accessor m15-test-tool-registry-scoped-count)))

(defmethod tool-registry-for-scope
    ((registry m15-test-custom-tool-registry) scope)
  (let ((result (make-instance 'm15-test-custom-tool-registry :scope scope)))
    (dolist (definition
             (tool-registry-definitions registry :include-scoped-p nil))
      (tool-registry-register result definition))
    (incf (m15-test-tool-registry-scoped-count registry))
    result))

(defclass m15-test-custom-provider-registry (provider-registry)
  ((scoped-count :initform 0
                 :accessor m15-test-provider-registry-scoped-count)))

(defmethod provider-registry-for-scope
    ((registry m15-test-custom-provider-registry) scope)
  (let ((result (make-instance 'm15-test-custom-provider-registry :scope scope)))
    (dolist (provider (provider-registry-providers registry))
      (provider-registry-register result provider))
    (incf (m15-test-provider-registry-scoped-count registry))
    result))

(defclass m15-test-mock-runtime ()
  ()
  (:documentation "Protocol-only runtime for managed subagent loop tests."))

(defmethod agent-runtime-run ((runtime m15-test-mock-runtime)
                              &key max-turns hooks cancellation-token
                                (initial-turn 1))
  (declare (ignore runtime max-turns hooks cancellation-token initial-turn))
  :mock-protocol-result)

(defclass m15-test-mock-agent-loop (ailh-agent-runtime:agent-loop)
  ((build-calls :initform '()
                :accessor m15-test-mock-agent-loop-build-calls)
   (run-calls :initform '()
              :accessor m15-test-mock-agent-loop-run-calls)
   (last-scope-tool :initform nil
                    :accessor m15-test-mock-agent-loop-last-scope-tool)))

(defmethod ailh-agent-runtime:agent-loop-build-runtime
    ((loop m15-test-mock-agent-loop) &rest arguments)
  (push (copy-list arguments)
        (m15-test-mock-agent-loop-build-calls loop))
  (setf (m15-test-mock-agent-loop-last-scope-tool loop)
        (tool-registry-find (getf arguments :tool-registry) :scope-tool))
  (make-instance 'm15-test-mock-runtime))

(defmethod ailh-agent-runtime:agent-loop-run
    ((loop m15-test-mock-agent-loop) runtime
     &key max-turns hooks cancellation-token (initial-turn 1))
  (declare (ignore runtime hooks cancellation-token initial-turn))
  (push (list :max-turns max-turns)
        (m15-test-mock-agent-loop-run-calls loop))
  (make-instance 'agent-run-result
                 :stop-reason :completed
                 :turns 1
                 :final-message (make-assistant-message "mock loop output")
                 :last-response :mock-response))

(test m15-managed-subagent-uses-injected-agent-loop-and-scoped-registries
  (let* ((provider (make-fake-provider :id :fake :responses (list "unused")))
         (context (make-effect-context))
         (provider-registry (make-instance 'm15-test-custom-provider-registry))
         (surface (make-scope :name :managed-surface))
         (local-tool (make-tool-definition :id :local-tool
                                           :description "Local tool."))
         (scope-tool (make-tool-definition :id :scope-tool
                                           :description "Scoped tool."))
         (tool-registry (make-instance 'm15-test-custom-tool-registry))
         (loop (make-instance 'm15-test-mock-agent-loop))
         (manager (make-subagent-manager
                   :agent-loop loop
                   :max-active-subagents 2
                   :max-depth 1))
         (spec (make-standalone-subagent
                :id :worker
                :provider-id :fake
                :model "test-model"
                :scope surface
                :tool-registry tool-registry
                :tool-executor (orchestration-test-echo-executor)
                :max-turns 2)))
    (provider-registry-register provider-registry provider)
    (install-provider-registry context provider-registry)
    (install-default-model-gateway context)
    (tool-registry-register tool-registry local-tool)
    (scope-register surface :tool :scope-tool scope-tool)
    (unwind-protect
         (let* ((handle (subagent-manager-spawn manager "worker" "work" spec
                                                :parent-context context))
                (result (subagent-wait handle))
                (build-args
                  (first (m15-test-mock-agent-loop-build-calls loop)))
                (run-scope (getf build-args :scope))
                (effective-registry (getf build-args :tool-registry))
                (child-registry
                  (context-provider-registry
                   (subagent-run-result-context result))))
           (is (eq :ok (subagent-run-result-status result)))
           (is (string= "mock loop output"
                        (subagent-run-result-output result)))
           (is (typep (subagent-run-result-agent result)
                      'm15-test-mock-runtime))
           (is (= 1 (length (m15-test-mock-agent-loop-run-calls loop))))
           (is (eq surface (scope-parent run-scope)))
           (is (= 1 (m15-test-tool-registry-scoped-count tool-registry)))
           (is (typep effective-registry 'm15-test-custom-tool-registry))
           (is (eq run-scope (tool-registry-scope effective-registry)))
           (is (eq local-tool
                   (tool-registry-find effective-registry :local-tool)))
           (is (eq scope-tool
                   (m15-test-mock-agent-loop-last-scope-tool loop)))
           (is (= 1 (m15-test-provider-registry-scoped-count provider-registry)))
           (is (typep child-registry 'm15-test-custom-provider-registry))
           (is (eq run-scope (provider-registry-scope child-registry))))
      (scope-dispose surface :signal-errors nil))))
