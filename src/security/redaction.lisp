(in-package #:ailh-security)

;;; Sensitive-data redaction shared by audit records and persistence codecs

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
