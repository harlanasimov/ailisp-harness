(in-package #:lisp-harness.tools)

(defclass <tool-execution-context> ()
  ((context :initarg :context
            :initform nil
            :reader tool-execution-context-context)
   (definition :initarg :definition
               :initform nil
               :reader tool-execution-context-definition))
  (:documentation "Per-call execution context passed to tool handlers.

CONTEXT is an optional kernel context (for services and diagnostics).
DEFINITION is the registered <TOOL-DEFINITION> used to validate arguments."))

(defmethod initialize-instance :after ((execution-context <tool-execution-context>) &key)
  (let ((context (tool-execution-context-context execution-context))
        (definition (tool-execution-context-definition execution-context)))
    (check-type context (or null <context>))
    (check-type definition (or null <tool-definition>))))

(defun make-tool-execution-context (&key context definition)
  "Create a <TOOL-EXECUTION-CONTEXT>."
  (make-instance '<tool-execution-context>
                 :context context
                 :definition definition))

(defclass <tool-executor> ()
  ((handlers :initform (make-hash-table :test #'eq)
             :reader %tool-executor-handlers)
   (order :initform '()
          :accessor %tool-executor-order))
  (:documentation "Execution layer mapping tool ids to handler functions.

Handlers are registered independently of <TOOL-REGISTRY> definitions. A handler
is called with (arguments execution-context), where ARGUMENTS is the validated
and normalized property list."))

(defun %ensure-tool-handler (tool-id handler)
  (cond
    ((functionp handler) handler)
    ((and (symbolp handler) (fboundp handler)) (symbol-function handler))
    (t
     (error 'invalid-tool-handler
            :tool-id tool-id
            :reason (format nil "Handler must be a function or fbound symbol, got ~S."
                            handler)))))

(defun make-tool-executor (&key handlers)
  "Create a tool executor and register HANDLERS.

HANDLERS is a property list of tool ids to handler functions or fbound symbols."
  (unless (and (listp handlers) (evenp (length handlers)))
    (error 'invalid-tool-handler
           :reason "Handlers must be a property list of tool ids to handlers."))
  (let ((executor (make-instance '<tool-executor>)))
    (loop for (tool-id handler) on handlers by #'cddr
          do (tool-executor-register executor tool-id handler))
    executor))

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

(defmethod execute-tool-call ((executor <tool-executor>) tool-call execution-context)
  (check-type tool-call <tool-call>)
  (check-type execution-context <tool-execution-context>)
  (let* ((tool-id (tool-call-name tool-call))
         (handler (or (tool-executor-find executor tool-id)
                      (error 'unknown-tool-handler :tool-id tool-id)))
         (definition (tool-execution-context-definition execution-context))
         (arguments (if definition
                        (validate-tool-arguments definition (tool-call-arguments tool-call))
                        (tool-call-arguments tool-call))))
    (funcall handler arguments execution-context)))
