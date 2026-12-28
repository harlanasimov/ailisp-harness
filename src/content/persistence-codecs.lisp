(in-package #:ailh-content)

;;; Content/artifact-owned persistence codec registrations

(defun %artifact-keyword-plist-p (value)
  (and (%plist-p value)
       (loop for (key nil) on value by #'cddr always (keywordp key))))

(defun %artifact-persistence-event-payload (payload)
  (unless (and (%artifact-keyword-plist-p payload) (%artifact-safe-data-p payload))
    (error 'invalid-artifact
           :reason (format nil "Artifact event payload must be a safe property list, got ~S."
                           payload)))
  (%copy-artifact-data payload))

(defun %artifact-snapshot-data (artifact)
  (check-type artifact artifact)
  (let ((data (artifact-to-plist artifact)))
    (unless (and (%artifact-keyword-plist-p data) (%artifact-safe-data-p data))
      (error 'invalid-artifact
             :reason "Artifact snapshot contains non-portable data."))
    (%copy-artifact-data data)))

(defun %artifact-snapshot-from-data (data)
  (unless (and (%artifact-keyword-plist-p data) (%artifact-safe-data-p data))
    (error 'invalid-artifact
           :reason (format nil "Artifact snapshot data must be a safe property list, got ~S."
                           data)))
  (make-artifact
   :id (or (getf data :artifact-id) (getf data :id))
   :kind (or (getf data :kind) (getf data :artifact-type) :artifact)
   :locator (getf data :locator)
   :media-type (or (getf data :media-type) "text/plain")
   :size (or (getf data :size) 0)
   :digest (getf data :digest)
   :metadata (getf data :metadata)
   :state (or (getf data :state) :available)
   :name (getf data :name)
   :description (getf data :description)
   :content-reference (getf data :content-reference)
   :version (or (getf data :version) 1)
   :provenance (getf data :provenance)
   :integrity (getf data :integrity)
   :owner (getf data :owner)
   :created-at (getf data :created-at)
   :updated-at (getf data :updated-at)
   :archived-at (getf data :archived-at)
   :retention (getf data :retention)
   :supersedes (getf data :supersedes)
   :superseded-by (getf data :superseded-by)
   :domain-record-p t))

(defun register-content-persistence-codecs
    (&optional (registry (current-persistence-codec-registry)))
  "Register artifact state snapshot and durable event codecs in REGISTRY."
  (register-persistence-snapshot-codec
   registry
   :source-reference "artifact-state"
   :version 1
   :encoder #'%artifact-snapshot-data
   :decoder #'%artifact-snapshot-from-data
   :owner :content
   :metadata (list :category :domain-snapshot
                   :entity-kind :artifact
                   :description "Artifact aggregate state snapshot")
   :replace t)
  (dolist (event-type '(:artifact/created
                        :artifact/available
                        :artifact/superseded
                        :artifact/archived
                        :artifact/deleted))
    (register-persistence-event-codec
     registry
     :type event-type
     :version 1
     :encoder #'%artifact-persistence-event-payload
     :decoder #'%artifact-persistence-event-payload
     :owner :content
     :metadata (list :category :artifact-event)
     :replace t))
  registry)

(register-content-persistence-codecs (current-persistence-codec-registry))
