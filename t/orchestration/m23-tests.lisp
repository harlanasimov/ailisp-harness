(in-package #:ailh-tests)

(in-suite :ailh-orchestration-m23)

(defmacro m23-with-temp-dir ((directory) &body body)
  (let ((base (gensym "BASE"))
        (path (gensym "PATH")))
    `(let* ((,base (uiop:temporary-directory))
            (,path (merge-pathnames
                    (format nil "ailisp-harness-m23-~D-~D/"
                            (get-universal-time) (random 1000000))
                    (uiop:ensure-directory-pathname ,base))))
       (ensure-directories-exist ,path)
       (unwind-protect
            (let ((,directory (uiop:ensure-directory-pathname (truename ,path))))
              ,@body)
         (when (probe-file ,path)
           (uiop:delete-directory-tree
            (uiop:ensure-directory-pathname (truename ,path))
            :validate t :if-does-not-exist :ignore))))))

(defun m23-write-file (path text)
  (ensure-directories-exist path)
  (with-open-file (stream path
                          :direction :output
                          :if-exists :supersede
                          :if-does-not-exist :create
                          :external-format :utf-8)
    (write-string text stream))
  path)

(defun m23-write-skill (directory id content &key name keywords)
  (let ((path (merge-pathnames
               (make-pathname :name "skill" :type "sexp")
               (uiop:ensure-directory-pathname
                (merge-pathnames (format nil "~A/" id)
                                 (uiop:ensure-directory-pathname directory))))))
    (m23-write-file
     path
     (with-output-to-string (out)
       (format out "(:id :~A :name ~S :description ~S :instructions ~S :keywords ~S)~%"
               id (or name (string-upcase id))
               (format nil "~A skill." id)
               content keywords)))
    path))

(defun m23-write-workflow (directory id description steps)
  (let ((path (merge-pathnames
               (make-pathname :name "workflow" :type "sexp")
               (uiop:ensure-directory-pathname
                (merge-pathnames (format nil "~A/" id)
                                 (uiop:ensure-directory-pathname directory))))))
    (m23-write-file
     path
     (with-output-to-string (out)
       (format out "(:id :~A :description ~S :steps ~A)~%" id description steps)))
    path))

(defun m23-provider-context (provider)
  (let ((context (make-effect-context)))
    (install-provider-registry
     context
     (make-provider-registry :providers (list provider)))
    (install-default-model-gateway context)
    context))

(defclass m23-function-provider (llm-provider)
  ((responder :initarg :responder :reader m23-function-provider-responder)
   (requests :initform '() :accessor m23-function-provider-requests)))

(defmethod provider-complete ((provider m23-function-provider) request)
  (push request (m23-function-provider-requests provider))
  (funcall (m23-function-provider-responder provider) request))

(defun m23-latest-interaction-message (request)
  (find-if (lambda (message)
             (member (message-role message) '(:user :tool) :test #'eq))
           (reverse (completion-request-messages request))))

(defun m23-text-completion (request text)
  (make-completion-response
   :message (make-assistant-message text)
   :finish-reason :stop
   :model (completion-request-model request)))

(defun m23-tool-completion (request call-id name arguments)
  (make-completion-response
   :message (make-assistant-message
             ""
             :tool-calls (list (make-tool-call :id call-id
                                               :name name
                                               :arguments arguments)))
   :finish-reason :tool-calls
   :model (completion-request-model request)))

(defun m23-runtime-config (workspace &key (subagent-max-active 4)
                                           (subagent-max-depth 2)
                                           subagent-session-directory)
  (make-runtime-config
   :id "m23-test"
   :workspace-root workspace
   :workspace-directory workspace
   :subagent-max-active subagent-max-active
   :subagent-max-depth subagent-max-depth
   :subagent-session-directory subagent-session-directory
   :sandbox-mode :workspace-write
   :approval-policy :ask))

(defun m23-make-runtime (context config
                         &key skill-directories workflow-directories)
  (make-runtime
   :context context
   :config config
   :service-registry
   (make-test-runtime-services
    context config
    :skill-directories skill-directories
    :workflow-directories workflow-directories
    :context-budget
    (make-context-budget
     :context-window 32768
     :output-reserve 0
     :pressure-threshold 0.95
     :critical-threshold 0.99))))

(defun m23-make-profile (provider config &key (session-backend nil)
                                           (max-turns 12)
                                           skill-directories
                                           workflow-directories)
  (let* ((context (m23-provider-context provider))
         (kernel (make-kernel :context context))
         (runtime (m23-make-runtime
                   context config
                   :skill-directories skill-directories
                   :workflow-directories workflow-directories)))
    (make-headless-profile :id "m23-profile"
                           :context context
                           :kernel kernel
                           :session-backend (or session-backend
                                                (make-memory-session-backend))
                           :runtime runtime
                           :provider-id :fake
                           :model "m23-model"
                           :max-turns max-turns)))

(defun m23-make-control-host (provider config &key (event-limit 1024)
                                                skill-directories
                                                workflow-directories)
  (let* ((context (m23-provider-context provider))
         (runtime (m23-make-runtime
                   context config
                   :skill-directories skill-directories
                   :workflow-directories workflow-directories))
         (host (make-standalone-control-host
                :context context
                :agent-factory (runtime-make-agent-factory runtime)
                :event-limit event-limit)))
    (values host runtime context)))

(defun m23-run-agent (runtime context log prompt &key (max-turns 20))
  (let ((agent (runtime-create-agent
                runtime
                :context context
                :provider-id :fake
                :model "m23-model"
                :event-log log
                :system-prompt "M23 test system prompt."
                :max-turns max-turns)))
    (agent-inject-message agent prompt)
    (run-agent agent :max-turns max-turns)))

(defun m23-json-array-length (value)
  (if (json-array-p value)
      (length (json-array-items value))
      0))

(defun m23-tool-messages (log)
  (remove-if-not (lambda (message)
                   (eq (message-role message) :tool))
                 (session-log-model-messages log)))

(defun m23-tool-contents (log)
  (mapcar #'message-content (m23-tool-messages log)))

(defun m23-find-task (tasks id)
  (find id tasks :key (lambda (task) (getf task :id)) :test #'string=))

(defun m23-request-tool-content (request name)
  (let ((message (m23-latest-interaction-message request)))
    (and (eq (message-role message) :tool)
         (message-tool-name message)
         (string-equal name (message-tool-name message))
         (message-content message))))

(test m23-skill-catalog-layers-runtime-tool-reload-and-cli
  (m23-with-temp-dir (directory)
    (let ((adapter
            (ailh-platform:make-fake-runtime-adapter
             :environment
             (list (cons "HOME"
                         (namestring (merge-pathnames "home/" directory)))))))
      (ailh-platform:with-runtime-adapter (adapter)
        (let* ((workspace (merge-pathnames "workspace/" directory))
           (workspace-skills (merge-pathnames "skills/" workspace))
           (profile-skills (merge-pathnames "profile-skills/" directory)))
      (ensure-directories-exist workspace)
      (ensure-directories-exist profile-skills)
      (m23-write-skill workspace-skills "workspace-only"
                       "WORKSPACE_ONLY_INSTRUCTIONS" :keywords '(:alpha))
      (m23-write-skill workspace-skills "shared" "WORKSPACE_SHARED_INSTRUCTIONS")
      (m23-write-skill profile-skills "shared" "PROFILE_SHARED_INSTRUCTIONS")
      (m23-write-skill profile-skills "profile-only" "PROFILE_ONLY_INSTRUCTIONS")
      (let* ((provider
               (make-instance
                'm23-function-provider
                :id :fake
                :responder
                (lambda (request)
                  (let ((message (m23-latest-interaction-message request)))
                    (cond
                      ((and (eq (message-role message) :user)
                            (search "load shared" (message-content message)))
                       (m23-tool-completion request "skill-call-1" :skill
                                            (list :id "shared")))
                      ((and (eq (message-role message) :tool)
                            (search "Skill:" (message-content message)))
                       (m23-text-completion request "shared loaded"))
                      (t (m23-text-completion request "done")))))))
             (context (m23-provider-context provider))
             (config (m23-runtime-config workspace))
             (skill-directories (list profile-skills))
             (runtime nil))
        (unwind-protect
             (progn
               (setf runtime
                     (m23-make-runtime
                      context config
                      :skill-directories skill-directories))
               (let* ((registry (runtime-tool-registry runtime))
                      (report (runtime-orchestration-report runtime))
                      (skills (getf report :skills))
                      (catalog (runtime-skill-catalog runtime)))
                 (is (member :skill (tool-registry-ids registry)))
                 (dolist (tool-id (orchestration-tool-ids))
                   (is (member tool-id (tool-registry-ids registry))))
                 (is (= 3 (length (getf skills :ids))))
                 (is (member "SHARED" (getf skills :ids) :test #'string=))
                 (is (member "WORKSPACE-ONLY" (getf skills :ids) :test #'string=))
                 (is (member "PROFILE-ONLY" (getf skills :ids) :test #'string=))
                 (is (eq :profile (ailh-skills::skill-catalog-layer-of catalog :shared)))
                 (is (string= "PROFILE_SHARED_INSTRUCTIONS"
                              (skill-instructions (skill-catalog-find catalog :shared))))
                 (is (equal '(:project :profile)
                            (mapcar #'skill-layer-name
                                    (skill-catalog-layers catalog))))
                 (is (search "PROFILE_SHARED_INSTRUCTIONS"
                             (runtime-skill-text runtime "shared")))
                 (let* ((log (make-session-log)))
                   (m23-run-agent runtime context log "load shared" :max-turns 4)
                   (is (= 1 (length (m23-tool-messages log))))
                   (is (search "PROFILE_SHARED_INSTRUCTIONS"
                               (first (m23-tool-contents log))))
                   (let* ((state (project-orchestration-state log))
                          (skill-state (getf state :skill-catalog)))
                     (is (not (null skill-state)))
                     (is (> (getf skill-state :revision) 0))
                     (is (member :shared (getf skill-state :skill-ids)))
                     (is (member :workspace-only (getf skill-state :skill-ids)))
                     (is (member :profile-only (getf skill-state :skill-ids)))
                     (is (equal (project-orchestration-state log)
                                (project-orchestration-state
                                 (decode-session-log (encode-session-log log))))))))
               ;; Slash commands and reload through the runtime/cli host.
               (let* ((backend (make-memory-session-backend))
                      (profile (m23-make-profile
                                provider config
                                :session-backend backend
                                :skill-directories skill-directories)))
                 (unwind-protect
                      (progn
                        ;; Add a skill after runtime creation; reload must observe it.
                        (m23-write-skill profile-skills "late-skill"
                                         "LATE_SKILL_INSTRUCTIONS")
                        (multiple-value-bind (code output error)
                            (m21-cli-run
                             (list "chat" "--session" "m23-skills-session")
                             :profile profile
                             :interactive-p nil
                             :input (make-string-input-stream
                                     (format nil "/skill shared~%/skill reload~%/skill~%/quit~%")))
                          (declare (ignore error))
                          (is (= 0 code))
                          (is (search "PROFILE_SHARED_INSTRUCTIONS" output))
                          (is (search "Skill catalog reloaded:" output))
                          (is (search "LATE-SKILL" output)))
                        (multiple-value-bind (code output error)
                            (m21-cli-run (list "skills" "list")
                                         :profile profile
                                         :interactive-p nil)
                          (declare (ignore error))
                          (is (= 0 code))
                          (is (search "Skills:" output))
                          (is (search "SHARED" output))
                          (is (search "Skill layers:" output))
                          (is (search "Workflows:" output)))
                        (multiple-value-bind (code output error)
                            (m21-cli-run (list "skills" "reload")
                                         :profile profile
                                         :interactive-p nil)
                          (declare (ignore error))
                          (is (= 0 code))
                          (is (search "Skill catalog reloaded:" output)))
                        (multiple-value-bind (code output error)
                            (m21-cli-run (list "skills" "--json")
                                         :profile profile
                                         :interactive-p nil)
                          (declare (ignore error))
                          (is (= 0 code))
                          (is (search "workspace-only" (string-downcase output))))
                        (let ((control-provider
                                (make-instance 'm23-function-provider
                                               :id :fake
                                               :responder (lambda (request)
                                                            (m23-text-completion request "ok")))))
                          (multiple-value-bind (host host-runtime host-context)
                              (m23-make-control-host
                               control-provider config
                               :skill-directories skill-directories)
                            (declare (ignore host-context))
                            (unwind-protect
                                 (let* ((reload-result (control-host-reload-skills host))
                                        (orchestration (control-host-orchestration host))
                                        (capabilities (control-host-capabilities host)))
                                   (is (getf reload-result :reloaded-p))
                                   (let ((runtime-skills
                                           (getf (getf orchestration :runtime) :skills)))
                                     (is (member "LATE-SKILL" (getf runtime-skills :ids)
                                                 :test #'string=)))
                                   (is (member :orchestration/get
                                               (getf capabilities :methods)))
                                   (is (member :orchestration
                                               (getf capabilities :features))))
                              (ignore-errors (runtime-close host-runtime)))))
                        (ignore-errors (runtime-close (headless-profile-runtime profile)))))
          (when runtime (ignore-errors (runtime-close runtime))))))))))))

(test m23-planning-goal-task-and-job-tools-durable-projections
  (m23-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (provider
             (make-fake-provider
              :id :fake
              :responses
              (list
               (list :content "" :tool-calls
                     (list (list :id "c1" :name :todo_write
                                 :arguments
                                 (list :items
                                       (list (list :content "Analyze market" :status :pending)
                                             (list :content "Review risk" :status :pending))))))
               (list :content "" :tool-calls
                     (list (list :id "c2" :name :plan_enter
                                 :arguments (list :reason "draft plan"))))
               (list :content "" :tool-calls
                     (list (list :id "c3" :name :task_create
                                 :arguments (list :id "t1" :title "Analyze"))))
               (list :content "" :tool-calls
                     (list (list :id "c4" :name :task_create
                                 :arguments (list :id "t2" :title "Review"
                                                  :blocked_by (list "t1")))))
               (list :content "" :tool-calls
                     (list (list :id "c5" :name :task_query
                                 :arguments (list :ready_only t))))
               (list :content "" :tool-calls
                     (list (list :id "c6a" :name :task_update
                                 :arguments (list :id "t1" :expected_revision 1
                                                  :status "queued"))))
               (list :content "" :tool-calls
                     (list (list :id "c6b" :name :task_update
                                 :arguments (list :id "t1" :expected_revision 2
                                                  :status "assigned"))))
               (list :content "" :tool-calls
                     (list (list :id "c6c" :name :task_update
                                 :arguments (list :id "t1" :expected_revision 3
                                                  :status "running"))))
               (list :content "" :tool-calls
                     (list (list :id "c6d" :name :task_update
                                 :arguments (list :id "t1" :expected_revision 4
                                                  :status "completed"
                                                  :result (list :content "done")))))
               (list :content "" :tool-calls
                     (list (list :id "c7" :name :task_query
                                 :arguments (list :ready_only t))))
               (list :content "" :tool-calls
                     (list (list :id "c8" :name :goal_set
                                 :arguments (list :text "Ship M23" :id "goal-1"))))
               (list :content "" :tool-calls
                     (list (list :id "c9" :name :goal_continue
                                 :arguments (list :reason "next step"))))
               (list :content "" :tool-calls
                     (list (list :id "c10" :name :goal_get :arguments nil)))
               (list :content "" :tool-calls
                     (list (list :id "c11" :name :goal_complete
                                 :arguments (list :summary "done"))))
               (list :content "" :tool-calls
                     (list (list :id "c12" :name :exit_plan_mode
                                 :arguments (list :summary "ready"))))
               "planning complete")))
           (context (m23-provider-context provider))
           (runtime nil))
      (ensure-directories-exist workspace)
      (unwind-protect
           (let* ((config (m23-runtime-config workspace))
                  (runtime (setf runtime (m23-make-runtime context config)))
                  (log (make-session-log)))
             (runtime-register-job runtime "j1"
                                   (lambda (job)
                                     (job-emit-output job "j1-line")
                                     (format nil "j1-done"))
                                   :due-at 5 :output-limit 2)
             (runtime-register-job runtime "j2"
                                   (lambda (job)
                                     (declare (ignore job))
                                     :j2-result)
                                   :due-at 10)
             (is (equal '("j1" "j2")
                        (getf (runtime-orchestration-report runtime) :jobs)))
             (m23-run-agent runtime context log "plan the work" :max-turns 20)
             (let* ((state (project-orchestration-state log))
                    (todos (getf state :todos))
                    (plan (getf state :plan-mode))
                    (goal (getf state :goal))
                    (tasks (getf state :tasks))
                    (t1 (m23-find-task tasks "t1"))
                    (t2 (m23-find-task tasks "t2")))
               (is (= 2 (length todos)))
               (is (string= "Analyze market" (getf (first todos) :content)))
               (is (eq :pending (getf (first todos) :status)))
               (is (not (null plan)))
               (is (null (getf plan :enabled-p)))
               (is (string= "ready" (getf plan :summary)))
               (is (not (null goal)))
               (is (eq :completed (getf goal :status)))
               (is (string= "Ship M23" (getf goal :text)))
               (is (= 1 (or (getf goal :continuations) 0)))
               (is (string= "done" (getf goal :summary)))
               (is (= 2 (length tasks)))
               (is (eq :completed (getf t1 :status)))
               (is (= 5 (getf t1 :revision)))
               (is (eq :created (getf t2 :status)))
               (is (equal '("t1") (getf t2 :blocked-by)))
               (let ((contents (m23-tool-contents log)))
                 (is (some (lambda (content)
                             (and (search "t1 [CREATED]" content)
                                  (not (search "t2" content))))
                           contents))
                 (is (some (lambda (content)
                             (search "t2 [CREATED]" content))
                           contents))
                 (is (some (lambda (content)
                             (search "t1 [COMPLETED]" content))
                           contents))
                 (is (some (lambda (content)
                             (search "goal goal-1 [ACTIVE]" content))
                           contents))
                 (is (some (lambda (content)
                             (search "continuations=1" content))
                           contents))
                 (is (some (lambda (content)
                             (search "Plan mode exited." content))
                           contents)))
               (is (equal state
                          (project-orchestration-state
                           (decode-session-log (encode-session-log log))))))
             ;; Job tools over the same session log.
             (let* ((job-log (make-session-log))
                    (job-provider
                      (make-fake-provider
                       :id :fake
                       :responses
                       (list
                        (list :content "" :tool-calls
                              (list (list :id "jc1" :name :job_run_due
                                          :arguments (list :now 10))))
                        (list :content "" :tool-calls
                              (list (list :id "jc2" :name :job_status
                                          :arguments (list :id "j1"))))
                        (list :content "" :tool-calls
                              (list (list :id "jc3" :name :job_list :arguments nil)))
                        "jobs complete"))))
               (let ((job-context (m23-provider-context job-provider)))
                 (m23-run-agent runtime job-context job-log "run jobs" :max-turns 8)
                 (let ((contents (m23-tool-contents job-log))
                       (jobs (project-jobs job-log)))
                   (is (some (lambda (content)
                               (and (search "j1 [SETTLED]" content)
                                    (search "j2 [SETTLED]" content)))
                             contents))
                   (is (some (lambda (content)
                               (search "status=:SETTLED" content))
                             contents))
                   (is (some (lambda (content)
                               (search "output=(\"j1-line\")" content))
                             contents))
                   (is (= 2 (length jobs)))
                   (is (eq :settled (getf (find "j1" jobs
                                                :key (lambda (job) (getf job :id))
                                                :test #'string=)
                                          :status)))
                   (is (eq :settled (getf (find "j2" jobs
                                                :key (lambda (job) (getf job :id))
                                                :test #'string=)
                                          :status)))
                   (is (equal jobs
                              (project-jobs
                               (decode-session-log (encode-session-log job-log)))))))))
        (when runtime (ignore-errors (runtime-close runtime)))))))

(test m23-subagent-tools-bounds-fork-cancel-and-projections
  (m23-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (provider
             (make-instance
              'm23-function-provider
              :id :fake
              :responder
              (lambda (request)
                (let* ((message (m23-latest-interaction-message request))
                       (role (message-role message))
                       (content (or (message-content message) "")))
                  (cond
                    ((eq role :user)
                     (cond
                       ((search "spawn task" content)
                        (m23-tool-completion request "s1" :subagent_spawn
                                             (list :name "worker"
                                                   :task "child task"
                                                   :max_turns 2)))
                       ((search "fork task" content)
                        (m23-tool-completion request "s2" :subagent_fork
                                             (list :name "forked"
                                                   :task "child task"
                                                   :from_session_id "parent-session"
                                                   :max_turns 2)))
                       ((search "cancel task" content)
                        (m23-tool-completion request "s3" :subagent_spawn
                                             (list :name "slow"
                                                   :task "slow child"
                                                   :max_turns 2)))
                       ((search "depth task" content)
                        (m23-tool-completion request "s4" :subagent_spawn
                                             (list :name "bounded"
                                                   :task "nested spawn"
                                                   :max_turns 3)))
                       ((search "nested spawn" content)
                        (m23-tool-completion request "s5" :subagent_spawn
                                             (list :name "grand"
                                                   :task "child task"
                                                   :max_turns 2)))
                       ((search "child task" content)
                        (m23-text-completion request "child answer"))
                       ((search "slow child" content)
                        (sleep 0.25)
                        (m23-text-completion request "slow answer"))
                       (t (m23-text-completion request "ok"))))
                    ((eq role :tool)
                     (cond
                       ((or (search "exceeds limit" content)
                            (search "Subagent depth" content))
                        (m23-text-completion request "depth denied"))
                       ((search "result status=" content)
                        (m23-text-completion request "child done"))
                       ((search "Cancellation requested" content)
                        (m23-tool-completion request "s6" :subagent_wait
                                             (list :id "slow" :timeout 5)))
                       ((search "worker [" content)
                        (m23-tool-completion request "s7" :subagent_wait
                                             (list :id "worker" :timeout 5)))
                       ((search "forked [" content)
                        (m23-tool-completion request "s8" :subagent_wait
                                             (list :id "forked" :timeout 5)))
                       ((search "bounded [" content)
                        (m23-tool-completion request "s9" :subagent_wait
                                             (list :id "bounded" :timeout 5)))
                       ((search "slow [" content)
                        (m23-tool-completion request "s10" :subagent_cancel
                                             (list :id "slow" :reason "stop")))
                       (t (m23-text-completion request "ok"))))
                    (t (m23-text-completion request "ok")))))))
           (context (m23-provider-context provider))
           (config nil)
           (runtime nil))
      (ensure-directories-exist workspace)
      (setf config (m23-runtime-config workspace))
      (unwind-protect
           (let ((runtime (setf runtime (m23-make-runtime context config))))
             ;; Basic spawn, wait, list/status tool wiring and projection.
             (let* ((log (make-session-log)))
               (m23-run-agent runtime context log "spawn task" :max-turns 8)
               (let* ((contents (m23-tool-contents log))
                      (state (project-orchestration-state log))
                      (subagents (getf state :subagents))
                      (report-subagents
                        (getf (runtime-orchestration-report runtime) :subagents)))
                 (is (some (lambda (content)
                             (search "child answer" content))
                           contents))
                 (is (= 1 (length subagents)))
                 (is (string= "worker" (getf (first subagents) :name)))
                 (is (eq :ok (getf (first subagents) :status)))
                 (is (string= "child answer"
                              (getf (first subagents) :output-preview)))
                 (is (= 0 (getf report-subagents :active-count)))
                 (is (= 1 (length (getf report-subagents :handles))))
                 (is (equal state
                            (project-orchestration-state
                             (decode-session-log (encode-session-log log)))))))
             ;; Fork inherits durable parent history and gets an independent session.
             (let* ((manager (runtime-subagent-manager runtime))
                    (backend (subagent-manager-backend manager))
                    (parent (open-session-handle backend "parent-session" :mode :write)))
               (session-handle-append-event
                parent (make-message-event :message (make-user-message "parent question")))
               (session-handle-append-event
                parent (make-message-event :message (make-assistant-message "parent answer")))
               (session-handle-flush parent)
               (session-handle-close parent)
               (let* ((log (make-session-log)))
                 (m23-run-agent runtime context log "fork task" :max-turns 8)
                 (let* ((state (project-orchestration-state log))
                        (forked-entry (find "forked" (getf state :subagents)
                                            :key (lambda (entry) (getf entry :name))
                                            :test #'string=))
                        (handle (subagent-manager-find manager "forked"))
                        (reader (open-session-handle
                                 backend (managed-subagent-session-id handle)
                                 :mode :read)))
                   (unwind-protect
                        (progn
                          (is (not (null forked-entry)))
                          (is (getf forked-entry :forked-p))
                          (is (eq :ok (getf forked-entry :status)))
                          (is (string= "parent-session"
                                       (getf (session-lineage reader) :forked-from)))
                          (is (= 2 (getf (session-lineage reader) :fork-sequence)))
                          (let ((messages
                                  (mapcar #'message-content
                                          (session-log-model-messages
                                           (session-handle-log reader)))))
                            (is (member "parent question" messages :test #'string=))
                            (is (member "child answer" messages :test #'string=))))
                     (session-handle-close reader))))))
             ;; Cancel running child via tool; wait observes cancellation.
             (let* ((log (make-session-log)))
               (m23-run-agent runtime context log "cancel task" :max-turns 8)
               (let* ((state (project-orchestration-state log))
                      (slow (find "slow" (getf state :subagents)
                                  :key (lambda (entry) (getf entry :name))
                                  :test #'string=)))
                 (is (not (null slow)))
                 (is (member (getf slow :status) '(:cancelled :ok) :test #'eq))
                 (let ((handle (subagent-manager-find
                                (runtime-subagent-manager runtime) "slow")))
                   (is (eq :settled (managed-subagent-status handle)))
                   (is (eq :cancelled (subagent-run-result-status
                                       (managed-subagent-result handle)))))))
             ;; Nested spawn over max-depth is rejected and surfaced to parent.
             (let* ((depth-config (m23-runtime-config workspace :subagent-max-depth 0))
                    (depth-provider
                      (make-instance 'm23-function-provider
                                     :id :fake
                                     :responder
                                     (lambda (request)
                                       (let* ((message (m23-latest-interaction-message request))
                                              (role (message-role message))
                                              (content (or (message-content message) "")))
                                         (cond
                                           ((and (eq role :user)
                                                 (search "depth task" content))
                                            (m23-tool-completion
                                             request "d1" :subagent_spawn
                                             (list :name "bounded"
                                                   :task "nested spawn"
                                                   :max_turns 3)))
                                           ((and (eq role :user)
                                                 (search "nested spawn" content))
                                            (m23-tool-completion
                                             request "d2" :subagent_spawn
                                             (list :name "grand"
                                                   :task "child task"
                                                   :max_turns 2)))
                                           ((and (eq role :user)
                                                 (search "child task" content))
                                            (m23-text-completion request "child answer"))
                                           ((and (eq role :tool)
                                                 (search "exceeds limit" content))
                                            (m23-text-completion request "depth denied"))
                                           ((and (eq role :tool)
                                                 (search "result status=" content))
                                            (m23-text-completion request "child done"))
                                           ((and (eq role :tool)
                                                 (search "bounded [" content))
                                            (m23-tool-completion
                                             request "d3" :subagent_wait
                                             (list :id "bounded" :timeout 5)))
                                           (t (m23-text-completion request "ok"))))))))
               (let* ((depth-context (m23-provider-context depth-provider))
                      (depth-runtime (m23-make-runtime depth-context depth-config))
                      (log (make-session-log)))
                 (unwind-protect
                      (progn
                        (m23-run-agent depth-runtime depth-context log
                                       "depth task" :max-turns 8)
                        (let* ((state (project-orchestration-state log))
                               (subagents (getf state :subagents))
                               (manager (runtime-subagent-manager depth-runtime)))
                          (is (= 1 (length subagents)))
                          (is (string= "bounded" (getf (first subagents) :name)))
                          (is (string= "depth denied"
                                       (getf (first subagents) :output-preview)))
                          (is (null (subagent-manager-find manager "grand")))
                          (is (some (lambda (request)
                                      (let ((message (m23-latest-interaction-message request)))
                                        (and (eq (message-role message) :tool)
                                             (search "exceeds limit"
                                                     (message-content message)))))
                                    (m23-function-provider-requests depth-provider)))))
                   (ignore-errors (runtime-close depth-runtime)))))
        (when runtime (ignore-errors (runtime-close runtime)))))))

(test m23-workflow-descriptor-tool-cli-control-cancel-and-resume
  (m23-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (workspace-skills (merge-pathnames "skills/" workspace))
           (workspace-workflows (merge-pathnames "workflows/" workspace))
           (profile-workflows (merge-pathnames "profile-workflows/" directory))
           (sessions (merge-pathnames "sessions/" directory)))
      (ensure-directories-exist workspace)
      (ensure-directories-exist sessions)
      (m23-write-skill workspace-skills "shared" "WORKFLOW_SHARED_INSTRUCTIONS")
      (m23-write-workflow
       workspace-workflows "flow" "Workspace flow"
       "((:id :first :description \"First step\" :prompt \"First {{input}}\" :skill-id :shared)
         (:id :second :description \"Second step\" :prompt \"Second {{previous}}\"))")
      (m23-write-workflow
       workspace-workflows "extra" "Workspace only"
       "((:id :only :description \"Only step\" :prompt \"Only {{input}}\"))")
      (m23-write-workflow
       profile-workflows "flow" "Profile flow override"
       "((:id :first :description \"First profile step\" :prompt \"First {{input}}\" :skill-id :shared)
         (:id :second :description \"Second profile step\" :prompt \"Second {{previous}}\"))")
      (let* ((provider
               (make-instance
                'm23-function-provider
                :id :fake
                :responder
                (lambda (request)
                  (let* ((message (m23-latest-interaction-message request))
                         (role (message-role message))
                         (content (or (message-content message) "")))
                    (cond
                      ((eq role :user)
                       (cond
                         ((search "run flow" content)
                          (m23-tool-completion request "wf1" :workflow_run
                                               (list :id "flow" :input "x")))
                         ((search "First" content)
                          (m23-text-completion request "step-one"))
                         ((search "Second" content)
                          (m23-text-completion request "step-two"))
                         ((search "Only" content)
                          (m23-text-completion request "only-output"))
                         (t (m23-text-completion request "ok"))))
                      ((eq role :tool)
                       (if (search "workflow FLOW run" content)
                           (m23-text-completion request "flow done")
                           (m23-text-completion request "ok")))
                      (t (m23-text-completion request "ok")))))))
             (context (m23-provider-context provider))
             (config (m23-runtime-config workspace))
             (workflow-directories (list profile-workflows))
             (runtime nil))
        (unwind-protect
             (progn
               (setf runtime
                     (m23-make-runtime
                      context config
                      :workflow-directories workflow-directories))
               (let* ((report (runtime-orchestration-report runtime))
                      (workflows (getf report :workflows))
                      (definitions (getf workflows :definitions))
                      (flow (find "FLOW" definitions
                                  :key (lambda (entry) (getf entry :id))
                                  :test #'string=))
                      (extra (find "EXTRA" definitions
                                   :key (lambda (entry) (getf entry :id))
                                   :test #'string=)))
                 (is (not (null flow)))
                 (is (not (null extra)))
                 (is (string= "Profile flow override" (getf flow :description)))
                 (is (= 2 (getf flow :step-count)))
                 (is (= 1 (getf extra :step-count)))
                 (let* ((log (make-session-log)))
                   (m23-run-agent runtime context log "run flow" :max-turns 8)
                   (let* ((contents (m23-tool-contents log))
                          (state (project-orchestration-state log))
                          (runs (getf state :workflow-runs))
                          (run (first runs)))
                     (is (some (lambda (content)
                                 (and (search "workflow FLOW run" content)
                                      (search "status=COMPLETED" content)
                                      (search "steps=2" content)))
                               contents))
                     (is (some (lambda (content)
                                 (and (search "step-one" content)
                                      (search "step-two" content)))
                               contents))
                     (is (= 1 (length runs)))
                     (is (eq :completed (getf run :status)))
                     (is (= 3 (getf run :next-step-index)))
                     (is (= 2 (length (getf run :step-results))))
                     (is (>= (length (ailh-workflow::workflow-extension-events log)) 6))
                     (is (some (lambda (request)
                                 (some (lambda (message)
                                         (search "WORKFLOW_SHARED_INSTRUCTIONS"
                                                 (or (message-content message) "")))
                                       (completion-request-messages request)))
                               (m23-function-provider-requests provider)))
                     (is (equal state
                                (project-orchestration-state
                                 (decode-session-log (encode-session-log log)))))))
                 ;; Programmatic workflow: cancellation after step one and durable resume.
                 (let* ((token (make-cancellation-token))
                        (workflow
                          (make-workflow
                           :id :resume-flow
                           :steps
                           (list
                            (make-workflow-step
                             :id :one :prompt "First {{input}}"
                             :output-parser
                             (lambda (step output)
                               (declare (ignore step output))
                               (cancel-cancellation-token token "stop after first")
                               :cancelled-step))
                            (make-workflow-step
                             :id :two :prompt "Second {{previous}}"))))
                        (log (make-session-log)))
                   (runtime-register-workflow runtime workflow)
                   (let* ((cancelled
                            (run-orchestration-workflow
                             (runtime-orchestration runtime) :resume-flow
                             :input "start" :target log
                             :provider-id :fake :model "m23-model"
                             :cancellation-token token :run-id "resume-run"))
                          (cancelled-state (project-workflow-run log "resume-run")))
                     (is (eq :cancelled (workflow-run-result-stop-reason cancelled)))
                     (is (typep (workflow-run-result-condition cancelled)
                                'workflow-cancelled))
                     (is (= 1 (length (workflow-run-result-step-results cancelled))))
                     (is (eq :cancelled (getf cancelled-state :status)))
                     (is (= 2 (getf cancelled-state :next-step-index)))
                     (let* ((resumed
                              (resume-orchestration-workflow
                               (runtime-orchestration runtime) :resume-flow
                               :run-id "resume-run" :target log
                               :provider-id :fake :model "m23-model"))
                            (resumed-state (project-workflow-run log "resume-run")))
                       (is (eq :completed (workflow-run-result-stop-reason resumed)))
                       (is (= 2 (length (workflow-run-result-step-results resumed))))
                       (is (equal '(:ok :ok)
                                  (mapcar #'workflow-step-result-status
                                          (workflow-run-result-step-results resumed))))
                       (is (string= "step-one"
                                    (workflow-step-result-output
                                     (first (workflow-run-result-step-results resumed)))))
                       (is (eq :completed (getf resumed-state :status)))
                       (is (= 3 (getf resumed-state :next-step-index)))
                       (is (equal (project-workflow-runs log)
                                  (project-workflow-runs
                                   (decode-session-log
                                    (encode-session-log log))))))))
               ;; CLI and slash command workflow surfaces.
               (let* ((backend (make-file-session-backend :directory sessions))
                      (profile (m23-make-profile
                                provider config
                                :session-backend backend
                                :workflow-directories workflow-directories)))
                 (unwind-protect
                      (progn
                        (multiple-value-bind (code output error)
                            (m21-cli-run
                             (list "workflows" "list")
                             :profile profile :interactive-p nil)
                          (declare (ignore error))
                          (is (= 0 code))
                          (is (search "FLOW" output))
                          (is (search "Profile flow override" output))
                          (is (search "EXTRA" output)))
                        (multiple-value-bind (code output error)
                            (m21-cli-run
                             (list "workflows" "run" "flow"
                                   "--input" "x"
                                   "--run-id" "cli-flow-run"
                                   "--session" "wf-cli-session")
                             :profile profile :interactive-p nil)
                          (declare (ignore error))
                          (is (= 0 code))
                          (is (search "COMPLETED" output))
                          (is (search "cli-flow-run" output)))
                        (multiple-value-bind (code output error)
                            (m21-cli-run
                             (list "workflows" "status" "wf-cli-session"
                                   "--run-id" "cli-flow-run")
                             :profile profile :interactive-p nil)
                          (declare (ignore error))
                          (is (= 0 code))
                          (is (search "COMPLETED" output)))
                        (multiple-value-bind (code output error)
                            (m21-cli-run
                             (list "chat" "--session" "wf-slash-session")
                             :profile profile :interactive-p nil
                             :input (make-string-input-stream
                                     (format nil "/workflow list~%/workflow run flow x~%/workflow status~%/quit~%")))
                          (declare (ignore error))
                          (is (= 0 code))
                          (is (search "FLOW" output))
                          (is (search "status=COMPLETED" output))))
                   (ignore-errors (runtime-close (headless-profile-runtime profile)))))
               ;; Control protocol workflow/run + result projection.
               (let* ((control-provider
                        (make-instance 'm23-function-provider
                                       :id :fake
                                       :responder
                                       (lambda (request)
                                         (let* ((message (m23-latest-interaction-message request))
                                                (content (or (message-content message) "")))
                                           (cond
                                             ((and (eq (message-role message) :user)
                                                   (search "First" content))
                                              (m23-text-completion request "step-one"))
                                             ((and (eq (message-role message) :user)
                                                   (search "Second" content))
                                              (m23-text-completion request "step-two"))
                                             (t (m23-text-completion request "ok"))))))))
                      (multiple-value-bind (host host-runtime host-context)
                          (m23-make-control-host
                           control-provider config
                           :workflow-directories workflow-directories)
                        (declare (ignore host-context))
                        (unwind-protect
                             (let ((response
                                     (control-host-request
                                      host :orchestration/workflow/run
                                      :params (list :workflow-id "flow"
                                                    :input "x"
                                                    :session-id "ctrl-wf"
                                                    :provider-id :fake
                                                    :model "m23-model"
                                                    :run-id "ctrl-run"))))
                               (is (getf response :ok))
                               (let ((result (getf response :result)))
                                 (is (string= "ctrl-wf" (getf result :session-id)))
                                 (is (eq :completed (getf result :status)))
                                 (is (= 2 (length (getf result :steps)))))
                               (let* ((orchestration
                                        (control-host-request
                                         host :orchestration/get
                                         :params (list :session-id "ctrl-wf")))
                                      (state (getf (getf orchestration :result) :state)))
                                 (is (getf orchestration :ok))
                                 (is (eq :completed
                                         (getf (first (getf state :workflow-runs))
                                               :status)))))
                          (ignore-errors (runtime-close host-runtime)))))))
          (when runtime (ignore-errors (runtime-close runtime))))))))

(defun m23-orchestration-responder (request)
  (let* ((message (m23-latest-interaction-message request))
         (role (message-role message))
         (content (or (message-content message) "")))
    (cond
      ((eq role :user)
       (cond
         ((equal content "orchestration task")
          (m23-tool-completion request "e1" :skill (list :id "shared")))
         ((equal content "control task")
          (m23-tool-completion request "c1" :todo_write
                               (list :items
                                     (list (list :content "Control task"
                                                 :status :pending)))))
         ((search "child task" content)
          (m23-text-completion request "child answer"))
         ((search "First" content)
          (m23-text-completion request "step-one"))
         ((search "Second" content)
          (m23-text-completion request "step-two"))
         (t (m23-text-completion request "ok"))))
      ((eq role :tool)
       (cond
         ((search "Skill:" content)
          (m23-tool-completion
           request "e2" :todo_write
           (list :items
                 (list (list :content "Analyze market" :status :pending)
                       (list :content "Review risk" :status :pending)))))
         ((search "Wrote " content)
          (m23-tool-completion request "e3" :plan_enter
                               (list :reason "M23 plan")))
         ((search "Plan mode entered." content)
          (m23-tool-completion request "e4" :task_create
                               (list :id "t1" :title "Analyze")))
         ((search "t1 [CREATED]" content)
          (m23-tool-completion request "e5" :task_create
                               (list :id "t2" :title "Review"
                                     :blocked_by (list "t1"))))
         ((search "t2 [CREATED]" content)
          (m23-tool-completion request "e6a" :task_update
                               (list :id "t1" :expected_revision 1
                                     :status "queued")))
         ((search "t1 [QUEUED]" content)
          (m23-tool-completion request "e6b" :task_update
                               (list :id "t1" :expected_revision 2
                                     :status "assigned")))
         ((search "t1 [ASSIGNED]" content)
          (m23-tool-completion request "e6c" :task_update
                               (list :id "t1" :expected_revision 3
                                     :status "running")))
         ((search "t1 [RUNNING]" content)
          (m23-tool-completion request "e6d" :task_update
                               (list :id "t1" :expected_revision 4
                                     :status "completed"
                                     :result (list :content "done"))))
         ((search "t1 [COMPLETED]" content)
          (m23-tool-completion request "e7" :goal_set
                               (list :text "Ship M23" :id "goal-1")))
         ((search "goal " content)
          (m23-tool-completion request "e8" :job_run_due
                               (list :now 10)))
         ((search "j1 [SETTLED]" content)
          (m23-tool-completion request "e9" :subagent_spawn
                               (list :name "worker" :task "child task"
                                     :max_turns 2)))
         ((search "result status=" content)
          (m23-tool-completion request "e10" :workflow_run
                               (list :id "flow" :input "x")))
         ((search "worker [" content)
          (m23-tool-completion request "e11" :subagent_wait
                               (list :id "worker" :timeout 5)))
         ((search "workflow FLOW run" content)
          (m23-tool-completion request "e12" :exit_plan_mode
                               (list :summary "ready")))
         ((search "Plan mode exited." content)
          (m23-text-completion request "orchestration complete"))
         ((equal content "Wrote 1 todo item.")
          (m23-tool-completion request "c2" :plan_enter
                               (list :reason "control plan")))
         (t (m23-text-completion request "ok"))))
      (t (m23-text-completion request "ok")))))

(test m23-end-to-end-orchestration-ndjson-control-and-tui-projection
  (m23-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (sessions (merge-pathnames "sessions/" directory))
           (workspace-skills (merge-pathnames "skills/" workspace))
           (workspace-workflows (merge-pathnames "workflows/" workspace)))
      (ensure-directories-exist workspace)
      (ensure-directories-exist sessions)
      (m23-write-skill workspace-skills "shared" "E2E_SHARED_INSTRUCTIONS")
      (m23-write-workflow
       workspace-workflows "flow" "End-to-end flow"
       "((:id :first :description \"First\" :prompt \"First {{input}}\")
         (:id :second :description \"Second\" :prompt \"Second {{previous}}\"))")
      (let* ((config (m23-runtime-config workspace))
             (provider
               (make-instance 'm23-function-provider
                              :id :fake
                              :responder #'m23-orchestration-responder))
             (backend (make-file-session-backend :directory sessions))
             (profile (m23-make-profile provider config
                                        :session-backend backend
                                        :max-turns 24)))
        (unwind-protect
             (progn
               (runtime-register-job (headless-profile-runtime profile) "j1"
                                     (lambda (job)
                                       (job-emit-output job "e2e-job-output")
                                       "e2e-result")
                                     :due-at 5)
               (multiple-value-bind (code output error)
                   (m21-cli-run
                    (list "run" "--json" "--session" "m23-e2e"
                          "orchestration" "task")
                    :profile profile :interactive-p nil)
                 (declare (ignore error))
                 (is (= 0 code))
                 (let* ((lines (m22-json-lines output))
                        (types (m22-json-event-types lines))
                        (finished (find "run.finished" lines
                                        :key (lambda (line)
                                               (json-object-get line "type"))
                                        :test #'string=))
                        (orchestration-events
                          (remove-if-not
                           (lambda (line)
                             (string= "orchestration.updated"
                                      (json-object-get line "type")))
                           lines)))
                   (is (member "orchestration.updated" types :test #'string=))
                   (is (member "tool.finished" types :test #'string=))
                   (is (member "run.finished" types :test #'string=))
                   (is (>= (length orchestration-events) 5))
                   (is (string= "orchestration complete"
                                (json-object-get
                                 (json-object-get finished "data")
                                 "final_message")))
                   (let* ((event (car (last orchestration-events)))
                          (state (json-object-get
                                  (json-object-get event "data") "state")))
                     (is (not (null state)))
                     (is (= 2 (m23-json-array-length (json-object-get state "todos"))))
                     (is (= 2 (m23-json-array-length (json-object-get state "tasks"))))
                     (is (= 1 (m23-json-array-length (json-object-get state "jobs"))))
                     (is (= 1 (m23-json-array-length (json-object-get state "subagents"))))
                     (is (= 1 (m23-json-array-length (json-object-get state "workflow_runs")))))))
               ;; Durable file session projections survive the CLI run.
               (let* ((handle (open-session-handle backend "m23-e2e" :mode :read)))
                 (unwind-protect
                      (let* ((state (project-orchestration-state handle))
                             (todos (getf state :todos))
                             (plan (getf state :plan-mode))
                             (goal (getf state :goal))
                             (tasks (getf state :tasks))
                             (t1 (m23-find-task tasks "t1"))
                             (t2 (m23-find-task tasks "t2"))
                             (jobs (getf state :jobs))
                             (subagents (getf state :subagents))
                             (runs (getf state :workflow-runs))
                             (skill-state (getf state :skill-catalog)))
                        (is (= 2 (length todos)))
                        (is (null (getf plan :enabled-p)))
                        (is (string= "ready" (getf plan :summary)))
                        (is (eq :active (getf goal :status)))
                        (is (string= "Ship M23" (getf goal :text)))
                        (is (= 2 (length tasks)))
                        (is (eq :completed (getf t1 :status)))
                        (is (= 5 (getf t1 :revision)))
                        (is (eq :created (getf t2 :status)))
                        (is (equal '("t1") (getf t2 :blocked-by)))
                        (is (= 1 (length jobs)))
                        (is (eq :settled (getf (first jobs) :status)))
                        (is (string= "e2e-result"
                                     (getf (first jobs) :result-summary)))
                        (is (= 1 (length subagents)))
                        (is (string= "worker" (getf (first subagents) :name)))
                        (is (eq :ok (getf (first subagents) :status)))
                        (is (string= "child answer"
                                     (getf (first subagents) :output-preview)))
                        (is (= 1 (length runs)))
                        (is (eq :completed (getf (first runs) :status)))
                        (is (= 2 (length (getf (first runs) :step-results))))
                        (is (not (null skill-state)))
                        (is (member :shared (getf skill-state :skill-ids)))
                        (is (equal state
                                   (project-orchestration-state
                                    (decode-session-log
                                     (encode-session-log
                                      (session-handle-log handle)))))))
                   (session-handle-close handle)))
               ;; CLI orchestration view and slash commands.
               (multiple-value-bind (code output error)
                   (m21-cli-run
                    (list "orchestration" "--session" "m23-e2e")
                    :profile profile :interactive-p nil)
                 (declare (ignore error))
                 (is (= 0 code))
                 (is (search "Plan mode: off" output))
                 (is (search "Todos (2)" output))
                 (is (search "Tasks (2)" output))
                 (is (search "Jobs (1)" output))
                 (is (search "Workflow runs (1)" output))
                 (is (search "Subagents (1)" output))
                 (is (search "Injected skill catalog:" output)))
               (multiple-value-bind (code output error)
                   (m21-cli-run
                    (list "chat" "--session" "m23-slash")
                    :profile profile :interactive-p nil
                    :input (make-string-input-stream
                            (format nil "/plan enter~%/todos add check~%/goal Ship slash~%/tasks~%/jobs~%/subagents~%/skill shared~%/orchestration~%/quit~%")))
                 (declare (ignore error))
                 (is (= 0 code))
                 (is (search "Plan mode entered." output))
                 (is (search "check" output))
                 (is (search "Goal set: Ship slash" output))
                 (is (search "E2E_SHARED_INSTRUCTIONS" output))
                 (is (search "Plan mode: on" output))
                 (is (search "Todos (1)" output))
                 (is (search "Goal: goal" output)))
               ;; Control protocol orchestration projection, capabilities, and TUI.
               (let* ((control-provider
                        (make-instance
                         'm23-function-provider
                         :id :fake
                         :responder
                         (lambda (request)
                           (let* ((message (m23-latest-interaction-message request))
                                  (role (message-role message))
                                  (content (or (message-content message) "")))
                             (cond
                               ((and (eq role :user)
                                     (equal content "control task"))
                                (m23-tool-completion
                                 request "ctrl1" :todo_write
                                 (list :items
                                       (list (list :content "Control task"
                                                   :status :pending)))))
                               ((and (eq role :tool)
                                     (equal content "Wrote 1 todo item."))
                                (m23-tool-completion
                                 request "ctrl2" :plan_enter
                                 (list :reason "control plan")))
                               ((and (eq role :tool)
                                     (equal content "Plan mode entered."))
                                (m23-text-completion request "control complete"))
                               (t (m23-text-completion request "ok")))))))
                      (memory-config (m23-runtime-config workspace)))
                 (multiple-value-bind (host host-runtime host-context)
                     (m23-make-control-host control-provider memory-config)
                   (declare (ignore host-context))
                   (unwind-protect
                        (let* ((capabilities (control-host-capabilities host))
                               (snapshot (control-host-snapshot host)))
                          (is (member :orchestration/get
                                      (getf capabilities :methods)))
                          (is (member :orchestration/workflow/run
                                      (getf capabilities :methods)))
                          (let ((features (getf capabilities :features)))
                            (dolist (feature '(:orchestration :skill-catalog :tasks
                                               :jobs :subagents :workflows
                                               :workflow-runs))
                              (is (member feature features :test #'eq))))
                          (is (not (null (getf snapshot :orchestration))))
                          (control-host-create-agent host
                                                     :id "m23-control"
                                                     :session-id "m23-control-session"
                                                     :provider-id :fake
                                                     :model "m23-model")
                          (let* ((cursor (control-host-current-cursor host))
                                 (started (control-host-start-agent-prompt
                                           host "m23-control" "control task"))
                                 (run-id (getf started :run-id))
                                 (session-id (getf started :session-id)))
                            (multiple-value-bind (timed-events finished)
                                (m21-collect-until-finished host cursor run-id)
                              (is (string= "control complete"
                                           (getf (getf finished :data) :final-message)))
                              (is (member :orchestration.updated
                                          (m21-event-types timed-events)))
                              (let* ((projection
                                       (control-host-session-projection
                                        host session-id))
                                     (detail
                                       (control-host-session-detail host session-id))
                                     (detail-state (getf detail :orchestration)))
                                (is (not (null projection)))
                                (is (not (null detail)))
                                (is (getf (getf detail-state :plan-mode) :enabled-p))
                                (is (= 1 (length (getf detail-state :todos)))))
                            (let* ((response
                                     (control-host-request
                                      host :orchestration/get
                                      :params (list :agent-id "m23-control")))
                                   (state (getf (getf response :result) :state))
                                   (tui-output (make-string-output-stream))
                                   (tui-error (make-string-output-stream))
                                   (tui (make-cli-tui
                                         :input (make-string-input-stream "")
                                         :output tui-output
                                         :error-output tui-error
                                         :interactive-p t
                                         :tty-p t
                                         :ansi-p nil)))
                              (is (getf response :ok))
                              (is (getf (getf state :plan-mode) :enabled-p))
                              (is (= 1 (length (getf state :todos))))
                              (cli-render-event
                               tui
                               (list :type :orchestration.updated
                                     :data (list :state state)))
                              (let ((status (cli-tui-status-string tui)))
                                (is (search "plan=on" status))
                                (is (search "todos=1" status))
                                (is (search "tasks=0" status))
                                (is (search "subagents=0" status)))
                              (is (search "[orchestration]"
                                          (cli-tui-snapshot tui :max-lines 20)))
                              (ignore-errors
                                (get-output-stream-string tui-error))))
                            (let ((subagents-response
                                    (control-host-request
                                     host :orchestration/subagents)))
                              (is (getf subagents-response :ok))
                              (is (listp (getf subagents-response :result))))))
                     (ignore-errors (runtime-close host-runtime))))))
          (ignore-errors (runtime-close (headless-profile-runtime profile))))))))
