(in-package #:ailh-memory)

(defparameter +memory-redacted-event-keys+
  '(:content :memory-content :raw-content :title :secret :password :token
    :credential :credential-value))

(defparameter +memory-snapshot-sources+
  '("memory-record"
    "memory-scope"
    "memory-acl"
    "memory-provenance"
    "memory-entity"
    "memory-relation"
    "memory-embedding"
    "memory-version"
    "memory-snapshot"))

(defun %memory-sanitize-event-value (value)
  (cond
    ((%plist-p value)
     (let ((result '()))
       (loop for (key item) on value by #'cddr
             unless (member key +memory-redacted-event-keys+ :test #'eq)
               do (setf (getf result key)
                        (%memory-sanitize-event-value item)))
       result))
    ((and (%proper-list-p value) (consp value))
     (mapcar #'%memory-sanitize-event-value value))
    ((stringp value) (copy-seq value))
    (t value)))

(defun %memory-event-encode (payload)
  (handler-case
      (let ((safe (%require-safe-data payload :what "Memory event payload")))
        (%memory-sanitize-event-value safe))
    (memory-error (condition)
      (error 'memory-serialization-error
             :reason (format nil "Cannot encode memory event payload: ~A" condition)))))

(defun %memory-event-decode (data)
  (handler-case
      (let ((safe (%require-safe-data data :what "Stored memory event payload")))
        (%memory-sanitize-event-value safe))
    (memory-error (condition)
      (error 'memory-serialization-error
             :reason (format nil "Cannot decode memory event payload: ~A" condition)))))

(defun %memory-snapshot-encode (value)
  (handler-case
      (cond
        ((typep value 'memory-record) (memory-record-to-plist value))
        ((typep value 'memory-scope) (memory-scope-to-plist value))
        ((typep value 'memory-acl) (memory-acl-to-plist value))
        ((typep value 'memory-provenance) (memory-provenance-to-plist value))
        ((typep value 'knowledge-entity) (knowledge-entity-to-plist value))
        ((typep value 'knowledge-relation) (knowledge-relation-to-plist value))
        ((typep value 'embedding-reference)
         (embedding-reference-to-plist value))
        ((typep value 'memory-version) (memory-version-to-plist value))
        ((%plist-p value) (%copy-safe-data value))
        (t (error 'memory-serialization-error
                  :reason (format nil "Unsupported memory snapshot value ~S."
                                  value))))
    (memory-error (condition)
      (if (typep condition 'memory-serialization-error)
          (error condition)
          (error 'memory-serialization-error
                 :reason (format nil "Cannot encode memory snapshot: ~A" condition))))))

(defun %memory-snapshot-decode (source data)
  (handler-case
      (progn
        (unless (%plist-p data)
          (error 'memory-serialization-error
                 :reason "Stored memory snapshot must be a property list."))
        (cond
          ((string= source "memory-record") (memory-record-from-plist data))
          ((string= source "memory-scope") (memory-scope-from-plist data))
          ((string= source "memory-acl") (memory-acl-from-plist data))
          ((string= source "memory-provenance") (memory-provenance-from-plist data))
          ((string= source "memory-entity") (knowledge-entity-from-plist data))
          ((string= source "memory-relation") (knowledge-relation-from-plist data))
          ((string= source "memory-embedding") (embedding-reference-from-plist data))
          ((string= source "memory-version") (memory-version-from-plist data))
          ((string= source "memory-snapshot") (%copy-safe-data data))
          (t (error 'memory-serialization-error
                    :reason (format nil "Unknown memory snapshot source ~S."
                                    source)))))
    (memory-error (condition)
      (if (typep condition 'memory-serialization-error)
          (error condition)
          (error 'memory-serialization-error
                 :reason (format nil "Cannot decode memory snapshot ~A: ~A"
                                 source condition))))))

(defun register-memory-persistence-codecs
    (&optional (registry (current-persistence-codec-registry)))
  "Register RFC-0013 memory event and snapshot codecs in REGISTRY."
  (dolist (event-type +memory-event-types+)
    (register-persistence-event-codec
     registry
     :type event-type
     :version 1
     :encoder #'%memory-event-encode
     :decoder #'%memory-event-decode
     :owner :memory
     :metadata (list :category :memory-event
                     :redaction-policy :content-redacted)
     :replace t))
  (dolist (source +memory-snapshot-sources+)
    (register-persistence-snapshot-codec
     registry
     :source-reference source
     :version 1
     :encoder #'%memory-snapshot-encode
     :decoder (lambda (data)
                (%memory-snapshot-decode source data))
     :owner :memory
     :metadata (list :category :domain-snapshot
                     :entity-kind source
                     :redaction-policy :sensitive-content-redacted
                     :description
                     (format nil "RFC-0013 memory snapshot ~A" source))
     :replace t))
  registry)

(register-memory-persistence-codecs (current-persistence-codec-registry))
