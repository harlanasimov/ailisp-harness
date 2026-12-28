(in-package #:ailh-llm)

;;; Streaming model and protocol

(defclass stream-event ()
  ((request-id :initarg :request-id
               :initform nil
               :reader stream-event-request-id)
   (sequence :initarg :sequence
             :initform nil
             :reader stream-event-sequence)
   (timestamp :initarg :timestamp
              :initform nil
              :reader stream-event-timestamp)
   (metadata :initarg :metadata
             :initform nil
             :reader %stream-event-metadata)
   (index :initarg :index
          :initform nil
          :reader stream-event-index)
   (elapsed-seconds :initarg :elapsed-seconds
                    :initform nil
                    :reader stream-event-elapsed-seconds))
  (:documentation "Base class for events produced by an LLM-STREAM.

REQUEST-ID, SEQUENCE, TIMESTAMP, and METADATA are the RFC-0006 stream event
envelope fields. INDEX and ELAPSED-SECONDS remain durable-replay timing
metadata."))

(defun stream-event-metadata (event)
  "Return a fresh copy of EVENT's metadata property list."
  (check-type event stream-event)
  (copy-tree (%stream-event-metadata event)))

(defun event-request-id (event) (stream-event-request-id event))
(defun event-sequence (event) (stream-event-sequence event))
(defun event-timestamp (event) (stream-event-timestamp event))
(defun event-metadata (event) (stream-event-metadata event))

(defmethod initialize-instance :after ((event stream-event) &key)
  (let ((request-id (stream-event-request-id event))
        (sequence (stream-event-sequence event))
        (timestamp (stream-event-timestamp event))
        (metadata (%stream-event-metadata event))
        (index (stream-event-index event))
        (elapsed (stream-event-elapsed-seconds event)))
    (unless (or (null request-id)
                (and (stringp request-id) (plusp (length request-id))))
      (error 'invalid-stream-event
             :reason (format nil "Stream event request-id must be NIL or a non-empty string, got ~S."
                             request-id)))
    (unless (or (null sequence)
                (and (integerp sequence) (>= sequence 0)))
      (error 'invalid-stream-event
             :reason (format nil "Stream event sequence must be NIL or a non-negative integer, got ~S."
                             sequence)))
    (unless (or (null timestamp) (realp timestamp))
      (error 'invalid-stream-event
             :reason (format nil "Stream event timestamp must be NIL or a real, got ~S."
                             timestamp)))
    (unless (%model-optional-plist-p metadata)
      (error 'invalid-stream-event
             :reason (format nil "Stream event metadata must be NIL or a property list, got ~S."
                             metadata)))
    (setf (slot-value event 'metadata) (copy-tree metadata))
    (unless (or (null index) (and (integerp index) (>= index 0)))
      (error 'invalid-stream-event
             :reason (format nil "Stream event index must be NIL or a non-negative integer, got ~S."
                             index)))
    (unless (or (null elapsed) (and (realp elapsed) (>= elapsed 0)))
      (error 'invalid-stream-event
             :reason (format nil "Stream event elapsed time must be NIL or a non-negative real, got ~S."
                             elapsed)))))

(defclass text-delta-event (stream-event)
  ((text :initarg :text
         :reader text-delta-text)
   (block-index :initarg :block-index
                :initform nil
                :reader text-delta-block-index))
  (:documentation "RFC-0006 TEXT-DELTA event."))

(defclass text-delta (text-delta-event)
  ()
  (:documentation "A chunk of assistant text, optionally associated with BLOCK-INDEX."))

(defun make-text-delta (text &key block-index request-id sequence timestamp metadata
                                index elapsed-seconds)
  "Create a TEXT-DELTA event containing TEXT."
  (unless (stringp text)
    (error 'invalid-stream-event
           :reason (format nil "Text delta must be a string, got ~S." text)))
  (unless (or (null block-index) (and (integerp block-index) (>= block-index 0)))
    (error 'invalid-stream-event
           :reason (format nil "Text delta block index must be NIL or a non-negative integer, got ~S."
                           block-index)))
  (make-instance 'text-delta :text text :block-index block-index
                               :request-id request-id :sequence sequence
                               :timestamp timestamp :metadata metadata
                               :index index :elapsed-seconds elapsed-seconds))

(defclass stream-finish (stream-event)
  ((finish-reason :initarg :finish-reason
                  :initform :stop
                  :reader stream-finish-finish-reason)
   (usage :initarg :usage
          :initform nil
          :reader stream-finish-usage)
   (error :initarg :error
          :initform nil
          :reader stream-finish-error))
  (:documentation "Final event of a stream with finish reason, optional usage, and
optional terminal error condition."))

(defclass stream-end (stream-finish)
  ()
  (:documentation "RFC-0006 STREAM-END terminal event."))

(defclass stream-error-event (stream-finish)
  ()
  (:documentation "RFC-0006 STREAM-ERROR terminal event (named to avoid CL:STREAM-ERROR)."))

(defclass stream-cancelled (stream-finish)
  ()
  (:documentation "RFC-0006 STREAM-CANCELLED terminal event."))

(defparameter +stream-finish-reasons+ +model-finish-reasons+
  "Closed set of terminal stream finish reasons (RFC-0006).")

(defun event-error (event)
  "Return the terminal error condition carried by EVENT, if any."
  (check-type event stream-finish)
  (stream-finish-error event))

(defun make-stream-finish (&key (finish-reason :stop) usage error request-id
                                sequence timestamp metadata index elapsed-seconds)
  "Create the canonical RFC-0006 terminal stream event for FINISH-REASON.

Successful finishes produce a STREAM-END (STREAM-FINISH subclass), :ERROR
produces STREAM-ERROR, and :CANCELLED produces STREAM-CANCELLED."
  (unless (member finish-reason +stream-finish-reasons+ :test #'eq)
    (error 'invalid-stream-event
           :reason (format nil "Finish reason must be one of ~S, got ~S."
                           +stream-finish-reasons+ finish-reason)))
  (unless (or (null usage) (typep usage 'token-usage))
    (error 'invalid-stream-event
           :reason (format nil "Usage must be NIL or a TOKEN-USAGE, got ~S." usage)))
  (unless (or (null error) (typep error 'error))
    (error 'invalid-stream-event
           :reason (format nil "Stream finish error must be NIL or an error condition, got ~S."
                           error)))
  (when (and error (not (eq finish-reason :error)))
    (error 'invalid-stream-event
           :reason "A stream finish error condition is only valid with :ERROR finish reason."))
  (when (and (eq finish-reason :error) (null error))
    (error 'invalid-stream-event
           :reason "A STREAM-ERROR terminal event requires an error condition."))
  (let ((class (case finish-reason
                 (:error 'stream-error-event)
                 (:cancelled 'stream-cancelled)
                 (otherwise 'stream-end))))
    (make-instance class
                   :finish-reason finish-reason
                   :usage usage
                   :error error
                   :request-id request-id
                   :sequence sequence
                   :timestamp timestamp
                   :metadata metadata
                   :index index
                   :elapsed-seconds elapsed-seconds)))

(defclass model-stream ()
  ((request-id :initarg :request-id
               :initform nil
               :accessor stream-request-id)
   (state :initarg :state
          :initform :created
          :accessor stream-state)
   (cancel-function :initarg :cancel-function
                    :initform nil
                    :accessor stream-cancel-function)
   (metadata :initarg :metadata
             :initform nil
             :reader %stream-metadata)
   (sequence-counter :initform 0
                     :accessor %stream-sequence-counter))
  (:documentation "RFC-0006 provider-independent MODEL-STREAM base class."))

(defclass llm-stream (model-stream)
  ()
  (:documentation "Base class for provider streams consumed with STREAM-NEXT / LLM-STREAM-NEXT."))

(defun stream-metadata (stream)
  "Return a fresh copy of STREAM's metadata property list."
  (check-type stream llm-stream)
  (copy-tree (%stream-metadata stream)))

(defgeneric stream-next (stream)
  (:documentation "Return (values event present-p) for STREAM per RFC-0006."))

(defgeneric cancel-stream (stream &key reason)
  (:documentation "Cancel STREAM per RFC-0006 and release transport resources."))

(defgeneric close-stream (stream)
  (:documentation "Close STREAM and release resources per RFC-0006."))

(defmethod stream-next ((stream llm-stream))
  (let ((event (llm-stream-next stream)))
    (values event (not (null event)))))

(defmethod cancel-stream ((stream llm-stream) &key reason)
  (declare (ignore reason))
  (llm-stream-cancel stream))

(defmethod close-stream ((stream llm-stream))
  (llm-stream-close stream))

(defmethod llm-stream-close ((stream llm-stream))
  (declare (ignore stream))
  nil)

(defmethod llm-stream-cancel ((stream llm-stream))
  (llm-stream-close stream))
