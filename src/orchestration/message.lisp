(in-package #:ailh-orchestration)

;;; Orchestration message protocol and router

(defparameter +agent-message-types+
  '(:request :response :inform :delegate :handoff :accept :reject :progress
    :question :cancel :interrupt :error :result :ack)
  "Canonical RFC-0011 agent-to-agent control message types.")

(defclass orchestration-message ()
  ((id :initarg :id :reader orchestration-message-id)
   (session-id :initarg :session-id :initform nil
               :reader orchestration-message-session-id)
   (group-id :initarg :group-id :initform nil
             :reader orchestration-message-group-id)
   (conversation-id :initarg :conversation-id :initform nil
                    :reader orchestration-message-conversation-id)
   (sender :initarg :sender :reader orchestration-message-sender)
   (recipient :initarg :recipient :reader orchestration-message-recipient)
   (recipient-group-id :initarg :recipient-group-id :initform nil
                       :reader orchestration-message-recipient-group-id)
   (kind :initarg :kind :reader orchestration-message-kind)
   (correlation-id :initarg :correlation-id :initform nil
                   :reader orchestration-message-correlation-id)
   (causation-id :initarg :causation-id :initform nil
                 :reader orchestration-message-causation-id)
   (task-id :initarg :task-id :initform nil
            :reader orchestration-message-task-id)
   (run-id :initarg :run-id :initform nil
           :reader orchestration-message-run-id)
   (payload :initarg :payload :initform nil :reader %orchestration-message-payload)
   (content-type :initarg :content-type :initform "application/json"
                 :reader orchestration-message-content-type)
   (trust-level :initarg :trust-level :initform :untrusted
                :reader orchestration-message-trust-level)
   (timestamp :initarg :timestamp :initform nil
              :reader orchestration-message-timestamp)
   (expires-at :initarg :expires-at :initform nil
               :reader orchestration-message-expires-at)
   (sequence :initarg :sequence :initform nil
             :reader orchestration-message-sequence)
   (metadata :initarg :metadata :initform nil
             :reader %orchestration-message-metadata))
  (:documentation "Immutable orchestration protocol message."))

(defclass agent-message (orchestration-message)
  ()
  (:documentation "RFC-0011 named alias for ORCHESTRATION-MESSAGE."))

