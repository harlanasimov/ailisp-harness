(in-package #:ailh-execution-core)

;;; Execution session lifecycle and state machine

(defparameter +execution-session-states+
  '(:created :validating :authorized :queued :starting :running
    :waiting :finalizing :completed :failed :cancelled :timed-out
    :rejected :indeterminate)
  "All RFC-0012 execution session states.")

(defparameter +execution-terminal-states+
  '(:completed :failed :cancelled :timed-out :rejected :indeterminate)
  "Terminal RFC-0012 execution session states.")

(defparameter +execution-state-transitions+
  '((:created . (:validating :rejected))
    (:validating . (:authorized :rejected :failed))
    (:authorized . (:queued :rejected :failed))
    (:queued . (:starting :cancelled :rejected :failed))
    (:starting . (:running :failed :cancelled :timed-out))
    (:running . (:waiting :finalizing :failed :cancelled :timed-out
                 :indeterminate))
    (:waiting . (:running :finalizing :failed :cancelled :timed-out
                 :indeterminate))
    (:finalizing . (:completed :failed :cancelled :timed-out
                    :indeterminate)))
  "Legal execution session state transitions.")

(defun execution-state-transition-allowed-p (from to)
  "Return true when a session may transition from FROM to TO."
  (unless (member from +execution-session-states+ :test #'eq)
    (error 'invalid-execution-state-transition
           :current-state from
           :new-state to
           :reason (format nil "Unknown current execution state ~S." from)))
  (unless (member to +execution-session-states+ :test #'eq)
    (error 'invalid-execution-state-transition
           :current-state from
           :new-state to
           :reason (format nil "Unknown target execution state ~S." to)))
  (not (null (member to (cdr (assoc from +execution-state-transitions+))
                     :test #'eq))))

(defclass execution-session ()
  ((id :initarg :id
       :reader execution-session-id)
   (backend-id :initarg :backend-id
               :initform nil
               :accessor execution-session-backend-id)
   (request-id :initarg :request-id
               :initform nil
               :reader execution-session-request-id)
   (state :initarg :state
          :initform :created
          :accessor execution-session-state)
   (isolation-session-id :initarg :isolation-session-id
                         :initform nil
                         :accessor execution-session-isolation-session-id)
   (process-reference :initarg :process-reference
                      :initform nil
                      :accessor execution-session-process-reference)
   (started-at :initarg :started-at
               :initform nil
               :accessor execution-session-started-at)
   (ended-at :initarg :ended-at
             :initform nil
             :accessor execution-session-ended-at)
   (resource-usage :initarg :resource-usage
                   :initform nil
                   :accessor execution-session-resource-usage)
   (profile-id :initarg :profile-id
               :initform nil
               :accessor execution-session-profile-id)
   (profile-version :initarg :profile-version
                    :initform nil
                    :accessor execution-session-profile-version)
   (isolation-session :initarg :isolation-session
                      :initform nil
                      :accessor execution-session-isolation-session-internal)
   (metadata :initarg :metadata
             :initform nil
             :reader execution-session-metadata)
   (transition-history :initform nil
                       :accessor %execution-session-transition-history))
  (:documentation "Per-execution session tracking lifecycle state, isolation session, output/process references, and resource usage.

All state changes must pass through TRANSITION-EXECUTION-STATE; illegal moves
signal INVALID-EXECUTION-STATE-TRANSITION. INDETERMINATE is terminal and is
never automatically mapped to FAILED for retry."))

(defmethod initialize-instance :after ((session execution-session) &key)
  (unless (%valid-id-p (execution-session-id session))
    (%execution-invalid-backend
     "Execution session id must be a keyword, symbol, or non-empty string."))
  (let ((backend-id (execution-session-backend-id session))
        (request-id (execution-session-request-id session)))
    (unless (or (null backend-id) (%valid-id-p backend-id))
      (%execution-invalid-backend
       "Execution session backend-id must be NIL or a valid identifier."))
    (unless (or (null request-id) (%valid-id-p request-id))
      (%execution-invalid-backend
       "Execution session request-id must be NIL or a valid identifier.")))
  (unless (member (execution-session-state session)
                  +execution-session-states+ :test #'eq)
    (error 'invalid-execution-state-transition
           :session-id (execution-session-id session)
           :current-state nil
           :new-state (execution-session-state session)
           :reason "Initial execution session state is invalid."))
  (unless (or (null (execution-session-resource-usage session))
              (%proper-plist-p (execution-session-resource-usage session)))
    (%execution-invalid-backend
     "Execution session resource-usage must be NIL or a property list."))
  (unless (or (null (execution-session-metadata session))
              (%proper-plist-p (execution-session-metadata session)))
    (%execution-invalid-backend
     "Execution session metadata must be NIL or a property list."))
  (setf (%execution-session-transition-history session)
        (list (list :from nil
                    :to (execution-session-state session)
                    :reason "initial"
                    :at (platform-monotonic-seconds))))
  session)

(defun make-execution-session (&key id backend-id request-id (state :created)
                                    isolation-session-id isolation-session
                                    process-reference started-at ended-at
                                    resource-usage profile-id profile-version
                                    metadata)
  "Create a validated EXECUTION-SESSION."
  (make-instance 'execution-session
                 :id (or id request-id (gensym "EXECUTION-SESSION-"))
                 :backend-id backend-id
                 :request-id request-id
                 :state state
                 :isolation-session-id isolation-session-id
                 :isolation-session isolation-session
                 :process-reference process-reference
                 :started-at started-at
                 :ended-at ended-at
                 :resource-usage resource-usage
                 :profile-id profile-id
                 :profile-version profile-version
                 :metadata metadata))

(defun execution-session-terminal-p (session)
  "Return true when SESSION is in a terminal state."
  (check-type session execution-session)
  (not (null (member (execution-session-state session)
                     +execution-terminal-states+ :test #'eq))))

(defgeneric transition-execution-state (session new-state &key reason)
  (:documentation "Transition SESSION to NEW-STATE, signaling INVALID-EXECUTION-STATE-TRANSITION when illegal.

Returns SESSION. Records transition history and started/ended timestamps."))

(defmethod transition-execution-state ((session execution-session) new-state
                                       &key reason)
  (let* ((current (execution-session-state session))
         (now (platform-monotonic-seconds)))
    (unless (execution-state-transition-allowed-p current new-state)
      (error 'invalid-execution-state-transition
             :session-id (execution-session-id session)
             :current-state current
             :new-state new-state
             :reason (or reason
                         (format nil "Illegal execution transition from ~S to ~S."
                                 current new-state))))
    (setf (execution-session-state session) new-state)
    (when (and (eq new-state :running)
               (null (execution-session-started-at session)))
      (setf (execution-session-started-at session) now))
    (when (member new-state +execution-terminal-states+ :test #'eq)
      (setf (execution-session-ended-at session) now))
    (setf (%execution-session-transition-history session)
          (append (%execution-session-transition-history session)
                  (list (list :from current
                              :to new-state
                              :reason reason
                              :at now))))
    session))

(defun execution-session-data (session)
  "Return a safe plist representation of SESSION."
  (check-type session execution-session)
  (list :id (execution-session-id session)
        :backend-id (execution-session-backend-id session)
        :request-id (execution-session-request-id session)
        :state (execution-session-state session)
        :isolation-session-id (execution-session-isolation-session-id session)
        :process-reference (execution-session-process-reference session)
        :started-at (execution-session-started-at session)
        :ended-at (execution-session-ended-at session)
        :resource-usage (copy-tree (execution-session-resource-usage session))
        :profile-id (execution-session-profile-id session)
        :profile-version (execution-session-profile-version session)
        :metadata (copy-tree (execution-session-metadata session))
        :transitions (copy-tree (%execution-session-transition-history session))))
