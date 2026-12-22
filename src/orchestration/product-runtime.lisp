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

