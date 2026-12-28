(in-package #:ailh-security)

;;; Security-owned persistence codec registrations

(defun %security-sensitive-key-p (key)
  (when key
    (let ((name (string-upcase (symbol-name key))))
      (or (search "SECRET" name)
          (search "TOKEN" name)
          (search "PASSWORD" name)
          (search "API-KEY" name)
          (search "APIKEY" name)
          (search "AUTHORIZATION" name)
          (search "CREDENTIAL" name)
          (search "PRIVATE-KEY" name)))))

(defun %security-proper-list-p (value)
  (and (listp value)
       (handler-case (progn (length value) t)
         (type-error () nil))))

(defun %security-safe-data-p (value)
  (cond
    ((null value) t)
    ((member value '(t) :test #'eq) t)
    ((or (keywordp value) (and (symbolp value) value)) t)
    ((or (stringp value) (realp value) (characterp value)) t)
    ((and (vectorp value) (not (stringp value)))
     (every #'%security-safe-data-p value))
    ((consp value)
     (and (%security-proper-list-p value)
          (every #'%security-safe-data-p value)))
    (t nil)))

(defun %security-redact-value (value &optional key)
  (cond
    ((and key (%security-sensitive-key-p key)) "[REDACTED]")
    ((null value) nil)
    ((or (keywordp value) (symbolp value)
         (realp value) (characterp value))
     value)
    ((stringp value) (copy-seq value))
    ((and (vectorp value) (not (stringp value)))
     (map 'list #'%security-redact-value value))
    ((consp value)
     (if (%proper-plist-p value)
         (loop for (entry-key entry-value) on value by #'cddr
               append (list entry-key
                            (%security-redact-value entry-value entry-key)))
         (mapcar #'%security-redact-value value)))
    (t (princ-to-string value))))

(defun %security-remove-plist-key (plist key)
  (let ((result '()))
    (loop for (entry-key entry-value) on plist by #'cddr
          unless (eq entry-key key)
            do (setf result (append result (list entry-key entry-value))))
    result))

(defun %security-manager-data (manager)
  (list :name (security-manager-name manager)
        :policy-ids (mapcar #'security-policy-id (security-manager-policies manager))))

(defun %security-approval-request-data (request)
  (list :request (%security-redact-value
                  (security-request-data (security-approval-request-request request)))
        :decision (%security-redact-value
                   (policy-decision-data (security-approval-request-decision request)))
        :context (%security-redact-value (security-approval-request-context request))
        :metadata (%security-redact-value (security-approval-request-metadata request))
        :correlation-id (security-approval-request-correlation-id request)))

(defun %security-event-payload-encode (payload)
  (unless (and (%security-proper-list-p payload)
               (evenp (length payload))
               (loop for (key nil) on payload by #'cddr always (keywordp key)))
    (error 'invalid-security-pipeline
           :reason (format nil "Security event payload must be a property list, got ~S."
                           payload)))
  (loop for (key value) on payload by #'cddr
        append
        (list
         key
         (case key
           (:manager
            (if (typep value 'security-manager)
                (%security-manager-data value)
                (%security-redact-value value key)))
           (:request
            (cond
              ((typep value 'security-request)
               (%security-redact-value (security-request-data value)))
              ((typep value 'security-approval-request)
               (%security-approval-request-data value))
              (t (%security-redact-value value key))))
           (:decision
            (if (typep value 'policy-decision)
                (%security-redact-value (policy-decision-data value))
                (%security-redact-value value key)))
           (otherwise (%security-redact-value value key))))))

(defun %security-event-payload-decode (data)
  (unless (and (%security-proper-list-p data)
               (evenp (length data))
               (%security-safe-data-p data))
    (error 'invalid-security-pipeline
           :reason (format nil "Stored security event payload must be a safe property list, got ~S."
                           data)))
  (%security-redact-value data))

(defun %security-audit-record-snapshot-data (record)
  (check-type record security-audit-record)
  (%security-redact-value (security-audit-record-data record)))

(defun %security-audit-record-from-snapshot-data (data)
  (unless (and (%security-proper-list-p data)
               (evenp (length data))
               (%security-safe-data-p data))
    (error 'invalid-security-pipeline
           :reason (format nil "Security audit snapshot data must be a safe property list, got ~S."
                           data)))
  (let ((approval (%security-remove-plist-key (getf data :approval) :status)))
    (make-instance 'security-audit-record
                   :correlation-id (getf data :correlation-id)
                   :timestamp (getf data :timestamp)
                   :request-data (getf data :request)
                   :authorization-data (getf data :authorization)
                   :decision-data (getf data :decision)
                   :governance-results (getf data :governance-results)
                   :approval approval
                   :constraints (getf data :constraints)
                   :outcome (getf data :outcome)
                   :reason (getf data :reason))))

(defun register-security-persistence-codecs
    (&optional (registry (current-persistence-codec-registry)))
  "Register security audit snapshot and durable event codecs in REGISTRY."
  (register-persistence-snapshot-codec
   registry
   :source-reference "security-audit-record"
   :version 1
   :encoder #'%security-audit-record-snapshot-data
   :decoder #'%security-audit-record-from-snapshot-data
   :owner :security
   :metadata (list :category :domain-snapshot
                   :entity-kind :security-audit-record
                   :redaction-policy :sensitive-data-redacted
                   :description "Correlated security audit record snapshot")
   :replace t)
  (dolist (event-type '(:security/policy
                        :security/approval))
    (register-persistence-event-codec
     registry
     :type event-type
     :version 1
     :encoder #'%security-event-payload-encode
     :decoder #'%security-event-payload-decode
     :owner :security
     :metadata (list :category :security-event
                     :redaction-policy :sensitive-data-redacted)
     :replace t))
  registry)

(register-security-persistence-codecs (current-persistence-codec-registry))
