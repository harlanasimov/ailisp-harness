(in-package #:lisp-harness.tools)

(defclass <tool-execution-context> ()
  ((context :initarg :context
            :initform nil
            :reader tool-execution-context-context)
   (definition :initarg :definition
               :initform nil
               :reader tool-execution-context-definition)
   (permission :initarg :permission
               :initform nil
               :reader tool-execution-context-permission)
   (observer :initarg :observer
             :initform nil
             :reader tool-execution-context-observer))
  (:documentation "Per-call execution context passed to tool handlers.

CONTEXT is an optional kernel context (for services and diagnostics).
DEFINITION is the registered <TOOL-DEFINITION> used to validate arguments.
PERMISSION is the active permission declaration bound by the executor for the
duration of the call; boundary helpers read it to authorize capabilities.
OBSERVER, when non-NIL, is called with event plists before approval and before
handler execution so runtimes can record durable intents."))

(defmethod initialize-instance :after ((execution-context <tool-execution-context>) &key)
  (let ((context (tool-execution-context-context execution-context))
        (definition (tool-execution-context-definition execution-context))
        (permission (tool-execution-context-permission execution-context))
        (observer (tool-execution-context-observer execution-context)))
    (check-type context (or null <context>))
    (check-type definition (or null <tool-definition>))
    (check-type permission (or null <tool-permission>))
    (check-type observer (or null function))))

(defun make-tool-execution-context (&key context definition permission observer)
  "Create a <TOOL-EXECUTION-CONTEXT>."
  (make-instance '<tool-execution-context>
                 :context context
                 :definition definition
                 :permission permission
                 :observer observer))

(defclass <tool-executor> ()
  ((handlers :initform (make-hash-table :test #'eq)
             :reader %tool-executor-handlers)
   (order :initform '()
          :accessor %tool-executor-order)
   (permissions :initform (make-hash-table :test #'eq)
                :reader %tool-executor-permissions)
   (permission-order :initform '()
                     :accessor %tool-executor-permission-order)
   (approval-hook :initarg :approval-hook
                  :initform nil
                  :accessor %tool-executor-approval-hook))
  (:documentation "Execution layer mapping tool ids to handler functions.

Handlers are registered independently of <TOOL-REGISTRY> definitions. A handler
is called with (arguments execution-context), where ARGUMENTS is the validated
and normalized property list. Optional permission declarations govern
filesystem/process capabilities and approval requirements; execution is always
routed through EXECUTE-TOOL-CALL."))

(defun %ensure-tool-handler (tool-id handler)
  (cond
    ((functionp handler) handler)
    ((and (symbolp handler) (fboundp handler)) (symbol-function handler))
    (t
     (error 'invalid-tool-handler
            :tool-id tool-id
            :reason (format nil "Handler must be a function or fbound symbol, got ~S."
                            handler)))))

(defun make-tool-executor (&key handlers permissions approval-hook)
  "Create a tool executor and register HANDLERS, PERMISSIONS, and APPROVAL-HOOK.

HANDLERS is a property list of tool ids to handler functions or fbound symbols.
PERMISSIONS is a list of <TOOL-PERMISSION> declarations. APPROVAL-HOOK may be
NIL, an <APPROVAL-HOOK>, or a function designator accepting an approval request."
  (unless (and (listp handlers) (evenp (length handlers)))
    (error 'invalid-tool-handler
           :reason "Handlers must be a property list of tool ids to handlers."))
  (check-type permissions list)
  (let ((executor (make-instance '<tool-executor>
                                 :approval-hook (%normalize-approval-hook approval-hook))))
    (loop for (tool-id handler) on handlers by #'cddr
          do (tool-executor-register executor tool-id handler))
    (dolist (permission permissions executor)
      (tool-executor-register-permission executor permission))))

(defun tool-executor-register (executor tool-id handler)
  "Register HANDLER for TOOL-ID in EXECUTOR and return the handler function.

Signals INVALID-TOOL-HANDLER for a bad id or handler and
DUPLICATE-TOOL-HANDLER when TOOL-ID is already handled."
  (check-type executor <tool-executor>)
  (unless (and tool-id (symbolp tool-id))
    (error 'invalid-tool-handler
           :tool-id tool-id
           :reason (format nil "Tool id must be a non-nil symbol, got ~S." tool-id)))
  (let ((function (%ensure-tool-handler tool-id handler)))
    (when (nth-value 1 (gethash tool-id (%tool-executor-handlers executor)))
      (error 'duplicate-tool-handler :tool-id tool-id))
    (setf (gethash tool-id (%tool-executor-handlers executor)) function)
    (setf (%tool-executor-order executor)
          (append (%tool-executor-order executor) (list tool-id)))
    function))

(defun tool-executor-find (executor tool-id)
  "Return the handler function for TOOL-ID in EXECUTOR, or NIL."
  (check-type executor <tool-executor>)
  (gethash tool-id (%tool-executor-handlers executor)))

(defun tool-executor-unregister (executor tool-id)
  "Remove TOOL-ID's handler from EXECUTOR.

Return true when a handler was removed, NIL otherwise."
  (check-type executor <tool-executor>)
  (when (nth-value 1 (gethash tool-id (%tool-executor-handlers executor)))
    (remhash tool-id (%tool-executor-handlers executor))
    (setf (%tool-executor-order executor)
          (remove tool-id (%tool-executor-order executor) :test #'eq))
    t))

(defun tool-executor-ids (executor)
  "Return EXECUTOR's tool ids in registration order."
  (check-type executor <tool-executor>)
  (copy-list (%tool-executor-order executor)))

(defun tool-executor-register-permission (executor permission)
  "Register permission declaration PERMISSION in EXECUTOR and return it.

Signals DUPLICATE-TOOL-PERMISSION when the tool id already has a declaration."
  (check-type executor <tool-executor>)
  (check-type permission <tool-permission>)
  (let ((tool-id (tool-permission-tool-id permission)))
    (when (nth-value 1 (gethash tool-id (%tool-executor-permissions executor)))
      (error 'duplicate-tool-permission :tool-id tool-id))
    (setf (gethash tool-id (%tool-executor-permissions executor)) permission)
    (setf (%tool-executor-permission-order executor)
          (append (%tool-executor-permission-order executor) (list tool-id)))
    permission))

(defun tool-executor-find-permission (executor tool-id)
  "Return the permission declaration for TOOL-ID in EXECUTOR, or NIL."
  (check-type executor <tool-executor>)
  (gethash tool-id (%tool-executor-permissions executor)))

(defun tool-executor-remove-permission (executor tool-id)
  "Remove TOOL-ID's permission declaration from EXECUTOR.

Return true when a declaration was removed, NIL otherwise."
  (check-type executor <tool-executor>)
  (when (nth-value 1 (gethash tool-id (%tool-executor-permissions executor)))
    (remhash tool-id (%tool-executor-permissions executor))
    (setf (%tool-executor-permission-order executor)
          (remove tool-id (%tool-executor-permission-order executor) :test #'eq))
    t))

(defun tool-executor-permissions (executor)
  "Return EXECUTOR's permission declarations in registration order."
  (check-type executor <tool-executor>)
  (mapcar (lambda (tool-id)
            (gethash tool-id (%tool-executor-permissions executor)))
          (copy-list (%tool-executor-permission-order executor))))

(defun tool-executor-approval-hook (executor)
  "Return EXECUTOR's approval hook object, or NIL."
  (check-type executor <tool-executor>)
  (%tool-executor-approval-hook executor))

(defun tool-executor-set-approval-hook (executor approval-hook)
  "Set EXECUTOR's approval hook and return the normalized hook (or NIL)."
  (check-type executor <tool-executor>)
  (setf (%tool-executor-approval-hook executor)
        (%normalize-approval-hook approval-hook)))

(defun %notify-tool-observer (execution-context &rest event)
  (let ((observer (tool-execution-context-observer execution-context)))
    (when observer
      (funcall observer event)))
  nil)

(defun %require-tool-approval (executor tool-call definition permission arguments
                               execution-context)
  (let ((hook (tool-executor-approval-hook executor)))
    (%notify-tool-observer execution-context
                           :event :approval-request
                           :tool-call tool-call
                           :tool-id (tool-call-name tool-call)
                           :permission permission
                           :arguments (copy-list arguments))
    (unless hook
      (let ((reason "Tool call requires approval but no approval hook is configured."))
        (%notify-tool-observer execution-context
                               :event :approval-decision
                               :tool-call tool-call
                               :tool-id (tool-call-name tool-call)
                               :approved-p nil
                               :reason reason
                               :arguments (copy-list arguments))
        (error 'tool-approval-denied
               :tool-id (tool-call-name tool-call)
               :reason reason)))
    (let ((request (make-approval-request :tool-call tool-call
                                          :definition definition
                                          :permission permission
                                          :arguments arguments
                                          :execution-context execution-context)))
      (multiple-value-bind (approved reason)
          (request-tool-approval hook request)
        (%notify-tool-observer execution-context
                               :event :approval-decision
                               :tool-call tool-call
                               :tool-id (tool-call-name tool-call)
                               :approved-p (and approved t)
                               :reason reason
                               :arguments (copy-list arguments))
        (unless approved
          (error 'tool-approval-denied
                 :tool-id (tool-call-name tool-call)
                 :reason (or reason "Approval hook denied the tool call.")))))))

(defmethod execute-tool-call ((executor <tool-executor>) tool-call execution-context)
  (check-type tool-call <tool-call>)
  (check-type execution-context <tool-execution-context>)
  (let* ((tool-id (tool-call-name tool-call))
         (handler (or (tool-executor-find executor tool-id)
                      (error 'unknown-tool-handler :tool-id tool-id)))
         (definition (tool-execution-context-definition execution-context))
         (arguments (if definition
                        (validate-tool-arguments definition (tool-call-arguments tool-call))
                        (tool-call-arguments tool-call)))
         (permission (tool-executor-find-permission executor tool-id)))
    (let ((previous-permission (tool-execution-context-permission execution-context)))
      (unwind-protect
           (progn
             (setf (slot-value execution-context 'permission) permission)
             (%notify-tool-observer execution-context
                                    :event :permission
                                    :tool-call tool-call
                                    :tool-id tool-id
                                    :permission permission
                                    :arguments (copy-list arguments))
             (when (and permission (tool-permission-requires-approval-p permission))
               (%require-tool-approval executor tool-call definition permission
                                       arguments execution-context))
             (%notify-tool-observer execution-context
                                    :event :side-effect-intent
                                    :tool-call tool-call
                                    :tool-id tool-id
                                    :arguments (copy-list arguments))
             (funcall handler arguments execution-context))
        (setf (slot-value execution-context 'permission) previous-permission)))))
