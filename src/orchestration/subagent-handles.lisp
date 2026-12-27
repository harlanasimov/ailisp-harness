(in-package #:ailh-orchestration)

;;; Managed subagent handle operations

;;; Handle operations

(defun subagent-status (handle)
  "Return a managed subagent's lifecycle status."
  (check-type handle managed-subagent)
  (managed-subagent-status handle))

(defun subagent-result (handle)
  "Return a managed subagent's structured result, or NIL before settlement."
  (check-type handle managed-subagent)
  (managed-subagent-result handle))

(defun subagent-wait (handle)
  "Wait until HANDLE settles and return its structured SUBAGENT-RUN-RESULT."
  (check-type handle managed-subagent)
  (let ((fiber (%managed-subagent-fiber handle)))
    (when fiber
      (fiber-join fiber :signal-errors nil)))
  (loop until (eq (managed-subagent-status handle) :settled)
        do (platform-sleep 0.005))
  (managed-subagent-result handle))

(defun subagent-cancel (handle &optional reason)
  "Cancel HANDLE's run cooperatively and return HANDLE."
  (check-type handle managed-subagent)
  (unless (eq (managed-subagent-status handle) :settled)
    (cancel-cancellation-token (managed-subagent-cancellation-token handle)
                               (or reason "Subagent cancelled.")))
  handle)

(defun subagent-interrupt (handle &optional reason)
  "Interrupt HANDLE's run (sets interrupted flag and cancels) and return HANDLE."
  (check-type handle managed-subagent)
  (setf (managed-subagent-interrupted-p handle) t)
  (subagent-cancel handle (or reason "Subagent interrupted.")))

(defun subagent-send-message (handle message &key (delivery :steer))
  "Durably enqueue MESSAGE (string) into HANDLE's child session log.

DELIVERY is one of :NORMAL, :INJECT, :STEER, :FOLLOWUP. Signals
INVALID-SUBAGENT-EXECUTION when HANDLE is not active."
  (check-type handle managed-subagent)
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
  (check-type handle managed-subagent)
  (let ((session-handle (managed-subagent-session-handle handle)))
    (when session-handle
      (session-lineage (session-handle-metadata session-handle)))))
