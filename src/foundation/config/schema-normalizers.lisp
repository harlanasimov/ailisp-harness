(in-package #:ailh-config)

;;; Normalizers

(defun config-normalize-keyword (value &optional choices)
  "Normalize VALUE to a keyword, optionally requiring membership in CHOICES.

Strings/symbols are uppercased with underscores converted to hyphens."
  (let ((keyword
          (cond
            ((keywordp value) value)
            ((and (stringp value) (plusp (length value)))
             (intern (string-upcase (substitute #\- #\_ value)) :keyword))
            ((and (symbolp value) value)
             (intern (string-upcase
                      (substitute #\- #\_ (symbol-name value)))
                     :keyword))
            (t nil))))
    (when (and choices (not (member keyword choices :test #'eq)))
      (error 'invalid-configuration
             :reason (format nil "Value ~S must be one of ~{~S~^, ~}."
                             value choices)))
    keyword))

(defun config-normalize-http-url (value &key allow-nil)
  "Validate VALUE as an absolute http(s) URL, or NIL when ALLOW-NIL."
  (when (and (null value) allow-nil)
    (return-from config-normalize-http-url nil))
  (unless (and (stringp value)
               (plusp (length value))
               (or (uiop:string-prefix-p "http://" (string-downcase value))
                   (uiop:string-prefix-p "https://" (string-downcase value)))
               (not (find #\Space value))
               (not (find #\Tab value))
               (not (find #\Newline value))
               (not (find #\Return value))
               (not (find #\Null value)))
    (error 'invalid-configuration
           :reason (format nil "Expected an absolute http:// or https:// URL, got ~S." value)))
  value)

(defun config-normalize-env-var-name (value &key allow-nil)
  "Validate VALUE as an environment variable name, or NIL when ALLOW-NIL."
  (when (and (null value) allow-nil)
    (return-from config-normalize-env-var-name nil))
  (unless (and (stringp value)
               (plusp (length value))
               (or (alpha-char-p (char value 0))
                   (char= (char value 0) #\_))
               (every (lambda (character)
                        (or (alphanumericp character)
                            (char= character #\_)))
                      value))
    (error 'invalid-configuration
           :reason (format nil "Environment variable name is invalid: ~S." value)))
  value)

(defun config-normalize-domain-list (value)
  "Normalize a list of domain names, lowercasing and de-duplicating entries."
  (unless (or (null value) (%proper-list-p value))
    (error 'invalid-configuration
           :reason (format nil "Expected a list of domains, got ~S." value)))
  (let ((result '()))
    (dolist (item value (nreverse result))
      (unless (and (stringp item) (plusp (length item)))
        (error 'invalid-configuration
               :reason (format nil "Domain entries must be non-empty strings, got ~S." item)))
      (let* ((lower (string-downcase (string-trim '(#\Space #\Tab) item)))
             (domain (string-left-trim "." lower)))
        (unless (and (plusp (length domain))
                     (not (find #\/ domain))
                     (not (find #\: domain))
                     (not (find #\Space domain))
                     (not (find #\Tab domain))
                     (not (find #\Newline domain))
                     (not (find #\Return domain))
                     (not (find #\Null domain)))
          (error 'invalid-configuration
                 :reason (format nil "Invalid domain ~S." item)))
        (unless (member domain result :test #'string=)
          (push domain result))))))

(defun config-normalize-path-or-path-list (value)
  "Validate VALUE as a path/string or a proper list of paths/strings."
  (cond
    ((or (and (stringp value) (plusp (length value))) (pathnamep value))
     value)
    ((and (%proper-list-p value)
          (every (lambda (item)
                   (or (and (stringp item) (plusp (length item)))
                       (pathnamep item)))
                 value))
     value)
    (t
     (error 'invalid-configuration
            :reason (format nil "Expected a path or list of paths, got ~S." value)))))

(defun config-normalize-safe-relative-directory (value)
  "Validate VALUE as a safe workspace-relative directory string."
  (unless (and (stringp value) (plusp (length value))
               (<= (length value) 256)
               (not (position #\Null value)))
    (error 'invalid-configuration
           :reason (format nil "Expected a non-empty relative path string, got ~S." value)))
  (let ((parts (remove "" (uiop:split-string value :separator '(#\\ #\/))
                       :test #'string=)))
    (when (or (zerop (length parts))
              (member ".." parts :test #'string=)
              (member "." parts :test #'string=))
      (error 'invalid-configuration
             :reason (format nil "Path must not contain . or .. components: ~S." value)))
    (let ((joined (format nil "~{~A~^/~}" parts)))
      (when (or (zerop (length joined))
                (and (plusp (length value)) (char= (char value 0) #\/)))
        (error 'invalid-configuration
               :reason (format nil "Path must be relative under the workspace: ~S." value)))
      joined)))
