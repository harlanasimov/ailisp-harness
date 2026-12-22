(in-package #:lisp-harness.orchestration)

;;; M23 orchestration productization: runtime catalog, tools, jobs, subagents, workflows

(defparameter +orchestration-runtime-context-key+
  :lisp-harness.orchestration/runtime
  "Kernel context key for the assembled <ORCHESTRATION-RUNTIME>.")

(defclass <orchestration-session-state> ()
  ((target :initarg :target :reader orchestration-session-target)
   (task-store :initarg :task-store :reader orchestration-session-task-store)
   (job-manager :initarg :job-manager :reader orchestration-session-job-manager)
   (job-templates :initform (make-hash-table :test #'equal)
                  :reader orchestration-session-job-templates))
  (:documentation "Lazy per-session task/job state over a session log or handle."))

(defclass <orchestration-runtime> ()
  ((context :initarg :context :initform nil :reader orchestration-runtime-context)
   (tool-registry :initarg :tool-registry :initform nil
                  :reader orchestration-runtime-tool-registry)
   (tool-executor :initarg :tool-executor :initform nil
                  :reader orchestration-runtime-tool-executor)
   (skill-catalog :initarg :skill-catalog :initform nil
                  :reader orchestration-runtime-skill-catalog)
   (workflow-registry :initarg :workflow-registry :initform nil
                      :reader orchestration-runtime-workflow-registry)
   (subagent-manager :initarg :subagent-manager :initform nil
                     :reader orchestration-runtime-subagent-manager)
   (workflow-agent-factory :initarg :workflow-agent-factory
                           :initform nil
                           :accessor orchestration-runtime-workflow-agent-factory)
   (job-templates :initform '() :accessor %orchestration-job-templates)
   (session-states :initform (make-hash-table :test #'eq)
                   :reader %orchestration-session-states))
  (:documentation "Runtime-level orchestration components and product tool wiring."))

(defun make-orchestration-runtime (&key context tool-registry tool-executor
                                         skill-catalog workflow-registry
                                         subagent-manager workflow-agent-factory)
  "Create an <ORCHESTRATION-RUNTIME> with explicit components."
  (make-instance '<orchestration-runtime>
                 :context context
                 :tool-registry tool-registry
                 :tool-executor tool-executor
                 :skill-catalog skill-catalog
                 :workflow-registry workflow-registry
                 :subagent-manager subagent-manager
                 :workflow-agent-factory workflow-agent-factory))

(defun install-orchestration-runtime (context orchestration-runtime)
  "Install ORCHESTRATION-RUNTIME in CONTEXT and return it."
  (check-type context <context>)
  (check-type orchestration-runtime <orchestration-runtime>)
  (context-set context +orchestration-runtime-context-key+ orchestration-runtime))

(defun context-orchestration-runtime (context)
  "Return the <ORCHESTRATION-RUNTIME> installed in CONTEXT, or NIL."
  (check-type context <context>)
  (let ((value (context-get context +orchestration-runtime-context-key+ nil)))
    (and (typep value '<orchestration-runtime>) value)))

;;; IDs and projection helpers

(defun %product-symbol-name (value)
  (cond
    ((stringp value) value)
    ((symbolp value) (symbol-name value))
    (t (princ-to-string value))))

(defun %product-name-string (value)
  (string-upcase (%product-symbol-name value)))

(defun %product-keyword-id (value)
  (cond
    ((null value) nil)
    ((keywordp value) value)
    ((symbolp value) (intern (string-upcase (symbol-name value)) :keyword))
    ((stringp value)
     (let ((trimmed (string-trim '(#\Space #\Tab #\Return #\Newline)
                                 (string-left-trim ":" value))))
       (unless (plusp (length trimmed))
         (error 'invalid-orchestration-target :reason "Identifier string is empty."))
       (intern (string-upcase trimmed) :keyword)))
    (t (error 'invalid-orchestration-target
              :reason (format nil "Identifier must be a string or symbol, got ~S."
                              value)))))

(defun %product-parse-status (value)
  (cond
    ((keywordp value) value)
    ((stringp value)
     (intern (string-upcase (substitute #\- #\_ (string-trim '(#\Space #\Tab) value)))
             :keyword))
    ((symbolp value) (intern (string-upcase (symbol-name value)) :keyword))
    (t nil)))

(defun %product-render-condition (condition)
  (and condition (format nil "~A" condition)))

(defun %product-entry-path (directory id suffix)
  (merge-pathnames
   (format nil "~A/~A" id suffix)
   (uiop:ensure-directory-pathname directory)))

;;; Workflow descriptor files

(defun %workflow-descriptor-invalid (reason)
  (error 'invalid-workflow :reason reason))

(defun %workflow-descriptor-plist-p (value)
  (and (%proper-list-p value) (evenp (length value))))

(defun %workflow-descriptor-symbol (value description)
  (cond
    ((keywordp value) value)
    ((symbolp value) (intern (string-upcase (symbol-name value)) :keyword))
    ((stringp value)
     (let ((trimmed (string-left-trim ":" value)))
       (unless (plusp (length trimmed))
         (%workflow-descriptor-invalid
          (format nil "~A must be a non-empty symbol or string, got ~S." description value)))
       (intern (string-upcase trimmed) :keyword)))
    (t (%workflow-descriptor-invalid
        (format nil "~A must be a symbol or string, got ~S." description value)))))

(defun %workflow-descriptor-id (value description)
  (unless value
    (%workflow-descriptor-invalid (format nil "~A is required." description)))
  (%workflow-descriptor-symbol value description))

(defun %validate-descriptor-keys (plist allowed description)
  (unless (%workflow-descriptor-plist-p plist)
    (%workflow-descriptor-invalid
     (format nil "~A must be an even-length property list, got ~S." description plist)))
  (loop for (key nil) on plist by #'cddr
        do (unless (keywordp key)
             (%workflow-descriptor-invalid
              (format nil "~A key ~S must be a keyword." description key)))
           (unless (member key allowed :test #'eq)
             (%workflow-descriptor-invalid
              (format nil "Unknown ~A key ~S." description key))))
  plist)

(defun %read-workflow-sexp (pathname)
  (handler-case
      (with-open-file (stream pathname :direction :input :external-format :utf-8)
        (with-standard-io-syntax
          (let ((*read-eval* nil)
                (*package* (find-package '#:keyword))
                (*readtable* (copy-readtable nil))
                (eof (gensym "EOF")))
            (let ((form (read stream nil eof)))
              (when (eq form eof)
                (%workflow-descriptor-invalid
                 (format nil "Workflow descriptor ~A is empty." (namestring pathname))))
              (unless (eq (read stream nil eof) eof)
                (%workflow-descriptor-invalid
                 (format nil "Workflow descriptor ~A has trailing data." (namestring pathname))))
              form))))
    (invalid-workflow (condition) (error condition))
    (error (condition)
      (%workflow-descriptor-invalid
       (format nil "Could not read workflow descriptor ~A: ~A"
               (namestring pathname) condition)))))

(defparameter +workflow-descriptor-keys+
  '(:id :description :steps :metadata :max-turns))

(defparameter +workflow-step-descriptor-keys+
  '(:id :description :prompt :skill-id :max-turns :metadata))

(defun %runtime-description-value (value description)
  (unless (stringp value)
    (%workflow-descriptor-invalid (format nil "~A must be a string, got ~S." description value)))
  value)

(defun %workflow-step-from-descriptor (step)
  (%validate-descriptor-keys step +workflow-step-descriptor-keys+
                             "Workflow step descriptor")
  (make-workflow-step
   :id (%workflow-descriptor-id (getf step :id) "Workflow step :ID")
   :description (%runtime-description-value (getf step :description "") "Workflow step description")
   :prompt (let ((prompt (getf step :prompt)))
             (unless (and (stringp prompt) (plusp (length prompt)))
               (%workflow-descriptor-invalid
                "Workflow step :PROMPT must be a non-empty string."))
             prompt)
   :skill-id (let ((skill-id (getf step :skill-id)))
               (and skill-id (%workflow-descriptor-symbol skill-id "Workflow step :SKILL-ID")))
   :max-turns (getf step :max-turns)
   :metadata (let ((metadata (getf step :metadata)))
               (unless (or (null metadata) (%workflow-descriptor-plist-p metadata))
                 (%workflow-descriptor-invalid
                  "Workflow step :METADATA must be a property list."))
               metadata)))

(defun workflow-from-descriptor (descriptor)
  (%validate-descriptor-keys descriptor +workflow-descriptor-keys+
                             "Workflow descriptor")
  (let ((steps (getf descriptor :steps)))
    (unless (and (%proper-list-p steps) steps)
      (%workflow-descriptor-invalid
       "Workflow :STEPS must be a non-empty list of step descriptors."))
    (make-workflow
     :id (%workflow-descriptor-id (getf descriptor :id) "Workflow :ID")
     :description (%runtime-description-value (getf descriptor :description "")
                                               "Workflow :DESCRIPTION")
     :steps (mapcar #'%workflow-step-from-descriptor steps)
     :metadata (let ((metadata (getf descriptor :metadata)))
                 (unless (or (null metadata) (%workflow-descriptor-plist-p metadata))
                   (%workflow-descriptor-invalid
                    "Workflow :METADATA must be a property list."))
                 metadata)
     :max-turns (getf descriptor :max-turns))))

(defun load-workflow-file (pathname)
  "Load and validate one safe S-expression workflow descriptor file."
  (workflow-from-descriptor (%read-workflow-sexp pathname)))

(defun discover-workflow-files (directory)
  "Discover workflow.sexp descriptors in immediate subdirectories of DIRECTORY."
  (unless (or (stringp directory) (pathnamep directory))
    (%workflow-descriptor-invalid
     (format nil "Workflow directory must be a string or pathname, got ~S." directory)))
  (handler-case
      (let ((root (uiop:ensure-directory-pathname directory)))
        (if (probe-file root)
            (sort (loop for subdirectory in (uiop:subdirectories root)
                        for manifest = (merge-pathnames "workflow.sexp" subdirectory)
                        when (probe-file manifest)
                          collect manifest)
                  #'string< :key #'namestring)
            '()))
    (error (condition)
      (%workflow-descriptor-invalid
       (format nil "Could not scan workflow directory ~A: ~A" directory condition)))))

(defun %load-workflow-file-safe (path)
  (handler-case (load-workflow-file path)
    (error (condition)
      (%workflow-descriptor-invalid
       (format nil "Could not load workflow ~A: ~A" (namestring path) condition)))))

(defun load-workflow-registry (directories &key (registry (make-workflow-registry)))
  "Load workflow descriptors from DIRECTORIES into REGISTRY.

Later directories override earlier definitions for the same workflow id.
Returns REGISTRY."
  (check-type registry <workflow-registry>)
  (dolist (directory directories registry)
    (dolist (file (discover-workflow-files directory))
      (let ((workflow (%load-workflow-file-safe file)))
        (ignore-errors (workflow-registry-remove registry (workflow-id workflow)))
        (workflow-registry-register registry workflow)))))

;;; Skill catalog helpers

(defun orchestration-reload-skill-catalog (orchestration-runtime)
  "Reload the runtime skill catalog and return ORCHESTRATION-RUNTIME."
  (check-type orchestration-runtime <orchestration-runtime>)
  (let ((catalog (orchestration-runtime-skill-catalog orchestration-runtime)))
    (when catalog
      (skill-catalog-reload catalog)))
  orchestration-runtime)

(defun orchestration-inject-skill-catalog (orchestration-runtime target
                                           &key force)
  "Inject the runtime catalog into TARGET when it has skills; return event or NIL."
  (check-type orchestration-runtime <orchestration-runtime>)
  (let ((catalog (orchestration-runtime-skill-catalog orchestration-runtime)))
    (when (and catalog (skill-catalog-skills catalog))
      (inject-skill-catalog catalog target :force force))))

;;; Job templates and session state

(defun %sync-job-templates (orchestration-runtime state)
  (let ((manager (orchestration-session-job-manager state))
        (registered (orchestration-session-job-templates state)))
    (dolist (template (%orchestration-job-templates orchestration-runtime))
      (let ((id (getf template :id)))
        (unless (gethash id registered)
          (setf (gethash id registered) t)
          (job-manager-register manager id (getf template :function)
                                :kind (getf template :kind :task)
                                :output-limit (getf template :output-limit 20)
                                :metadata (getf template :metadata))
          (when (%plist-has-key-p template :due-at)
            (job-manager-schedule manager id
                                  :due-at (getf template :due-at)
                                  :interval (getf template :interval)))))))
  state)

(defun orchestration-session-state (orchestration-runtime target)
  "Return (creating lazily) the session task/job state for TARGET."
  (check-type orchestration-runtime <orchestration-runtime>)
  (unless (or (typep target '<session-log>) (typep target '<session-handle>))
    (error 'invalid-orchestration-target
           :reason (format nil "Expected a <SESSION-LOG> or <SESSION-HANDLE>, got ~S."
                           target)))
  (let ((table (%orchestration-session-states orchestration-runtime)))
    (or (gethash target table)
        (let* ((task-store (if (typep target '<session-handle>)
                               (make-task-store :handle target)
                               (make-task-store :log target)))
               (job-manager (if (typep target '<session-handle>)
                                (make-job-manager :handle target)
                                (make-job-manager :log target)))
               (state (make-instance '<orchestration-session-state>
                                     :target target
                                     :task-store task-store
                                     :job-manager job-manager)))
          (setf (gethash target table) state)
          (%sync-job-templates orchestration-runtime state)))))

(defun orchestration-register-job (orchestration-runtime id function
                                   &key (kind :task) (output-limit 20)
                                        metadata due-at interval)
  "Register a runtime job template ID; existing session managers are updated."
  (check-type orchestration-runtime <orchestration-runtime>)
  (when (find id (%orchestration-job-templates orchestration-runtime)
              :key (lambda (template) (getf template :id))
              :test #'equal)
    (error 'duplicate-job :job-id id))
  (let ((template (list :id id :function function :kind kind
                        :output-limit output-limit :metadata (copy-list metadata))))
    (when (not (null due-at))
      (setf template (append template (list :due-at due-at :interval interval))))
    (setf (%orchestration-job-templates orchestration-runtime)
          (append (%orchestration-job-templates orchestration-runtime)
                  (list template)))
    (let ((table (%orchestration-session-states orchestration-runtime)))
      (maphash (lambda (key state)
                 (declare (ignore key))
                 (%sync-job-templates orchestration-runtime state))
               table))
    template))

(defun orchestration-run-due-jobs (orchestration-runtime target &key (now 0))
  "Run due runtime jobs for TARGET at NOW and return settled jobs."
  (let* ((state (orchestration-session-state orchestration-runtime target))
         (manager (orchestration-session-job-manager state)))
    (job-manager-run-due-jobs manager :now now)))

;;; Durable projections

(defun project-jobs (target)
  "Project durable job extension events from TARGET into latest job records."
  (let ((by-id (make-hash-table :test #'equal))
        (order '()))
    (dolist (event (%extension-events target :kind :job))
      (let* ((data (%copy-extension-data event))
             (id (getf data :job-id)))
        (unless (nth-value 1 (gethash id by-id))
          (setf order (append order (list id))))
        (let ((previous (or (gethash id by-id) '())))
          (setf (gethash id by-id)
                (append
                 (list :id id
                       :kind (or (getf data :kind) (getf previous :kind))
                       :status (or (getf data :status) (getf previous :status))
                       :error (or (getf data :error) (getf previous :error))
                       :result-summary
                       (or (getf data :result-summary)
                           (getf previous :result-summary)))
                 (when (getf data :action)
                   (list :action (getf data :action))))))))
    (loop for id in order
          collect (gethash id by-id))))

(defun project-subagents (target)
  "Project durable parent-visible subagent extension events from TARGET."
  (let ((by-id (make-hash-table :test #'equal))
        (order '()))
    (dolist (event (%extension-events target :kind :subagent))
      (let* ((data (%copy-extension-data event))
             (name (getf data :name))
             (session-id (getf data :session-id))
             (key (or name session-id "subagent")))
        (unless (nth-value 1 (gethash key by-id))
          (setf order (append order (list key))))
        (let ((previous (or (gethash key by-id) '())))
          (setf (gethash key by-id)
                (append
                 (list :name (or name (getf previous :name))
                       :session-id (or session-id (getf previous :session-id))
                       :provider-id (or (getf data :provider-id)
                                        (getf previous :provider-id))
                       :depth (or (getf data :depth) (getf previous :depth))
                       :forked-p (or (getf data :forked-p)
                                     (getf previous :forked-p))
                       :status (or (getf data :status) (getf previous :status))
                       :task-preview (or (getf data :task-preview)
                                         (getf previous :task-preview))
                       :output-preview (or (getf data :output-preview)
                                           (getf previous :output-preview))
                       :action (getf data :action)))))))
    (loop for key in order
          collect (gethash key by-id))))

(defun %latest-skill-catalog-event (target)
  (let ((found nil))
    (dolist (event (%orchestration-log-events target) found)
      (when (and (typep event '<instruction-event>)
                 (equal "skill-catalog" (instruction-event-source event)))
        (setf found event)))))

(defun project-orchestration-state (target)
  "Return durable orchestration projections for TARGET."
  (let* ((skill-event (%latest-skill-catalog-event target))
         (skill-metadata (and skill-event (instruction-event-metadata skill-event))))
    (list :todos (project-todos target)
          :plan-mode (plan-mode-state target)
          :goal (session-goal target)
          :tasks (task-projection target)
          :jobs (project-jobs target)
          :workflow-runs (project-workflow-runs target)
          :subagents (project-subagents target)
          :skill-catalog (when skill-event
                           (list :sequence (session-event-sequence skill-event)
                                 :revision (getf skill-metadata :skill-catalog-revision)
                                 :digest (getf skill-metadata :skill-catalog-digest)
                                 :skill-ids (copy-list (getf skill-metadata :skill-ids)))))))

;;; Runtime report

(defun %orchestration-subagent-data (handle)
  (list :name (managed-subagent-name handle)
        :session-id (managed-subagent-session-id handle)
        :provider-id (managed-subagent-provider-id handle)
        :task-preview (let ((task (managed-subagent-task handle)))
                        (if (> (length task) 200) (subseq task 0 200) task))
        :parent-name (managed-subagent-parent-name handle)
        :depth (managed-subagent-depth handle)
        :forked-p (managed-subagent-forked-p handle)
        :status (managed-subagent-status handle)))

(defun orchestration-runtime-report (orchestration-runtime)
  "Return a safe deterministic report of ORCHESTRATION-RUNTIME components."
  (check-type orchestration-runtime <orchestration-runtime>)
  (let* ((catalog (orchestration-runtime-skill-catalog orchestration-runtime))
         (workflows (orchestration-runtime-workflow-registry orchestration-runtime))
         (manager (orchestration-runtime-subagent-manager orchestration-runtime)))
    (list
     :skills
     (when catalog
       (list :revision (skill-catalog-revision catalog)
             :ids (mapcar #'%product-name-string (skill-catalog-ids catalog))
             :layers (mapcar (lambda (layer)
                               (list :name (skill-layer-name layer)
                                     :priority (skill-layer-priority layer)
                                     :directory (namestring (skill-layer-directory layer))))
                             (skill-catalog-layers catalog))))
     :workflows
     (when workflows
       (list :ids (mapcar #'%product-name-string (workflow-registry-ids workflows))
             :definitions
             (mapcar (lambda (workflow)
                       (list :id (%product-name-string (workflow-id workflow))
                             :description (workflow-description workflow)
                             :step-count (workflow-step-count workflow)))
                     (workflow-registry-workflows workflows))))
     :subagents
     (when manager
       (list :max-active (subagent-manager-max-active-subagents manager)
             :max-depth (subagent-manager-max-depth manager)
             :active-count (subagent-manager-active-count manager)
             :providers (mapcar #'%product-name-string
                                (subagent-provider-ids
                                 (subagent-manager-providers manager)))
             :handles (mapcar #'%orchestration-subagent-data
                              (subagent-manager-list manager))))
     :jobs (mapcar (lambda (template) (getf template :id))
                   (%orchestration-job-templates orchestration-runtime)))))

(defun orchestration-runtime-subagent-list (orchestration-runtime)
  "Return safe metadata for all managed subagents in ORCHESTRATION-RUNTIME."
  (let ((manager (orchestration-runtime-subagent-manager orchestration-runtime)))
    (when manager
      (mapcar #'%orchestration-subagent-data (subagent-manager-list manager)))))

;;; Execution-context target helpers

(defun %execution-agent (execution-context)
  (and execution-context (tool-execution-context-agent execution-context)))

(defun %execution-target (execution-context)
  (let* ((agent (%execution-agent execution-context))
         (log (and agent (agent-event-log agent))))
    (unless log
      (error 'invalid-orchestration-target
             :reason "Orchestration tool requires an agent session event log."))
    log))

(defun %execution-agent-provider (execution-context)
  (let ((agent (%execution-agent execution-context)))
    (and agent (agent-provider-id agent))))

(defun %execution-agent-model (execution-context)
  (let ((agent (%execution-agent execution-context)))
    (and agent (agent-model agent))))

;;; Additional planning/goal tools

(defun product-goal-tool-definitions ()
  "Return model-facing session goal tools."
  (list
   (make-tool-definition
    :id :goal_get
    :description "Session goal."
    :parameters nil)
   (make-tool-definition
    :id :goal_set
    :description "Set goal."
    :parameters (list (make-tool-parameter :name :text :type 'string :required-p t)
                      (make-tool-parameter :name :id :type 'string :default "goal")))
   (make-tool-definition
    :id :goal_continue
    :description "Continue goal."
    :parameters (list (make-tool-parameter :name :reason :type 'string :default "")))
   (make-tool-definition
    :id :goal_complete
    :description "Complete goal."
    :parameters (list (make-tool-parameter :name :summary :type 'string :default "")))
   (make-tool-definition
    :id :goal_cancel
    :description "Cancel goal."
    :parameters (list (make-tool-parameter :name :reason :type 'string :default "")))))

(defun %render-goal (goal)
  (if (null goal)
      "(no goal)"
      (format nil "goal ~A [~A] continuations=~D text=~A~@[ summary=~A~]~@[ reason=~A~]"
              (getf goal :id) (getf goal :status)
              (or (getf goal :continuations) 0)
              (getf goal :text)
              (getf goal :summary)
              (getf goal :last-reason))))

(defun %call-with-target (execution-context function)
  (funcall function (%execution-target execution-context)))

(defun product-planning-tool-definitions ()
  "Return M23 model-facing planning tools (todo/plan/goal)."
  (append
   (list
    (todo-tool-definition)
    (make-tool-definition
     :id :plan_enter
     :description "Enter plan mode."
     :parameters (list (make-tool-parameter :name :reason :type 'string :default "")))
    (make-tool-definition
     :id :exit_plan_mode
     :description "Exit plan mode."
     :parameters (list (make-tool-parameter :name :summary :type 'string :default ""))))
   (product-goal-tool-definitions)))

(defun %product-planning-handlers (orchestration-runtime)
  (declare (ignore orchestration-runtime))
  (list
   :todo_write (lambda (arguments execution-context)
                 (%call-with-target
                  execution-context
                  (lambda (target)
                    (funcall (todo-tool-handler target) arguments execution-context))))
   :plan_enter (lambda (arguments execution-context)
                 (%call-with-target
                  execution-context
                  (lambda (target)
                    (enter-plan-mode target :reason (or (getf arguments :reason) ""))
                    "Plan mode entered.")))
   :exit_plan_mode (lambda (arguments execution-context)
                     (%call-with-target
                      execution-context
                      (lambda (target)
                        (exit-plan-mode target :summary (or (getf arguments :summary) ""))
                        "Plan mode exited.")))
   :goal_get (lambda (arguments execution-context)
               (declare (ignore arguments))
               (%call-with-target execution-context
                                  (lambda (target)
                                    (%render-goal (session-goal target)))))
   :goal_set (lambda (arguments execution-context)
               (%call-with-target
                execution-context
                (lambda (target)
                  (%render-goal
                   (set-session-goal target (getf arguments :text)
                                     :id (or (getf arguments :id) "goal"))))))
   :goal_continue (lambda (arguments execution-context)
                    (%call-with-target
                     execution-context
                     (lambda (target)
                       (%render-goal
                        (continue-session-goal target
                                               :reason (or (getf arguments :reason) ""))))))
   :goal_complete (lambda (arguments execution-context)
                    (%call-with-target
                     execution-context
                     (lambda (target)
                       (%render-goal
                        (complete-session-goal target
                                               :summary (or (getf arguments :summary) ""))))))
   :goal_cancel (lambda (arguments execution-context)
                  (%call-with-target
                   execution-context
                   (lambda (target)
                     (%render-goal
                      (cancel-session-goal target
                                           :reason (or (getf arguments :reason) ""))))))))

;;; Subagent and workflow model tools

(defun orchestration-worker-spec (orchestration-runtime execution-context
                                 &key system-prompt (max-turns 4)
                                      (max-tool-calls 8) timeout)
  "Build a bounded <SUBAGENT> specification using the current agent's model."
  (check-type orchestration-runtime <orchestration-runtime>)
  (let* ((agent (%execution-agent execution-context))
         (registry (orchestration-runtime-tool-registry orchestration-runtime))
         (executor (orchestration-runtime-tool-executor orchestration-runtime)))
    (unless agent
      (error 'invalid-subagent-execution
             :reason "Subagent tools require an active parent agent."))
    (unless (and registry executor)
      (error 'invalid-subagent-execution
             :reason "Orchestration runtime has no tool registry/executor."))
    (make-subagent
     :id :orchestration-subagent
     :provider-id (agent-provider-id agent)
     :model (agent-model agent)
     :system-prompt system-prompt
     :tool-registry registry
     :tool-executor executor
     :max-turns max-turns
     :max-tool-calls max-tool-calls
     :timeout timeout)))

(defun %subagent-handle-status-text (handle)
  (format nil "~A [~A] session=~A provider=~A depth=~D~@[ forked-from=~A~]"
          (managed-subagent-name handle)
          (managed-subagent-status handle)
          (managed-subagent-session-id handle)
          (managed-subagent-provider-id handle)
          (managed-subagent-depth handle)
          (managed-subagent-forked-from handle)))

(defun %subagent-output-preview (result)
  (when result
    (let ((output (subagent-run-result-output result)))
      (when (stringp output)
        (if (> (length output) 400)
            (subseq output 0 400)
            output)))))

(defun %subagent-result-data (handle)
  (let ((result (managed-subagent-result handle)))
    (when result
      (list :status (subagent-run-result-status result)
            :turns (subagent-run-result-turns result)
            :tool-calls (subagent-run-result-tool-call-count result)
            :budget-exceeded-p (subagent-run-result-budget-exceeded-p result)
            :output-preview (%subagent-output-preview result)
            :condition-text (%product-render-condition
                             (subagent-run-result-condition result))))))

(defun %find-managed-subagent (manager identifier)
  (or (subagent-manager-find manager identifier)
      (error 'unknown-managed-subagent :identifier identifier)))

(defun %parent-subagent-handle (manager agent)
  (and agent
       (find-if (lambda (handle)
                  (eq (managed-subagent-agent handle) agent))
                (subagent-manager-list manager))))

(defun %append-parent-subagent-event (execution-context action data)
  (let ((target (%execution-target execution-context)))
    (%append-extension target :subagent
                       (append (list :action action) data)
                       :source "subagent-tools" :flush t)))

(defun %subagent-common-args (arguments)
  (let ((name (getf arguments :name))
        (task (getf arguments :task)))
    (values name task
            (getf arguments :system_prompt)
            (or (getf arguments :max_turns) 4)
            (or (getf arguments :max_tool_calls) 8)
            (getf arguments :timeout))))

(defun %spawn-subagent-handler (orchestration-runtime execution-context arguments
                                &key fork-from)
  (let ((manager (orchestration-runtime-subagent-manager orchestration-runtime))
        (execution-context execution-context))
    (unless manager
      (error 'invalid-subagent-execution
             :reason "Orchestration runtime has no subagent manager."))
    (multiple-value-bind (name task system-prompt max-turns max-tool-calls timeout)
        (%subagent-common-args arguments)
      (let* ((spec (orchestration-worker-spec
                    orchestration-runtime execution-context
                    :system-prompt system-prompt
                    :max-turns max-turns
                    :max-tool-calls max-tool-calls
                    :timeout timeout))
             (agent (%execution-agent execution-context))
             (parent (%parent-subagent-handle manager agent))
             (provider (%product-keyword-id (or (getf arguments :provider)
                                                (if fork-from :fork :local))))
             (parent-context (or (tool-execution-context-context execution-context)
                                 (orchestration-runtime-context orchestration-runtime)))
             (handle
               (if fork-from
                   (subagent-manager-fork
                    manager name task spec fork-from
                    :provider provider
                    :parent-name (and parent (managed-subagent-name parent))
                    :parent-context parent-context
                    :scope (and parent (managed-subagent-scope parent)))
                   (subagent-manager-spawn
                    manager name task spec
                    :provider provider
                    :parent-name (and parent (managed-subagent-name parent))
                    :parent-context parent-context
                    :scope (and parent (managed-subagent-scope parent))))))
        (%append-parent-subagent-event
         execution-context :spawned
         (list :name name
               :session-id (managed-subagent-session-id handle)
               :provider-id (managed-subagent-provider-id handle)
               :depth (managed-subagent-depth handle)
               :forked-p (managed-subagent-forked-p handle)
               :status (managed-subagent-status handle)
               :task-preview (if (> (length task) 200) (subseq task 0 200) task)))
        (%subagent-handle-status-text handle)))))

(defun product-subagent-tool-definitions ()
  "Return model-facing bounded subagent tools."
  (list
   (make-tool-definition
    :id :subagent_spawn
    :description "Spawn subagent."
    :parameters
    (list (make-tool-parameter :name :name :type 'string :required-p t)
          (make-tool-parameter :name :task :type 'string :required-p t)
          (make-tool-parameter :name :system_prompt :type '(or null string) :default nil)
          (make-tool-parameter :name :provider :type 'string :default "local")
          (make-tool-parameter :name :max_turns :type 'integer :default 4)
          (make-tool-parameter :name :max_tool_calls :type 'integer :default 8)
          (make-tool-parameter :name :timeout :type '(or null real) :default nil))
    :side-effect-p t)
   (make-tool-definition
    :id :subagent_fork
    :description "Fork subagent."
    :parameters
    (list (make-tool-parameter :name :name :type 'string :required-p t)
          (make-tool-parameter :name :task :type 'string :required-p t)
          (make-tool-parameter :name :from_session_id :type 'string :required-p t)
          (make-tool-parameter :name :system_prompt :type '(or null string) :default nil)
          (make-tool-parameter :name :provider :type 'string :default "fork")
          (make-tool-parameter :name :max_turns :type 'integer :default 4)
          (make-tool-parameter :name :max_tool_calls :type 'integer :default 8)
          (make-tool-parameter :name :timeout :type '(or null real) :default nil))
    :side-effect-p t)
   (make-tool-definition
    :id :subagent_list
    :description "List subagents."
    :parameters nil)
   (make-tool-definition
    :id :subagent_status
    :description "Subagent status."
    :parameters (list (make-tool-parameter :name :id :type 'string :required-p t)))
   (make-tool-definition
    :id :subagent_wait
    :description "Wait subagent."
    :parameters
    (list (make-tool-parameter :name :id :type 'string :required-p t)
          (make-tool-parameter :name :timeout :type '(or null real) :default 30.0)))
   (make-tool-definition
    :id :subagent_message
    :description "Message subagent."
    :parameters
    (list (make-tool-parameter :name :id :type 'string :required-p t)
          (make-tool-parameter :name :message :type 'string :required-p t)
          (make-tool-parameter :name :delivery :type 'string :default "steer"))
    :side-effect-p t)
   (make-tool-definition
    :id :subagent_cancel
    :description "Cancel subagent."
    :parameters
    (list (make-tool-parameter :name :id :type 'string :required-p t)
          (make-tool-parameter :name :reason :type 'string :default ""))
    :side-effect-p t)
   (make-tool-definition
    :id :subagent_interrupt
    :description "Interrupt subagent."
    :parameters
    (list (make-tool-parameter :name :id :type 'string :required-p t)
          (make-tool-parameter :name :reason :type 'string :default ""))
    :side-effect-p t)))

(defun %product-subagent-handlers (orchestration-runtime)
  (flet ((manager ()
           (or (orchestration-runtime-subagent-manager orchestration-runtime)
               (error 'invalid-subagent-execution
                      :reason "Orchestration runtime has no subagent manager."))))
    (list
     :subagent_spawn
     (lambda (arguments execution-context)
       (%spawn-subagent-handler orchestration-runtime execution-context arguments))
     :subagent_fork
     (lambda (arguments execution-context)
       (%spawn-subagent-handler orchestration-runtime execution-context arguments
                                 :fork-from (getf arguments :from_session_id)))
     :subagent_list
     (lambda (arguments execution-context)
       (declare (ignore arguments execution-context))
       (let ((handles (subagent-manager-list (manager))))
         (if (null handles)
             "(no subagents)"
             (with-output-to-string (stream)
               (dolist (handle handles)
                 (write-string (%subagent-handle-status-text handle) stream)
                 (terpri stream))))))
     :subagent_status
     (lambda (arguments execution-context)
       (declare (ignore execution-context))
       (let* ((handle (%find-managed-subagent (manager) (getf arguments :id)))
              (data (%subagent-result-data handle)))
         (with-output-to-string (stream)
           (write-string (%subagent-handle-status-text handle) stream)
           (when data
             (format stream "~%result status=~A turns=~A tool-calls=~A budget-exceeded=~A~@[ output=~A~]~@[ error=~A~]"
                     (getf data :status) (getf data :turns)
                     (getf data :tool-calls) (getf data :budget-exceeded-p)
                     (getf data :output-preview) (getf data :condition-text))))))
     :subagent_wait
     (lambda (arguments execution-context)
       (let* ((handle (%find-managed-subagent (manager) (getf arguments :id)))
              (timeout (or (getf arguments :timeout) 30.0))
              (deadline (+ (get-internal-real-time)
                           (round (* timeout internal-time-units-per-second)))))
         (loop
           (when (eq (managed-subagent-status handle) :settled)
             (return))
           (when (>= (get-internal-real-time) deadline)
             (return))
           (sleep 0.02))
         (let* ((status (managed-subagent-status handle))
                (data (%subagent-result-data handle)))
           (when (eq status :settled)
             (%append-parent-subagent-event
              execution-context :settled
              (append (list :name (managed-subagent-name handle)
                            :session-id (managed-subagent-session-id handle)
                            :status (getf data :status :ok))
                      (when (getf data :output-preview)
                        (list :output-preview (getf data :output-preview))))))
           (with-output-to-string (stream)
             (write-string (%subagent-handle-status-text handle) stream)
             (when data
               (format stream "~%result status=~A turns=~A tool-calls=~A budget-exceeded=~A~@[ output=~A~]~@[ error=~A~]"
                       (getf data :status) (getf data :turns)
                       (getf data :tool-calls) (getf data :budget-exceeded-p)
                       (getf data :output-preview) (getf data :condition-text)))))))
     :subagent_message
     (lambda (arguments execution-context)
       (let* ((handle (%find-managed-subagent (manager) (getf arguments :id)))
              (delivery (%product-keyword-id (or (getf arguments :delivery) "steer")))
              (message (getf arguments :message)))
         (subagent-send-message handle message :delivery delivery)
         (%append-parent-subagent-event
          execution-context :message
          (list :name (managed-subagent-name handle)
                :session-id (managed-subagent-session-id handle)
                :status (managed-subagent-status handle)
                :task-preview (if (> (length message) 200)
                                  (subseq message 0 200)
                                  message)))
         (format nil "Sent ~(~A~) message to ~A."
                 delivery (managed-subagent-name handle))))
     :subagent_cancel
     (lambda (arguments execution-context)
       (let* ((handle (%find-managed-subagent (manager) (getf arguments :id)))
              (reason (or (getf arguments :reason) "")))
         (subagent-cancel handle (if (plusp (length reason)) reason "Subagent cancelled."))
         (%append-parent-subagent-event
          execution-context :cancelled
          (list :name (managed-subagent-name handle)
                :session-id (managed-subagent-session-id handle)
                :status (managed-subagent-status handle)))
         (format nil "Cancellation requested for ~A." (managed-subagent-name handle))))
     :subagent_interrupt
     (lambda (arguments execution-context)
       (let* ((handle (%find-managed-subagent (manager) (getf arguments :id)))
              (reason (or (getf arguments :reason) "")))
         (subagent-interrupt handle (if (plusp (length reason)) reason "Subagent interrupted."))
         (%append-parent-subagent-event
          execution-context :interrupted
          (list :name (managed-subagent-name handle)
                :session-id (managed-subagent-session-id handle)
                :status (managed-subagent-status handle)))
         (format nil "Interrupted ~A." (managed-subagent-name handle)))))))

(defun %workflow-by-id-or-error (orchestration-runtime workflow-id)
  (let* ((id (%product-keyword-id workflow-id))
         (registry (orchestration-runtime-workflow-registry orchestration-runtime))
         (workflow (and registry (workflow-registry-find registry id))))
    (unless workflow
      (error 'invalid-workflow-execution
             :reason (format nil "Unknown workflow ~S." id)))
    workflow))

(defun %workflow-factory-or-error (orchestration-runtime)
  (or (orchestration-runtime-workflow-agent-factory orchestration-runtime)
      (error 'invalid-workflow-execution
             :reason "No workflow agent factory is configured on this runtime.")))

(defun %workflow-step-agent-factory (orchestration-runtime workflow provider-id model)
  (let ((factory (%workflow-factory-or-error orchestration-runtime)))
    (lambda (step prompt)
      (declare (ignore prompt))
      (funcall factory
               :provider-id provider-id
               :model model
               :max-turns (or (workflow-step-max-turns step)
                              (workflow-max-turns workflow)
                              4)))))

(defun run-orchestration-workflow (orchestration-runtime workflow-id
                                   &key (input "") target provider-id model
                                        cancellation-token run-id)
  "Run WORKFLOW-ID on TARGET using the runtime workflow agent factory."
  (check-type orchestration-runtime <orchestration-runtime>)
  (unless (and provider-id model)
    (error 'invalid-workflow-execution
           :reason "Workflow execution requires an explicit provider id and model."))
  (let* ((workflow (%workflow-by-id-or-error orchestration-runtime workflow-id))
         (catalog (orchestration-runtime-skill-catalog orchestration-runtime)))
    (run-workflow workflow
                  :input input
                  :agent-factory (%workflow-step-agent-factory
                                  orchestration-runtime workflow provider-id model)
                  :skill-registry (and catalog (skill-catalog-registry catalog))
                  :event-log target
                  :cancellation-token cancellation-token
                  :run-id run-id)))

(defun resume-orchestration-workflow (orchestration-runtime workflow-id
                                      &key run-id target provider-id model
                                           cancellation-token)
  "Resume WORKFLOW-ID run RUN-ID on TARGET using the runtime factory."
  (check-type orchestration-runtime <orchestration-runtime>)
  (unless (and provider-id model)
    (error 'invalid-workflow-execution
           :reason "Workflow resume requires an explicit provider id and model."))
  (let* ((workflow (%workflow-by-id-or-error orchestration-runtime workflow-id))
         (catalog (orchestration-runtime-skill-catalog orchestration-runtime)))
    (resume-workflow workflow
                     :run-id run-id
                     :agent-factory (%workflow-step-agent-factory
                                     orchestration-runtime workflow provider-id model)
                     :skill-registry (and catalog (skill-catalog-registry catalog))
                     :event-log target
                     :cancellation-token cancellation-token)))

(defun %preview-text (value limit)
  (let ((text (cond
                ((stringp value) value)
                ((null value) "")
                (t (format nil "~S" value)))))
    (if (> (length text) limit) (subseq text 0 limit) text)))

(defun orchestration-workflow-result-summary (result)
  "Return a safe, deterministic plist summary for WORKFLOW-RUN-RESULT RESULT."
  (list :run-id (workflow-run-result-run-id result)
        :workflow-id (workflow-run-result-workflow-id result)
        :status (workflow-run-result-stop-reason result)
        :final-output-preview (%preview-text
                              (workflow-run-result-final-output result) 1000)
        :steps (mapcar (lambda (step-result)
                         (list :step-id (workflow-step-result-step-id step-result)
                               :status (workflow-step-result-status step-result)
                               :output-preview
                               (%preview-text (workflow-step-result-output step-result) 400)
                               :structured-output
                               (workflow-step-result-structured-output step-result)
                               :condition-text
                               (%product-render-condition
                                (workflow-step-result-condition step-result))))
                       (workflow-run-result-step-results result))
        :structured-outputs
        (mapcar (lambda (entry)
                  (list :step-id (car entry) :value (cdr entry)))
                (workflow-run-result-structured-outputs result))
        :condition-text (%product-render-condition
                         (workflow-run-result-condition result))))

(defun %render-workflow-result (result)
  (let* ((summary (orchestration-workflow-result-summary result)))
    (with-output-to-string (stream)
      (format stream "workflow ~A run ~A status=~A steps=~D~@[ condition=~A~]"
              (getf summary :workflow-id) (getf summary :run-id)
              (getf summary :status) (length (getf summary :steps))
              (getf summary :condition-text))
      (dolist (step (getf summary :steps))
        (format stream "~%  - ~A [~A]~@[ output=~A~]"
                (getf step :step-id) (getf step :status)
                (let ((output (getf step :output-preview)))
                  (and output (plusp (length output)) output)))))))

(defun %render-workflow-state (state)
  (format nil "workflow ~A run ~A [~A] next-step=~A steps=~D~@[ final=~A~]"
          (getf state :workflow-id) (getf state :run-id)
          (getf state :status) (getf state :next-step-index)
          (length (getf state :step-results))
          (%preview-text (getf state :final-output) 300)))

(defun product-workflow-tool-definitions ()
  "Return model-facing durable workflow tools."
  (list
   (make-tool-definition
    :id :workflow_list
    :description "List workflows."
    :parameters nil)
   (make-tool-definition
    :id :workflow_status
    :description "Workflow runs."
    :parameters
    (list (make-tool-parameter :name :run_id :type '(or null string) :default nil)))
   (make-tool-definition
    :id :workflow_run
    :description "Run workflow."
    :parameters
    (list (make-tool-parameter :name :id :type 'string :required-p t)
          (make-tool-parameter :name :input :type 'string :default ""))
    :side-effect-p t)
   (make-tool-definition
    :id :workflow_resume
    :description "Resume workflow."
    :parameters
    (list (make-tool-parameter :name :id :type 'string :required-p t)
          (make-tool-parameter :name :run_id :type 'string :required-p t))
    :side-effect-p t)))

(defun %product-workflow-handlers (orchestration-runtime)
  (list
   :workflow_list
   (lambda (arguments execution-context)
     (declare (ignore arguments execution-context))
     (let* ((registry (orchestration-runtime-workflow-registry orchestration-runtime))
            (workflows (and registry (workflow-registry-workflows registry))))
       (if (null workflows)
           "(no workflows)"
           (with-output-to-string (stream)
             (dolist (workflow workflows)
               (format stream "~A (~D steps)~@[ — ~A~]~%"
                       (%product-name-string (workflow-id workflow))
                       (workflow-step-count workflow)
                       (let ((description (workflow-description workflow)))
                         (and (plusp (length description)) description))))))))
   :workflow_status
   (lambda (arguments execution-context)
     (%call-with-target
      execution-context
      (lambda (target)
        (let* ((run-id (getf arguments :run_id))
               (states (if run-id
                           (let ((state (project-workflow-run target run-id)))
                             (when state (list state)))
                           (project-workflow-runs target))))
          (if (null states)
              "(no workflow runs)"
              (with-output-to-string (stream)
                (dolist (state states)
                  (write-string (%render-workflow-state state) stream)
                  (terpri stream))))))))
   :workflow_run
   (lambda (arguments execution-context)
     (let ((target (%execution-target execution-context))
           (provider (%execution-agent-provider execution-context))
           (model (%execution-agent-model execution-context)))
       (%render-workflow-result
        (run-orchestration-workflow
         orchestration-runtime (getf arguments :id)
         :input (or (getf arguments :input) "")
         :target target
         :provider-id provider
         :model model
         :cancellation-token (tool-execution-context-cancellation-token execution-context)))))
   :workflow_resume
   (lambda (arguments execution-context)
     (let ((target (%execution-target execution-context))
           (provider (%execution-agent-provider execution-context))
           (model (%execution-agent-model execution-context)))
       (%render-workflow-result
        (resume-orchestration-workflow
         orchestration-runtime (getf arguments :id)
         :run-id (getf arguments :run_id)
         :target target
         :provider-id provider
         :model model
         :cancellation-token (tool-execution-context-cancellation-token execution-context)))))))

;;; Job product tools

(defun %product-job-tool-definitions ()
  (append
   (job-tool-definitions)
   (list
    (make-tool-definition
     :id :job_run_due
     :description "Run due jobs."
     :parameters (list (make-tool-parameter :name :now :type 'real :default 0))
     :side-effect-p t))))

(defun %product-job-handlers (orchestration-runtime)
  (flet ((manager (execution-context)
           (let* ((target (%execution-target execution-context))
                  (state (orchestration-session-state orchestration-runtime target)))
             (orchestration-session-job-manager state))))
    (list
     :job_list (lambda (arguments execution-context)
                 (funcall (getf (job-tool-handlers (manager execution-context)) :job_list)
                          arguments execution-context))
     :job_status (lambda (arguments execution-context)
                   (funcall (getf (job-tool-handlers (manager execution-context)) :job_status)
                            arguments execution-context))
     :job_run (lambda (arguments execution-context)
                (funcall (getf (job-tool-handlers (manager execution-context)) :job_run)
                         arguments execution-context))
     :job_run_due
     (lambda (arguments execution-context)
       (let ((ran (job-manager-run-due-jobs (manager execution-context)
                                            :now (or (getf arguments :now) 0))))
         (if (null ran)
             "(no due jobs)"
             (with-output-to-string (stream)
               (dolist (job ran)
                 (write-string (%render-job-summary job) stream)
                 (terpri stream)))))))))

;;; Task tool wrappers

(defun %product-task-handlers (orchestration-runtime)
  (flet ((handlers (execution-context)
           (let* ((target (%execution-target execution-context))
                  (state (orchestration-session-state orchestration-runtime target)))
             (task-tool-handlers (orchestration-session-task-store state)))))
    (list
     :task_create (lambda (arguments execution-context)
                    (funcall (getf (handlers execution-context) :task_create)
                             arguments execution-context))
     :task_update (lambda (arguments execution-context)
                    (funcall (getf (handlers execution-context) :task_update)
                             arguments execution-context))
     :task_query (lambda (arguments execution-context)
                   (funcall (getf (handlers execution-context) :task_query)
                            arguments execution-context)))))

;;; Combined registration

(defun orchestration-tool-definitions ()
  "Return all model-facing orchestration tool definitions."
  (append
   (list (skill-loader-tool-definition))
   (product-planning-tool-definitions)
   (task-tool-definitions)
   (%product-job-tool-definitions)
   (product-subagent-tool-definitions)
   (product-workflow-tool-definitions)))

(defun orchestration-tool-ids ()
  "Return all orchestration tool ids in definition order."
  (mapcar #'lisp-harness.tools:tool-definition-id
          (orchestration-tool-definitions)))

(defparameter +orchestration-read-tool-ids+
  '(:skill :goal_get :task_query :job_list :job_status :subagent_list
    :subagent_status :workflow_list :workflow_status))

(defun orchestration-tool-id-p (tool-id)
  "Return true when TOOL-ID is an orchestration product tool id."
  (member tool-id (orchestration-tool-ids) :test #'eq))

(defun %product-handlers (orchestration-runtime)
  (append (list :skill (skill-loader-handler
                        (orchestration-runtime-skill-catalog orchestration-runtime)))
          (%product-planning-handlers orchestration-runtime)
          (%product-task-handlers orchestration-runtime)
          (%product-job-handlers orchestration-runtime)
          (%product-subagent-handlers orchestration-runtime)
          (%product-workflow-handlers orchestration-runtime)))

(defun orchestration-register-tools (orchestration-runtime registry executor)
  "Register orchestration tool definitions, handlers, and permissions."
  (check-type orchestration-runtime <orchestration-runtime>)
  (check-type registry <tool-registry>)
  (check-type executor <tool-executor>)
  (let ((handlers (%product-handlers orchestration-runtime)))
    (dolist (definition (orchestration-tool-definitions) registry)
      (let* ((tool-id (lisp-harness.tools:tool-definition-id definition))
             (handler (getf handlers tool-id)))
        (unless handler
          (error 'invalid-orchestration-target
                 :reason (format nil "Missing handler for orchestration tool ~S." tool-id)))
        (tool-registry-register registry definition)
        (tool-executor-register executor tool-id handler)
        (tool-executor-register-permission
         executor
         (make-tool-permission
          :tool-id tool-id
          :risk-level (if (member tool-id +orchestration-read-tool-ids+ :test #'eq)
                          :low
                          :medium)
          :requires-approval-p nil))))))

;;; Exported subagent action helpers

(defun %orchestration-require-manager (orchestration-runtime)
  (or (orchestration-runtime-subagent-manager orchestration-runtime)
      (error 'invalid-subagent-execution
             :reason "Orchestration runtime has no subagent manager.")))

(defun orchestration-cancel-subagent (orchestration-runtime identifier &optional reason)
  "Cancel managed subagent IDENTIFIER and return its handle."
  (let* ((manager (%orchestration-require-manager orchestration-runtime))
         (handle (%find-managed-subagent manager identifier)))
    (subagent-cancel handle (or reason "Subagent cancelled."))
    handle))

(defun orchestration-interrupt-subagent (orchestration-runtime identifier &optional reason)
  "Interrupt managed subagent IDENTIFIER and return its handle."
  (let* ((manager (%orchestration-require-manager orchestration-runtime))
         (handle (%find-managed-subagent manager identifier)))
    (subagent-interrupt handle (or reason "Subagent interrupted."))
    handle))

(defun orchestration-wait-subagent (orchestration-runtime identifier
                                    &key (timeout 30.0))
  "Wait up to TIMEOUT seconds for managed subagent IDENTIFIER to settle."
  (let* ((manager (%orchestration-require-manager orchestration-runtime))
         (handle (%find-managed-subagent manager identifier))
         (deadline (+ (get-internal-real-time)
                      (round (* timeout internal-time-units-per-second)))))
    (loop
      (when (eq (managed-subagent-status handle) :settled)
        (return handle))
      (when (>= (get-internal-real-time) deadline)
        (return handle))
      (sleep 0.02))))

(defun orchestration-send-subagent-message (orchestration-runtime identifier message
                                            &key (delivery :steer))
  "Send MESSAGE to managed subagent IDENTIFIER and return the message object."
  (let* ((manager (%orchestration-require-manager orchestration-runtime))
         (handle (%find-managed-subagent manager identifier)))
    (subagent-send-message handle message :delivery delivery)))

(defun orchestration-skill-text (orchestration-runtime identifier)
  "Return full lazy-loaded instructions for skill IDENTIFIER or signal UNKNOWN-SKILL."
  (check-type orchestration-runtime <orchestration-runtime>)
  (let* ((catalog (orchestration-runtime-skill-catalog orchestration-runtime))
         (name (%product-symbol-name identifier))
         (skill (and catalog
                     (find name (skill-catalog-skills catalog)
                           :key (lambda (candidate)
                                  (symbol-name (skill-id candidate)))
                           :test #'string-equal))))
    (unless skill
      (error 'unknown-skill :skill-id identifier))
    (format nil "Skill: ~A~%~A" (skill-name skill) (skill-instructions skill))))

(defun orchestration-register-workflow (orchestration-runtime workflow)
  "Register or replace WORKFLOW in ORCHESTRATION-RUNTIME's workflow registry."
  (check-type orchestration-runtime <orchestration-runtime>)
  (let ((registry (orchestration-runtime-workflow-registry orchestration-runtime)))
    (unless registry
      (error 'invalid-workflow-execution
             :reason "Orchestration runtime has no workflow registry."))
    (ignore-errors (workflow-registry-remove registry (workflow-id workflow)))
    (workflow-registry-register registry workflow)))
