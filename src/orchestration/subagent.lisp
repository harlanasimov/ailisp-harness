(in-package #:lisp-harness.orchestration)

;;; Subagent specification

(defclass <subagent> ()
  ((id :initarg :id
       :reader subagent-id)
   (provider-id :initarg :provider-id
                :reader subagent-provider-id)
   (model :initarg :model
          :reader subagent-model)
   (system-prompt :initarg :system-prompt
                  :initform nil
                  :reader subagent-system-prompt)
   (scope :initarg :scope
          :initform nil
          :reader subagent-scope)
   (tool-registry :initarg :tool-registry
                  :initform nil
                  :reader subagent-tool-registry)
   (tool-executor :initarg :tool-executor
                  :initform (make-tool-executor)
                  :reader subagent-tool-executor)
   (max-turns :initarg :max-turns
              :initform 4
              :reader subagent-max-turns)
   (max-tool-calls :initarg :max-tool-calls
                   :initform 8
                   :reader subagent-max-tool-calls)
   (temperature :initarg :temperature
                :initform nil
                :reader subagent-temperature)
   (max-tokens :initarg :max-tokens
               :initform nil
               :reader subagent-max-tokens)
   (retry-policy :initarg :retry-policy
                 :initform (make-retry-policy)
                 :reader subagent-retry-policy)
   (timeout :initarg :timeout
            :initform nil
            :reader subagent-timeout))
  (:documentation "Reusable configuration for an isolated, budgeted subagent run."))

(defmethod initialize-instance :after ((subagent <subagent>) &key)
  (flet ((invalid (reason)
           (error 'invalid-subagent :reason reason)))
    (let ((id (subagent-id subagent))
          (provider-id (subagent-provider-id subagent))
          (model (subagent-model subagent))
          (system-prompt (subagent-system-prompt subagent))
          (scope (subagent-scope subagent))
          (tool-registry (subagent-tool-registry subagent))
          (tool-executor (subagent-tool-executor subagent))
          (max-turns (subagent-max-turns subagent))
          (max-tool-calls (subagent-max-tool-calls subagent))
          (temperature (subagent-temperature subagent))
          (max-tokens (subagent-max-tokens subagent))
          (retry-policy (subagent-retry-policy subagent))
          (timeout (subagent-timeout subagent)))
      (unless (and id (symbolp id))
        (invalid (format nil "Subagent id must be a non-nil symbol, got ~S." id)))
      (unless (and provider-id (symbolp provider-id))
        (invalid (format nil "Provider id must be a non-nil symbol, got ~S." provider-id)))
      (unless (and (stringp model) (plusp (length model)))
        (invalid (format nil "Model must be a non-empty string, got ~S." model)))
      (unless (or (null system-prompt) (stringp system-prompt))
        (invalid (format nil "System prompt must be NIL or a string, got ~S." system-prompt)))
      (when scope
        (unless (and (typep scope '<scope>) (not (scope-disposed-p scope)))
          (invalid (format nil "Scope must be a live <SCOPE>, got ~S." scope))))
      (unless (typep tool-registry '<tool-registry>)
        (invalid (format nil "Tool registry must be a <TOOL-REGISTRY>, got ~S."
                         tool-registry)))
      (unless (typep tool-executor '<tool-executor>)
        (invalid (format nil "Tool executor must be a <TOOL-EXECUTOR>, got ~S."
                         tool-executor)))
      (unless (and (integerp max-turns) (plusp max-turns))
        (invalid (format nil "Max turns must be a positive integer, got ~S." max-turns)))
      (unless (or (null max-tool-calls)
                  (and (integerp max-tool-calls) (>= max-tool-calls 0)))
        (invalid (format nil "Max tool calls must be NIL or a non-negative integer, got ~S."
                         max-tool-calls)))
      (unless (or (null temperature)
                  (and (realp temperature) (>= temperature 0)))
        (invalid (format nil "Temperature must be NIL or a non-negative real, got ~S."
                         temperature)))
      (unless (or (null max-tokens)
                  (and (integerp max-tokens) (plusp max-tokens)))
        (invalid (format nil "Max tokens must be NIL or a positive integer, got ~S."
                         max-tokens)))
      (unless (typep retry-policy '<retry-policy>)
        (invalid (format nil "Retry policy must be a <RETRY-POLICY>, got ~S."
                         retry-policy)))
      (unless (or (null timeout)
                  (and (realp timeout) (plusp timeout)))
        (invalid (format nil "Timeout must be NIL or a positive real, got ~S." timeout))))))

(defun make-subagent (&key id provider-id model system-prompt
                           scope
                           (tool-registry nil tool-registry-supplied-p)
                           (tool-executor (make-tool-executor))
                           (max-turns 4)
                           (max-tool-calls 8)
                           temperature max-tokens
                           (retry-policy (make-retry-policy)) timeout)
  "Create and validate a <SUBAGENT> specification.

MAX-TURNS bounds agent model calls (default 4). MAX-TOOL-CALLS bounds executed
tool calls (default 8; NIL means unlimited). SCOPE optionally scopes the
subagent and its default tool registry."
  (when scope
    (unless (and (typep scope '<scope>) (not (scope-disposed-p scope)))
      (error 'invalid-subagent
             :reason (format nil "Scope must be a live <SCOPE>, got ~S." scope))))
  (let ((effective-tool-registry
          (if tool-registry-supplied-p
              tool-registry
              (make-tool-registry :scope scope))))
    (make-instance '<subagent>
                 :id id
                 :provider-id provider-id
                 :model model
                 :system-prompt system-prompt
                 :scope scope
                 :tool-registry effective-tool-registry
                 :tool-executor tool-executor
                 :max-turns max-turns
                 :max-tool-calls max-tool-calls
                 :temperature temperature
                 :max-tokens max-tokens
                 :retry-policy retry-policy
                 :timeout timeout)))

;;; Isolated context and budgeted execution

(defun make-isolated-subagent-context (parent-context)
  "Create a fresh isolated <CONTEXT> for a subagent run.

The child context contains a fresh provider registry populated with the parent
context's providers when available; other parent context entries are not
copied, and mutations to the child do not affect the parent."
  (check-type parent-context <context>)
  (let ((child (make-context)))
    (handler-case
        (let* ((registry (context-provider-registry parent-context))
               (providers (provider-registry-providers registry)))
          (install-provider-registry
           child
           (make-provider-registry :providers providers)))
      (provider-registry-missing ()
        nil))
    child))

(defclass <budgeted-tool-executor> (<tool-executor>)
  ((inner :initarg :inner
          :reader %budgeted-tool-executor-inner)
   (max-tool-calls :initarg :max-tool-calls
                   :initform nil
                   :reader %budgeted-tool-executor-max-tool-calls)
   (used :initform 0
         :accessor %budgeted-tool-executor-used)
   (exceeded-p :initform nil
               :accessor %budgeted-tool-executor-exceeded-p))
  (:documentation "Internal tool executor wrapper enforcing a subagent tool-call budget."))

(defmethod execute-tool-call ((executor <budgeted-tool-executor>) tool-call execution-context)
  (let ((limit (%budgeted-tool-executor-max-tool-calls executor))
        (used (%budgeted-tool-executor-used executor)))
    (when (and limit (>= used limit))
      (setf (%budgeted-tool-executor-exceeded-p executor) t)
      (error 'subagent-budget-exceeded
             :kind :tool-calls
             :limit limit
             :used used
             :tool-id (tool-call-name tool-call)))
    (incf (%budgeted-tool-executor-used executor))
    (execute-tool-call (%budgeted-tool-executor-inner executor)
                       tool-call
                       execution-context)))

;;; Subagent results

(defclass <subagent-run-result> ()
  ((subagent-id :initarg :subagent-id
                :reader subagent-run-result-subagent-id)
   (task :initarg :task
         :reader subagent-run-result-task)
   (status :initarg :status
           :reader subagent-run-result-status)
   (condition :initarg :condition
              :initform nil
              :reader subagent-run-result-condition)
   (agent-run-result :initarg :agent-run-result
                     :initform nil
                     :reader subagent-run-result-agent-run-result)
   (output :initarg :output
           :initform nil
           :reader subagent-run-result-output)
   (stop-reason :initarg :stop-reason
                :initform nil
                :reader subagent-run-result-stop-reason)
   (turns :initarg :turns
          :initform 0
          :reader subagent-run-result-turns)
   (tool-call-count :initarg :tool-call-count
                    :initform 0
                    :reader subagent-run-result-tool-call-count)
   (budget-exceeded-p :initarg :budget-exceeded-p
                      :initform nil
                      :reader subagent-run-result-budget-exceeded-p)
   (agent :initarg :agent
          :initform nil
          :reader subagent-run-result-agent)
   (context :initarg :context
            :initform nil
            :reader subagent-run-result-context)
   (name :initarg :name
         :initform nil
         :reader subagent-run-result-name)
   (session-id :initarg :session-id
               :initform nil
               :reader subagent-run-result-session-id)
   (depth :initarg :depth
          :initform nil
          :reader subagent-run-result-depth)
   (forked-p :initarg :forked-p
             :initform nil
             :reader subagent-run-result-forked-p))
  (:documentation "Structured result of one isolated subagent execution."))

(defun %normalize-context-factory (factory)
  (cond
    ((functionp factory) factory)
    ((and (symbolp factory) (fboundp factory)) (symbol-function factory))
    (t
     (error 'invalid-subagent-execution
            :reason (format nil "Context factory must be a function or fbound symbol, got ~S."
                            factory)))))

(defun %default-subagent-context-factory (parent-context subagent)
  (declare (ignore subagent))
  (make-isolated-subagent-context parent-context))

(defun run-subagent (parent-context subagent task
                     &key (max-turns nil max-turns-supplied-p)
                          (max-tool-calls nil max-tool-calls-supplied-p)
                          (context-factory nil context-factory-supplied-p)
                          (scope nil scope-supplied-p))
  "Run SUBAGENT for TASK in a fresh isolated context and return a <SUBAGENT-RUN-RESULT>.

PARENT-CONTEXT supplies providers for the default isolated context; the child
context is fresh and mutations do not leak to the parent. MAX-TURNS defaults to
SUBAGENT-MAX-TURNS and MAX-TOOL-CALLS defaults to SUBAGENT-MAX-TOOL-CALLS.
SCOPE optionally supplies a parent scope for a per-run child scope (disposed
after the run); otherwise SUBAGENT-SCOPE is used. Execution errors are captured
in the returned result with status :ERROR rather than re-signaled."
  (check-type parent-context <context>)
  (check-type subagent <subagent>)
  (unless (stringp task)
    (error 'invalid-subagent-execution
           :reason (format nil "Subagent task must be a string, got ~S." task)))
  (let* ((effective-max-turns
           (if max-turns-supplied-p max-turns (subagent-max-turns subagent)))
         (effective-max-tool-calls
           (if max-tool-calls-supplied-p
               max-tool-calls
               (subagent-max-tool-calls subagent)))
         (resolved-context-factory
           (if (and context-factory-supplied-p context-factory)
               (%normalize-context-factory context-factory)
               #'%default-subagent-context-factory))
         (scope-parent (if scope-supplied-p scope (subagent-scope subagent)))
         (run-scope (when scope-parent
                      (unless (typep scope-parent '<scope>)
                        (error 'invalid-subagent-execution
                               :reason (format nil "Subagent scope must be NIL or a <SCOPE>, got ~S."
                                               scope-parent)))
                      (scope-child scope-parent
                                   :name (list (subagent-id subagent) :run)))))
    (unless (and (integerp effective-max-turns) (plusp effective-max-turns))
      (error 'invalid-subagent-execution
             :reason (format nil "Max turns must be a positive integer, got ~S."
                             effective-max-turns)))
    (unless (or (null effective-max-tool-calls)
                (and (integerp effective-max-tool-calls)
                     (>= effective-max-tool-calls 0)))
      (error 'invalid-subagent-execution
             :reason
             (format nil "Max tool calls must be NIL or a non-negative integer, got ~S."
                     effective-max-tool-calls)))
    (let ((budgeted nil)
          (child-context nil))
      (unwind-protect
           (handler-case
               (let* ((context (funcall resolved-context-factory parent-context subagent)))
                 (unless (typep context '<context>)
                   (error 'invalid-subagent-execution
                          :reason (format nil "Context factory returned ~S, not a <CONTEXT>."
                                          context)))
                 (setf child-context context
                       budgeted (make-instance '<budgeted-tool-executor>
                                               :inner (subagent-tool-executor subagent)
                                               :max-tool-calls effective-max-tool-calls))
                 (let* ((tool-registry
                          (if run-scope
                              (make-tool-registry
                               :definitions (tool-registry-definitions
                                             (subagent-tool-registry subagent))
                               :scope run-scope)
                              (subagent-tool-registry subagent)))
                        (agent
                          (make-agent :context context
                                      :provider-id (subagent-provider-id subagent)
                                      :model (subagent-model subagent)
                                      :system-prompt (subagent-system-prompt subagent)
                                      :scope run-scope
                                      :tool-registry tool-registry
                                      :tool-executor budgeted
                                      :max-turns effective-max-turns
                                      :temperature (subagent-temperature subagent)
                                      :max-tokens (subagent-max-tokens subagent)
                                      :retry-policy (subagent-retry-policy subagent)
                                      :timeout (subagent-timeout subagent))))
                   (conversation-append-message (agent-conversation agent)
                                                (make-user-message task))
                   (let* ((run-result (run-agent agent))
                          (final-message (agent-run-result-final-message run-result))
                          (output (if final-message
                                      (message-content final-message)
                                      ""))
                          (stop-reason (agent-run-result-stop-reason run-result))
                          (turns (agent-run-result-turns run-result))
                          (tool-calls (%budgeted-tool-executor-used budgeted))
                          (exceeded-p (or (%budgeted-tool-executor-exceeded-p budgeted)
                                          (eq stop-reason :max-turns))))
                     (make-instance '<subagent-run-result>
                                    :subagent-id (subagent-id subagent)
                                    :task task
                                    :status :ok
                                    :condition nil
                                    :agent-run-result run-result
                                    :output output
                                    :stop-reason stop-reason
                                    :turns turns
                                    :tool-call-count tool-calls
                                    :budget-exceeded-p exceeded-p
                                    :agent agent
                                    :context context))))
             (error (condition)
               (make-instance '<subagent-run-result>
                              :subagent-id (subagent-id subagent)
                              :task task
                              :status :error
                              :condition condition
                              :agent-run-result nil
                              :output nil
                              :stop-reason nil
                              :turns 0
                              :tool-call-count
                              (if budgeted
                                  (%budgeted-tool-executor-used budgeted)
                                  0)
                              :budget-exceeded-p
                              (if budgeted
                                  (%budgeted-tool-executor-exceeded-p budgeted)
                                  nil)
                              :agent nil
                              :context child-context)))
        (when run-scope
          (scope-dispose run-scope :signal-errors nil))))))

(defun run-subagent-tasks (parent-context subagent tasks
                           &key (max-turns nil max-turns-supplied-p)
                                (max-tool-calls nil max-tool-calls-supplied-p)
                                (context-factory nil context-factory-supplied-p)
                                (scope nil scope-supplied-p))
  "Run TASKS sequentially as separate isolated subagent executions.

Each task receives a fresh isolated context and fresh budgets. Return the list
of <SUBAGENT-RUN-RESULT> objects in task order."
  (check-type parent-context <context>)
  (check-type subagent <subagent>)
  (unless (and (%proper-list-p tasks) (every #'stringp tasks))
    (error 'invalid-subagent-execution
           :reason (format nil "Subagent tasks must be a list of strings, got ~S." tasks)))
  (let ((arguments
          (append (when max-turns-supplied-p (list :max-turns max-turns))
                  (when max-tool-calls-supplied-p (list :max-tool-calls max-tool-calls))
                  (when context-factory-supplied-p
                    (list :context-factory context-factory))
                  (when scope-supplied-p (list :scope scope))))
        (results '()))
    (dolist (task tasks (nreverse results))
      (push (apply #'run-subagent parent-context subagent task arguments) results))))
