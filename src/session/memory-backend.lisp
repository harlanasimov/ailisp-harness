(in-package #:ailh-session)

(defclass memory-session-record ()
  ((id :initarg :id
       :reader memory-session-record-id)
   (metadata :initarg :metadata
             :initform nil
             :accessor %memory-session-record-metadata)
   (events :initarg :events
           :initform nil
           :accessor %memory-session-record-events)
   (generation :initarg :generation
               :initform 1
               :accessor %memory-session-record-generation)
   (updated-at :initarg :updated-at
               :initform (platform-universal-time)
               :accessor %memory-session-record-updated-at))
  (:documentation "In-memory durable-session record."))

(defclass memory-session-backend (session-backend)
  ((records :initform (make-hash-table :test #'equal)
            :reader %memory-backend-records))
  (:documentation "In-memory event-session backend with the same handle semantics as file storage."))

(defun make-memory-session-backend (&key sessions)
  "Create an empty memory session backend, optionally importing SESSIONS."
  (check-type sessions list)
  (let ((backend (make-instance 'memory-session-backend)))
    (dolist (session sessions backend)
      (session-backend-import-session backend session :overwrite t))))

(defun %memory-record (backend session-id)
  (gethash session-id (%memory-backend-records backend)))

(defmethod %backend-load ((backend memory-session-backend) session-id &key truncate-torn-tail)
  (declare (ignore truncate-torn-tail))
  (%validate-session-id session-id)
  (let ((record (%memory-record backend session-id)))
    (unless record
      (error 'unknown-session :session-id session-id))
    (list :metadata (copy-list (%memory-session-record-metadata record))
          :events (copy-list (%memory-session-record-events record))
          :generation (%memory-session-record-generation record)
          :torn-tail-p nil
          :legacy-p nil)))

(defmethod %backend-append-events ((backend memory-session-backend) session-id
                                   generation events)
  (declare (ignore generation))
  (%validate-session-id session-id)
  (check-type events list)
  (let ((record (%memory-record backend session-id)))
    (unless record
      (error 'unknown-session :session-id session-id))
    (setf (%memory-session-record-events record)
          (append (%memory-session-record-events record) (copy-list events))
          (%memory-session-record-updated-at record)
          (platform-universal-time))
    (incf (%backend-append-count backend))
    events))

(defmethod %backend-sync ((backend memory-session-backend) session-id generation)
  (declare (ignore session-id generation))
  (incf (%backend-sync-count backend))
  t)

(defmethod %backend-materialize-generation ((backend memory-session-backend)
                                             session-id metadata base-generation events)
  (%validate-session-id session-id)
  (%validate-session-metadata metadata)
  (check-type events list)
  (let* ((new-generation (1+ base-generation))
         (record (%memory-record backend session-id)))
    (if record
        (setf (%memory-session-record-metadata record) (copy-list metadata)
              (%memory-session-record-events record) (copy-list events)
              (%memory-session-record-generation record) new-generation
              (%memory-session-record-updated-at record) (platform-universal-time))
        (setf (gethash session-id (%memory-backend-records backend))
              (make-instance 'memory-session-record
                             :id session-id
                             :metadata (copy-list metadata)
                             :events (copy-list events)
                             :generation new-generation
                             :updated-at (platform-universal-time))))
    (incf (%backend-materialization-count backend))
    new-generation))

(defmethod %session-backend-updated-at ((backend memory-session-backend) session-id)
  (%validate-session-id session-id)
  (let ((record (%memory-record backend session-id)))
    (and record (%memory-session-record-updated-at record))))

(defmethod session-backend-ids ((backend memory-session-backend))
  (let ((ids '()))
    (maphash (lambda (key value)
               (declare (ignore value))
               (push key ids))
             (%memory-backend-records backend))
    (sort ids #'string<)))

(defmethod session-backend-delete ((backend memory-session-backend) session-id)
  (%validate-session-id session-id)
  (when (%backend-write-locked-p backend session-id)
    (error 'session-write-locked :session-id session-id))
  (let ((present-p (nth-value 1 (gethash session-id
                                        (%memory-backend-records backend)))))
    (when present-p
      (remhash session-id (%memory-backend-records backend)))
    present-p))
