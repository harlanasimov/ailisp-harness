(in-package #:ailh-agent-lifecycle)

(defclass agent-scheduler ()
  ()
  (:documentation "Scheduler seam for agent task execution.

Implementations schedule a thunk and expose await/cancel operations. The
default scheduler executes synchronously in the caller."))

(defgeneric schedule-agent-task (scheduler key function)
  (:documentation "Schedule FUNCTION under KEY on SCHEDULER and return a handle."))

(defgeneric await-agent-task (scheduler handle)
  (:documentation "Wait for HANDLE on SCHEDULER and return the task's values."))

(defgeneric cancel-agent-task (scheduler handle)
  (:documentation "Request cancellation of HANDLE on SCHEDULER and return the result."))

(defclass synchronous-agent-scheduler (agent-scheduler)
  ()
  (:documentation "In-process immediate scheduler using the caller thread."))

(defun make-synchronous-agent-scheduler ()
  "Create an agent scheduler that runs tasks synchronously."
  (make-instance 'synchronous-agent-scheduler))

(defmethod schedule-agent-task ((scheduler synchronous-agent-scheduler) key function)
  (declare (ignore scheduler key))
  (funcall function))

(defmethod await-agent-task ((scheduler synchronous-agent-scheduler) handle)
  (declare (ignore scheduler))
  handle)

(defmethod cancel-agent-task ((scheduler synchronous-agent-scheduler) handle)
  (declare (ignore scheduler handle))
  nil)

(defun run-with-agent-scheduler (scheduler key function)
  "Schedule FUNCTION under KEY and await it using SCHEDULER."
  (check-type scheduler agent-scheduler)
  (let ((handle (schedule-agent-task scheduler key function)))
    (await-agent-task scheduler handle)))
