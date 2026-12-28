(in-package #:ailh-agent-runtime)

;;; Agent inbox controls

(defclass agent-inbox-queue ()
  ((steer :initform '()
          :accessor %inbox-steer)
   (followup :initform '()
             :accessor %inbox-followup)
   (lock :initform (make-lock :name "agent-inbox")
         :reader %inbox-lock))
  (:documentation "Queue of steer and followup user messages for an agent run.

Message lists are stored oldest-first. INJECT messages are logged immediately
by AGENT-INJECT-MESSAGE instead of waiting in the inbox. Queue operations are
serialized through the platform lock."))

(defmacro %with-inbox-lock ((inbox) &body body)
  `(with-lock ((%inbox-lock ,inbox))
     ,@body))

(defun make-agent-inbox ()
  "Create an empty AGENT-INBOX-QUEUE."
  (make-instance 'agent-inbox-queue))

(defun %inbox-queue-slot (delivery)
  (ecase delivery
    (:steer 'steer)
    (:followup 'followup)))

(defun %inbox-queue (inbox delivery)
  (ecase (%inbox-queue-slot delivery)
    (steer (%inbox-steer inbox))
    (followup (%inbox-followup inbox))))

(defun %set-inbox-queue (inbox delivery value)
  (ecase (%inbox-queue-slot delivery)
    (steer (setf (%inbox-steer inbox) value))
    (followup (setf (%inbox-followup inbox) value))))

(defun agent-inbox-enqueue (inbox delivery message)
  "Queue MESSAGE in INBOX for DELIVERY (:STEER or :FOLLOWUP) and return MESSAGE."
  (check-type inbox agent-inbox-queue)
  (check-type message message)
  (unless (member delivery '(:steer :followup) :test #'eq)
    (error 'invalid-agent-configuration
           :reason (format nil "Inbox delivery must be :STEER or :FOLLOWUP, got ~S."
                           delivery)))
  (%with-inbox-lock (inbox)
    (%set-inbox-queue inbox delivery
                      (append (%inbox-queue inbox delivery) (list message))))
  message)

(defun agent-inbox-drain (inbox delivery)
  "Remove and return queued messages for DELIVERY in chronological order."
  (check-type inbox agent-inbox-queue)
  (%with-inbox-lock (inbox)
    (let ((messages (%inbox-queue inbox delivery)))
      (%set-inbox-queue inbox delivery '())
      messages)))

(defun agent-inbox-pending-messages (inbox delivery)
  "Return a fresh chronological list of queued messages for DELIVERY."
  (check-type inbox agent-inbox-queue)
  (%with-inbox-lock (inbox)
    (copy-list (%inbox-queue inbox delivery))))

(defun agent-inbox-pending-count (inbox delivery)
  "Return the number of queued messages for DELIVERY."
  (check-type inbox agent-inbox-queue)
  (%with-inbox-lock (inbox)
    (length (%inbox-queue inbox delivery))))


(defmethod tool-cancellation-requested-p ((token cancellation-token))
  (cancellation-token-cancelled-p token))

(defmethod llm-cancellation-requested-p ((token cancellation-token))
  (cancellation-token-cancelled-p token))

(defmethod transport-cancellation-requested-p ((token cancellation-token))
  (cancellation-token-cancelled-p token))
