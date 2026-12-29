(in-package #:ailh-workflow)

;;; RFC-0021 persistent timers, external signals, and wait services

(defparameter +timer-statuses+ '(:pending :fired :cancelled :expired)
  "RFC-0021 timer statuses.")

(defparameter +signal-statuses+ '(:received :processed :duplicate :rejected)
  "RFC-0021 signal processing statuses.")

(defclass workflow-timer ()
  ((id :initarg :id :reader timer-id)
   (workflow-id :initarg :workflow-id :reader timer-workflow-id)
   (step-id :initarg :step-id :reader timer-step-id)
   (due-at :initarg :due-at :reader timer-due-at)
   (status :initarg :status :initform :pending :accessor timer-status)
   (idempotency-key :initarg :idempotency-key :initform nil
                    :reader timer-idempotency-key)
   (created-at :initarg :created-at :initform nil :reader timer-created-at)
   (fired-at :initarg :fired-at :initform nil :accessor timer-fired-at))
  (:documentation "RFC-0021 persistent workflow timer."))

(defun make-workflow-timer (&key id workflow-id step-id due-at
                                 (status :pending) idempotency-key created-at
                                 fired-at)
  "Create and validate a WORKFLOW-TIMER."
  (unless (or (and id (symbolp id))
              (%orchestration-non-empty-string-p id))
    (%approval-invalid
     (format nil "Timer id must be a symbol or non-empty string, got ~S." id)))
  (unless workflow-id
    (%approval-invalid "Timer requires a workflow id."))
  (unless (and (realp due-at) (>= due-at 0))
    (%approval-invalid
     (format nil "Timer due-at must be a non-negative real, got ~S." due-at)))
  (unless (member status +timer-statuses+ :test #'eq)
    (%approval-invalid (format nil "Unknown timer status ~S." status)))
  (make-instance 'workflow-timer
                 :id (if (stringp id) (copy-seq id) id)
                 :workflow-id workflow-id
                 :step-id step-id
                 :due-at due-at
                 :status status
                 :idempotency-key (or idempotency-key
                                      (workflow-idempotency-key workflow-id
                                                                (or step-id id)
                                                                :timer))
                 :created-at (or created-at (platform-monotonic-seconds))
                 :fired-at fired-at))

(defclass workflow-signal ()
  ((id :initarg :id :reader signal-id)
   (workflow-id :initarg :workflow-id :reader signal-workflow-id)
   (signal-name :initarg :signal-name :reader signal-name)
   (payload :initarg :payload :initform nil :reader signal-payload)
   (source :initarg :source :initform nil :reader signal-source)
   (received-at :initarg :received-at :reader signal-received-at)
   (idempotency-key :initarg :idempotency-key :initform nil
                    :reader signal-idempotency-key)
   (status :initarg :status :initform :received :accessor signal-status))
  (:documentation "RFC-0021 external workflow signal with source and idempotency metadata."))

(defun make-workflow-signal (&key id workflow-id signal-name payload source
                                  received-at idempotency-key
                                  (status :received))
  "Create and validate a WORKFLOW-SIGNAL."
  (unless (or (and id (symbolp id))
              (%orchestration-non-empty-string-p id))
    (%approval-invalid
     (format nil "Signal id must be a symbol or non-empty string, got ~S." id)))
  (unless workflow-id
    (error 'workflow-signal-invalid
           :reason "Signal requires a workflow id."))
  (unless (and signal-name (symbolp signal-name))
    (error 'workflow-signal-invalid
           :workflow-id workflow-id
           :reason (format nil "Signal name must be a non-NIL symbol, got ~S." signal-name)))
  (unless (%safe-data-p payload)
    (error 'workflow-signal-invalid
           :workflow-id workflow-id
           :signal-id signal-name
           :reason "Signal payload must contain only safe Lisp data."))
  (unless (member status +signal-statuses+ :test #'eq)
    (error 'workflow-signal-invalid
           :workflow-id workflow-id
           :signal-id signal-name
           :reason (format nil "Unknown signal status ~S." status)))
  (make-instance 'workflow-signal
                 :id (if (stringp id) (copy-seq id) id)
                 :workflow-id workflow-id
                 :signal-name signal-name
                 :payload (%copy-data payload)
                 :source source
                 :received-at (or received-at (platform-monotonic-seconds))
                 :idempotency-key (or idempotency-key
                                      (workflow-idempotency-key workflow-id
                                                                signal-name
                                                                (or id
                                                                    signal-name)))
                 :status status))

(defclass workflow-timer-service ()
  ((timers :initform (make-hash-table :test #'equal)
           :reader %timer-service-timers)
   (order :initform nil :accessor %timer-service-order)
   (lock :initform (make-lock :name "workflow-timer-service")
         :reader %timer-service-lock)
   (event-log :initarg :event-log :initform nil
              :reader timer-service-event-log)
   (counter :initform 0 :accessor %timer-service-counter))
  (:documentation "In-memory/persisted workflow timer service interface."))

(defun make-workflow-timer-service (&key event-log)
  "Create a WORKFLOW-TIMER-SERVICE."
  (make-instance 'workflow-timer-service :event-log event-log))

(defun %timer-service-append (service action data)
  (when (timer-service-event-log service)
    (%append-extension (timer-service-event-log service)
                       :workflow
                       (append (list :action action
                                     :timestamp (platform-monotonic-seconds))
                               data)
                       :source "workflow-timer-service"
                       :flush t)))

(defun schedule-workflow-timer (service &key id workflow-id step-id due-at
                                               idempotency-key)
  "Schedule a persistent timer in SERVICE."
  (check-type service workflow-timer-service)
  (with-lock ((%timer-service-lock service))
    (let* ((timer-id (or id
                         (progn
                           (incf (%timer-service-counter service))
                           (format nil "timer-~A-~D"
                                   (workflow-instance-key-string workflow-id)
                                   (%timer-service-counter service)))))
           (timer (make-workflow-timer
                   :id timer-id
                   :workflow-id workflow-id
                   :step-id step-id
                   :due-at due-at
                   :idempotency-key idempotency-key)))
      (setf (gethash timer-id (%timer-service-timers service)) timer)
      (unless (member timer-id (%timer-service-order service) :test #'equal)
        (setf (%timer-service-order service)
              (append (%timer-service-order service) (list timer-id))))
      (%timer-service-append service :workflow/timer-scheduled
                             (list :workflow-id workflow-id
                                   :step-id step-id
                                   :timer-id timer-id
                                   :due-at due-at))
      timer)))

(defun workflow-timer-find (service timer-id)
  "Return the timer TIMER-ID from SERVICE, or NIL."
  (check-type service workflow-timer-service)
  (with-lock ((%timer-service-lock service))
    (gethash timer-id (%timer-service-timers service))))

(defun workflow-timers (service &key workflow-id status)
  "Return timers from SERVICE filtered by WORKFLOW-ID and STATUS."
  (check-type service workflow-timer-service)
  (with-lock ((%timer-service-lock service))
    (loop for id in (%timer-service-order service)
          for timer = (gethash id (%timer-service-timers service))
          when (and timer
                    (or (null workflow-id)
                        (equal workflow-id (timer-workflow-id timer)))
                    (or (null status) (eq status (timer-status timer))))
            collect timer)))

(defun fire-due-workflow-timers (service now &key workflow-id)
  "Mark all pending timers due at NOW as fired and return them."
  (check-type service workflow-timer-service)
  (let ((fired '()))
    (with-lock ((%timer-service-lock service))
      (dolist (timer-id (%timer-service-order service))
        (let ((timer (gethash timer-id (%timer-service-timers service))))
          (when (and timer
                     (eq (timer-status timer) :pending)
                     (or (null workflow-id)
                         (equal workflow-id (timer-workflow-id timer)))
                     (<= (timer-due-at timer) now))
            (setf (timer-status timer) :fired
                  (timer-fired-at timer) now)
            (push timer fired)))))
    (setf fired (nreverse fired))
    (dolist (timer fired)
      (%timer-service-append service :workflow/timer-fired
                             (list :workflow-id (timer-workflow-id timer)
                                   :step-id (timer-step-id timer)
                                   :timer-id (timer-id timer)
                                   :due-at (timer-due-at timer))))
    fired))

(defun cancel-workflow-timer (service timer-id &key reason)
  "Cancel pending timer TIMER-ID."
  (check-type service workflow-timer-service)
  (let ((timer (workflow-timer-find service timer-id)))
    (unless timer
      (%approval-invalid (format nil "Unknown workflow timer ~S." timer-id)))
    (unless (eq (timer-status timer) :pending)
      (error 'workflow-state-conflict
             :workflow-id (timer-workflow-id timer)
             :from (timer-status timer) :to :cancelled
             :reason (or reason "Only pending timers may be cancelled.")))
    (setf (timer-status timer) :cancelled)
    (%timer-service-append service :workflow/timer-cancelled
                           (list :workflow-id (timer-workflow-id timer)
                                 :timer-id (timer-id timer)
                                 :reason reason))
    timer))

(defclass workflow-signal-service ()
  ((signals :initform (make-hash-table :test #'equal)
            :reader %signal-service-signals)
   (order :initform nil :accessor %signal-service-order)
   (idempotency :initform (make-hash-table :test #'equal)
                 :reader %signal-service-idempotency)
   (lock :initform (make-lock :name "workflow-signal-service")
         :reader %signal-service-lock)
   (event-log :initarg :event-log :initform nil
              :reader signal-service-event-log)
   (counter :initform 0 :accessor %signal-service-counter))
  (:documentation "Workflow signal service validating source, ownership, payload, idempotency, and duplicates."))

(defun make-workflow-signal-service (&key event-log)
  "Create a WORKFLOW-SIGNAL-SERVICE."
  (make-instance 'workflow-signal-service :event-log event-log))

(defun %signal-service-append (service action data)
  (when (signal-service-event-log service)
    (%append-extension (signal-service-event-log service)
                       :workflow
                       (append (list :action action
                                     :timestamp (platform-monotonic-seconds))
                               data)
                       :source "workflow-signal-service"
                       :flush t)))

(defun deliver-workflow-signal (service &key id workflow-id signal-name payload
                                              source received-at idempotency-key)
  "Deliver a signal into SERVICE, deduplicating by workflow/name/idempotency key."
  (check-type service workflow-signal-service)
  (with-lock ((%signal-service-lock service))
    (let* ((effective-key (or idempotency-key
                              (workflow-idempotency-key workflow-id signal-name id)))
           (dedupe-key (list workflow-id signal-name effective-key))
           (existing (gethash dedupe-key (%signal-service-idempotency service))))
      (if existing
          (make-workflow-signal
           :id (signal-id existing)
           :workflow-id (signal-workflow-id existing)
           :signal-name (signal-name existing)
           :payload (signal-payload existing)
           :source (signal-source existing)
           :received-at (signal-received-at existing)
           :idempotency-key (signal-idempotency-key existing)
           :status :duplicate)
          (let* ((signal-id (or id
                                (progn
                                  (incf (%signal-service-counter service))
                                  (format nil "signal-~A-~D"
                                          (workflow-instance-key-string signal-name)
                                          (%signal-service-counter service)))))
                 (signal (make-workflow-signal
                          :id signal-id
                          :workflow-id workflow-id
                          :signal-name signal-name
                          :payload payload
                          :source source
                          :received-at received-at
                          :idempotency-key effective-key)))
            (setf (gethash signal-id (%signal-service-signals service)) signal
                  (gethash dedupe-key (%signal-service-idempotency service)) signal)
            (unless (member signal-id (%signal-service-order service) :test #'equal)
              (setf (%signal-service-order service)
                    (append (%signal-service-order service) (list signal-id))))
            (%signal-service-append service :workflow/signal-received
                                    (list :workflow-id workflow-id
                                          :signal-id signal-name
                                          :signal-instance-id signal-id
                                          :source source
                                          :idempotency-key effective-key))
            signal)))))

(defun process-workflow-signal (service signal &key payload-validator)
  "Validate and mark SIGNAL processed, optionally checking PAYLOAD-VALIDATOR."
  (check-type service workflow-signal-service)
  (let ((entry (if (typep signal 'workflow-signal)
                   signal
                   (find signal (%signal-service-signals service)
                         :key #'signal-id))))
    (unless entry
      (error 'workflow-signal-invalid :reason "Unknown workflow signal."))
    (when payload-validator
      (unless (funcall payload-validator (signal-payload entry))
        (setf (signal-status entry) :rejected)
        (error 'workflow-signal-invalid
               :workflow-id (signal-workflow-id entry)
               :signal-id (signal-name entry)
               :reason "Signal payload failed schema validation.")))
    (unless (member (signal-status entry) '(:received :processed) :test #'eq)
      (error 'workflow-signal-invalid
             :workflow-id (signal-workflow-id entry)
             :signal-id (signal-name entry)
             :reason (format nil "Signal cannot be processed from status ~S."
                             (signal-status entry))))
    (setf (signal-status entry) :processed)
    entry))

(defun workflow-signal-find (service signal-instance-id)
  "Return signal instance SIGNAL-INSTANCE-ID from SERVICE, or NIL."
  (check-type service workflow-signal-service)
  (with-lock ((%signal-service-lock service))
    (gethash signal-instance-id (%signal-service-signals service))))

(defun workflow-signals (service &key workflow-id signal-name status)
  "Return signals stored in SERVICE filtered by workflow, name, and status."
  (check-type service workflow-signal-service)
  (with-lock ((%signal-service-lock service))
    (loop for id in (%signal-service-order service)
          for signal = (gethash id (%signal-service-signals service))
          when (and signal
                    (or (null workflow-id)
                        (equal workflow-id (signal-workflow-id signal)))
                    (or (null signal-name)
                        (eq signal-name (signal-name signal)))
                    (or (null status) (eq status (signal-status signal))))
            collect signal)))
