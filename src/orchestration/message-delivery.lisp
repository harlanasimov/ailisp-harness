(in-package #:ailh-orchestration)

;;; RFC-0011 message delivery, routing, acknowledgement, and dead letters

(defun %router-id-equal-p (left right)
  (or (equal left right)
      (and (stringp left) (stringp right) (string-equal left right))
      (and (symbolp left) (stringp right) (string-equal (symbol-name left) right))
      (and (stringp left) (symbolp right) (string-equal left (symbol-name right)))
      (and (symbolp left) (symbolp right)
           (string-equal (symbol-name left) (symbol-name right)))))

(defun %router-now ()
  (platform-monotonic-seconds))

(defun %router-persist (router action message &key recipients reason sequence)
  (let ((target (%message-router-target router)))
    (when target
      (%append-extension
       target :agent-message
       (list :action action
             :message-id (orchestration-message-id message)
             :recipients (copy-list recipients)
             :reason reason
             :sequence sequence
             :message (orchestration-message-data message)
             :timestamp (%router-now))
       :source "message-router")))
  message)

(defun %router-copy-id-list (value)
  (if (listp value) (copy-list value) value))

(defun message-router-register-agent (router agent-id &key capabilities groups roles)
  "Register routing metadata for AGENT-ID and return its routing record."
  (check-type router message-router)
  (unless (%message-route-id-p agent-id)
    (%message-invalid
     (format nil "Router agent id must be a non-NIL symbol or non-empty string, got ~S."
             agent-id)))
  (unless (and (%proper-list-p capabilities)
               (every (lambda (value) (and value (symbolp value))) capabilities))
    (%message-invalid
     (format nil "Router agent capabilities must be a symbol list, got ~S." capabilities)))
  (unless (and (%proper-list-p groups) (every #'%message-route-id-p groups))
    (%message-invalid
     (format nil "Router agent groups must be a list of agent group ids, got ~S." groups)))
  (unless (and (%proper-list-p roles)
               (every (lambda (value) (and value (symbolp value))) roles))
    (%message-invalid
     (format nil "Router agent roles must be a symbol list, got ~S." roles)))
  (let ((record (list :agent-id (%router-copy-id-list agent-id)
                      :capabilities (copy-list capabilities)
                      :groups (copy-list groups)
                      :roles (copy-list roles))))
    (with-lock ((%message-router-lock router))
      (setf (gethash agent-id (%message-router-agents router)) record)
      (dolist (group-id groups)
        (let ((members (gethash group-id (%message-router-groups router))))
          (unless (some (lambda (member) (%router-id-equal-p member agent-id))
                        members)
            (setf (gethash group-id (%message-router-groups router))
                  (append members (list agent-id)))))))
    record))

(defun message-router-register-group (router group-id members)
  "Register GROUP-ID with MEMBERS for group routing and return the member list."
  (check-type router message-router)
  (unless (%message-route-id-p group-id)
    (%message-invalid
     (format nil "Router group id must be a non-NIL symbol or non-empty string, got ~S."
             group-id)))
  (unless (and (%proper-list-p members) (every #'%message-route-id-p members))
    (%message-invalid
     (format nil "Router group members must be a list of agent ids, got ~S." members)))
  (let ((members (copy-list members)))
    (with-lock ((%message-router-lock router))
      (setf (gethash group-id (%message-router-groups router)) members))
    members))

(defun message-router-register-task-agent (router task-id agent-id)
  "Bind TASK-ID to AGENT-ID for task-based routing."
  (check-type router message-router)
  (unless (%message-route-id-p task-id)
    (%message-invalid
     (format nil "Router task id must be a non-NIL symbol or non-empty string, got ~S."
             task-id)))
  (unless (%message-route-id-p agent-id)
    (%message-invalid
     (format nil "Router task agent id must be a non-NIL symbol or non-empty string, got ~S."
             agent-id)))
  (with-lock ((%message-router-lock router))
    (setf (gethash task-id (%message-router-task-agents router)) agent-id))
  agent-id)

(defun message-router-registered-agents (router)
  "Return registered routing agent ids in deterministic order."
  (check-type router message-router)
  (with-lock ((%message-router-lock router))
    (let ((ids '()))
      (maphash (lambda (id value)
                 (declare (ignore value))
                 (setf ids (append ids (list id))))
               (%message-router-agents router))
      (sort ids #'string< :key (lambda (id) (string-downcase (princ-to-string id)))))))

(defun %router-agent-record (router agent-id)
  (gethash agent-id (%message-router-agents router)))

(defun %router-agent-has-role-p (record role)
  (and (listp record)
       (some (lambda (candidate) (eq candidate role))
             (getf record :roles))))

(defun %router-capability-matches-p (record required-capabilities)
  (let ((capabilities (getf record :capabilities)))
    (and capabilities
         (every (lambda (capability)
                  (member capability capabilities :test #'eq))
                required-capabilities))))

(defun %router-message-capabilities (message)
  (let ((metadata (orchestration-message-metadata message)))
    (let ((value (or (getf metadata :required-capabilities)
                     (getf metadata :capabilities)
                     (getf metadata :capability))))
      (cond
        ((null value) nil)
        ((and (symbolp value) value) (list value))
        ((and (%proper-list-p value) (every (lambda (item) (and item (symbolp item))) value))
         value)
        (t nil)))))

(defun %router-message-role (message)
  (or (getf (orchestration-message-metadata message) :recipient-role)
      (getf (orchestration-message-metadata message) :role)))

(defun %router-resolve-recipients (router message)
  "Resolve direct, group, task, capability, role, multicast, and broadcast targets."
  (let* ((recipient (orchestration-message-recipient message))
         (group-id (orchestration-message-recipient-group-id message))
         (task-id (orchestration-message-task-id message))
         (capabilities (%router-message-capabilities message))
         (role (%router-message-role message))
         (targets '()))
    (labels ((add (agent-id)
               (when (and agent-id
                          (not (some (lambda (existing)
                                       (%router-id-equal-p existing agent-id))
                                     targets)))
                 (setf targets (append targets (list agent-id))))))
      (cond
        ((or (eq recipient :all) (eq recipient :broadcast))
         (dolist (agent-id (message-router-registered-agents router))
           (add agent-id))
         (dolist (group-id (with-lock ((%message-router-lock router))
                             (let (groups)
                               (maphash (lambda (key members)
                                          (declare (ignore members))
                                          (setf groups (append groups (list key))))
                                        (%message-router-groups router))
                               groups)))
           (dolist (member (with-lock ((%message-router-lock router))
                             (copy-list (gethash group-id (%message-router-groups router)))))
             (add member))))
        ((%proper-list-p recipient)
         (dolist (target recipient)
           (if (eq target :all)
               (dolist (agent-id (message-router-registered-agents router))
                 (add agent-id))
               (add target))))
        ((and recipient (not (member recipient '(:all :broadcast :coordinator)
                                      :test #'eq)))
         (add recipient)))
      (when group-id
        (dolist (member (with-lock ((%message-router-lock router))
                          (copy-list (gethash group-id (%message-router-groups router)))))
          (add member)))
      (when task-id
        (let ((agent-id (with-lock ((%message-router-lock router))
                          (gethash task-id (%message-router-task-agents router)))))
          (when agent-id (add agent-id))))
      (when capabilities
        (dolist (agent-id (message-router-registered-agents router))
          (when (%router-capability-matches-p (%router-agent-record router agent-id)
                                              capabilities)
            (add agent-id))))
      (when role
        (dolist (agent-id (message-router-registered-agents router))
          (when (%router-agent-has-role-p (%router-agent-record router agent-id) role)
            (add agent-id))))
      (when (and (eq recipient :coordinator))
        (dolist (agent-id (message-router-registered-agents router))
          (when (%router-agent-has-role-p (%router-agent-record router agent-id)
                                          :coordinator)
            (add agent-id))))
      targets)))

(defun %router-scope-key (message)
  (or (let ((conversation (orchestration-message-conversation-id message)))
        (and conversation (list :conversation conversation)))
      (let ((task-id (orchestration-message-task-id message)))
        (and task-id (list :task task-id)))
      (let ((group-id (orchestration-message-recipient-group-id message)))
        (and group-id (list :group group-id)))
      :global))

(defun %router-assign-sequence (router message)
  (if (orchestration-message-sequence message)
      message
      (let ((sequence
              (with-lock ((%message-router-lock router))
                (let* ((key (%router-scope-key message))
                       (value (1+ (gethash key (%message-router-scope-sequences router) 0))))
                  (setf (gethash key (%message-router-scope-sequences router)) value)
                  value))))
        (%message-copy message :sequence sequence :timestamp (%router-now)))))

(defun %router-delivery-key (message recipient)
  (list (orchestration-message-id message) recipient))

(defun %router-record-receipt (router message-id recipient status message &key duplicate-p)
  (with-lock ((%message-router-lock router))
    (let ((key (%router-delivery-key message recipient))
          (now (%router-now)))
      (let ((existing (gethash key (%message-router-receipts router))))
        (setf (gethash key (%message-router-receipts router))
              (list :message-id message-id
                    :recipient recipient
                    :status status
                    :duplicate-p (or duplicate-p
                                     (getf existing :duplicate-p))
                    :attempts (if existing
                                  (getf existing :attempts 1)
                                  1)
                    :sent-at (or (getf existing :sent-at) now)
                    :updated-at now
                    :message message-id
                    :sequence (orchestration-message-sequence message)))))))

(defun %router-delivery-key-to-plist (key)
  (list :message-id (first key) :recipient (second key)))

(defun %router-enqueue (router message recipients)
  (let ((now (%router-now)))
    (with-lock ((%message-router-lock router))
      (dolist (recipient recipients)
        (let ((key (%router-delivery-key message recipient)))
          (setf (gethash recipient (%message-router-inboxes router))
                (append (gethash recipient (%message-router-inboxes router))
                        (list (list :message message
                                    :recipient recipient
                                    :queued-at now
                                    :attempts 1))))
          (setf (%message-router-delivery-order router)
                (append (%message-router-delivery-order router) (list key))))))
    recipients))

(defun %router-message-expired-p (message now)
  (let ((expires-at (orchestration-message-expires-at message)))
    (and expires-at (realp expires-at) (>= now expires-at))))

(defun %router-mark-seen (router message recipients)
  (with-lock ((%message-router-lock router))
    (let ((seen (gethash (orchestration-message-id message)
                         (%message-router-seen router))))
      (when seen
        (return-from %router-mark-seen t))
      (setf (gethash (orchestration-message-id message)
                     (%message-router-seen router))
            (list :recipients (copy-list recipients)
                  :first-seen-at (%router-now)
                  :sequence (orchestration-message-sequence message)))
      nil)))

(defun message-router-dead-letters (router)
  "Return ROUTER's dead-letter entries in chronological order."
  (check-type router message-router)
  (with-lock ((%message-router-lock router))
    (copy-tree (%message-router-dead-letters router))))

(defun dead-letter-message (router message reason)
  "Record MESSAGE (or MESSAGE-ID) as a dead letter with REASON and return the entry."
  (check-type router message-router)
  (let ((real-message
          (cond
            ((typep message 'orchestration-message) message)
            ((or (and message (symbolp message))
                 (%orchestration-non-empty-string-p message))
             (or (find message (message-router-history router)
                       :key #'orchestration-message-id :test #'equal)
                 (%message-invalid
                  (format nil "Cannot dead-letter unknown message ~S." message))))
            (t (%message-invalid
                (format nil "Dead-letter target must be a message or message id, got ~S."
                        message))))))
    (unless (or (null reason) (stringp reason))
      (%message-invalid
       (format nil "Dead-letter reason must be NIL or a string, got ~S." reason)))
    (let ((entry (list :message-id (orchestration-message-id real-message)
                       :recipient (orchestration-message-recipient real-message)
                       :reason (or reason "Message dead-lettered.")
                       :timestamp (%router-now)
                       :message (orchestration-message-data real-message))))
      (with-lock ((%message-router-lock router))
        (setf (%message-router-dead-letters router)
              (append (%message-router-dead-letters router) (list entry))))
      (%router-persist router :dead-letter real-message
                       :recipients (list (orchestration-message-recipient real-message))
                       :reason reason)
      entry)))

(defun %route-agent-message-internal (router message &key (dedup-p t))
  (check-type router message-router)
  (check-type message orchestration-message)
  (let ((now (%router-now)))
    (when (%router-message-expired-p message now)
      (dead-letter-message router message "Message expired.")
      (error 'message-expired
             :message-id (orchestration-message-id message)
             :expires-at (orchestration-message-expires-at message)
             :now now)))
  (let* ((with-sequence (%router-assign-sequence router message))
         (recipients (%router-resolve-recipients router with-sequence))
         (duplicate-p (and dedup-p (%router-mark-seen router with-sequence recipients)))
         (deliveries nil))
    (if duplicate-p
        (list :message-id (orchestration-message-id with-sequence)
              :sequence (orchestration-message-sequence with-sequence)
              :recipients recipients
              :deliveries nil
              :duplicate-p t
              :enqueued-count 0
              :status :duplicate)
        (progn
          (when recipients
            (%router-enqueue router with-sequence recipients)
            (dolist (recipient recipients)
              (%router-record-receipt router (orchestration-message-id with-sequence)
                                      recipient :queued with-sequence)))
          (setf deliveries (message-router-publish router with-sequence))
          (%router-persist router :sent with-sequence
                           :recipients recipients
                           :sequence (orchestration-message-sequence with-sequence))
          (dolist (delivery deliveries)
            (when (and (not (getf delivery :ok))
                       (getf delivery :subscription-id))
              (%router-persist router :delivery-failed with-sequence
                               :recipients recipients
                               :reason (getf delivery :error-text))))
          (list :message-id (orchestration-message-id with-sequence)
                :sequence (orchestration-message-sequence with-sequence)
                :recipients recipients
                :deliveries deliveries
                :duplicate-p nil
                :enqueued-count (length recipients)
                :status :sent)))))

(defun send-agent-message (router message)
  "Send MESSAGE through ROUTER with deduplication, ordering, and delivery tracking."
  (%route-agent-message-internal router message :dedup-p t))

(defun route-agent-message (router message)
  "Route MESSAGE through ROUTER to subscriptions and recipient inboxes."
  (%route-agent-message-internal router message :dedup-p t))

(defun receive-agent-message (router agent-id &key timeout)
  "Receive the next pending message for AGENT-ID, or NIL when none arrives.

TIMEOUT is NIL (non-blocking) or a non-negative number of seconds to wait."
  (check-type router message-router)
  (unless (%message-route-id-p agent-id)
    (%message-invalid
     (format nil "Receive agent id must be a non-NIL symbol or non-empty string, got ~S."
             agent-id)))
  (when (and timeout (not (and (realp timeout) (>= timeout 0))))
    (%message-invalid
     (format nil "Receive timeout must be NIL or a non-negative real, got ~S." timeout)))
  (let ((deadline (and timeout (+ (%router-now) timeout))))
    (loop
      (let ((entry
              (with-lock ((%message-router-lock router))
                (let ((queue (gethash agent-id (%message-router-inboxes router))))
                  (when queue
                    (let ((entry (first queue)))
                      (setf (gethash agent-id (%message-router-inboxes router))
                            (rest queue))
                      (let* ((message (getf entry :message))
                             (key (%router-delivery-key message agent-id)))
                        (setf (gethash key (%message-router-in-flight router)) message)
                        (setf (gethash key (%message-router-receipts router))
                              (list :message-id (orchestration-message-id message)
                                    :recipient agent-id
                                    :status :received
                                    :attempts (getf entry :attempts 1)
                                    :sent-at (getf entry :queued-at)
                                    :received-at (%router-now)
                                    :updated-at (%router-now)
                                    :sequence (orchestration-message-sequence message))))
                      entry))))))
        (when entry
          (let ((message (getf entry :message)))
            (%router-persist router :received message :recipients (list agent-id)
                             :sequence (orchestration-message-sequence message))
            (return-from receive-agent-message message))))
      (when (or (null deadline) (>= (%router-now) deadline))
        (return-from receive-agent-message nil))
      (platform-sleep 0.01))))

(defun acknowledge-agent-message (router message-id agent-id)
  "Acknowledge MESSAGE-ID for AGENT-ID and return the receipt plist."
  (check-type router message-router)
  (unless (or (and message-id (symbolp message-id))
              (%orchestration-non-empty-string-p message-id))
    (%message-invalid
     (format nil "Acknowledge message id must be a non-NIL symbol or non-empty string, got ~S."
             message-id)))
  (unless (%message-route-id-p agent-id)
    (%message-invalid
     (format nil "Acknowledge agent id must be a non-NIL symbol or non-empty string, got ~S."
             agent-id)))
  (let ((receipt nil)
        (message nil))
    (with-lock ((%message-router-lock router))
      (let* ((key (list message-id agent-id))
             (existing (gethash key (%message-router-receipts router))))
        (unless existing
          (error 'message-delivery-failed
                 :message-id message-id
                 :reason (format nil "No delivery record for message ~S to agent ~S."
                                 message-id agent-id)))
        (setf message (gethash key (%message-router-in-flight router)))
        (remhash key (%message-router-in-flight router))
        (setf receipt
              (list :message-id message-id
                    :recipient agent-id
                    :status :acknowledged
                    :attempts (or (getf existing :attempts) 1)
                    :sent-at (getf existing :sent-at)
                    :received-at (getf existing :received-at)
                    :acknowledged-at (%router-now)
                    :acked-p t
                    :sequence (getf existing :sequence)))
        (setf (gethash key (%message-router-receipts router)) receipt)))
    (when message
      (%router-persist router :acknowledged message :recipients (list agent-id)
                       :sequence (orchestration-message-sequence message)))
    receipt))

(defun retry-agent-message (router message-id)
  "Re-deliver unacknowledged deliveries for MESSAGE-ID and return retry entries."
  (check-type router message-router)
  (unless (or (and message-id (symbolp message-id))
              (%orchestration-non-empty-string-p message-id))
    (%message-invalid
     (format nil "Retry message id must be a non-NIL symbol or non-empty string, got ~S."
             message-id)))
  (let ((retried '()))
    (with-lock ((%message-router-lock router))
      (maphash
       (lambda (key message)
         (when (and (equal (first key) message-id)
                    (not (eq (getf (gethash key (%message-router-receipts router)) :status)
                             :acknowledged)))
           (let ((recipient (second key)))
             (setf (gethash recipient (%message-router-inboxes router))
                   (append (gethash recipient (%message-router-inboxes router))
                           (list (list :message message
                                       :recipient recipient
                                       :queued-at (%router-now)
                                       :attempts (1+ (or (getf (gethash key (%message-router-receipts router)) :attempts) 1))))))
             (setf retried (append retried (list (list :message-id message-id
                                                       :recipient recipient
                                                       :retried-p t)))))))
       (%message-router-in-flight router)))
    (unless retried
      (let ((message (find message-id (message-router-history router)
                           :key #'orchestration-message-id :test #'equal)))
        (unless message
          (error 'message-delivery-failed
                 :message-id message-id
                 :reason (format nil "No message or in-flight delivery matches ~S."
                                 message-id)))
        (let* ((recipients (%router-resolve-recipients router message))
               (unacked (remove-if
                         (lambda (recipient)
                           (eq (getf (message-router-receipt router message-id recipient)
                                     :status)
                               :acknowledged))
                         recipients)))
          (when unacked
            (%router-enqueue router message unacked)
            (dolist (recipient unacked)
              (%router-record-receipt router message-id recipient :queued message))
            (setf retried (mapcar (lambda (recipient)
                                    (list :message-id message-id
                                          :recipient recipient
                                          :retried-p t))
                                  unacked))))))
    (when retried
      (let ((message (find message-id (message-router-history router)
                           :key #'orchestration-message-id :test #'equal)))
        (when message
          (%router-persist router :retried message
                           :recipients (mapcar (lambda (entry) (getf entry :recipient))
                                               retried)))))
    retried))

(defun subscribe-agent-messages (router agent-id handler &key pattern id)
  "Subscribe HANDLER to messages addressed to AGENT-ID and return the subscription."
  (check-type router message-router)
  (unless (%message-route-id-p agent-id)
    (%message-invalid
     (format nil "Subscribe agent id must be a NIL symbol or non-empty string, got ~S."
             agent-id)))
  (message-router-subscribe router (or pattern (list :recipient agent-id))
                            handler :id id))

(defun unsubscribe-agent-messages (router subscription-or-id)
  "Unsubscribe SUBSCRIPTION-OR-ID from ROUTER."
  (message-router-unsubscribe router subscription-or-id))

(defun message-router-receipt (router message-id agent-id)
  "Return the delivery receipt for MESSAGE-ID and AGENT-ID, or NIL."
  (check-type router message-router)
  (with-lock ((%message-router-lock router))
    (copy-tree (gethash (list message-id agent-id)
                        (%message-router-receipts router)))))

(defun message-router-inbox-count (router agent-id)
  "Return the number of queued messages for AGENT-ID."
  (check-type router message-router)
  (with-lock ((%message-router-lock router))
    (length (gethash agent-id (%message-router-inboxes router)))))

(defun project-agent-messages (target &key message-id)
  "Project persisted message lifecycle events from TARGET in chronological order."
  (let ((events (remove-if-not
                 (lambda (event)
                   (and (typep event 'extension-event)
                        (eq (extension-event-kind event) :agent-message)
                        (or (null message-id)
                            (equal message-id
                                   (getf (%copy-extension-data event) :message-id)))))
                 (%orchestration-log-events target))))
    (mapcar #'%copy-extension-data events)))
