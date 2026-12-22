(in-package #:lisp-harness.agent)

;;; Cancellation tokens

(defclass <cancellation-token> ()
  ((cancelled-p :initform nil
                :accessor %cancellation-token-cancelled-p)
   (reason :initform nil
           :accessor %cancellation-token-reason))
  (:documentation "Cooperative cancellation flag shared with an active agent run."))

(defun make-cancellation-token ()
  "Create an uncancelled <CANCELLATION-TOKEN>."
  (make-instance '<cancellation-token>))

(defun cancellation-token-cancelled-p (token)
  "Return true when TOKEN has been cancelled."
  (check-type token <cancellation-token>)
  (%cancellation-token-cancelled-p token))

(defun cancellation-token-reason (token)
  "Return TOKEN's cancellation reason, or NIL."
  (check-type token <cancellation-token>)
  (%cancellation-token-reason token))

(defun cancel-cancellation-token (token &optional reason)
  "Cancel TOKEN with optional REASON string and return TOKEN."
  (check-type token <cancellation-token>)
  (when (and reason (not (stringp reason)))
    (error 'invalid-agent-configuration
           :reason (format nil "Cancellation reason must be a string, got ~S." reason)))
  (setf (%cancellation-token-cancelled-p token) t
        (%cancellation-token-reason token)
        (or reason (%cancellation-token-reason token) "Agent run was cancelled."))
  token)

;;; Agent inbox controls

(defclass <agent-inbox> ()
  ((steer :initform '()
          :accessor %inbox-steer)
   (followup :initform '()
             :accessor %inbox-followup)
   (mutex :initarg :mutex
          :initform nil
          :reader %inbox-mutex))
  (:documentation "Queue of steer and followup user messages for an agent run.

Message lists are stored oldest-first. INJECT messages are logged immediately
by AGENT-INJECT-MESSAGE instead of waiting in the inbox. Queue operations are
serialized when SBCL threads are available."))

#+sb-thread
(defmacro %with-inbox-lock ((inbox) &body body)
  `(let ((mutex (%inbox-mutex ,inbox)))
     (if mutex
         (sb-thread:with-mutex (mutex) ,@body)
         (progn ,@body))))

#-sb-thread
(defmacro %with-inbox-lock ((inbox) &body body)
  `(progn ,inbox ,@body))

(defun make-agent-inbox ()
  "Create an empty <AGENT-INBOX>."
  (make-instance '<agent-inbox>
                 :mutex #+sb-thread (sb-thread:make-mutex :name "agent-inbox")))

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
  (check-type inbox <agent-inbox>)
  (check-type message <message>)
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
  (check-type inbox <agent-inbox>)
  (%with-inbox-lock (inbox)
    (let ((messages (%inbox-queue inbox delivery)))
      (%set-inbox-queue inbox delivery '())
      messages)))

(defun agent-inbox-pending-messages (inbox delivery)
  "Return a fresh chronological list of queued messages for DELIVERY."
  (check-type inbox <agent-inbox>)
  (%with-inbox-lock (inbox)
    (copy-list (%inbox-queue inbox delivery))))

(defun agent-inbox-pending-count (inbox delivery)
  "Return the number of queued messages for DELIVERY."
  (check-type inbox <agent-inbox>)
  (%with-inbox-lock (inbox)
    (length (%inbox-queue inbox delivery))))


(defmethod tool-cancellation-requested-p ((token <cancellation-token>))
  (cancellation-token-cancelled-p token))

(defmethod llm-cancellation-requested-p ((token <cancellation-token>))
  (cancellation-token-cancelled-p token))

(defmethod transport-cancellation-requested-p ((token <cancellation-token>))
  (cancellation-token-cancelled-p token))
