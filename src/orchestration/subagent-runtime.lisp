(in-package #:ailh-orchestration)

;;; Managed subagent runtime and manager

;;; Managed subagent handles

(defclass managed-subagent ()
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
   (fiber :initform nil :accessor %managed-subagent-fiber))
  (:documentation "Handle for one asynchronous named managed subagent run with durable session ownership."))

(defclass subagent-manager ()
  ((providers :initarg :providers :reader subagent-manager-providers)
   (backend :initarg :backend :reader subagent-manager-backend)
   (agent-loop :initarg :agent-loop :initform nil
               :reader subagent-manager-agent-loop)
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
  (:documentation "Named subagent runtime with provider registry, execution loop, limits, async handles, and durable sessions."))

(defun make-subagent-manager (&key providers backend (max-active-subagents 4)
                                    (max-depth 2) default-context default-scope
                                    (agent-loop nil agent-loop-supplied-p))
  "Create a managed subagent runtime.

PROVIDERS is an optional provider list; when NIL, local :LOCAL and :FORK
providers are registered. BACKEND defaults to a fresh memory session backend.
AGENT-LOOP supplies the execution loop; when omitted the default AGENT-LOOP
implementation is used. MAX-ACTIVE-SUBAGENTS and MAX-DEPTH bound active child
count and nesting depth."
  (unless (and (integerp max-active-subagents) (plusp max-active-subagents))
    (error 'invalid-subagent
           :reason (format nil "Max active subagents must be a positive integer, got ~S."
                           max-active-subagents)))
  (unless (and (integerp max-depth) (>= max-depth 0))
    (error 'invalid-subagent
           :reason (format nil "Max depth must be a non-negative integer, got ~S."
                           max-depth)))
  (when (and agent-loop-supplied-p (not (typep agent-loop 'agent-loop)))
    (error 'invalid-subagent
           :reason (format nil "Agent loop must be an AGENT-LOOP, got ~S."
                           agent-loop)))
  (when (and default-scope
             (not (and (typep default-scope 'scope)
                       (not (scope-disposed-p default-scope)))))
    (error 'invalid-subagent
           :reason (format nil "Default scope must be a live SCOPE, got ~S."
                           default-scope)))
  (let* ((registry (make-subagent-provider-registry :providers providers))
         (effective-registry registry)
         (effective-agent-loop
           (if agent-loop-supplied-p agent-loop (make-default-agent-loop))))
    (when (null providers)
      (subagent-provider-register
       effective-registry (make-local-subagent-provider :id :local :fork-p nil))
      (subagent-provider-register
       effective-registry (make-local-subagent-provider :id :fork :fork-p t)))
    (make-instance 'subagent-manager
                   :providers effective-registry
                   :backend (or backend (make-memory-session-backend))
                   :agent-loop effective-agent-loop
                   :max-active-subagents max-active-subagents
                   :max-depth max-depth
                   :default-context default-context
                   :default-scope default-scope)))

(defun %require-subagent-agent-loop (manager)
  (let ((loop (subagent-manager-agent-loop manager)))
    (unless (typep loop 'agent-loop)
      (error 'invalid-subagent-execution
             :reason (format nil "Subagent manager requires an AGENT-LOOP, got ~S."
                             loop)))
    loop))

(defun subagent-manager-register-provider (manager provider)
  "Register PROVIDER in MANAGER's named provider registry and return it."
  (check-type manager subagent-manager)
  (subagent-provider-register (subagent-manager-providers manager) provider))

(defun subagent-manager-provider (manager provider-id)
  "Return provider PROVIDER-ID or signal UNKNOWN-SUBAGENT-PROVIDER."
  (check-type manager subagent-manager)
  (or (subagent-provider-find (subagent-manager-providers manager) provider-id)
      (error 'unknown-subagent-provider :provider-id provider-id)))

(defun subagent-manager-active-count (manager)
  "Return the number of registered/running managed subagents."
  (check-type manager subagent-manager)
  (count-if (lambda (handle)
              (member (managed-subagent-status handle) '(:registered :running) :test #'eq))
            (subagent-manager-list manager)))

(defun subagent-manager-list (manager)
  "Return managed subagent handles in spawn order."
  (check-type manager subagent-manager)
  (mapcar (lambda (id) (gethash id (slot-value manager 'handles)))
          (slot-value manager 'order)))

(defun subagent-manager-names (manager)
  "Return managed subagent names in spawn order."
  (check-type manager subagent-manager)
  (mapcar #'managed-subagent-name (subagent-manager-list manager)))

(defun subagent-manager-session-ids (manager)
  "Return managed subagent session ids in spawn order."
  (check-type manager subagent-manager)
  (mapcar #'managed-subagent-session-id (subagent-manager-list manager)))

(defun subagent-manager-find (manager identifier)
  "Find a managed subagent by name or session id, returning NIL when absent."
  (check-type manager subagent-manager)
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
              (make-instance 'subagent-run-result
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
        (ailh-kernel:with-cleanup-errors-ignored
       (session-handle-flush session-handle))
        (ailh-kernel:with-cleanup-errors-ignored
       (session-handle-close session-handle))))
    (setf (managed-subagent-result handle) result
          (managed-subagent-status handle) :settled)
    result))

(defun %spawn-managed-subagent (manager name task spec provider-id
                                &key parent-name parent-context context-factory
                                     scope session-id metadata forked-from)
  (check-type manager subagent-manager)
  (check-type spec subagent)
  (%require-subagent-agent-loop manager)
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
    (when (and effective-scope (not (and (typep effective-scope 'scope)
                                         (not (scope-disposed-p effective-scope)))))
      (error 'invalid-subagent
             :reason (format nil "Subagent scope must be a live SCOPE, got ~S."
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
             (make-instance 'managed-subagent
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
                            (when context-factory
                              (%normalize-context-factory context-factory))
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
      (if (platform-threading-supported-p)
          (let ((fiber
                  (%make-orchestration-fiber
                   (lambda ()
                     (%run-managed-in-thread manager handle provider))
                   :context effective-context
                   :name (format nil "subagent-~A" name)
                   :metadata (list :subagent-name name
                                   :session-id effective-session-id
                                   :provider-id provider-id))))
            (setf (%managed-subagent-fiber handle) fiber)
            (fiber-start fiber))
          (%run-managed-in-thread manager handle provider))
      handle)))

(defun subagent-manager-spawn (manager name task spec &key (provider :local)
                                                       parent-name parent-context
                                                       context-factory scope
                                                       session-id metadata)
  "Spawn a managed subagent NAME for TASK from SPEC using provider PROVIDER.

Returns immediately with a MANAGED-SUBAGENT handle running in a background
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
  (check-type manager subagent-manager)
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
