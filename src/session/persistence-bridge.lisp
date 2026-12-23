(in-package #:ailh-session)

;;; Session/domain adapter for the pure persistence protocol

(defmethod persistence-session-adapter-p ((backend session-backend))
  (declare (ignore backend))
  t)

(defmethod persistence-session-adapter-kind ((backend session-backend))
  (declare (ignore backend))
  :event-backend)

(defmethod persistence-session-adapter-ids ((backend session-backend))
  (session-backend-ids backend))

(defmethod persistence-session-adapter-exists-p ((backend session-backend) session-id)
  (session-backend-exists-p backend session-id))

(defmethod persistence-session-adapter-delete ((backend session-backend) session-id)
  (session-backend-delete backend session-id))

(defmethod persistence-session-backend-p ((backend session-backend))
  (declare (ignore backend))
  t)

(defmethod persistence-session-read-events ((backend session-backend) session-id)
  (let ((handle (open-session-handle backend session-id :mode :read :recover nil)))
    (unwind-protect
         (session-log-events (session-handle-log handle))
      (session-handle-close handle))))

(defmethod persistence-session-append-extension-event
    ((backend session-backend) session-id kind data source)
  (let ((extension (make-extension-event :kind kind :data data :source source))
        (handle (open-session-handle backend session-id :mode :write :recover nil)))
    (unwind-protect
         (progn
           (session-handle-append-event handle extension)
           (session-handle-flush handle)
           extension)
      (session-handle-close handle))))

(defmethod persistence-session-recover-backend ((backend session-backend) session-id)
  (let ((handle (open-session-handle backend session-id :mode :write :recover t)))
    (unwind-protect
         (session-handle-recovered-p handle)
      (when (not (session-handle-closed-p handle))
        (ailh-kernel:with-cleanup-errors-ignored
          (session-handle-close handle))))))

(defmethod persistence-session-event-record ((event session-event))
  (let* ((type (session-event-type event))
         (record (list :type type
                       :turn (session-event-turn event)
                       :step (session-event-step event))))
    (case type
      (:approval
       (append record
               (list :tool-call-id (approval-event-tool-call-id event)
                     :tool-id (approval-event-tool-id event)
                     :phase (approval-event-phase event))))
      (:tool-intent
       (append record
               (list :tool-call-id (tool-intent-event-tool-call-id event))))
      (:tool-result
       (append record
               (list :tool-call-id (tool-result-event-tool-call-id event))))
      (:extension
       (if (extension-event-p event)
           (append record
                   (list :extension-kind (extension-event-kind event)
                         :extension-source (extension-event-source event)
                         :extension-data (extension-event-data event)))
           record))
      (otherwise record))))

(defmethod persistence-session-adapter-p ((store session-store))
  (declare (ignore store))
  t)

(defmethod persistence-session-adapter-kind ((store session-store))
  (declare (ignore store))
  :snapshot-store)

(defmethod persistence-session-adapter-ids ((store session-store))
  (session-store-ids store))

(defmethod persistence-session-adapter-exists-p ((store session-store) session-id)
  (session-store-contains-p store session-id))

(defmethod persistence-session-adapter-delete ((store session-store) session-id)
  (session-store-delete store session-id))

(defmethod persistence-session-snapshot-p ((store session-store))
  (declare (ignore store))
  t)

(defmethod persistence-session-snapshot-save ((store session-store) session)
  (session-store-save store session))

(defmethod persistence-session-snapshot-load ((store session-store) session-id)
  (session-store-load store session-id))
