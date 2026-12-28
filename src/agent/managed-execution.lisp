(in-package #:ailh-agent-runtime)

;;; Managed Kernel Fiber execution for agent model and tool work

(defun %agent-fiber-base-context (agent)
  (let* ((scope (agent-scope agent))
         (scope-live-p (and scope (not (scope-disposed-p scope)))))
    (or (and scope-live-p (scope-context scope))
        (agent-context agent))))

(defun %agent-fiber-parent-scope (agent)
  (let ((scope (agent-scope agent)))
    (and scope (not (scope-disposed-p scope)) scope)))

(defun %call-with-agent-telemetry (telemetry collector function)
  (cond
    ((and telemetry collector)
     (with-telemetry-context (telemetry)
       (with-telemetry-collector (collector)
         (funcall function))))
    (telemetry
     (with-telemetry-context (telemetry)
       (funcall function)))
    (collector
     (with-telemetry-collector (collector)
       (funcall function)))
    (t
     (funcall function))))

(defun %start-agent-fiber (agent function &key name cancellation-token metadata)
  "Create and start one managed Kernel Fiber for agent execution."
  (let* ((base-context (%agent-fiber-base-context agent))
         (kernel (context-kernel base-context))
         (supervisor (and kernel (kernel-fiber-supervisor kernel)))
         (parent-token (or cancellation-token
                            (and base-context
                                 (context-cancellation-token base-context))))
         (fiber-token (and parent-token
                           (make-cancellation-token :parent parent-token)))
         (parent-scope (%agent-fiber-parent-scope agent))
         (telemetry (current-telemetry-context))
         (collector (current-telemetry-collector))
         (fiber
           (apply #'make-fiber
                  (append
                   (list :name (or name "agent-task")
                         :supervisor supervisor
                         :context base-context
                         :cancellation-token fiber-token
                         :metadata (copy-tree metadata)
                         :function
                         (lambda ()
                           (%call-with-agent-telemetry
                            telemetry collector function)))
                   (when parent-scope
                     (list :scope parent-scope))))))
    (fiber-start fiber)
    fiber))

(defun %call-with-agent-fiber (agent function &key name cancellation-token metadata)
  "Execute FUNCTION in a managed Kernel Fiber and return its values.

When threading is unavailable FUNCTION runs directly. The Fiber inherits the
agent's Kernel Context, Scope, telemetry bindings, and the supplied run
cancellation token; cancellation is surfaced as AGENT-CANCELLED."
  (if (not (platform-threading-supported-p))
      (funcall function)
      (let* ((values nil)
             (fiber (%start-agent-fiber
                     agent
                     (lambda ()
                       (setf values (multiple-value-list (funcall function))))
                     :name name
                     :cancellation-token cancellation-token
                     :metadata metadata)))
        (handler-case
            (progn
              (fiber-join fiber :signal-errors t)
              (values-list values))
          (fiber-cancelled (condition)
            (error (make-condition
                    'agent-cancelled
                    :reason (or (fiber-cancelled-reason condition)
                                "Agent execution was cancelled."))))))))
