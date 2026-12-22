(in-package #:lisp-harness.orchestration)

;;; Orchestration message protocol and router

(defclass <orchestration-message> ()
  ((id :initarg :id :reader orchestration-message-id)
   (sender :initarg :sender :reader orchestration-message-sender)
   (recipient :initarg :recipient :reader orchestration-message-recipient)
   (kind :initarg :kind :reader orchestration-message-kind)
   (payload :initarg :payload :initform nil :reader %orchestration-message-payload)
   (correlation-id :initarg :correlation-id :initform nil
                   :reader orchestration-message-correlation-id)
   (timestamp :initarg :timestamp :initform nil
              :reader orchestration-message-timestamp)
   (sequence :initarg :sequence :initform nil
             :reader orchestration-message-sequence)
   (metadata :initarg :metadata :initform nil
             :reader %orchestration-message-metadata))
  (:documentation "Immutable orchestration protocol message."))

(defun %message-invalid (reason)
  (error 'invalid-orchestration-message :reason reason))

(defun %message-route-id-p (value)
  (or (and value (symbolp value))
      (%orchestration-non-empty-string-p value)))

(defun %message-copy (message &key sequence timestamp)
  (make-orchestration-message
   :id (orchestration-message-id message)
   :sender (orchestration-message-sender message)
   :recipient (orchestration-message-recipient message)
   :kind (orchestration-message-kind message)
   :payload (%copy-data (%orchestration-message-payload message))
   :correlation-id (orchestration-message-correlation-id message)
   :timestamp (or timestamp (orchestration-message-timestamp message))
   :sequence (or sequence (orchestration-message-sequence message))
   :metadata (%copy-data (%orchestration-message-metadata message))))

(defmethod initialize-instance :after ((message <orchestration-message>) &key)
  (let ((id (orchestration-message-id message))
        (sender (orchestration-message-sender message))
        (recipient (orchestration-message-recipient message))
        (kind (orchestration-message-kind message))
        (correlation-id (orchestration-message-correlation-id message))
        (timestamp (orchestration-message-timestamp message))
        (sequence (orchestration-message-sequence message)))
    (unless (%orchestration-non-empty-string-p id)
      (%message-invalid
       (format nil "Message id must be a non-empty string, got ~S." id)))
    (unless (%message-route-id-p sender)
      (%message-invalid
       (format nil "Message sender must be a non-NIL symbol or non-empty string, got ~S."
               sender)))
    (unless (%message-route-id-p recipient)
      (%message-invalid
       (format nil "Message recipient must be a non-NIL symbol or non-empty string, got ~S."
               recipient)))
    (unless (and kind (symbolp kind))
      (%message-invalid (format nil "Message kind must be a non-NIL symbol, got ~S." kind)))
    (unless (or (null correlation-id) (%orchestration-non-empty-string-p correlation-id))
      (%message-invalid
       (format nil "Message correlation id must be NIL or a non-empty string, got ~S."
               correlation-id)))
    (unless (or (null timestamp) (realp timestamp))
      (%message-invalid
       (format nil "Message timestamp must be NIL or a real, got ~S." timestamp)))
    (unless (or (null sequence) (and (integerp sequence) (>= sequence 0)))
      (%message-invalid
       (format nil "Message sequence must be NIL or a non-negative integer, got ~S."
               sequence)))
    (unless (%safe-data-p (%orchestration-message-payload message))
      (%message-invalid "Message payload must contain only safe Lisp data."))
    (setf (slot-value message 'payload)
          (%copy-data (%orchestration-message-payload message))
          (slot-value message 'metadata)
          (%validate-metadata (%orchestration-message-metadata message)
                              (lambda (reason)
                                (error 'invalid-orchestration-message :reason reason))))))

(defun make-orchestration-message (&key id sender recipient kind payload
                                        correlation-id timestamp sequence metadata)
  "Create a validated orchestration message."
  (make-instance '<orchestration-message>
                 :id (or id (format nil "message-~A" (gensym "MSG-")))
                 :sender sender
                 :recipient recipient
                 :kind (if (and kind (symbolp kind))
                           (intern (string-upcase (symbol-name kind)) :keyword)
                           kind)
                 :payload payload
                 :correlation-id correlation-id
                 :timestamp timestamp
                 :sequence sequence
                 :metadata metadata))

(defun orchestration-message-payload (message)
  "Return a fresh copy of MESSAGE's payload."
  (check-type message <orchestration-message>)
  (%copy-data (%orchestration-message-payload message)))

(defun orchestration-message-metadata (message)
  "Return a fresh copy of MESSAGE's metadata plist."
  (check-type message <orchestration-message>)
  (copy-list (%orchestration-message-metadata message)))

;;; Router

(defclass <message-subscription> ()
  ((id :initarg :id :reader message-subscription-id)
   (pattern :initarg :pattern :reader message-subscription-pattern)
   (handler :initarg :handler :reader message-subscription-handler))
  (:documentation "Subscription binding a message pattern to a handler function."))

(defclass <message-router> ()
  ((subscriptions :initform '() :accessor %message-router-subscriptions)
   (history :initform '() :accessor %message-router-history)
   (history-limit :initarg :history-limit :initform 100
                  :reader %message-router-history-limit)
   (sequence :initform 0 :accessor %message-router-sequence)
   (lock :initform (make-lock :name "message-router")
         :reader %message-router-lock))
  (:documentation "Thread-safe publish/subscribe router for orchestration messages."))

(defun make-message-router (&key (history-limit 100))
  "Create a <MESSAGE-ROUTER> retaining at most HISTORY-LIMIT messages."
  (unless (and (integerp history-limit) (>= history-limit 0))
    (%message-invalid
     (format nil "Message router history limit must be a non-negative integer, got ~S."
             history-limit)))
  (make-instance '<message-router> :history-limit history-limit))

(defun %message-subscription-by-id (router id)
  (find id (%message-router-subscriptions router)
        :key #'message-subscription-id :test #'equal))

(defun message-router-subscribe (router pattern handler &key id)
  "Subscribe HANDLER to PATTERN and return its <MESSAGE-SUBSCRIPTION>.

PATTERN is :ALL, a recipient/sender/kind identifier, a list of patterns, or
(:RECIPIENT X)/(:SENDER X)/(:KIND X)."
  (check-type router <message-router>)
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
      (let ((subscription (make-instance '<message-subscription>
                                         :id subscription-id
                                         :pattern pattern
                                         :handler callable)))
        (with-lock ((%message-router-lock router))
          (setf (%message-router-subscriptions router)
                (append (%message-router-subscriptions router) (list subscription))))
        subscription))))

(defun message-router-unsubscribe (router subscription-or-id)
  "Remove SUBSCRIPTION-OR-ID from ROUTER and return the removed subscription."
  (check-type router <message-router>)
  (with-lock ((%message-router-lock router))
    (let* ((id (if (typep subscription-or-id '<message-subscription>)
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
  (check-type router <message-router>)
  (with-lock ((%message-router-lock router))
    (copy-list (%message-router-subscriptions router))))

(defun message-router-history (router)
  "Return ROUTER's retained messages in chronological order."
  (check-type router <message-router>)
  (with-lock ((%message-router-lock router))
    (copy-list (%message-router-history router))))

(defun %message-pattern-matches-p (pattern message)
  (cond
    ((eq pattern :all) t)
    ((typep pattern '<message-subscription>) nil)
    ((and (consp pattern) (member (car pattern) '(:recipient :sender :kind) :test #'eq))
     (let* ((selector (case (car pattern) (:recipient #'orchestration-message-recipient)
                        (:sender #'orchestration-message-sender)
                        (:kind #'orchestration-message-kind)))
            (expected (second pattern))
            (actual (funcall selector message)))
       (if (and (stringp expected) (stringp actual))
           (string-equal expected actual)
           (equal expected actual))))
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
  (check-type router <message-router>)
  (check-type message <orchestration-message>)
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