(defun %message-invalid (reason)
  (error 'invalid-orchestration-message :reason reason))

(defun %message-route-id-p (value)
  (or (and value (symbolp value))
      (%orchestration-non-empty-string-p value)))

(defun %message-recipient-p (value)
  (or (%message-route-id-p value)
      (and (%proper-list-p value)
           value
           (every #'%message-route-id-p value))))

(defun %message-optional-id-p (value)
  (or (null value) (%message-route-id-p value)))

(defun %message-snapshot-args (message)
  (list :id (orchestration-message-id message)
        :session-id (orchestration-message-session-id message)
        :group-id (orchestration-message-group-id message)
        :conversation-id (orchestration-message-conversation-id message)
        :sender (orchestration-message-sender message)
        :recipient (orchestration-message-recipient message)
        :recipient-group-id (orchestration-message-recipient-group-id message)
        :kind (orchestration-message-kind message)
        :payload (%copy-data (%orchestration-message-payload message))
        :correlation-id (orchestration-message-correlation-id message)
        :causation-id (orchestration-message-causation-id message)
        :task-id (orchestration-message-task-id message)
        :run-id (orchestration-message-run-id message)
        :content-type (orchestration-message-content-type message)
        :trust-level (orchestration-message-trust-level message)
        :timestamp (orchestration-message-timestamp message)
        :expires-at (orchestration-message-expires-at message)
        :sequence (orchestration-message-sequence message)
        :metadata (%copy-data (%orchestration-message-metadata message))))

(defun copy-if-string (value)
  (if (stringp value) (copy-seq value) value))

(defun %build-orchestration-message (class &key id session-id group-id conversation-id
                                           sender recipient recipient-group-id kind
                                           payload correlation-id causation-id
                                           task-id run-id content-type trust-level
                                           timestamp created-at expires-at sequence metadata
                                           sender-agent-id recipient-agent-id
                                           message-type)
  (when (and sender sender-agent-id (not (equal sender sender-agent-id)))
    (%message-invalid "Specify consistent :SENDER and :SENDER-AGENT-ID values."))
  (when (and recipient recipient-agent-id
             (not (equal recipient recipient-agent-id)))
    (%message-invalid "Specify consistent :RECIPIENT and :RECIPIENT-AGENT-ID values."))
  (when (and kind message-type (not (eq kind message-type)))
    (%message-invalid "Specify consistent :KIND and :MESSAGE-TYPE values."))
  (when (and timestamp created-at (not (equal timestamp created-at)))
    (%message-invalid "Specify consistent :TIMESTAMP and :CREATED-AT values."))
  (let* ((effective-timestamp (or timestamp created-at))
         (effective-sender (or sender sender-agent-id))
         (effective-recipient (or recipient recipient-agent-id))
         (effective-kind (or kind message-type)))
    (make-instance class
                   :id (or id (format nil "message-~A" (gensym "MSG-")))
                   :session-id session-id
                   :group-id group-id
                   :conversation-id conversation-id
                   :sender effective-sender
                   :recipient effective-recipient
                   :recipient-group-id recipient-group-id
                   :kind (if (and effective-kind (symbolp effective-kind))
                             (intern (string-upcase (symbol-name effective-kind)) :keyword)
                             effective-kind)
                   :payload payload
                   :correlation-id correlation-id
                   :causation-id causation-id
                   :task-id task-id
                   :run-id run-id
                   :content-type (if content-type content-type "application/json")
                   :trust-level (if trust-level trust-level :untrusted)
                   :timestamp effective-timestamp
                   :expires-at expires-at
                   :sequence sequence
                   :metadata metadata)))

(defun %message-copy (message &key sequence timestamp)
  (%build-orchestration-message
   (class-of message)
   :id (orchestration-message-id message)
   :session-id (orchestration-message-session-id message)
   :group-id (orchestration-message-group-id message)
   :conversation-id (orchestration-message-conversation-id message)
   :sender (orchestration-message-sender message)
   :recipient (orchestration-message-recipient message)
   :recipient-group-id (orchestration-message-recipient-group-id message)
   :kind (orchestration-message-kind message)
   :payload (%copy-data (%orchestration-message-payload message))
   :correlation-id (orchestration-message-correlation-id message)
   :causation-id (orchestration-message-causation-id message)
   :task-id (orchestration-message-task-id message)
   :run-id (orchestration-message-run-id message)
   :content-type (orchestration-message-content-type message)
   :trust-level (orchestration-message-trust-level message)
   :timestamp (or timestamp (orchestration-message-timestamp message))
   :expires-at (orchestration-message-expires-at message)
   :sequence (or sequence (orchestration-message-sequence message))
   :metadata (%copy-data (%orchestration-message-metadata message))))

(defmethod initialize-instance :after ((message orchestration-message) &key)
  (let ((id (orchestration-message-id message))
        (session-id (orchestration-message-session-id message))
        (group-id (orchestration-message-group-id message))
        (conversation-id (orchestration-message-conversation-id message))
        (sender (orchestration-message-sender message))
        (recipient (orchestration-message-recipient message))
        (recipient-group-id (orchestration-message-recipient-group-id message))
        (kind (orchestration-message-kind message))
        (correlation-id (orchestration-message-correlation-id message))
        (causation-id (orchestration-message-causation-id message))
        (task-id (orchestration-message-task-id message))
        (run-id (orchestration-message-run-id message))
        (content-type (orchestration-message-content-type message))
        (trust-level (orchestration-message-trust-level message))
        (timestamp (orchestration-message-timestamp message))
        (expires-at (orchestration-message-expires-at message))
        (sequence (orchestration-message-sequence message)))
    (unless (%orchestration-non-empty-string-p id)
      (%message-invalid
       (format nil "Message id must be a non-empty string, got ~S." id)))
    (unless (%message-route-id-p sender)
      (%message-invalid
       (format nil "Message sender must be a non-NIL symbol or non-empty string, got ~S."
               sender)))
    (unless (or (%message-recipient-p recipient)
                (%message-route-id-p recipient-group-id)
                (%message-route-id-p task-id))
      (%message-invalid
       (format nil "Message recipient must be a non-NIL symbol, non-empty string, recipient list, group id, or task id, got ~S."
               recipient)))
    (dolist (pair (list (cons "session-id" session-id)
                        (cons "group-id" group-id)
                        (cons "conversation-id" conversation-id)
                        (cons "recipient-group-id" recipient-group-id)
                        (cons "task-id" task-id)
                        (cons "run-id" run-id)))
      (unless (%message-optional-id-p (cdr pair))
        (%message-invalid
         (format nil "Message ~A must be NIL, a non-NIL symbol, or a non-empty string, got ~S."
                 (car pair) (cdr pair)))))
    (unless (and kind (symbolp kind))
      (%message-invalid (format nil "Message kind must be a non-NIL symbol, got ~S." kind)))
    (unless (or (null correlation-id) (%orchestration-non-empty-string-p correlation-id))
      (%message-invalid
       (format nil "Message correlation id must be NIL or a non-empty string, got ~S."
               correlation-id)))
    (unless (or (null causation-id) (%orchestration-non-empty-string-p causation-id))
      (%message-invalid
       (format nil "Message causation id must be NIL or a non-empty string, got ~S."
               causation-id)))
    (unless (or (null content-type) (%orchestration-non-empty-string-p content-type))
      (%message-invalid
       (format nil "Message content-type must be NIL or a non-empty string, got ~S."
               content-type)))
    (unless (or (null trust-level) (and trust-level (symbolp trust-level)))
      (%message-invalid
       (format nil "Message trust-level must be NIL or a non-NIL symbol, got ~S."
               trust-level)))
    (unless (or (null timestamp) (realp timestamp))
      (%message-invalid
       (format nil "Message timestamp must be NIL or a real, got ~S." timestamp)))
    (unless (or (null expires-at) (realp expires-at))
      (%message-invalid
       (format nil "Message expires-at must be NIL or a real, got ~S." expires-at)))
    (unless (or (null sequence) (and (integerp sequence) (>= sequence 0)))
      (%message-invalid
       (format nil "Message sequence must be NIL or a non-negative integer, got ~S."
               sequence)))
    (unless (%safe-data-p (%orchestration-message-payload message))
      (%message-invalid "Message payload must contain only safe Lisp data."))
    (setf (slot-value message 'session-id)
          (copy-if-string session-id)
          (slot-value message 'group-id) (copy-if-string group-id)
          (slot-value message 'conversation-id) (copy-if-string conversation-id)
          (slot-value message 'recipient) (%copy-data recipient)
          (slot-value message 'recipient-group-id)
          (copy-if-string recipient-group-id)
          (slot-value message 'causation-id)
          (copy-if-string causation-id)
          (slot-value message 'task-id) (copy-if-string task-id)
          (slot-value message 'run-id) (copy-if-string run-id)
          (slot-value message 'content-type) (copy-if-string content-type)
          (slot-value message 'payload)
          (%copy-data (%orchestration-message-payload message))
          (slot-value message 'metadata)
          (%validate-metadata (%orchestration-message-metadata message)
                              (lambda (reason)
                                (error 'invalid-orchestration-message :reason reason))))))

(defun make-orchestration-message (&key id session-id group-id conversation-id
                                        sender recipient recipient-group-id kind
                                        payload correlation-id causation-id
                                        task-id run-id content-type trust-level
                                        timestamp created-at expires-at sequence metadata
                                        sender-agent-id recipient-agent-id
                                        message-type)
  "Create a validated orchestration message."
  (when (and sender sender-agent-id (not (equal sender sender-agent-id)))
    (%message-invalid "Specify consistent :SENDER and :SENDER-AGENT-ID values."))
  (when (and recipient recipient-agent-id
             (not (equal recipient recipient-agent-id)))
    (%message-invalid "Specify consistent :RECIPIENT and :RECIPIENT-AGENT-ID values."))
  (when (and kind message-type (not (eq kind message-type)))
    (%message-invalid "Specify consistent :KIND and :MESSAGE-TYPE values."))
  (when (and timestamp created-at (not (equal timestamp created-at)))
    (%message-invalid "Specify consistent :TIMESTAMP and :CREATED-AT values."))
  (%build-orchestration-message
   'orchestration-message
   :id id :session-id session-id :group-id group-id
   :conversation-id conversation-id
   :sender sender :recipient recipient :recipient-group-id recipient-group-id
   :kind kind :payload payload :correlation-id correlation-id
   :causation-id causation-id :task-id task-id :run-id run-id
   :content-type content-type :trust-level trust-level
   :timestamp timestamp :created-at created-at :expires-at expires-at
   :sequence sequence :metadata metadata :sender-agent-id sender-agent-id
   :recipient-agent-id recipient-agent-id :message-type message-type))

(defun make-agent-message (&rest arguments)
  "Create an RFC-0011 AGENT-MESSAGE using agent-message field names."
  (apply #'%build-orchestration-message 'agent-message arguments))

(defun orchestration-message-sender-agent-id (message)
  "Return MESSAGE's sender agent id."
  (check-type message orchestration-message)
  (orchestration-message-sender message))

(defun orchestration-message-recipient-agent-id (message)
  "Return MESSAGE's recipient agent id."
  (check-type message orchestration-message)
  (orchestration-message-recipient message))

(defun orchestration-message-message-type (message)
  "Return MESSAGE's message type (alias for KIND)."
  (check-type message orchestration-message)
  (orchestration-message-kind message))

(defun orchestration-message-created-at (message)
  "Return MESSAGE's creation timestamp (alias for TIMESTAMP)."
  (check-type message orchestration-message)
  (orchestration-message-timestamp message))

(defun agent-message-id (message)
  "Return MESSAGE's id."
  (check-type message orchestration-message)
  (orchestration-message-id message))

(defun agent-message-session-id (message)
  "Return MESSAGE's session id."
  (check-type message orchestration-message)
  (orchestration-message-session-id message))

(defun agent-message-group-id (message)
  "Return MESSAGE's group id."
  (check-type message orchestration-message)
  (orchestration-message-group-id message))

(defun agent-message-conversation-id (message)
  "Return MESSAGE's conversation id."
  (check-type message orchestration-message)
  (orchestration-message-conversation-id message))

(defun agent-message-sender-agent-id (message)
  "Return MESSAGE's sender agent id."
  (check-type message orchestration-message)
  (orchestration-message-sender message))

(defun agent-message-recipient-agent-id (message)
  "Return MESSAGE's recipient agent id."
  (check-type message orchestration-message)
  (orchestration-message-recipient message))

(defun agent-message-recipient-group-id (message)
  "Return MESSAGE's recipient group id."
  (check-type message orchestration-message)
  (orchestration-message-recipient-group-id message))

(defun agent-message-message-type (message)
  "Return MESSAGE's message type."
  (check-type message orchestration-message)
  (orchestration-message-kind message))

(defun agent-message-correlation-id (message)
  "Return MESSAGE's correlation id."
  (check-type message orchestration-message)
  (orchestration-message-correlation-id message))

(defun agent-message-causation-id (message)
  "Return MESSAGE's causation id."
  (check-type message orchestration-message)
  (orchestration-message-causation-id message))

(defun agent-message-task-id (message)
  "Return MESSAGE's task id."
  (check-type message orchestration-message)
  (orchestration-message-task-id message))

(defun agent-message-run-id (message)
  "Return MESSAGE's run id."
  (check-type message orchestration-message)
  (orchestration-message-run-id message))

(defun agent-message-sequence (message)
  "Return MESSAGE's sequence number."
  (check-type message orchestration-message)
  (orchestration-message-sequence message))

(defun agent-message-created-at (message)
  "Return MESSAGE's creation timestamp."
  (check-type message orchestration-message)
  (orchestration-message-timestamp message))

(defun agent-message-expires-at (message)
  "Return MESSAGE's expiration time."
  (check-type message orchestration-message)
  (orchestration-message-expires-at message))

(defun agent-message-content-type (message)
  "Return MESSAGE's content type."
  (check-type message orchestration-message)
  (orchestration-message-content-type message))

(defun agent-message-payload (message)
  "Return a fresh copy of MESSAGE's payload."
  (check-type message orchestration-message)
  (%copy-data (%orchestration-message-payload message)))

(defun agent-message-trust-level (message)
  "Return MESSAGE's trust level."
  (check-type message orchestration-message)
  (orchestration-message-trust-level message))

(defun agent-message-metadata (message)
  "Return a fresh copy of MESSAGE's metadata plist."
  (check-type message orchestration-message)
  (copy-list (%orchestration-message-metadata message)))

(defun orchestration-message-payload (message)
  "Return a fresh copy of MESSAGE's payload."
  (check-type message orchestration-message)
  (%copy-data (%orchestration-message-payload message)))

(defun orchestration-message-metadata (message)
  "Return a fresh copy of MESSAGE's metadata plist."
  (check-type message orchestration-message)
  (copy-list (%orchestration-message-metadata message)))

(defun orchestration-message-data (message)
  "Return a portable safe plist snapshot of MESSAGE."
  (check-type message orchestration-message)
  (list :id (orchestration-message-id message)
        :session-id (orchestration-message-session-id message)
        :group-id (orchestration-message-group-id message)
        :conversation-id (orchestration-message-conversation-id message)
        :sender-agent-id (orchestration-message-sender message)
        :recipient-agent-id (orchestration-message-recipient message)
        :recipient-group-id (orchestration-message-recipient-group-id message)
        :message-type (orchestration-message-kind message)
        :correlation-id (orchestration-message-correlation-id message)
        :causation-id (orchestration-message-causation-id message)
        :task-id (orchestration-message-task-id message)
        :run-id (orchestration-message-run-id message)
        :sequence (orchestration-message-sequence message)
        :created-at (orchestration-message-timestamp message)
        :expires-at (orchestration-message-expires-at message)
        :content-type (orchestration-message-content-type message)
        :trust-level (orchestration-message-trust-level message)
        :payload (orchestration-message-payload message)
        :metadata (orchestration-message-metadata message)))

(defun orchestration-message-from-data (data)
  "Restore an ORCHESTRATION-MESSAGE from a portable plist DATA."
  (unless (%plist-p data)
    (%message-invalid
     (format nil "Message data must be a property list, got ~S." data)))
  (make-orchestration-message
   :id (getf data :id)
   :session-id (getf data :session-id nil)
   :group-id (getf data :group-id nil)
   :conversation-id (getf data :conversation-id nil)
   :sender (or (getf data :sender-agent-id) (getf data :sender))
   :recipient (or (getf data :recipient-agent-id) (getf data :recipient))
   :recipient-group-id (getf data :recipient-group-id nil)
   :kind (or (getf data :message-type) (getf data :kind))
   :correlation-id (getf data :correlation-id nil)
   :causation-id (getf data :causation-id nil)
   :task-id (getf data :task-id nil)
   :run-id (getf data :run-id nil)
   :sequence (getf data :sequence nil)
   :timestamp (or (getf data :created-at) (getf data :timestamp))
   :expires-at (getf data :expires-at nil)
   :content-type (getf data :content-type nil)
   :trust-level (getf data :trust-level nil)
   :payload (getf data :payload nil)
   :metadata (getf data :metadata nil)))

;;; Router

(defclass message-subscription ()
  ((id :initarg :id :reader message-subscription-id)
   (pattern :initarg :pattern :reader message-subscription-pattern)
   (handler :initarg :handler :reader message-subscription-handler))
  (:documentation "Subscription binding a message pattern to a handler function."))

(defclass message-router ()
  ((subscriptions :initform '() :accessor %message-router-subscriptions)
   (history :initform '() :accessor %message-router-history)
   (history-limit :initarg :history-limit :initform 100
                  :reader %message-router-history-limit)
   (sequence :initform 0 :accessor %message-router-sequence)
   (target :initarg :target :initform nil :reader %message-router-target)
   (seen :initform (make-hash-table :test #'equal)
         :reader %message-router-seen)
   (inboxes :initform (make-hash-table :test #'equal)
            :reader %message-router-inboxes)
   (in-flight :initform (make-hash-table :test #'equal)
              :reader %message-router-in-flight)
   (receipts :initform (make-hash-table :test #'equal)
             :reader %message-router-receipts)
   (dead-letters :initform '() :accessor %message-router-dead-letters)
   (registered-agents :initform (make-hash-table :test #'equal)
                      :reader %message-router-agents)
   (groups :initform (make-hash-table :test #'equal)
           :reader %message-router-groups)
   (task-agents :initform (make-hash-table :test #'equal)
                :reader %message-router-task-agents)
   (scope-sequences :initform (make-hash-table :test #'equal)
                    :reader %message-router-scope-sequences)
   (delivery-order :initform '() :accessor %message-router-delivery-order)
   (lock :initform (make-lock :name "message-router")
         :reader %message-router-lock))
  (:documentation "Thread-safe publish/subscribe router for orchestration messages."))

(defun make-message-router (&key (history-limit 100) target log handle)
  "Create a MESSAGE-ROUTER retaining at most HISTORY-LIMIT messages.

TARGET/LOG/HANDLE optionally name a durable session log or write handle used
to persist message delivery lifecycle events."
  (when (and log handle)
    (%message-invalid "Specify at most one of :LOG or :HANDLE."))
  (unless (and (integerp history-limit) (>= history-limit 0))
    (%message-invalid
     (format nil "Message router history limit must be a non-negative integer, got ~S."
             history-limit)))
  (let ((effective-target (or target log handle)))
    (when (and effective-target
               (not (or (typep effective-target 'session-log)
                        (typep effective-target 'session-handle))))
      (%message-invalid
       (format nil "Message router target must be NIL, a SESSION-LOG, or a SESSION-HANDLE, got ~S."
               effective-target)))
    (make-instance 'message-router :history-limit history-limit
                                   :target effective-target)))

(defun %message-subscription-by-id (router id)
  (find id (%message-router-subscriptions router)
        :key #'message-subscription-id :test #'equal))

(defun message-router-subscribe (router pattern handler &key id)
  "Subscribe HANDLER to PATTERN and return its MESSAGE-SUBSCRIPTION.

PATTERN is :ALL, a recipient/sender/kind identifier, a list of patterns, or
(:RECIPIENT X)/(:SENDER X)/(:KIND X)."
  (check-type router message-router)
  (when (null pattern)
    (%message-invalid "Message subscription pattern must not be NIL."))
  (let ((callable (%normalize-callable
                   handler "Message handler"
                   (lambda (reason)
                     (error 'invalid-orchestration-message :reason reason)))))
    (unless callable
      (%message-invalid "Message handler must be callable."))
    (let ((subscription-id (or id (format nil "subscription-~A" (gensym "SUB-")))))
      (when (and id (%message-subscription-by-id router id))
        (%message-invalid (format nil "Message subscription id ~S already exists." id)))
      (let ((subscription (make-instance 'message-subscription
                                         :id subscription-id
                                         :pattern pattern
                                         :handler callable)))
        (with-lock ((%message-router-lock router))
          (setf (%message-router-subscriptions router)
                (append (%message-router-subscriptions router) (list subscription))))
        subscription))))

(defun message-router-unsubscribe (router subscription-or-id)
  "Remove SUBSCRIPTION-OR-ID from ROUTER and return the removed subscription."
  (check-type router message-router)
  (with-lock ((%message-router-lock router))
    (let* ((id (if (typep subscription-or-id 'message-subscription)
                   (message-subscription-id subscription-or-id)
                   subscription-or-id))
           (subscription (%message-subscription-by-id router id)))
      (unless subscription
        (error 'unknown-message-subscription :id id))
      (setf (%message-router-subscriptions router)
            (remove subscription (%message-router-subscriptions router) :test #'eq))
      subscription)))

(defun message-router-subscriptions (router)
  "Return ROUTER's subscriptions in registration order."
  (check-type router message-router)
  (with-lock ((%message-router-lock router))
    (copy-list (%message-router-subscriptions router))))

(defun message-router-history (router)
  "Return ROUTER's retained messages in chronological order."
  (check-type router message-router)
  (with-lock ((%message-router-lock router))
    (copy-list (%message-router-history router))))

(defun %message-value-equal-p (left right)
  (or (equal left right)
      (and (stringp left) (stringp right) (string-equal left right))
      (and (symbolp left) (stringp right) (string-equal (symbol-name left) right))
      (and (stringp left) (symbolp right) (string-equal left (symbol-name right)))))

(defun %message-recipient-matches-p (expected actual)
  (cond
    ((or (eq expected :all) (eq expected :broadcast)) t)
    ((%proper-list-p actual)
     (some (lambda (candidate) (%message-value-equal-p expected candidate)) actual))
    (t (%message-value-equal-p expected actual))))

(defun %message-pattern-matches-p (pattern message)
  (cond
    ((eq pattern :all) t)
    ((typep pattern 'message-subscription) nil)
    ((and (consp pattern)
          (member (car pattern)
                  '(:recipient :sender :kind :group :task :capability :conversation
                    :run :role :message-type)
                  :test #'eq))
     (let* ((selector (case (car pattern)
                        (:recipient #'orchestration-message-recipient)
                        (:sender #'orchestration-message-sender)
                        ((:kind :message-type) #'orchestration-message-kind)
                        (:group #'orchestration-message-recipient-group-id)
                        (:task #'orchestration-message-task-id)
                        (:capability
                         (lambda (msg)
                           (or (getf (orchestration-message-metadata msg) :capability)
                               (getf (orchestration-message-metadata msg) :capabilities)
                               (orchestration-message-metadata msg))))
                        (:conversation #'orchestration-message-conversation-id)
                        (:run #'orchestration-message-run-id)
                        (:role
                         (lambda (msg)
                           (getf (orchestration-message-metadata msg) :role)))))
            (expected (second pattern))
            (actual (funcall selector message)))
       (cond
         ((eq (car pattern) :recipient)
          (%message-recipient-matches-p expected actual))
         ((and (listp actual) (not (stringp actual)))
          (some (lambda (candidate) (%message-value-equal-p expected candidate))
                actual))
         (t (%message-value-equal-p expected actual)))))
    ((and (listp pattern) (not (null pattern)))
     (some (lambda (candidate) (%message-pattern-matches-p candidate message))
           pattern))
    ((and (stringp pattern) (stringp (orchestration-message-recipient message)))
     (or (string-equal pattern (orchestration-message-recipient message))
         (and (stringp (orchestration-message-sender message))
              (string-equal pattern (orchestration-message-sender message)))))
    (t
     (or (equal pattern (orchestration-message-recipient message))
         (equal pattern (orchestration-message-sender message))
         (eq pattern (orchestration-message-kind message))))))

(defun message-router-publish (router message)
  "Route MESSAGE to matching subscriptions and return delivery plists.

Handler errors are isolated into :OK NIL delivery entries with :ERROR-TEXT and
do not prevent other subscribers from receiving the message."
  (check-type router message-router)
  (check-type message orchestration-message)
  (let (routed matches)
    (with-lock ((%message-router-lock router))
      (incf (%message-router-sequence router))
      (setf routed (%message-copy
                    message
                    :sequence (or (orchestration-message-sequence message)
                                  (%message-router-sequence router))
                    :timestamp (or (orchestration-message-timestamp message)
                                   (platform-monotonic-seconds))))
      (setf (%message-router-history router)
            (let ((updated (append (%message-router-history router) (list routed)))
                  (limit (%message-router-history-limit router)))
              (if (zerop limit)
                  '()
                  (if (> (length updated) limit)
                      (last updated limit)
                      updated))))
      (setf matches
            (remove-if-not (lambda (subscription)
                             (%message-pattern-matches-p
                              (message-subscription-pattern subscription)
                              routed))
                           (%message-router-subscriptions router))))
    (mapcar
     (lambda (subscription)
       (handler-case
           (list :subscription-id (message-subscription-id subscription)
                 :pattern (message-subscription-pattern subscription)
                 :message-id (orchestration-message-id routed)
                 :sequence (orchestration-message-sequence routed)
                 :ok t
                 :result (funcall (message-subscription-handler subscription) routed)
                 :error-text nil)
         (error (condition)
           (list :subscription-id (message-subscription-id subscription)
                 :pattern (message-subscription-pattern subscription)
                 :message-id (orchestration-message-id routed)
                 :sequence (orchestration-message-sequence routed)
                 :ok nil
                 :result nil
                 :error-text (princ-to-string condition)))))
     matches)))
