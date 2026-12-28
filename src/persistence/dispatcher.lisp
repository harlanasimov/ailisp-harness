(in-package #:ailh-persistence)

;;; Durable outbox dispatcher (at-least-once publish with idempotency and reconciliation)

(defparameter +outbox-publish-idempotency-scope+ :outbox-publish
  "Idempotency scope used for durable outbox publishing.")

(defclass outbox-dispatcher ()
  ((outbox :initarg :outbox :reader outbox-dispatcher-outbox)
   (event-store :initarg :event-store :reader outbox-dispatcher-event-store)
   (handler :initarg :handler :reader outbox-dispatcher-handler)
   (inbox :initarg :inbox :initform nil :reader outbox-dispatcher-inbox)
   (idempotency-store :initarg :idempotency-store :initform nil
                      :reader outbox-dispatcher-idempotency-store)
   (reconciliation-service :initarg :reconciliation-service :initform nil
                           :reader outbox-dispatcher-reconciliation-service)
   (worker-id :initarg :worker-id :initform "outbox-dispatcher"
              :reader outbox-dispatcher-worker-id)
   (consumer :initarg :consumer :initform nil :reader outbox-dispatcher-consumer)
   (destination :initarg :destination :initform nil
                :reader outbox-dispatcher-destination)
   (max-attempts :initarg :max-attempts :initform 5
                 :reader outbox-dispatcher-max-attempts)
   (backoff-seconds :initarg :backoff-seconds :initform 0
                    :reader outbox-dispatcher-backoff-seconds)
   (lease-seconds :initarg :lease-seconds :initform 30
                  :reader outbox-dispatcher-lease-seconds))
  (:documentation "Durable outbox dispatcher that claims pending outbox records,
loads their persisted events, invokes a delivery handler, and records
idempotent publication or uncertain-outcome reconciliation state."))

(defun %valid-outbox-destination-p (destination)
  (or (%non-empty-string-p destination)
      (and (symbolp destination) destination)))

(defun %outbox-publish-key (record)
  (format nil "~S::~S"
          (outbox-record-destination record)
          (outbox-record-event-id record)))

(defun %outbox-publish-hash (record)
  (persistence-digest
   (list :outbox-publish
         (outbox-record-destination record)
         (outbox-record-event-id record))))

(defun make-outbox-dispatcher (&key outbox event-store handler inbox
                                    idempotency-store reconciliation-service
                                    (worker-id "outbox-dispatcher")
                                    consumer destination (max-attempts 5)
                                    (backoff-seconds 0) (lease-seconds 30))
  "Create an OUTBOX-DISPATCHER over OUTBOX, EVENT-STORE, and HANDLER.

HANDLER is called as (HANDLER PERSISTENT-EVENT OUTBOX-RECORD). A normal return
marks the delivery published; signaling OUTBOX-DELIVERY-UNCERTAIN records
reconciliation-required evidence and marks the idempotency outcome unknown.
DESTINATION optionally restricts the dispatcher to one outbox destination."
  (unless (typep outbox 'outbox-store)
    (%invalid-config "Outbox dispatcher requires an OUTBOX-STORE."))
  (unless (typep event-store 'event-store)
    (%invalid-config "Outbox dispatcher requires an EVENT-STORE."))
  (unless (functionp handler)
    (%invalid-config "Outbox dispatcher requires a delivery handler function."))
  (unless (or (null inbox) (typep inbox 'inbox-store))
    (%invalid-config "Outbox dispatcher inbox must be NIL or an INBOX-STORE."))
  (unless (or (null idempotency-store) (typep idempotency-store 'idempotency-store))
    (%invalid-config "Outbox dispatcher idempotency-store must be NIL or an IDEMPOTENCY-STORE."))
  (unless (or (null reconciliation-service)
              (typep reconciliation-service 'reconciliation-service))
    (%invalid-config "Outbox dispatcher reconciliation-service must be NIL or a RECONCILIATION-SERVICE."))
  (unless (%valid-id-p worker-id)
    (%invalid-config "Outbox dispatcher worker-id must be a valid id."))
  (unless (or (null destination) (%valid-outbox-destination-p destination))
    (%invalid-config "Outbox dispatcher destination must be NIL or a non-empty string/symbol."))
  (unless (or (null max-attempts)
              (and (integerp max-attempts) (plusp max-attempts)))
    (%invalid-config "Outbox dispatcher max-attempts must be NIL or a positive integer."))
  (unless (and (realp backoff-seconds) (not (minusp backoff-seconds)))
    (%invalid-config "Outbox dispatcher backoff-seconds must be a non-negative real."))
  (unless (and (realp lease-seconds) (plusp lease-seconds))
    (%invalid-config "Outbox dispatcher lease-seconds must be a positive real."))
  (let ((resolved-consumer
          (when inbox
            (or consumer
                (format nil "outbox-consumer:~A" (or destination "all"))))))
    (when inbox
      (unless (%valid-id-p resolved-consumer)
        (%invalid-config "Outbox dispatcher consumer must be a valid id when inbox is supplied.")))
    (make-instance 'outbox-dispatcher
                   :outbox outbox
                   :event-store event-store
                   :handler handler
                   :inbox inbox
                   :idempotency-store idempotency-store
                   :reconciliation-service reconciliation-service
                   :worker-id worker-id
                   :consumer resolved-consumer
                   :destination destination
                   :max-attempts max-attempts
                   :backoff-seconds backoff-seconds
                   :lease-seconds lease-seconds)))

(defun make-persistence-service-outbox-dispatcher (service handler &key destination
                                                                       worker-id consumer
                                                                       max-attempts
                                                                       backoff-seconds
                                                                       lease-seconds)
  "Create an OUTBOX-DISPATCHER using SERVICE's stores and HANDLER."
  (check-type service persistence-service)
  (make-outbox-dispatcher
   :outbox (persistence-service-outbox service)
   :event-store (persistence-service-event-store service)
   :inbox (persistence-service-inbox service)
   :idempotency-store (persistence-service-idempotency-store service)
   :reconciliation-service (persistence-service-reconciliation-service service)
   :handler handler
   :destination destination
   :worker-id (or worker-id "outbox-dispatcher")
   :consumer consumer
   :max-attempts max-attempts
   :backoff-seconds (or backoff-seconds 0)
   :lease-seconds (or lease-seconds 30)))

(defun make-outbox-inbox-handler (inbox consumer handler)
  "Return a dispatcher handler that processes each event once per CONSUMER.

Duplicate processed events skip HANDLER while still returning success so the
outbox record can be marked published."
  (unless (typep inbox 'inbox-store)
    (%invalid-config "Outbox inbox handler requires an INBOX-STORE."))
  (unless (%valid-id-p consumer)
    (%invalid-config "Outbox inbox handler consumer must be a valid id."))
  (unless (functionp handler)
    (%invalid-config "Outbox inbox handler requires a handler function."))
  (lambda (event record)
    (inbox-process-once inbox consumer (persistent-event-id event)
                        (lambda (inbox-record)
                          (declare (ignore inbox-record))
                          (funcall handler event record)))))

(defun %invoke-outbox-handler (dispatcher event record)
  (let ((handler (outbox-dispatcher-handler dispatcher))
        (inbox (outbox-dispatcher-inbox dispatcher)))
    (if inbox
        (inbox-process-once inbox (outbox-dispatcher-consumer dispatcher)
                            (persistent-event-id event)
                            (lambda (inbox-record)
                              (declare (ignore inbox-record))
                              (funcall handler event record)))
        (funcall handler event record))))

(defun %outbox-delivery-result (record &key duplicate-p uncertain-p error)
  (let ((status (outbox-record-status record)))
    (list :record-id (outbox-record-id record)
          :event-id (outbox-record-event-id record)
          :destination (outbox-record-destination record)
          :status (cond
                    ((eq status :published) :published)
                    ((eq status :dead-letter) :dead-letter)
                    ((eq status :pending) :retry)
                    (t status))
          :attempts (outbox-record-attempts record)
          :duplicate-p (and duplicate-p t)
          :uncertain-p (and uncertain-p t)
          :error (or error (outbox-record-last-error record)))))

(defun %record-outbox-reconciliation (dispatcher record now error)
  (let ((service (outbox-dispatcher-reconciliation-service dispatcher)))
    (when service
      (let ((key (%outbox-publish-key record)))
        (record-reconciliation-required
         service key
         (list :kind :outbox-delivery
               :outbox-record-id (outbox-record-id record)
               :event-id (outbox-record-event-id record)
               :destination (outbox-record-destination record)
               :attempts (outbox-record-attempts record)
               :observed-at now
               :error (or error "Outbox delivery outcome is unknown.")))))))

(defun %fail-outbox-delivery (dispatcher record now error uncertain-p)
  (when uncertain-p
    (%record-outbox-reconciliation dispatcher record now error))
  (let* ((error-text (if (stringp error) error (princ-to-string error)))
         (updated (mark-outbox-failed
                   (outbox-dispatcher-outbox dispatcher)
                   (outbox-record-id record)
                   :error error-text
                   :now now
                   :max-attempts (outbox-dispatcher-max-attempts dispatcher)
                   :backoff (outbox-dispatcher-backoff-seconds dispatcher))))
    (%outbox-delivery-result updated :uncertain-p uncertain-p :error error-text)))

(defun %publish-outbox-success (dispatcher record now &key duplicate-p result)
  (declare (ignore result))
  (let ((updated (mark-outbox-published
                  (outbox-dispatcher-outbox dispatcher)
                  (outbox-record-id record)
                  :now now)))
    (%outbox-delivery-result updated :duplicate-p duplicate-p)))

(defun %deliver-outbox-record (dispatcher record now)
  (let* ((event (get-event (outbox-dispatcher-event-store dispatcher)
                           (outbox-record-event-id record)))
         (idempotency (outbox-dispatcher-idempotency-store dispatcher)))
    (cond
      ((null event)
       (%fail-outbox-delivery
        dispatcher record now
        (format nil "Outbox event ~S is missing from the event store."
                (outbox-record-event-id record))
        nil))
      (t
       (let* ((key (%outbox-publish-key record))
              (hash (%outbox-publish-hash record))
              (existing (when idempotency
                          (idempotency-lookup idempotency
                                              +outbox-publish-idempotency-scope+
                                              key))))
         (cond
           ((and existing (eq (idempotency-record-status existing) :completed))
            (%publish-outbox-success dispatcher record now :duplicate-p t))
           ((and existing
                 (member (idempotency-record-status existing) '(:running :unknown)
                         :test #'eq))
            (%fail-outbox-delivery
             dispatcher record now
             (format nil "Prior outbox publish outcome for ~A is unknown and requires reconciliation."
                     key)
             t))
           (t
            (let ((published-p nil)
                  (uncertain-p nil)
                  (condition-signaled nil))
              (handler-case
                  (progn
                    (if idempotency
                        (multiple-value-bind (result idempotency-record)
                            (call-with-idempotency
                             idempotency
                             +outbox-publish-idempotency-scope+
                             key hash
                             (lambda (idempotency-record)
                               (declare (ignore idempotency-record))
                               (%invoke-outbox-handler dispatcher event record))
                             :now now)
                          (declare (ignore result))
                          (if (member (idempotency-record-status idempotency-record)
                                      '(:running :unknown)
                                      :test #'eq)
                              (setf uncertain-p t
                                    condition-signaled
                                    "Concurrent outbox publish left an unknown outcome.")
                              (setf published-p t)))
                        (progn
                          (%invoke-outbox-handler dispatcher event record)
                          (setf published-p t))))
                (outbox-delivery-uncertain (condition)
                  (setf uncertain-p t condition-signaled condition)
                  (when idempotency
                    (handler-case
                        (idempotency-fail idempotency
                                          +outbox-publish-idempotency-scope+
                                          key
                                          :reason condition
                                          :status :unknown
                                          :now now)
                      (error () nil))))
                (error (condition)
                  (setf condition-signaled condition)))
              (cond
                (published-p
                 (%publish-outbox-success dispatcher record now))
                (uncertain-p
                 (%fail-outbox-delivery dispatcher record now condition-signaled t))
                (t
                 (%fail-outbox-delivery dispatcher record now condition-signaled nil)))))))))))

(defun dispatch-outbox (dispatcher &key limit now)
  "Claim and deliver due outbox records through DISPATCHER.

Returns a list of delivery result property lists in claim order. Normal handler
failures are retried with configured backoff/dead-letter policy; uncertain
outcomes are marked reconciliation-required and are not blindly republished."
  (check-type dispatcher outbox-dispatcher)
  (let* ((effective-now (or now (persistence-now)))
         (records (claim-outbox
                   (outbox-dispatcher-outbox dispatcher)
                   (outbox-dispatcher-worker-id dispatcher)
                   :limit limit
                   :now effective-now
                   :lease-seconds (outbox-dispatcher-lease-seconds dispatcher)
                   :destination (outbox-dispatcher-destination dispatcher))))
    (loop for record in records
          collect (%deliver-outbox-record dispatcher record effective-now))))
