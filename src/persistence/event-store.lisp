(in-package #:ailh-persistence)

;;; Persistent events

(defclass persistent-event ()
  ((event-id :initarg :event-id
             :initform nil
             :accessor persistent-event-id)
   (aggregate-type :initarg :aggregate-type
                   :reader persistent-event-aggregate-type)
   (aggregate-id :initarg :aggregate-id
                 :reader persistent-event-aggregate-id)
   (sequence :initarg :sequence
             :initform nil
             :accessor persistent-event-sequence)
   (event-type :initarg :event-type
               :reader persistent-event-event-type)
   (schema-version :initarg :schema-version
                   :initform 1
                   :reader persistent-event-schema-version)
   (payload :initarg :payload
            :initform nil
            :accessor persistent-event-payload)
   (idempotency-key :initarg :idempotency-key
                    :initform nil
                    :reader persistent-event-idempotency-key)
   (metadata :initarg :metadata
             :initform nil
             :accessor persistent-event-metadata)
   (created-at :initarg :created-at
               :initform nil
               :accessor persistent-event-created-at)
   (causation-id :initarg :causation-id
                 :initform nil
                 :reader persistent-event-causation-id)
   (correlation-id :initarg :correlation-id
                   :initform nil
                   :reader persistent-event-correlation-id)
   (run-id :initarg :run-id
           :initform nil
           :reader persistent-event-run-id)
   (task-id :initarg :task-id
            :initform nil
            :reader persistent-event-task-id))
  (:documentation "Append-only event record with aggregate sequence, schema version, payload, and idempotency key."))

(defmethod initialize-instance :after ((event persistent-event) &key)
  (when (null (persistent-event-id event))
    (setf (slot-value event 'event-id)
          (format nil "event-~A" (gensym "P-"))))
  (unless (%valid-id-p (persistent-event-id event))
    (%invalid-event "Persistent event id must be a non-empty id."))
  (unless (and (persistent-event-aggregate-type event)
               (symbolp (persistent-event-aggregate-type event)))
    (%invalid-event "Persistent event aggregate-type must be a non-nil symbol."))
  (unless (%valid-id-p (persistent-event-aggregate-id event))
    (%invalid-event "Persistent event aggregate-id must be a non-empty id."))
  (let ((sequence (persistent-event-sequence event)))
    (unless (or (null sequence) (and (integerp sequence) (plusp sequence)))
      (%invalid-event "Persistent event sequence must be NIL or a positive integer.")))
  (unless (and (persistent-event-event-type event)
               (symbolp (persistent-event-event-type event)))
    (%invalid-event "Persistent event type must be a non-nil symbol."))
  (unless (and (integerp (persistent-event-schema-version event))
               (plusp (persistent-event-schema-version event)))
    (%invalid-event "Persistent event schema-version must be a positive integer."))
  (unless (or (null (persistent-event-idempotency-key event))
              (%valid-id-p (persistent-event-idempotency-key event)))
    (%invalid-event "Persistent event idempotency-key must be NIL or a non-empty id."))
  (unless (or (null (persistent-event-metadata event))
              (%proper-plist-p (persistent-event-metadata event)))
    (%invalid-event "Persistent event metadata must be NIL or a property list."))
  (let ((created (persistent-event-created-at event)))
    (unless (or (null created) (realp created))
      (%invalid-event "Persistent event created-at must be NIL or a real.")))
  (dolist (entry (list (cons (persistent-event-run-id event) "run-id")
                       (cons (persistent-event-task-id event) "task-id")))
    (unless (or (null (car entry)) (%valid-id-p (car entry)))
      (%invalid-event
       (format nil "Persistent event ~A must be NIL or a valid id." (cdr entry)))))
  (setf (slot-value event 'metadata)
        (copy-tree (persistent-event-metadata event))
        (slot-value event 'payload)
        (copy-tree (persistent-event-payload event))))

(defun make-persistent-event (&key event-id aggregate-type aggregate-id event-type
                                   (schema-version 1) payload idempotency-key metadata
                                   created-at causation-id correlation-id sequence
                                   run-id task-id)
  "Create a validated PERSISTENT-EVENT."
  (make-instance 'persistent-event
                 :event-id event-id
                 :aggregate-type aggregate-type
                 :aggregate-id aggregate-id
                 :sequence sequence
                 :event-type event-type
                 :schema-version schema-version
                 :payload payload
                 :idempotency-key idempotency-key
                 :metadata metadata
                 :created-at created-at
                 :causation-id causation-id
                 :correlation-id correlation-id
                 :run-id run-id
                 :task-id task-id))

(defun encode-persistent-event-payload (event &key (registry (current-persistence-codec-registry)))
  "Encode EVENT's payload using its registered event codec.

Domain modules register payload codecs by event type and schema version.
Signals INVALID-PERSISTENCE-CODEC when no codec is registered or encoding fails."
  (check-type event persistent-event)
  (encode-registered-persistence-value
   registry
   :event
   (persistent-event-event-type event)
   (persistent-event-payload event)
   :version (persistent-event-schema-version event)))

(defgeneric upcast-event (event-type from-version to-version payload)
  (:documentation "Upcast PAYLOAD for EVENT-TYPE from FROM-VERSION to TO-VERSION.

Implementations must be pure transformations: the committed event log is never
rewritten and upcasters run only while reading or projecting. Signal
EVENT-SCHEMA-INVALID when no upcaster exists."))

(defmethod upcast-event (event-type from-version to-version payload)
  (declare (ignore payload))
  (error 'event-schema-invalid
         :reason (format nil "No event upcaster for ~S from schema version ~S to ~S."
                         event-type from-version to-version)))

(defun upcast-event-payload (event-type payload from-version to-version)
  "Apply the EVENT-TYPE upcaster chain from FROM-VERSION to TO-VERSION.

Returns the transformed payload. FROM-VERSION must not exceed TO-VERSION."
  (unless (and (integerp from-version) (plusp from-version))
    (error 'event-schema-invalid
           :reason (format nil "Invalid event schema version ~S for ~S." from-version event-type)))
  (unless (and (integerp to-version) (plusp to-version))
    (error 'event-schema-invalid
           :reason (format nil "Invalid target event schema version ~S for ~S."
                           to-version event-type)))
  (when (> from-version to-version)
    (error 'event-schema-invalid
           :reason (format nil "Cannot downcast ~S from schema version ~D to ~D."
                           event-type from-version to-version)))
  (loop for version from from-version below to-version
        do (setf payload (upcast-event event-type version (1+ version) payload))
        finally (return payload)))

(defun %event-codec-target-version (registry event-type schema-version target-version)
  (cond
    ((null target-version) schema-version)
    ((eq target-version :latest)
     (let ((codec (find-persistence-codec registry :event event-type)))
       (and codec (persistence-codec-version codec))))
    (t target-version)))

(defun %decode-event-payload-at-version (registry event-type payload
                                         schema-version resolved-version)
  (when (> schema-version resolved-version)
    (error 'event-schema-invalid
           :reason (format nil "Stored schema version ~D for event ~S is newer than supported ~D."
                           schema-version event-type resolved-version)))
  (let* ((effective-payload
           (if (= schema-version resolved-version)
               payload
               (upcast-event-payload event-type payload schema-version resolved-version)))
         (decoded
           (decode-registered-persistence-value
            registry
            :event
            event-type
            effective-payload
            :version resolved-version)))
    (values decoded resolved-version)))

(defun decode-persistent-event-payload (event-type payload
                                        &key (schema-version 1)
                                             target-version
                                             (registry (current-persistence-codec-registry)))
  "Decode PAYLOAD stored at SCHEMA-VERSION for EVENT-TYPE.

With TARGET-VERSION NIL (the default) the payload is upgraded to the newest
registered codec when an upcaster chain is available; otherwise the codec for
the stored SCHEMA-VERSION is used for backward-compatible historical
inspection. With TARGET-VERSION given as an integer or :LATEST, upcasting is
required and missing upcasters signal EVENT-SCHEMA-INVALID.
Returns the decoded payload and the effective schema version as multiple values.
Signals INVALID-PERSISTENCE-CODEC when no codec is registered or decoding
fails, and EVENT-SCHEMA-INVALID when upcasting or version checks fail."
  (unless (and (integerp schema-version) (plusp schema-version))
    (error 'event-schema-invalid
           :reason (format nil "Invalid stored schema version ~S for event ~S."
                           schema-version event-type)))
  (if (null target-version)
      (let* ((latest-codec (find-persistence-codec registry :event event-type))
             (latest-version (and latest-codec (persistence-codec-version latest-codec))))
        (unless latest-version
          (error 'invalid-persistence-codec
                 :reason (format nil "No persistence codec registered for ~S/~S."
                                 :event event-type)))
        (when (> schema-version latest-version)
          (error 'event-schema-invalid
                 :reason (format nil "Stored schema version ~D for event ~S is newer than supported ~D."
                                 schema-version event-type latest-version)))
        (if (= schema-version latest-version)
            (%decode-event-payload-at-version registry event-type payload
                                              schema-version latest-version)
            (handler-case
                (%decode-event-payload-at-version registry event-type payload
                                                  schema-version latest-version)
              (event-schema-invalid (condition)
                (if (find-persistence-codec registry :event event-type
                                            :version schema-version)
                    (%decode-event-payload-at-version registry event-type payload
                                                      schema-version schema-version)
                    (error condition))))))
      (let ((resolved-version
              (%event-codec-target-version registry event-type
                                           schema-version target-version)))
        (unless resolved-version
          (error 'invalid-persistence-codec
                 :reason (format nil "No persistence codec registered for ~S/~S version ~S."
                                 :event event-type target-version)))
        (when (> schema-version resolved-version)
          (error 'event-schema-invalid
                 :reason (format nil "Stored schema version ~D for event ~S is newer than supported ~D."
                                 schema-version event-type resolved-version)))
        (%decode-event-payload-at-version registry event-type payload
                                          schema-version resolved-version))))

(defun persistent-event-data (event &key (registry (current-persistence-codec-registry)))
  "Return a portable plist representation of EVENT."
  (check-type event persistent-event)
  (list :id (persistent-event-id event)
        :aggregate-type (persistent-event-aggregate-type event)
        :aggregate-id (persistent-event-aggregate-id event)
        :sequence (persistent-event-sequence event)
        :event-type (persistent-event-event-type event)
        :schema-version (persistent-event-schema-version event)
        :payload (encode-persistent-event-payload event :registry registry)
        :idempotency-key (persistent-event-idempotency-key event)
        :metadata (copy-tree (persistent-event-metadata event))
        :created-at (persistent-event-created-at event)
        :causation-id (persistent-event-causation-id event)
        :correlation-id (persistent-event-correlation-id event)
        :run-id (persistent-event-run-id event)
        :task-id (persistent-event-task-id event)))

(defun persistent-event-from-data (data &key (registry (current-persistence-codec-registry))
                                           target-version)
  "Reconstruct a PERSISTENT-EVENT from portable DATA using registered event codecs.

TARGET-VERSION behaves as in DECODE-PERSISTENT-EVENT-PAYLOAD: NIL decodes with
the stored schema version codec; :LATEST or an integer applies upcasting."
  (unless (%proper-plist-p data)
    (error 'persistence-error :reason "Stored persistent event data must be a property list."))
  (let* ((event-type (getf data :event-type))
         (schema-version (getf data :schema-version 1)))
    (multiple-value-bind (decoded-payload target-version)
        (decode-persistent-event-payload event-type (getf data :payload)
                                         :schema-version schema-version
                                         :target-version target-version
                                         :registry registry)
      (make-persistent-event
       :event-id (getf data :id)
       :aggregate-type (getf data :aggregate-type)
       :aggregate-id (getf data :aggregate-id)
       :sequence (getf data :sequence)
       :event-type event-type
       :schema-version target-version
       :payload decoded-payload
       :idempotency-key (getf data :idempotency-key)
       :metadata (getf data :metadata)
       :created-at (getf data :created-at)
       :causation-id (getf data :causation-id)
       :correlation-id (getf data :correlation-id)
       :run-id (getf data :run-id)
       :task-id (getf data :task-id)))))

(defun %persistent-event-from-data (data)
  (persistent-event-from-data data))

;;; Event store protocol

(defclass event-store ()
  ()
  (:documentation "Append-only event store protocol with per-aggregate contiguous sequences."))

(defgeneric append-event (store event &key expected-sequence)
  (:documentation "Append EVENT to STORE and return the stored event.

Signals EVENT-SEQUENCE-CONFLICT when EXPECTED-SEQUENCE is non-NIL and differs
from the next aggregate sequence or when EVENT carries an incompatible
sequence."))

(defgeneric get-event (store event-id)
  (:documentation "Return the event with EVENT-ID from STORE, or NIL."))

(defgeneric query-events (store &key aggregate-type aggregate-id run-id task-id
                                  event-type after-sequence limit idempotency-key)
  (:documentation "Query events in deterministic aggregate/sequence order."))

(defgeneric get-event-position (store aggregate-type aggregate-id)
  (:documentation "Return the latest sequence number for the aggregate, or 0."))

(defgeneric replay-events (store aggregate-id &key aggregate-type from-sequence limit)
  (:documentation "Return events for AGGREGATE-ID with sequence >= FROM-SEQUENCE."))

(defgeneric read-event-range (store aggregate-id &key aggregate-type from-sequence limit)
  (:documentation "Read an ordered range of events for AGGREGATE-ID without executing them.

This is the recovery-support replay primitive: it returns stored events only
and never re-executes model requests, tool invocations, or external executions."))

(defmethod read-event-range ((store event-store) aggregate-id
                             &key aggregate-type from-sequence limit)
  (query-events store
                :aggregate-type aggregate-type
                :aggregate-id aggregate-id
                :after-sequence (when from-sequence (1- from-sequence))
                :limit limit))

(defgeneric verify-event-chain (store aggregate-id &key aggregate-type)
  (:documentation "Verify contiguous sequence numbers and return true, or signal EVENT-SEQUENCE-CONFLICT."))

;;; In-memory event store

(defclass memory-event-store (event-store)
  ((aggregates :initform (make-hash-table :test #'equal)
               :reader %event-store-aggregates)
   (aggregate-order :initform '()
                    :accessor %event-store-aggregate-order)
   (by-id :initform (make-hash-table :test #'equal)
          :reader %event-store-by-id)
   (idempotency :initform (make-hash-table :test #'equal)
                :reader %event-store-idempotency)
   (lock :initform (%thread-lock "memory-event-store")
         :reader %event-store-lock))
  (:documentation "Thread-safe in-memory append-only event store with idempotency dedup."))

(defun make-memory-event-store (&key events)
  "Create an in-memory event store, optionally appended with EVENTS."
  (let ((store (make-instance 'memory-event-store)))
    (dolist (event events store)
      (append-event store event))))

(defun %aggregate-key (aggregate-type aggregate-id)
  (cons aggregate-type aggregate-id))

(defun %event-idempotency-index-key (aggregate-type aggregate-id key)
  (list aggregate-type aggregate-id key))

(defmethod append-event ((store memory-event-store) event &key expected-sequence)
  (check-type event persistent-event)
  (with-lock ((%event-store-lock store))
    (let* ((event-id (persistent-event-id event))
           (existing-by-id (gethash event-id (%event-store-by-id store)))
           (key (persistent-event-idempotency-key event))
           (idem-key (and key
                          (%event-idempotency-index-key
                           (persistent-event-aggregate-type event)
                           (persistent-event-aggregate-id event)
                           key)))
           (existing-by-idem (and idem-key
                                  (gethash idem-key (%event-store-idempotency store)))))
      (cond
        (existing-by-id existing-by-id)
        (existing-by-idem existing-by-idem)
        (t
         (let* ((agg-key (%aggregate-key (persistent-event-aggregate-type event)
                                         (persistent-event-aggregate-id event)))
                (events (gethash agg-key (%event-store-aggregates store)))
                (next (1+ (length events)))
                (supplied (persistent-event-sequence event)))
           (when (and expected-sequence (not (eql expected-sequence next)))
             (error 'event-sequence-conflict
                    :reason (format nil "Expected next sequence ~S for aggregate ~S, actual next is ~D."
                                    expected-sequence agg-key next)))
           (when (and supplied (not (eql supplied next)))
             (error 'event-sequence-conflict
                    :reason (format nil "Event supplied sequence ~S but next aggregate sequence is ~D."
                                    supplied next)))
           (unless events
             (setf (%event-store-aggregate-order store)
                   (append (%event-store-aggregate-order store) (list agg-key))))
           (setf (persistent-event-sequence event) next)
           (unless (persistent-event-created-at event)
             (setf (persistent-event-created-at event) (persistence-now)))
           (setf (gethash agg-key (%event-store-aggregates store))
                 (append events (list event)))
           (setf (gethash event-id (%event-store-by-id store)) event)
           (when idem-key
             (setf (gethash idem-key (%event-store-idempotency store)) event))
           event))))))

(defmethod get-event ((store memory-event-store) event-id)
  (with-lock ((%event-store-lock store))
    (values (gethash event-id (%event-store-by-id store)))))

(defun %event-matches-query-p (event aggregate-type aggregate-id run-id task-id
                               event-type after-sequence idempotency-key)
  (and (or (null aggregate-type)
           (eq aggregate-type (persistent-event-aggregate-type event)))
       (or (null aggregate-id)
           (equal aggregate-id (persistent-event-aggregate-id event)))
       (or (null run-id)
           (equal run-id (persistent-event-run-id event)))
       (or (null task-id)
           (equal task-id (persistent-event-task-id event)))
       (or (null event-type)
           (eq event-type (persistent-event-event-type event)))
       (or (null after-sequence)
           (> (persistent-event-sequence event) after-sequence))
       (or (null idempotency-key)
           (equal idempotency-key (persistent-event-idempotency-key event)))))

(defmethod query-events ((store memory-event-store)
                         &key aggregate-type aggregate-id run-id task-id event-type
                           after-sequence limit idempotency-key)
  (with-lock ((%event-store-lock store))
    (let ((result '())
          (remaining limit))
      (dolist (agg-key (%event-store-aggregate-order store))
        (dolist (event (gethash agg-key (%event-store-aggregates store)))
          (when (and (or (null remaining) (plusp remaining))
                     (%event-matches-query-p event aggregate-type aggregate-id
                                             run-id task-id event-type
                                             after-sequence idempotency-key))
            (setf result (append result (list event)))
            (when remaining (decf remaining)))))
      result)))

(defmethod get-event-position ((store memory-event-store) aggregate-type aggregate-id)
  (with-lock ((%event-store-lock store))
    (let ((events (gethash (%aggregate-key aggregate-type aggregate-id)
                           (%event-store-aggregates store))))
      (if events (persistent-event-sequence (car (last events))) 0))))

(defmethod replay-events ((store memory-event-store) aggregate-id
                          &key aggregate-type from-sequence limit)
  (query-events store
                :aggregate-type aggregate-type
                :aggregate-id aggregate-id
                :after-sequence (when from-sequence (1- from-sequence))
                :limit limit))

(defmethod verify-event-chain ((store memory-event-store) aggregate-id
                               &key aggregate-type)
  (with-lock ((%event-store-lock store))
    (let ((events
            (loop for agg-key in (%event-store-aggregate-order store)
                  when (and (or (null aggregate-type)
                                (eq aggregate-type (car agg-key)))
                            (equal aggregate-id (cdr agg-key)))
                    append (gethash agg-key (%event-store-aggregates store)))))
      (let ((expected 1)
            (seen (make-hash-table :test #'equal)))
        (dolist (event events)
          (unless (eql (persistent-event-sequence event) expected)
            (error 'event-sequence-conflict
                   :reason (format nil "Aggregate ~S event ~S has sequence ~S, expected ~D."
                                   aggregate-id (persistent-event-id event)
                                   (persistent-event-sequence event) expected)))
          (when (nth-value 1 (gethash (persistent-event-id event) seen))
            (error 'event-sequence-conflict
                   :reason (format nil "Duplicate event id ~S in aggregate ~S."
                                   (persistent-event-id event) aggregate-id)))
          (setf (gethash (persistent-event-id event) seen) t)
          (incf expected))
        t))))

;;; Session backend event-store adapter

(defun %safe-session-key-p (value)
  (and (stringp value)
       (plusp (length value))
       (<= (length value) 128)
       (not (string= value "."))
       (not (string= value ".."))
       (every (lambda (character)
                (or (char<= #\a character #\z)
                    (char<= #\A character #\Z)
                    (char<= #\0 character #\9)
                    (member character '(#\- #\_ #\.) :test #'char=)))
              value)))

(defun %session-adapter-key (aggregate-type aggregate-id)
  (declare (ignore aggregate-type))
  (if (%safe-session-key-p aggregate-id)
      aggregate-id
      (format nil "aggregate-~A" (string-downcase (persistence-digest aggregate-id)))))

(defclass session-event-store (event-store)
  ((backend :initarg :backend
            :reader session-event-store-backend)
   (lock :initform (%thread-lock "session-event-store")
         :reader %session-event-store-lock))
  (:documentation "Event-store adapter over an existing SESSION-BACKEND.

Persistent events are stored as standard `:persistence-event` extension events
inside normal session logs, preserving session file/format compatibility."))

(defun make-session-event-store (&key backend)
  "Create an event-store adapter over session BACKEND."
  (unless (persistence-session-backend-p backend)
    (%invalid-config "Session event store requires a SESSION-BACKEND."))
  (make-instance 'session-event-store :backend backend))

(defun %read-session-events (backend session-id)
  (handler-case
      (persistence-session-read-events backend session-id)
    (error () nil)))

(defun %session-persistence-events (backend session-id)
  (let ((events (%read-session-events backend session-id)))
    (loop for session-event in events
          for record = (persistence-session-event-record session-event)
          when (and (eq (getf record :extension-kind) :persistence-event)
                    (equal (getf record :extension-source) "persistence"))
            collect (%persistent-event-from-data
                     (getf record :extension-data)))))

(defun %session-adapter-events (store &optional aggregate-type aggregate-id)
  (let* ((backend (session-event-store-backend store))
         (session-id (when aggregate-id
                       (%session-adapter-key aggregate-type aggregate-id)))
         (ids (if session-id
                  (if (persistence-session-backend-exists-p backend session-id)
                      (list session-id)
                      nil)
                  (persistence-session-backend-ids backend)))
         (result '()))
    (dolist (id ids)
      (dolist (event (%session-persistence-events backend id))
        (when (and (or (null aggregate-type)
                       (eq aggregate-type (persistent-event-aggregate-type event)))
                   (or (null aggregate-id)
                       (equal aggregate-id (persistent-event-aggregate-id event))))
          (setf result (append result (list event))))))
    result))

(defun %session-adapter-query (store aggregate-type aggregate-id event-type
                               after-sequence limit idempotency-key
                               run-id task-id)
  (let ((events (%session-adapter-events store aggregate-type aggregate-id))
        (result '())
        (remaining limit))
    (dolist (event events)
      (when (and (or (null remaining) (plusp remaining))
                 (or (null run-id)
                     (equal run-id (persistent-event-run-id event)))
                 (or (null task-id)
                     (equal task-id (persistent-event-task-id event)))
                 (or (null event-type)
                     (eq event-type (persistent-event-event-type event)))
                 (or (null after-sequence)
                     (> (persistent-event-sequence event) after-sequence))
                 (or (null idempotency-key)
                     (equal idempotency-key (persistent-event-idempotency-key event))))
        (setf result (append result (list event)))
        (when remaining (decf remaining))))
    result))

(defmethod append-event ((store session-event-store) event &key expected-sequence)
  (check-type event persistent-event)
  (with-lock ((%session-event-store-lock store))
    (let* ((backend (session-event-store-backend store))
           (aggregate-type (persistent-event-aggregate-type event))
           (aggregate-id (persistent-event-aggregate-id event))
           (session-id (%session-adapter-key aggregate-type aggregate-id))
           (existing (%session-adapter-events store aggregate-type aggregate-id))
           (existing-by-id (find (persistent-event-id event) existing
                                 :key #'persistent-event-id :test #'equal))
           (key (persistent-event-idempotency-key event))
           (existing-by-idem (and key
                                  (find key existing
                                        :key #'persistent-event-idempotency-key
                                        :test #'equal))))
      (cond
        (existing-by-id existing-by-id)
        (existing-by-idem existing-by-idem)
        (t
         (let ((next (1+ (length existing)))
               (supplied (persistent-event-sequence event)))
           (when (and expected-sequence (not (eql expected-sequence next)))
             (error 'event-sequence-conflict
                    :reason (format nil "Expected next sequence ~S, actual next is ~D."
                                    expected-sequence next)))
           (when (and supplied (not (eql supplied next)))
             (error 'event-sequence-conflict
                    :reason (format nil "Event supplied sequence ~S but next sequence is ~D."
                                    supplied next)))
           (setf (persistent-event-sequence event) next)
           (unless (persistent-event-created-at event)
             (setf (persistent-event-created-at event) (persistence-now)))
           (let ((data (persistent-event-data event)))
             (persistence-session-append-extension-event
              backend session-id :persistence-event data "persistence")
             event)))))))

(defmethod get-event ((store session-event-store) event-id)
  (with-lock ((%session-event-store-lock store))
    (find event-id (%session-adapter-events store)
          :key #'persistent-event-id :test #'equal)))

(defmethod query-events ((store session-event-store)
                         &key aggregate-type aggregate-id run-id task-id event-type
                           after-sequence limit idempotency-key)
  (with-lock ((%session-event-store-lock store))
    (%session-adapter-query store aggregate-type aggregate-id event-type
                            after-sequence limit idempotency-key run-id task-id)))

(defmethod get-event-position ((store session-event-store) aggregate-type aggregate-id)
  (with-lock ((%session-event-store-lock store))
    (let ((events (%session-adapter-events store aggregate-type aggregate-id)))
      (if events
          (reduce #'max events :key #'persistent-event-sequence)
          0))))

(defmethod replay-events ((store session-event-store) aggregate-id
                          &key aggregate-type from-sequence limit)
  (query-events store
                :aggregate-type aggregate-type
                :aggregate-id aggregate-id
                :after-sequence (when from-sequence (1- from-sequence))
                :limit limit))

(defmethod verify-event-chain ((store session-event-store) aggregate-id
                               &key aggregate-type)
  (with-lock ((%session-event-store-lock store))
    (let ((events (%session-adapter-events store aggregate-type aggregate-id)))
      (let ((expected 1)
            (seen (make-hash-table :test #'equal)))
        (dolist (event events)
          (unless (eql (persistent-event-sequence event) expected)
            (error 'event-sequence-conflict
                   :reason (format nil "Aggregate ~S event ~S has sequence ~S, expected ~D."
                                   aggregate-id (persistent-event-id event)
                                   (persistent-event-sequence event) expected)))
          (when (nth-value 1 (gethash (persistent-event-id event) seen))
            (error 'event-sequence-conflict
                   :reason (format nil "Duplicate event id ~S in aggregate ~S."
                                   (persistent-event-id event) aggregate-id)))
          (setf (gethash (persistent-event-id event) seen) t)
          (incf expected))
        t))))
