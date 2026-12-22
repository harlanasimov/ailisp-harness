(in-package #:lisp-harness.orchestration)

;;; Named subagent providers

(defclass <subagent-provider> ()
  ((id :initarg :id
       :reader subagent-provider-id)
   (fork-p :initarg :fork-p
           :initform nil
           :reader subagent-provider-fork-p))
  (:documentation "Base adapter for named subagent providers (local or external)."))

(defclass <local-subagent-provider> (<subagent-provider>)
  ()
  (:documentation "Local in-process subagent provider using the harness agent runtime."))

(defun make-local-subagent-provider (&key (id :local) (fork-p nil))
  "Create a local subagent provider named ID; FORK-P enables session fork history."
  (unless (and id (symbolp id))
    (error 'invalid-subagent-provider
           :reason (format nil "Provider id must be a non-nil symbol, got ~S." id)))
  (make-instance '<local-subagent-provider> :id id :fork-p fork-p))

(defgeneric subagent-provider-open-session (provider manager handle)
  (:documentation "Prepare durable child session state for HANDLE; return a write handle or NIL."))

(defgeneric subagent-provider-run (provider manager handle)
  (:documentation "Execute HANDLE's subagent using PROVIDER and return <SUBAGENT-RUN-RESULT>."))

(defmethod subagent-provider-open-session ((provider <subagent-provider>) manager handle)
  (declare (ignore provider manager handle))
  nil)

(defmethod subagent-provider-run ((provider <subagent-provider>) manager handle)
  (declare (ignore manager handle))
  (error 'invalid-subagent-execution
         :reason (format nil "Subagent provider ~S does not implement SUBAGENT-PROVIDER-RUN."
                         (subagent-provider-id provider))))

(defclass <subagent-provider-registry> ()
  ((providers :initform (make-hash-table :test #'eq))
   (order :initform '()))
  (:documentation "Named registry of subagent providers."))

(defun make-subagent-provider-registry (&key providers)
  "Create a provider registry, optionally registering PROVIDERS in order."
  (check-type providers list)
  (let ((registry (make-instance '<subagent-provider-registry>)))
    (dolist (provider providers registry)
      (subagent-provider-register registry provider))))

(defun subagent-provider-register (registry provider)
  "Register PROVIDER by id and return PROVIDER."
  (check-type registry <subagent-provider-registry>)
  (check-type provider <subagent-provider>)
  (let ((id (subagent-provider-id provider)))
    (unless (and id (symbolp id))
      (error 'invalid-subagent-provider
             :reason (format nil "Provider id must be a non-nil symbol, got ~S." id)))
    (when (nth-value 1 (gethash id (slot-value registry 'providers)))
      (error 'duplicate-subagent-provider :provider-id id))
    (setf (gethash id (slot-value registry 'providers)) provider)
    (setf (slot-value registry 'order)
          (append (slot-value registry 'order) (list id)))
    provider))

(defun subagent-provider-find (registry provider-id)
  "Return provider PROVIDER-ID, or NIL."
  (check-type registry <subagent-provider-registry>)
  (gethash provider-id (slot-value registry 'providers)))

(defun subagent-provider-ids (registry)
  "Return registered provider ids in registration order."
  (check-type registry <subagent-provider-registry>)
  (copy-list (slot-value registry 'order)))

;;; Managed subagent handles

(defclass <managed-subagent> ()
  ((name :initarg :name :reader managed-subagent-name)
   (session-id :initarg :session-id :reader managed-subagent-session-id)
   (provider-id :initarg :provider-id :reader managed-subagent-provider-id)
   (spec :initarg :spec :reader managed-subagent-spec)
   (task :initarg :task :reader managed-subagent-task)
   (parent-name :initarg :parent-name :initform nil :reader managed-subagent-parent-name)
   (depth :initarg :depth :initform 0 :reader managed-subagent-depth)
   (forked-p :initarg :forked-p :initform nil :reader managed-subagent-forked-p)
   (forked-from :initarg :forked-from :initform nil :reader managed-subagent-forked-from)
   (status :initform :registered :accessor managed-subagent-status)
   (result :initform nil :accessor managed-subagent-result)
   (session-handle :initform nil :accessor managed-subagent-session-handle)
   (agent :initform nil :accessor managed-subagent-agent)
   (parent-context :initarg :parent-context :reader %managed-subagent-parent-context)
   (context-factory :initarg :context-factory :reader %managed-subagent-context-factory)
   (scope :initarg :scope :initform nil :reader managed-subagent-scope)
   (cancellation-token :initform (make-cancellation-token)
                       :reader managed-subagent-cancellation-token)
   (interrupted-p :initform nil :accessor managed-subagent-interrupted-p)
   (metadata :initarg :metadata :initform nil :reader %managed-subagent-metadata)
   (thread :initform nil :accessor %managed-subagent-thread))
  (:documentation "Handle for one asynchronous named managed subagent run with durable session ownership."))

(defclass <subagent-manager> ()
  ((providers :initarg :providers :reader subagent-manager-providers)
   (backend :initarg :backend :reader subagent-manager-backend)
   (max-active-subagents :initarg :max-active-subagents
                         :reader subagent-manager-max-active-subagents)
   (max-depth :initarg :max-depth
              :reader subagent-manager-max-depth)
   (default-context :initarg :default-context
                    :initform nil
                    :reader subagent-manager-default-context)
   (default-scope :initarg :default-scope
                  :initform nil
                  :reader subagent-manager-default-scope)
   (handles :initform (make-hash-table :test #'equal))
   (by-session :initform (make-hash-table :test #'equal))
   (order :initform '()))
  (:documentation "Named subagent runtime with provider registry, limits, async handles, and durable sessions."))

(defun make-subagent-manager (&key providers backend (max-active-subagents 4)
                                    (max-depth 2) default-context default-scope)
  "Create a managed subagent runtime.

PROVIDERS is an optional provider list; when NIL, local :LOCAL and :FORK
providers are registered. BACKEND defaults to a fresh memory session backend.
MAX-ACTIVE-SUBAGENTS and MAX-DEPTH bound active child count and nesting depth."
  (unless (and (integerp max-active-subagents) (plusp max-active-subagents))
    (error 'invalid-subagent
           :reason (format nil "Max active subagents must be a positive integer, got ~S."
                           max-active-subagents)))
  (unless (and (integerp max-depth) (>= max-depth 0))
    (error 'invalid-subagent
           :reason (format nil "Max depth must be a non-negative integer, got ~S."
                           max-depth)))
  (when (and default-scope
             (not (and (typep default-scope '<scope>)
                       (not (scope-disposed-p default-scope)))))
    (error 'invalid-subagent
           :reason (format nil "Default scope must be a live <SCOPE>, got ~S."
                           default-scope)))
  (let* ((registry (make-subagent-provider-registry :providers providers))
         (effective-registry registry))
    (when (null providers)
      (subagent-provider-register
       effective-registry (make-local-subagent-provider :id :local :fork-p nil))
      (subagent-provider-register
       effective-registry (make-local-subagent-provider :id :fork :fork-p t)))
    (make-instance '<subagent-manager>
                   :providers effective-registry
                   :backend (or backend (make-memory-session-backend))
                   :max-active-subagents max-active-subagents
                   :max-depth max-depth
                   :default-context default-context
                   :default-scope default-scope)))

(defun subagent-manager-register-provider (manager provider)
  "Register PROVIDER in MANAGER's named provider registry and return it."
  (check-type manager <subagent-manager>)
  (subagent-provider-register (subagent-manager-providers manager) provider))

(defun subagent-manager-provider (manager provider-id)
  "Return provider PROVIDER-ID or signal UNKNOWN-SUBAGENT-PROVIDER."
  (check-type manager <subagent-manager>)
  (or (subagent-provider-find (subagent-manager-providers manager) provider-id)
      (error 'unknown-subagent-provider :provider-id provider-id)))

(defun subagent-manager-active-count (manager)
  "Return the number of registered/running managed subagents."
  (check-type manager <subagent-manager>)
  (count-if (lambda (handle)
              (member (managed-subagent-status handle) '(:registered :running) :test #'eq))
            (subagent-manager-list manager)))

(defun subagent-manager-list (manager)
  "Return managed subagent handles in spawn order."
  (check-type manager <subagent-manager>)
  (mapcar (lambda (id) (gethash id (slot-value manager 'handles)))
          (slot-value manager 'order)))

(defun subagent-manager-names (manager)
  "Return managed subagent names in spawn order."
  (check-type manager <subagent-manager>)
  (mapcar #'managed-subagent-name (subagent-manager-list manager)))

(defun subagent-manager-session-ids (manager)
  "Return managed subagent session ids in spawn order."
  (check-type manager <subagent-manager>)
  (mapcar #'managed-subagent-session-id (subagent-manager-list manager)))

(defun subagent-manager-find (manager identifier)
  "Find a managed subagent by name or session id, returning NIL when absent."
  (check-type manager <subagent-manager>)
  (or (gethash identifier (slot-value manager 'handles))
      (gethash identifier (slot-value manager 'by-session))))

(defun %manager-require-subagent (manager identifier)
  (or (subagent-manager-find manager identifier)
      (error 'unknown-managed-subagent :identifier identifier)))

(defun %managed-identifier-used-p (manager identifier)
  (or (nth-value 1 (gethash identifier (slot-value manager 'handles)))
      (nth-value 1 (gethash identifier (slot-value manager 'by-session)))))

(defun %unique-subagent-session-id (manager name)
  (let ((index 1))
    (loop
      (let ((candidate (format nil "~A-session-~D" name index)))
        (unless (%managed-identifier-used-p manager candidate)
          (return candidate))
        (incf index)))))

(defun %run-managed-in-thread (manager handle provider)
  (let ((result nil))
    (handler-case
        (setf result (subagent-provider-run provider manager handle))
      (error (condition)
        (setf result
              (make-instance '<subagent-run-result>
                             :subagent-id (subagent-id (managed-subagent-spec handle))
                             :task (managed-subagent-task handle)
                             :status (if (or (typep condition 'agent-cancelled)
                                             (typep condition 'tool-execution-cancelled)
                                             (cancellation-token-cancelled-p
                                              (managed-subagent-cancellation-token handle)))
                                         :cancelled :error)
                             :condition condition
                             :agent-run-result nil
                             :output nil
                             :stop-reason nil
                             :turns 0
                             :tool-call-count 0
                             :budget-exceeded-p nil
                             :agent nil
                             :context nil
                             :name (managed-subagent-name handle)
                             :session-id (managed-subagent-session-id handle)
                             :depth (managed-subagent-depth handle)
                             :forked-p (managed-subagent-forked-p handle)))))
    (let ((session-handle (managed-subagent-session-handle handle)))
      (when (and session-handle (not (session-handle-closed-p session-handle)))
        (ignore-errors (session-handle-flush session-handle))
        (ignore-errors (session-handle-close session-handle))))
    (setf (managed-subagent-result handle) result
          (managed-subagent-status handle) :settled)
    result))

(defun %spawn-managed-subagent (manager name task spec provider-id
                                &key parent-name parent-context context-factory
                                     scope session-id metadata forked-from)
  (check-type manager <subagent-manager>)
  (check-type spec <subagent>)
  (unless (and (stringp name) (plusp (length name)))
    (error 'invalid-subagent
           :reason (format nil "Managed subagent name must be a non-empty string, got ~S."
                           name)))
  (unless (stringp task)
    (error 'invalid-subagent-execution
           :reason (format nil "Managed subagent task must be a string, got ~S." task)))
  (unless (or (null session-id) (and (stringp session-id) (plusp (length session-id))))
    (error 'invalid-subagent
           :reason (format nil "Subagent session id must be NIL or a non-empty string, got ~S."
                           session-id)))
  (%validate-metadata metadata
                     (lambda (reason)
                       (error 'invalid-subagent :reason reason)))
  (let* ((provider (subagent-manager-provider manager provider-id))
         (parent-handle (when parent-name (%manager-require-subagent manager parent-name)))
         (depth (if parent-handle (1+ (managed-subagent-depth parent-handle)) 0))
         (limit (subagent-manager-max-active-subagents manager))
         (active (subagent-manager-active-count manager))
         (effective-session-id (or session-id
                                   (%unique-subagent-session-id manager name)))
         (effective-scope (or scope (subagent-scope spec)
                              (subagent-manager-default-scope manager))))
    (when (> depth (subagent-manager-max-depth manager))
      (error 'subagent-depth-exceeded
             :depth depth :limit (subagent-manager-max-depth manager)))
    (when (>= active limit)
      (error 'subagent-capacity-exceeded :limit limit :active active))
    (when (or (%managed-identifier-used-p manager name)
              (%managed-identifier-used-p manager effective-session-id))
      (error 'duplicate-managed-subagent
             :identifier (if (%managed-identifier-used-p manager name)
                             name effective-session-id)))
    (when (and effective-scope (not (and (typep effective-scope '<scope>)
                                         (not (scope-disposed-p effective-scope)))))
      (error 'invalid-subagent
             :reason (format nil "Subagent scope must be a live <SCOPE>, got ~S."
                             effective-scope)))
    (when (and context-factory
               (not (or (functionp context-factory)
                        (and (symbolp context-factory) (fboundp context-factory)))))
      (error 'invalid-subagent-execution
             :reason (format nil "Context factory must be callable, got ~S." context-factory)))
    (let* ((effective-context (or parent-context
                                  (subagent-manager-default-context manager)
                                  (make-context)))
           (handle
             (make-instance '<managed-subagent>
                            :name name
                            :session-id effective-session-id
                            :provider-id provider-id
                            :spec spec
                            :task task
                            :parent-name (and parent-handle
                                              (managed-subagent-name parent-handle))
                            :depth depth
                            :forked-p (subagent-provider-fork-p provider)
                            :forked-from forked-from
                            :metadata metadata
                            :parent-context effective-context
                            :context-factory
                            (if context-factory
                                (%normalize-context-factory context-factory)
                                #'%default-subagent-context-factory)
                            :scope effective-scope)))
      (setf (managed-subagent-session-handle handle)
            (subagent-provider-open-session provider manager handle))
      (when (managed-subagent-forked-p handle)
        (unless (and (stringp forked-from) (plusp (length forked-from)))
          (error 'invalid-subagent-execution
                 :reason "Fork subagent requires a non-empty :FROM-SESSION-ID.")))
      (setf (gethash name (slot-value manager 'handles)) handle
            (gethash effective-session-id (slot-value manager 'by-session)) handle
            (slot-value manager 'order)
            (append (slot-value manager 'order) (list name)))
      (setf (managed-subagent-status handle) :running)
      (setf (managed-subagent-result handle) nil)
      (setf (%managed-subagent-thread handle)
            (if (platform-threading-supported-p)
                (spawn-thread
                 (lambda () (%run-managed-in-thread manager handle provider))
                 :name (format nil "subagent-~A" name))
                (progn
                  (%run-managed-in-thread manager handle provider)
                  nil)))
      handle)))

(defun subagent-manager-spawn (manager name task spec &key (provider :local)
                                                       parent-name parent-context
                                                       context-factory scope
                                                       session-id metadata)
  "Spawn a managed subagent NAME for TASK from SPEC using provider PROVIDER.

Returns immediately with a <MANAGED-SUBAGENT> handle running in a background
thread. Metadata and session state are owned through the manager backend."
  (%spawn-managed-subagent manager name task spec provider
                           :parent-name parent-name
                           :parent-context parent-context
                           :context-factory context-factory
                           :scope scope
                           :session-id session-id
                           :metadata metadata
                           :forked-from nil))

(defun subagent-manager-fork (manager name task spec from-session-id
                              &key (provider :fork) parent-name parent-context
                                   context-factory scope session-id metadata)
  "Fork subagent NAME from FROM-SESSION-ID using a fork provider.

The child session starts by copying FROM-SESSION-ID history via session-fork
and runs independently using SPEC."
  (check-type manager <subagent-manager>)
  (unless (and (stringp from-session-id) (plusp (length from-session-id)))
    (error 'invalid-subagent-execution
           :reason (format nil "Fork source session id must be a non-empty string, got ~S."
                           from-session-id)))
  (let ((provider-object (subagent-manager-provider manager provider)))
    (unless (subagent-provider-fork-p provider-object)
      (error 'invalid-subagent-execution
             :reason (format nil "Subagent provider ~S does not support fork." provider))))
  (%spawn-managed-subagent manager name task spec provider
                           :parent-name parent-name
                           :parent-context parent-context
                           :context-factory context-factory
                           :scope scope
                           :session-id session-id
                           :metadata metadata
                           :forked-from from-session-id))

;;; Local provider implementation

(defmethod subagent-provider-open-session ((provider <local-subagent-provider>)
                                           manager handle)
  (let* ((backend (subagent-manager-backend manager))
         (sid (managed-subagent-session-id handle))
         (metadata (append
                    (list :subagent-name (managed-subagent-name handle)
                          :subagent-provider (managed-subagent-provider-id handle)
                          :subagent-depth (managed-subagent-depth handle))
                    (when (managed-subagent-parent-name handle)
                      (list :subagent-parent (managed-subagent-parent-name handle)))
                    (copy-list (%managed-subagent-metadata handle)))))
    (if (managed-subagent-forked-p handle)
        (let ((source (managed-subagent-forked-from handle)))
          (unless (and (stringp source) (plusp (length source)))
            (error 'invalid-subagent-execution
                   :reason "Fork subagent requires a source session id."))
          (session-fork backend source sid :metadata metadata))
        (progn
          (when (session-backend-exists-p backend sid)
            (error 'duplicate-managed-subagent :identifier sid))
          (open-session-handle backend sid
                               :mode :write
                               :metadata metadata
                               :recover nil)))))

(defun %managed-subagent-context (handle spec)
  (let ((factory (%managed-subagent-context-factory handle))
        (parent (%managed-subagent-parent-context handle)))
    (funcall factory parent spec)))

(defmethod subagent-provider-run ((provider <local-subagent-provider>)
                                  manager handle)
  (declare (ignore provider))
  (let* ((spec (managed-subagent-spec handle))
         (task (managed-subagent-task handle))
         (session-handle (managed-subagent-session-handle handle))
         (log (session-handle-log session-handle))
         (parent-scope (managed-subagent-scope handle))
         (run-scope (when parent-scope
                      (scope-child parent-scope
                                   :name (list (subagent-id spec) :run))))
         (effective-scope (or run-scope parent-scope))
         (context nil)
         (budgeted nil)
         (agent nil)
         (token (managed-subagent-cancellation-token handle)))
    (unwind-protect
         (handler-case
             (let* ((system-prompt (subagent-system-prompt spec))
                    (has-history-p (not (null (session-log-model-messages log)))))
               (when (and system-prompt has-history-p)
                 (session-log-append
                  log
                  (make-message-event :message (make-system-message system-prompt)
                                      :delivery :normal)))
               (setf context (%managed-subagent-context handle spec))
               (unless (typep context '<context>)
                 (error 'invalid-subagent-execution
                        :reason (format nil "Subagent context factory returned ~S, not a <CONTEXT>."
                                        context)))
               (setf budgeted
                     (make-instance '<budgeted-tool-executor>
                                    :inner (subagent-tool-executor spec)
                                    :max-tool-calls (subagent-max-tool-calls spec)))
               (let* ((tool-registry
                        (if effective-scope
                            (make-tool-registry
                             :definitions (tool-registry-definitions
                                           (subagent-tool-registry spec))
                             :scope effective-scope)
                            (subagent-tool-registry spec)))
                      (effective-agent
                        (make-agent
                         :context context
                         :provider-id (subagent-provider-id spec)
                         :model (subagent-model spec)
                         :system-prompt (if has-history-p nil system-prompt)
                         :scope effective-scope
                         :tool-registry tool-registry
                         :tool-executor budgeted
                         :max-turns (subagent-max-turns spec)
                         :temperature (subagent-temperature spec)
                         :max-tokens (subagent-max-tokens spec)
                         :retry-policy (subagent-retry-policy spec)
                         :timeout (subagent-timeout spec)
                         :event-log log
                         :checkpoint-function (make-session-checkpoint-function session-handle))))
                 (setf agent effective-agent
                       (managed-subagent-agent handle) effective-agent)
                 (%append-extension
                  log :subagent
                  (list :action :started
                        :name (managed-subagent-name handle)
                        :session-id (managed-subagent-session-id handle)
                        :provider-id (managed-subagent-provider-id handle)
                        :depth (managed-subagent-depth handle)
                        :task task)
                  :source "subagent-manager"
                  :flush t)
                 (conversation-append-message (agent-conversation effective-agent)
                                              (make-user-message task))
                 (let* ((run-result (run-agent effective-agent
                                               :cancellation-token token))
                        (stop-reason (agent-run-result-stop-reason run-result))
                        (final-message (agent-run-result-final-message run-result))
                        (output (if final-message (message-content final-message) ""))
                        (cancelled-p (or (eq stop-reason :cancelled)
                                         (cancellation-token-cancelled-p token)))
                        (status (if cancelled-p :cancelled :ok))
                        (condition (when cancelled-p
                                     (make-condition 'agent-cancelled :reason
                                                     (or (cancellation-token-reason token)
                                                         "Subagent cancelled."))))
                        (result
                          (make-instance '<subagent-run-result>
                                         :subagent-id (subagent-id spec)
                                         :task task
                                         :status status
                                         :condition condition
                                         :agent-run-result run-result
                                         :output output
                                         :stop-reason stop-reason
                                         :turns (agent-run-result-turns run-result)
                                         :tool-call-count (%budgeted-tool-executor-used budgeted)
                                         :budget-exceeded-p
                                         (or (%budgeted-tool-executor-exceeded-p budgeted)
                                             (eq stop-reason :max-turns))
                                         :agent effective-agent
                                         :context context
                                         :name (managed-subagent-name handle)
                                         :session-id (managed-subagent-session-id handle)
                                         :depth (managed-subagent-depth handle)
                                         :forked-p (managed-subagent-forked-p handle))))
                   (%append-extension
                    log :subagent
                    (list :action :settled
                          :name (managed-subagent-name handle)
                          :session-id (managed-subagent-session-id handle)
                          :status status
                          :output output)
                    :source "subagent-manager"
                    :flush t)
                   (session-handle-flush session-handle)
                   result)))
           (error (condition)
             (let* ((cancelled-p (or (typep condition 'agent-cancelled)
                                     (typep condition 'tool-execution-cancelled)
                                     (cancellation-token-cancelled-p token)))
                    (status (if cancelled-p :cancelled :error)))
               (when (and (managed-subagent-session-handle handle)
                          (not (session-handle-closed-p
                                (managed-subagent-session-handle handle))))
                 (ignore-errors
                  (%append-extension
                   (session-handle-log (managed-subagent-session-handle handle))
                   :subagent
                   (list :action :settled
                         :name (managed-subagent-name handle)
                         :session-id (managed-subagent-session-id handle)
                         :status status
                         :condition-text (format nil "~A" condition))
                   :source "subagent-manager"
                   :flush t)))
               (make-instance '<subagent-run-result>
                              :subagent-id (subagent-id spec)
                              :task task
                              :status status
                              :condition condition
                              :agent-run-result nil
                              :output nil
                              :stop-reason nil
                              :turns 0
                              :tool-call-count
                              (if budgeted (%budgeted-tool-executor-used budgeted) 0)
                              :budget-exceeded-p
                              (if budgeted
                                  (%budgeted-tool-executor-exceeded-p budgeted)
                                  nil)
                              :agent agent
                              :context context
                              :name (managed-subagent-name handle)
                              :session-id (managed-subagent-session-id handle)
                              :depth (managed-subagent-depth handle)
                              :forked-p (managed-subagent-forked-p handle)))))
      (when run-scope
        (scope-dispose run-scope :signal-errors nil)))))

;;; Handle operations

(defun subagent-status (handle)
  "Return a managed subagent's lifecycle status."
  (check-type handle <managed-subagent>)
  (managed-subagent-status handle))

(defun subagent-result (handle)
  "Return a managed subagent's structured result, or NIL before settlement."
  (check-type handle <managed-subagent>)
  (managed-subagent-result handle))

(defun subagent-wait (handle)
  "Wait until HANDLE settles and return its structured <SUBAGENT-RUN-RESULT>."
  (check-type handle <managed-subagent>)
  (loop until (eq (managed-subagent-status handle) :settled)
        do (platform-sleep 0.005))
  (managed-subagent-result handle))

(defun subagent-cancel (handle &optional reason)
  "Cancel HANDLE's run cooperatively and return HANDLE."
  (check-type handle <managed-subagent>)
  (unless (eq (managed-subagent-status handle) :settled)
    (cancel-cancellation-token (managed-subagent-cancellation-token handle)
                               (or reason "Subagent cancelled.")))
  handle)

(defun subagent-interrupt (handle &optional reason)
  "Interrupt HANDLE's run (sets interrupted flag and cancels) and return HANDLE."
  (check-type handle <managed-subagent>)
  (setf (managed-subagent-interrupted-p handle) t)
  (subagent-cancel handle (or reason "Subagent interrupted.")))

(defun subagent-send-message (handle message &key (delivery :steer))
  "Durably enqueue MESSAGE (string) into HANDLE's child session log.

DELIVERY is one of :NORMAL, :INJECT, :STEER, :FOLLOWUP. Signals
INVALID-SUBAGENT-EXECUTION when HANDLE is not active."
  (check-type handle <managed-subagent>)
  (unless (stringp message)
    (error 'invalid-subagent-execution
           :reason (format nil "Subagent message must be a string, got ~S." message)))
  (unless (member delivery '(:normal :inject :steer :followup) :test #'eq)
    (error 'invalid-subagent-execution
           :reason (format nil "Invalid message delivery ~S." delivery)))
  (when (eq (managed-subagent-status handle) :settled)
    (error 'invalid-subagent-execution
           :reason (format nil "Subagent ~S is already settled." (managed-subagent-name handle))))
  (let* ((session-handle (managed-subagent-session-handle handle))
         (message-object (make-user-message message)))
    (unless (and session-handle (not (session-handle-closed-p session-handle)))
      (error 'invalid-subagent-execution
             :reason (format nil "Subagent ~S has no open session handle."
                             (managed-subagent-name handle))))
    (session-handle-append-event
     session-handle
     (make-message-event :message message-object :delivery delivery))
    (session-handle-flush session-handle)
    message-object))

(defun subagent-lineage (handle)
  "Return durable fork lineage for HANDLE when available, or NIL."
  (check-type handle <managed-subagent>)
  (let ((session-handle (managed-subagent-session-handle handle)))
    (when session-handle
      (session-lineage (session-handle-metadata session-handle)))))
