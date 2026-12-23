(in-package #:ailh-persistence)

;;; Transactional outbox

(defparameter +outbox-statuses+ '(:pending :published :failed :dead-letter))

(defclass outbox-record ()
  ((id :initarg :id :reader outbox-record-id)
   (event-id :initarg :event-id :reader outbox-record-event-id)
   (destination :initarg :destination :reader outbox-record-destination)
   (status :initarg :status :initform :pending :accessor outbox-record-status)
   (attempts :initarg :attempts :initform 0 :accessor outbox-record-attempts)
   (next-attempt-at :initarg :next-attempt-at :initform nil
                    :accessor outbox-record-next-attempt-at)
   (locked-by :initarg :locked-by :initform nil :accessor outbox-record-locked-by)
   (locked-until :initarg :locked-until :initform nil
                 :accessor outbox-record-locked-until)
   (created-at :initarg :created-at :initform nil :reader outbox-record-created-at)
   (published-at :initarg :published-at :initform nil
                 :accessor outbox-record-published-at)
   (last-error :initarg :last-error :initform nil :accessor outbox-record-last-error))
  (:documentation "Transactional outbox record for at-least-once event delivery."))

(defmethod initialize-instance :after ((record outbox-record) &key)
  (unless (%valid-id-p (outbox-record-id record))
    (%persistent-error 'outbox-error "Outbox record id must be a valid id."))
  (unless (%valid-id-p (outbox-record-event-id record))
    (%persistent-error 'outbox-error "Outbox record event-id must be a valid id."))
  (unless (or (%non-empty-string-p (outbox-record-destination record))
              (and (symbolp (outbox-record-destination record))
                   (outbox-record-destination record)))
    (%persistent-error 'outbox-error "Outbox destination must be a non-empty string or symbol."))
  (unless (member (outbox-record-status record) +outbox-statuses+ :test #'eq)
    (%persistent-error 'outbox-error "Outbox status is invalid."))
  (unless (and (integerp (outbox-record-attempts record))
               (not (minusp (outbox-record-attempts record))))
    (%persistent-error 'outbox-error "Outbox attempts must be a non-negative integer."))
  (dolist (entry (list (cons (outbox-record-next-attempt-at record) "next-attempt-at")
                       (cons (outbox-record-locked-until record) "locked-until")
                       (cons (outbox-record-created-at record) "created-at")
                       (cons (outbox-record-published-at record) "published-at")))
    (unless (or (null (car entry)) (realp (car entry)))
      (%persistent-error 'outbox-error
                         (format nil "Outbox ~A must be NIL or a real." (cdr entry)))))
  (unless (or (null (outbox-record-last-error record))
              (stringp (outbox-record-last-error record)))
    (%persistent-error 'outbox-error "Outbox last-error must be NIL or a string.")))

(defclass outbox-store ()
  ()
  (:documentation "Outbox store protocol."))

(defgeneric enqueue-outbox (outbox event destination)
  (:documentation "Enqueue an EVENT (persistent event or id) for DESTINATION and return the record."))

(defgeneric outbox-pending (outbox &key limit now)
  (:documentation "Return due pending outbox records in deterministic order."))

(defgeneric claim-outbox (outbox worker-id &key limit now lease-seconds)
  (:documentation "Claim due outbox records for WORKER-ID under a short lease and return them."))

(defgeneric mark-outbox-published (outbox record-id &key now)
  (:documentation "Mark an outbox record published and return it."))

(defgeneric mark-outbox-failed (outbox record-id &key error now max-attempts backoff)
  (:documentation "Record a failed delivery with retry/backoff/dead-letter handling."))

(defgeneric outbox-records (outbox &key status destination)
  (:documentation "Return outbox records in deterministic order."))

(defgeneric outbox-count (outbox)
  (:documentation "Return the number of records in the outbox."))

(defclass memory-outbox-store (outbox-store)
  ((records :initform (make-hash-table :test #'equal) :reader %outbox-records)
   (order :initform '() :accessor %outbox-order)
   (unique :initform (make-hash-table :test #'equal) :reader %outbox-unique)
   (lock :initform (%thread-lock "memory-outbox-store") :reader %outbox-lock))
  (:documentation "Thread-safe in-memory transactional outbox store."))

(defun make-memory-outbox-store ()
  "Create an in-memory outbox store."
  (make-instance 'memory-outbox-store))

(defun %outbox-unique-key (event-id destination)
  (list event-id destination))

(defun %outbox-record-input-event-id (event)
  (cond
    ((typep event 'persistent-event) (persistent-event-id event))
    ((%valid-id-p event) event)
    (t (%persistent-error 'outbox-error "Outbox event must be a persistent event or valid id."))))

(defmethod enqueue-outbox ((outbox memory-outbox-store) event destination)
  (let ((event-id (%outbox-record-input-event-id event)))
    (unless (or (%non-empty-string-p destination) (and (symbolp destination) destination))
      (%persistent-error 'outbox-error "Outbox destination must be a non-empty string or symbol."))
    (with-lock ((%outbox-lock outbox))
      (let ((key (%outbox-unique-key event-id destination)))
        (if (nth-value 1 (gethash key (%outbox-unique outbox)))
            (gethash key (%outbox-unique outbox))
            (let* ((now (persistence-now))
                   (record
                     (make-instance 'outbox-record
                                    :id (format nil "outbox-~A" (gensym "O-"))
                                    :event-id event-id
                                    :destination destination
                                    :status :pending
                                    :attempts 0
                                    :next-attempt-at now
                                    :created-at now)))
              (setf (gethash (outbox-record-id record) (%outbox-records outbox)) record
                    (gethash key (%outbox-unique outbox)) record
                    (%outbox-order outbox)
                    (append (%outbox-order outbox) (list (outbox-record-id record))))
              record))))))

(defun %outbox-ordered-records (outbox)
  (loop for id in (%outbox-order outbox)
        for record = (gethash id (%outbox-records outbox))
        when record collect record))

(defmethod outbox-records ((outbox memory-outbox-store) &key status destination)
  (with-lock ((%outbox-lock outbox))
    (remove-if-not
     (lambda (record)
       (and (or (null status) (eq status (outbox-record-status record)))
            (or (null destination) (equal destination (outbox-record-destination record)))))
     (%outbox-ordered-records outbox))))

(defmethod outbox-count ((outbox memory-outbox-store))
  (with-lock ((%outbox-lock outbox))
    (hash-table-count (%outbox-records outbox))))

(defun %outbox-pending-unlocked (outbox limit now)
  (let ((records
          (remove-if-not
           (lambda (record)
             (and (eq (outbox-record-status record) :pending)
                  (or (null (outbox-record-next-attempt-at record))
                      (<= (outbox-record-next-attempt-at record) now))
                  (or (null (outbox-record-locked-by record))
                      (null (outbox-record-locked-until record))
                      (<= (outbox-record-locked-until record) now))))
           (%outbox-ordered-records outbox))))
    (if limit (subseq records 0 (min limit (length records))) records)))

(defmethod outbox-pending ((outbox memory-outbox-store) &key limit (now (persistence-now)))
  (with-lock ((%outbox-lock outbox))
    (%outbox-pending-unlocked outbox limit now)))

(defmethod claim-outbox ((outbox memory-outbox-store) worker-id
                        &key limit (now (persistence-now)) (lease-seconds 30))
  (unless (%valid-id-p worker-id)
    (%persistent-error 'outbox-error "Outbox worker id must be a valid id."))
  (unless (and (realp lease-seconds) (plusp lease-seconds))
    (%persistent-error 'outbox-error "Outbox claim lease-seconds must be positive."))
  (with-lock ((%outbox-lock outbox))
    (let ((claimed (%outbox-pending-unlocked outbox limit now)))
      (dolist (record claimed)
        (setf (outbox-record-locked-by record) worker-id
              (outbox-record-locked-until record) (+ now lease-seconds)))
      claimed)))

(defun %find-outbox-record (outbox record-id)
  (or (gethash record-id (%outbox-records outbox))
      (%persistent-error 'outbox-error
                         (format nil "Unknown outbox record ~S." record-id))))

(defmethod mark-outbox-published ((outbox memory-outbox-store) record-id
                                  &key (now (persistence-now)))
  (with-lock ((%outbox-lock outbox))
    (let ((record (%find-outbox-record outbox record-id)))
      (setf (outbox-record-status record) :published
            (outbox-record-published-at record) now
            (outbox-record-locked-by record) nil
            (outbox-record-locked-until record) nil
            (outbox-record-last-error record) nil)
      record)))

(defmethod mark-outbox-failed ((outbox memory-outbox-store) record-id
                               &key error (now (persistence-now)) max-attempts (backoff 0))
  (with-lock ((%outbox-lock outbox))
    (let ((record (%find-outbox-record outbox record-id)))
      (incf (outbox-record-attempts record))
      (setf (outbox-record-last-error record) (and error (princ-to-string error))
            (outbox-record-locked-by record) nil
            (outbox-record-locked-until record) nil)
      (if (and max-attempts (>= (outbox-record-attempts record) max-attempts))
          (setf (outbox-record-status record) :dead-letter)
          (setf (outbox-record-status record) :pending
                (outbox-record-next-attempt-at record) (+ now (or backoff 0))))
      record)))

;;; Transactional inbox

(defparameter +inbox-statuses+ '(:received :processed :failed))

(defclass inbox-record ()
  ((consumer :initarg :consumer :reader inbox-record-consumer)
   (event-id :initarg :event-id :reader inbox-record-event-id)
   (status :initarg :status :initform :received :accessor inbox-record-status)
   (received-at :initarg :received-at :initform nil :reader inbox-record-received-at)
   (processed-at :initarg :processed-at :initform nil
                 :accessor inbox-record-processed-at)
   (error :initarg :error :initform nil :accessor inbox-record-error))
  (:documentation "Inbox deduplication record for one consumer/event pair."))

(defmethod initialize-instance :after ((record inbox-record) &key)
  (unless (%valid-id-p (inbox-record-consumer record))
    (%persistent-error 'inbox-error "Inbox consumer must be a valid id."))
  (unless (%valid-id-p (inbox-record-event-id record))
    (%persistent-error 'inbox-error "Inbox event-id must be a valid id."))
  (unless (member (inbox-record-status record) +inbox-statuses+ :test #'eq)
    (%persistent-error 'inbox-error "Inbox status is invalid."))
  (dolist (entry (list (cons (inbox-record-received-at record) "received-at")
                       (cons (inbox-record-processed-at record) "processed-at")))
    (unless (or (null (car entry)) (realp (car entry)))
      (%persistent-error 'inbox-error
                         (format nil "Inbox ~A must be NIL or a real." (cdr entry)))))
  (unless (or (null (inbox-record-error record)) (stringp (inbox-record-error record)))
    (%persistent-error 'inbox-error "Inbox error must be NIL or a string.")))

(defclass inbox-store ()
  ()
  (:documentation "Inbox store protocol for idempotent consumer processing."))

(defgeneric inbox-receive (inbox consumer event-id &key now)
  (:documentation "Insert an inbox record if absent; return (values record new-p)."))

(defgeneric inbox-mark-processed (inbox consumer event-id &key now)
  (:documentation "Mark a consumer/event pair processed."))

(defgeneric inbox-mark-failed (inbox consumer event-id &key error now)
  (:documentation "Mark a consumer/event pair failed with error detail."))

(defgeneric find-inbox-record (inbox consumer event-id)
  (:documentation "Return the inbox record for consumer/event-id, or NIL."))

(defgeneric inbox-records (inbox &key consumer status)
  (:documentation "Return inbox records in deterministic order."))

(defgeneric inbox-process-once (inbox consumer event-id function &key now)
  (:documentation "Process EVENT-ID once for CONSUMER; duplicate processed records skip FUNCTION."))

(defclass memory-inbox-store (inbox-store)
  ((records :initform (make-hash-table :test #'equal) :reader %inbox-records)
   (order :initform '() :accessor %inbox-order)
   (lock :initform (%thread-lock "memory-inbox-store") :reader %inbox-lock))
  (:documentation "Thread-safe in-memory inbox store."))

(defun make-memory-inbox-store ()
  "Create an in-memory inbox store."
  (make-instance 'memory-inbox-store))

(defun %inbox-key (consumer event-id)
  (list consumer event-id))

(defmethod find-inbox-record ((inbox memory-inbox-store) consumer event-id)
  (with-lock ((%inbox-lock inbox))
    (values (gethash (%inbox-key consumer event-id) (%inbox-records inbox)))))

(defmethod inbox-receive ((inbox memory-inbox-store) consumer event-id
                          &key (now (persistence-now)))
  (with-lock ((%inbox-lock inbox))
    (let ((key (%inbox-key consumer event-id)))
      (multiple-value-bind (existing present-p)
          (gethash key (%inbox-records inbox))
        (if present-p
            (values existing nil)
            (let ((record (make-instance 'inbox-record
                                         :consumer consumer
                                         :event-id event-id
                                         :status :received
                                         :received-at now)))
              (setf (gethash key (%inbox-records inbox)) record
                    (%inbox-order inbox)
                    (append (%inbox-order inbox) (list key)))
              (values record t)))))))

(defun %find-inbox-record-or-error (inbox consumer event-id)
  (or (gethash (%inbox-key consumer event-id) (%inbox-records inbox))
      (%persistent-error 'inbox-error
                         (format nil "No inbox record for consumer ~S event ~S."
                                 consumer event-id))))

(defmethod inbox-mark-processed ((inbox memory-inbox-store) consumer event-id
                                 &key (now (persistence-now)))
  (with-lock ((%inbox-lock inbox))
    (let ((record (%find-inbox-record-or-error inbox consumer event-id)))
      (setf (inbox-record-status record) :processed
            (inbox-record-processed-at record) now
            (inbox-record-error record) nil)
      record)))

(defmethod inbox-mark-failed ((inbox memory-inbox-store) consumer event-id
                              &key error (now (persistence-now)))
  (with-lock ((%inbox-lock inbox))
    (let ((record (%find-inbox-record-or-error inbox consumer event-id)))
      (setf (inbox-record-status record) :failed
            (inbox-record-processed-at record) now
            (inbox-record-error record) (and error (princ-to-string error)))
      record)))

(defmethod inbox-records ((inbox memory-inbox-store) &key consumer status)
  (with-lock ((%inbox-lock inbox))
    (loop for key in (%inbox-order inbox)
          for record = (gethash key (%inbox-records inbox))
          when (and record
                    (or (null consumer) (equal consumer (inbox-record-consumer record)))
                    (or (null status) (eq status (inbox-record-status record))))
            collect record)))

(defmethod inbox-process-once ((inbox memory-inbox-store) consumer event-id
                               function &key (now (persistence-now)))
  (unless (functionp function)
    (%persistent-error 'inbox-error "inbox-process-once requires a function."))
  (multiple-value-bind (record created-p) (inbox-receive inbox consumer event-id :now now)
    (when (and (not created-p)
               (eq (inbox-record-status record) :processed))
      (return-from inbox-process-once (values nil nil record)))
    (handler-case
        (let ((result (funcall function record)))
          (inbox-mark-processed inbox consumer event-id :now now)
          (values result t record))
      (error (condition)
        (inbox-mark-failed inbox consumer event-id :error condition :now now)
        (error condition)))))
