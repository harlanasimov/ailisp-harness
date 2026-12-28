(in-package #:ailh-session)

;;; Session-owned persistence codec registrations

(defun %session-safe-data-p (value)
  (cond
    ((null value) t)
    ((or (keywordp value) (eq value t)) t)
    ((and (symbolp value) value) t)
    ((or (stringp value) (realp value) (characterp value)) t)
    ((and (vectorp value) (not (stringp value))) (every #'%session-safe-data-p value))
    ((consp value) (and (%proper-list-p value) (every #'%session-safe-data-p value)))
    (t nil)))

(defun %session-copy-data (value)
  (cond
    ((null value) nil)
    ((stringp value) (copy-seq value))
    ((consp value) (cons (%session-copy-data (car value))
                         (%session-copy-data (cdr value))))
    ((and (vectorp value) (not (stringp value))) (copy-seq value))
    (t value)))

(defun %session-keyword-plist-p (value)
  (and (%proper-list-p value)
       (evenp (length value))
       (loop for (key nil) on value by #'cddr always (keywordp key))))

(defun %session-persistence-event-payload (payload)
  (unless (and (%session-keyword-plist-p payload)
               (%session-safe-data-p payload))
    (error 'invalid-session
           :reason (format nil "Session event payload must be a safe property list, got ~S."
                           payload)))
  (%session-copy-data payload))

(defun %session-step-data (step)
  (cond
    ((typep step 'model-step)
     (list :kind :model
           :turn (agent-step-turn step)
           :status (agent-step-status step)
           :condition (encode-condition-data (agent-step-condition step))
           :request (encode-completion-request-data (model-step-request step))
           :response (encode-completion-response-data (model-step-response step))))
    ((typep step 'tool-step)
     (list :kind :tool
           :turn (agent-step-turn step)
           :status (agent-step-status step)
           :condition (encode-condition-data (agent-step-condition step))
           :tool-call (encode-tool-call-data (tool-step-tool-call step))
           :arguments (copy-tree (tool-step-arguments step))
           :result (tool-step-result step)))
    (t
     (error 'invalid-session
            :reason (format nil "Session snapshot contains unsupported step ~S." step)))))

(defun %session-step-from-data (data)
  (unless (and (%proper-list-p data) (evenp (length data)))
    (error 'invalid-session
           :reason (format nil "Session step snapshot data must be a property list, got ~S."
                           data)))
  (let ((kind (getf data :kind))
        (turn (getf data :turn))
        (status (getf data :status :ok))
        (condition (decode-condition-data (getf data :condition))))
    (case kind
      (:model
       (make-model-step
        :turn turn
        :request (decode-completion-request-data (getf data :request))
        :response (decode-completion-response-data (getf data :response))
        :status status
        :condition condition))
      (:tool
       (make-tool-step
        :turn turn
        :tool-call (decode-tool-call-data (getf data :tool-call))
        :arguments (copy-tree (getf data :arguments))
        :result (getf data :result)
        :status status
        :condition condition))
      (otherwise
       (error 'invalid-session
              :reason (format nil "Unsupported session step kind ~S." kind))))))

(defun %session-snapshot-data (session)
  (check-type session session)
  (let ((data
          (list :type :session-state
                :snapshot-version 1
                :session-id (session-id session)
                :state (session-state session)
                :metadata (session-metadata session)
                :messages (mapcar #'encode-message-data (session-messages session))
                :steps (mapcar #'%session-step-data (session-steps session))
                :participants (session-participants session)
                :agent-ids (session-agent-ids session)
                :run-ids (session-run-ids session)
                :task-ids (session-task-ids session)
                :workspace-ids (session-workspace-ids session)
                :history-ref (session-history-ref session)
                :history (session-history session)
                :created-at (session-created-at session)
                :updated-at (session-updated-at session)
                :closed-at (session-closed-at session)
                :version (session-version session))))
    (unless (%session-safe-data-p data)
      (error 'invalid-session
             :reason "Session snapshot contains non-portable message metadata or history."))
    data))

(defun %session-snapshot-from-data (data)
  (unless (and (%proper-list-p data) (evenp (length data)))
    (error 'invalid-session
           :reason (format nil "Session snapshot data must be a property list, got ~S."
                           data)))
  (let ((messages (mapcar #'decode-message-data (getf data :messages)))
        (steps (mapcar #'%session-step-from-data (getf data :steps))))
    (make-session
     :id (or (getf data :session-id) (getf data :id))
     :metadata (getf data :metadata)
     :messages messages
     :steps steps
     :state (getf data :state :created)
     :participants (getf data :participants)
     :agent-ids (getf data :agent-ids)
     :run-ids (getf data :run-ids)
     :task-ids (getf data :task-ids)
     :workspace-ids (getf data :workspace-ids)
     :history-ref (getf data :history-ref)
     :history (getf data :history)
     :created-at (getf data :created-at)
     :updated-at (getf data :updated-at)
     :closed-at (getf data :closed-at)
     :version (or (getf data :version) 1))))

(defun register-session-domain-persistence-codecs
    (&optional (registry (current-persistence-codec-registry)))
  "Register session aggregate snapshot and durable event codecs in REGISTRY."
  (register-persistence-snapshot-codec
   registry
   :source-reference "session-state"
   :version 1
   :encoder #'%session-snapshot-data
   :decoder #'%session-snapshot-from-data
   :owner :session
   :metadata (list :category :domain-snapshot
                   :entity-kind :session
                   :description "Session aggregate state snapshot")
   :replace t)
  (dolist (event-type '(:session/created
                        :session/activated
                        :session/idle
                        :session/closed))
    (register-persistence-event-codec
     registry
     :type event-type
     :version 1
     :encoder #'%session-persistence-event-payload
     :decoder #'%session-persistence-event-payload
     :owner :session
     :metadata (list :category :session-event)
     :replace t))
  registry)

(register-session-domain-persistence-codecs (current-persistence-codec-registry))
