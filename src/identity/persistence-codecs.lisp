(in-package #:ailh-identity)

;;; Identity-owned persistence codec registrations

(defun %identity-safe-plist-p (value)
  (and (%proper-plist-p value) (%safe-data-p value)))

(defun %identity-event-encode (payload)
  (unless (%identity-safe-plist-p payload)
    (error 'identity-invalid
           :reason (format nil "Identity event payload must be a safe property list, got ~S."
                           payload)))
  (%redact-plist payload))

(defun %identity-event-decode (data)
  (unless (%identity-safe-plist-p data)
    (error 'identity-invalid
           :reason (format nil "Stored identity event payload must be a safe property list, got ~S."
                           data)))
  (%redact-plist data))

(defun %identity-snapshot-data (value)
  (let ((data
          (cond
            ((typep value 'identity) (identity-data value))
            ((typep value 'tenant) (tenant-data value))
            ((typep value 'delegation) (delegation-data value))
            ((typep value 'trust-record) (trust-record-data value))
            ((typep value 'identity-federation) (federation-data value))
            ((typep value 'identity-mapping) (identity-mapping-data value))
            (t (error 'identity-invalid
                      :reason (format nil "Unsupported identity snapshot value ~S."
                                      value))))))
    (unless (%identity-safe-plist-p data)
      (error 'identity-invalid
             :reason "Identity snapshot contains non-portable data."))
    (%redact-plist data)))

(defun %identity-snapshot-decode (source data)
  (unless (%identity-safe-plist-p data)
    (error 'identity-invalid
           :reason (format nil "Stored identity snapshot must be a safe property list, got ~S."
                           data)))
  (cond
    ((string= source "identity-record") (identity-from-plist data))
    ((string= source "tenant-record") (tenant-from-plist data))
    ((string= source "delegation-record") (delegation-from-plist data))
    ((string= source "trust-record") (trust-record-from-plist data))
    ((string= source "identity-mapping") (identity-mapping-from-plist data))
    ((string= source "federation-record") (federation-from-plist data))
    (t (error 'identity-invalid
              :reason (format nil "Unknown identity snapshot source ~S." source)))))

(defun %register-identity-snapshot-codec (registry source-reference)
  (register-persistence-snapshot-codec
   registry
   :source-reference source-reference
   :version 1
   :encoder #'%identity-snapshot-data
   :decoder (lambda (data)
              (%identity-snapshot-decode source-reference data))
   :owner :identity
   :metadata (list :category :domain-snapshot
                   :entity-kind source-reference
                   :redaction-policy :credential-references-redacted
                   :description
                   (format nil "RFC-0023 identity snapshot ~A" source-reference))
   :replace t))

(defun register-identity-persistence-codecs
    (&optional (registry (current-persistence-codec-registry)))
  "Register identity event and snapshot codecs in REGISTRY."
  (dolist (event-type +identity-event-types+)
    (register-persistence-event-codec
     registry
     :type event-type
     :version 1
     :encoder #'%identity-event-encode
     :decoder #'%identity-event-decode
     :owner :identity
     :metadata (list :category :identity-event
                     :redaction-policy :credential-references-redacted)
     :replace t))
  (dolist (source-reference '("identity-record"
                              "tenant-record"
                              "delegation-record"
                              "trust-record"
                              "federation-record"
                              "identity-mapping"))
    (%register-identity-snapshot-codec registry source-reference))
  registry)

(register-identity-persistence-codecs (current-persistence-codec-registry))
