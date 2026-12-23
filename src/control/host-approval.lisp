(in-package #:ailh-control)

(defun %host-approval-snapshot (approval)
  (list :request-id (control-approval-request-id approval)
        :status (control-approval-status approval)
        :approved-p (control-approval-approved-p approval)
        :reason (control-approval-reason approval)
        :timed-out-p (control-approval-timed-out-p approval)
        :cancelled-p (control-approval-cancelled-p approval)
        :agent-id (control-approval-agent-id approval)
        :run-id (control-approval-run-id approval)
        :tool-call-id (control-approval-tool-call-id approval)
        :tool-id (control-approval-tool-id approval)
        :arguments (copy-tree (control-approval-arguments approval))
        :permission (copy-tree (control-approval-permission approval))
        :correlation-id (control-approval-correlation-id approval)))

(defun %host-question-snapshot (question)
  (list :request-id (control-question-request-id question)
        :status (control-question-status question)
        :prompt (control-question-prompt question)
        :options (copy-list (control-question-options question))
        :context (copy-tree (control-question-context question))
        :answer (control-question-answer question)
        :timed-out-p (control-question-timed-out-p question)
        :cancelled-p (control-question-cancelled-p question)))

(defun control-host-approvals (host &key pending-only)
  "Return approval request summaries for HOST in creation order."
  (check-type host control-host)
  (%with-host-lock (host)
    (let ((entries (mapcar (lambda (id) (gethash id (%host-approvals host)))
                           (copy-list (%host-approval-order host)))))
      (mapcar #'%host-approval-snapshot
              (if pending-only
                  (remove-if-not (lambda (entry)
                                   (eq (control-approval-status entry) :pending))
                                 entries)
                  entries)))))

(defun control-host-questions (host &key pending-only)
  "Return question request summaries for HOST in creation order."
  (check-type host control-host)
  (%with-host-lock (host)
    (let ((entries (mapcar (lambda (id) (gethash id (%host-questions host)))
                           (copy-list (%host-question-order host)))))
      (mapcar #'%host-question-snapshot
              (if pending-only
                  (remove-if-not (lambda (entry)
                                   (eq (control-question-status entry) :pending))
                                 entries)
                  entries)))))

(defclass control-approval-hook (approval-hook)
  ((host :initarg :host :reader control-approval-hook-host))
  (:documentation "Approval hook that routes tool approval requests to a CONTROL-HOST."))

(defun make-control-approval-hook (host)
  "Create an approval hook bound to HOST."
  (check-type host control-host)
  (make-instance 'control-approval-hook :host host))

(defmethod request-tool-approval ((hook control-approval-hook) request)
  (control-host-request-approval (control-approval-hook-host hook) request))

(defun %permission-data (permission)
  (when permission
    (list :tool-id (tool-permission-tool-id permission)
          :risk-level (tool-permission-risk-level permission)
          :requires-approval-p (tool-permission-requires-approval-p permission)
          :filesystem-read-roots
          (mapcar #'namestring (tool-permission-filesystem-read-roots permission))
          :filesystem-write-roots
          (mapcar #'namestring (tool-permission-filesystem-write-roots permission))
          :process-executables
          (copy-list (tool-permission-process-executables permission))
          :process-working-directories
          (mapcar #'namestring (tool-permission-process-working-directories permission)))))

(defun control-host-request-approval (host request)
  "Create a pending approval request, emit it, and block until decided.

Returns (values approved-p reason) for REQUEST-TOOL-APPROVAL."
  (check-type host control-host)
  (check-type request approval-request)
  (let* ((call (approval-request-tool-call request))
         (permission (approval-request-permission request))
         (run *control-current-run*)
         (request-id nil)
         (timeout nil))
    (%with-host-lock (host)
      (setf request-id (format nil "approval-~D" (incf (%host-approval-counter host)))
            timeout (control-host-approval-timeout host))
      (let ((record (make-instance 'control-approval
                                   :request-id request-id
                                   :agent-id (and run (control-run-agent-id run))
                                   :run-id (and run (control-run-id run))
                                   :tool-call-id (tool-call-id call)
                                   :tool-id (tool-call-name call)
                                   :arguments (copy-tree (approval-request-arguments request))
                                   :permission (%permission-data permission)
                                   :correlation-id
                                   (approval-request-correlation-id request))))
        (setf (gethash request-id (%host-approvals host)) record)
        (setf (%host-approval-order host)
              (append (%host-approval-order host) (list request-id)))
        (%host-emit-locked host :approval.requested
                           (%host-approval-snapshot record))))
    (let ((deadline (when timeout (make-platform-deadline timeout))))
      (loop
        (let ((resolved nil) (approved nil) (reason nil))
          (%with-host-lock (host)
            (let ((record (gethash request-id (%host-approvals host))))
              (cond
                ((eq (control-approval-status record) :pending)
                 (let ((run-token (and run (control-run-token run))))
                   (when (and run-token (cancellation-token-cancelled-p run-token))
                     (setf (control-approval-status record) :cancelled
                           (control-approval-approved-p record) nil
                           (control-approval-cancelled-p record) t
                           (control-approval-reason record)
                           "Run cancelled while awaiting approval.")
                     (%host-emit-locked host :approval.decided
                                        (%host-approval-snapshot record))
                     (setf resolved t approved nil
                           reason (control-approval-reason record)))))
                (t
                 (setf resolved t
                       approved (and (eq (control-approval-status record) :approved) t)
                       reason (control-approval-reason record))))))
          (when resolved
            (return (values approved reason))))
        (when (and deadline (deadline-expired-p deadline))
          (let ((reason "Approval request timed out."))
            (%with-host-lock (host)
              (let ((record (gethash request-id (%host-approvals host))))
                (when (eq (control-approval-status record) :pending)
                  (setf (control-approval-status record) :denied
                        (control-approval-approved-p record) nil
                        (control-approval-timed-out-p record) t
                        (control-approval-reason record) reason)
                  (%host-emit-locked host :approval.decided
                                     (%host-approval-snapshot record)))))
            (return (values nil reason))))
        (platform-sleep 0.005)))))

(defun control-host-decide-approval (host request-id approved &key reason)
  "Decide pending approval REQUEST-ID with APPROVED boolean and optional REASON."
  (check-type host control-host)
  (unless (and (stringp request-id) (plusp (length request-id)))
    (error 'invalid-control-request
           :reason "Approval :REQUEST-ID must be a non-empty string."))
  (unless (member approved '(t nil))
    (error 'invalid-control-request
           :reason "Approval :APPROVED must be T or NIL."))
  (unless (or (null reason) (stringp reason))
    (error 'invalid-control-request
           :reason "Approval :REASON must be NIL or a string."))
  (%with-host-lock (host)
    (let ((record (gethash request-id (%host-approvals host))))
      (unless record
        (error 'unknown-approval-request :request-id request-id))
      (unless (eq (control-approval-status record) :pending)
        (error 'approval-already-decided
               :request-id request-id
               :status (control-approval-status record)))
      (setf (control-approval-status record) (if approved :approved :denied)
            (control-approval-approved-p record) (and approved t)
            (control-approval-reason record)
            (or reason (if approved "Approved by control client." "Denied by control client.")))
      (let ((snapshot (%host-approval-snapshot record)))
        (%host-emit-locked host :approval.decided snapshot)
        snapshot))))

(defun control-host-ask-question (host prompt &key options context)
  "Create a pending question request, emit it, and return its summary."
  (check-type host control-host)
  (unless (and (stringp prompt) (plusp (length prompt)))
    (error 'invalid-control-request
           :reason "Question prompt must be a non-empty string."))
  (unless (or (null options) (control-message-safe-p options))
    (error 'invalid-control-request
           :reason "Question options must be safe wire data."))
  (unless (or (null context) (control-message-safe-p context))
    (error 'invalid-control-request
           :reason "Question context must be safe wire data."))
  (%with-host-lock (host)
    (let* ((request-id (format nil "question-~D" (incf (%host-question-counter host))))
           (question (make-instance 'control-question
                                    :request-id request-id
                                    :prompt prompt
                                    :options (copy-list options)
                                    :context (copy-tree context))))
      (setf (gethash request-id (%host-questions host)) question)
      (setf (%host-question-order host)
            (append (%host-question-order host) (list request-id)))
      (let ((snapshot (%host-question-snapshot question)))
        (%host-emit-locked host :question.requested snapshot)
        snapshot))))

(defun control-host-answer-question (host request-id answer)
  "Answer pending question REQUEST-ID and emit :QUESTION.ANSWERED."
  (check-type host control-host)
  (unless (and (stringp request-id) (plusp (length request-id)))
    (error 'invalid-control-request
           :reason "Question :REQUEST-ID must be a non-empty string."))
  (unless (control-message-safe-p answer)
    (error 'invalid-control-request
           :reason "Question answer must be safe wire data."))
  (%with-host-lock (host)
    (let ((question (gethash request-id (%host-questions host))))
      (unless question
        (error 'unknown-question-request :request-id request-id))
      (unless (eq (control-question-status question) :pending)
        (error 'question-already-answered
               :request-id request-id
               :status (control-question-status question)))
      (setf (control-question-status question) :answered
            (control-question-answer question) (%control-data answer))
      (let ((snapshot (%host-question-snapshot question)))
        (%host-emit-locked host :question.answered snapshot)
        snapshot))))

(defun control-host-wait-for-question (host request-id &key timeout)
  "Wait for question REQUEST-ID to be answered and return its answer."
  (check-type host control-host)
  (let ((deadline (when timeout (make-platform-deadline timeout))))
    (loop
      (let ((question (gethash request-id (%host-questions host))))
        (unless question
          (error 'unknown-question-request :request-id request-id))
        (unless (eq (control-question-status question) :pending)
          (return (control-question-answer question))))
      (when (and deadline (deadline-expired-p deadline))
        (error 'control-wait-timeout :kind :question :id request-id))
      (platform-sleep 0.005))))

(defclass control-question-hook (question-hook)
  ((host :initarg :host :reader control-question-hook-host))
  (:documentation "Question hook that routes tool questions to a CONTROL-HOST."))

(defun make-control-question-hook (host)
  "Create a question hook bound to HOST."
  (check-type host control-host)
  (make-instance 'control-question-hook :host host))

(defmethod request-user-question ((hook control-question-hook) request)
  (let ((definition (question-request-definition request)))
    (control-host-request-question
     (control-question-hook-host hook)
     (question-request-prompt request)
     :options (question-request-options request)
     :context (question-request-context request)
     :tool-id (and definition (tool-definition-id definition)))))

(defun control-host-request-question (host prompt &key options context timeout tool-id)
  "Create a pending question, emit it, and block until answered, cancelled, or timed out."
  (check-type host control-host)
  (unless (and (stringp prompt) (plusp (length prompt)))
    (error 'invalid-control-request
           :reason "Question prompt must be a non-empty string."))
  (unless (or (null options) (control-message-safe-p options))
    (error 'invalid-control-request
           :reason "Question options must be safe wire data."))
  (unless (or (null context) (control-message-safe-p context))
    (error 'invalid-control-request
           :reason "Question context must be safe wire data."))
  (let* ((run *control-current-run*)
         (request-id nil)
         (effective-timeout (or timeout (control-host-question-timeout host))))
    (%with-host-lock (host)
      (setf request-id (format nil "question-~D" (incf (%host-question-counter host))))
      (let ((question (make-instance 'control-question
                                     :request-id request-id
                                     :prompt prompt
                                     :options (copy-list options)
                                     :context (copy-tree context))))
        (setf (gethash request-id (%host-questions host)) question)
        (setf (%host-question-order host)
              (append (%host-question-order host) (list request-id)))
        (%host-emit-locked host :question.requested
                           (%host-question-snapshot question))))
    (let ((deadline (when effective-timeout
                      (make-platform-deadline effective-timeout)))
          (outcome :pending)
          (answer nil))
      (loop
        (let ((resolved nil))
          (%with-host-lock (host)
            (let ((question (gethash request-id (%host-questions host))))
              (cond
                ((eq (control-question-status question) :pending)
                 (let ((run-token (and run (control-run-token run))))
                   (when (and run-token
                              (cancellation-token-cancelled-p run-token))
                     (setf (control-question-status question) :cancelled
                           (control-question-cancelled-p question) t
                           (control-question-answer question) nil)
                     (%host-emit-locked host :question.cancelled
                                        (%host-question-snapshot question))
                     (setf resolved t outcome :cancelled answer nil))))
                (t
                 (setf resolved t
                       outcome (control-question-status question)
                       answer (control-question-answer question))))))
          (when resolved
            (return)))
        (when (and deadline (deadline-expired-p deadline))
          (%with-host-lock (host)
            (let ((question (gethash request-id (%host-questions host))))
              (when (eq (control-question-status question) :pending)
                (setf (control-question-status question) :timed-out
                      (control-question-timed-out-p question) t
                      (control-question-answer question) nil)
                (%host-emit-locked host :question.timed-out
                                   (%host-question-snapshot question)))))
          (setf outcome :timed-out answer nil)
          (return))
        (platform-sleep 0.005))
      (case outcome
        (:answered answer)
        (:cancelled
         (error 'tool-question-error
                :tool-id tool-id
                :reason "Run cancelled while awaiting user question."))
        (:timed-out
         (error 'tool-question-error
                :tool-id tool-id
                :reason "User question timed out."))
        (t
         (error 'tool-question-error
                :tool-id tool-id
                :reason (format nil "Unexpected question status ~S." outcome)))))))

;;; Human commands and manual compaction
