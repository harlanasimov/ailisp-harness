(in-package #:lisp-harness.integrations)

(defparameter +mcp-protocol-version+ "2025-03-26"
  "Preferred MCP protocol version sent during initialization.")

(defparameter +mcp-supported-protocol-versions+
  '("2025-03-26" "2024-11-05")
  "MCP protocol versions accepted during negotiation.")

(defparameter +integration-max-result-bytes+ (* 4 1024 1024)
  "Hard upper bound for external textual payloads accepted by integrations.")

(defparameter +integration-default-timeout+ 30
  "Default timeout in seconds for external MCP/LSP requests.")

(defun %proper-list-p (object)
  (let ((slow object) (fast object))
    (loop
      (cond ((null fast) (return t))
            ((not (consp fast)) (return nil)))
      (setf fast (cdr fast))
      (cond ((null fast) (return t))
            ((not (consp fast)) (return nil)))
      (setf fast (cdr fast) slow (cdr slow))
      (when (eq slow fast) (return nil)))))

(defun %plist-p (object)
  (and (%proper-list-p object) (evenp (length object))))

(defun %data-error (control &rest arguments)
  (error 'data-validation-error
         :reason (apply #'format nil control arguments)))

(defun %utf8-length (text)
  (unless (stringp text)
    (%data-error "Expected a string, got ~S." (type-of text)))
  #+sbcl
  (length (sb-ext:string-to-octets text :external-format :utf-8))
  #-sbcl
  (length text))

(defun %ensure-payload-size (text max-bytes context)
  (when (> (%utf8-length text) max-bytes)
    (error 'integration-payload-too-large
           :reason (format nil "~A exceeds the ~D byte integration limit (~D bytes)."
                           context max-bytes (%utf8-length text))))
  text)

(defun %decode-json (text)
  (unless (stringp text)
    (%data-error "JSON input must be a string, got ~S." (type-of text)))
  (handler-case
      (json-decode text)
    (json-error (condition)
      (%data-error "Malformed JSON: ~A" (json-error-message condition)))
    (error (condition)
      (%data-error "Malformed JSON: ~A" condition))))

(defun %encode-json (value)
  (handler-case
      (json-encode value)
    (json-error (condition)
      (%data-error "Could not encode JSON: ~A" (json-error-message condition)))
    (error (condition)
      (%data-error "Could not encode JSON: ~A" condition))))

(defun %json-object-entries-plist (object)
  (json-object-entries object))

(defun %json-object-required (object key context)
  (check-type object <json-object>)
  (unless (json-object-has-key-p object key)
    (%data-error "~A is missing required JSON field ~S." context key))
  (json-object-get object key))

(defun %json-object-optional (object key default)
  (check-type object <json-object>)
  (if (json-object-has-key-p object key)
      (json-object-get object key)
      default))

(defun %json-string (value context &key allow-empty)
  (unless (and (stringp value)
               (or allow-empty (plusp (length value))))
    (%data-error "~A must be a ~:[non-empty ~;~]string." context allow-empty))
  value)

(defun %json-integer (value context)
  (unless (integerp value)
    (%data-error "~A must be an integer, got ~S." context value))
  value)

(defun %json-object (value context)
  (unless (json-object-p value)
    (%data-error "~A must be a JSON object, got ~S." context value))
  value)

(defun %json-array (value context)
  (unless (json-array-p value)
    (%data-error "~A must be a JSON array, got ~S." context value))
  value)

(defun %json->data (value &optional (depth 0))
  "Convert JSON values to safe readable Lisp data for diagnostics."
  (handler-case
      (json-value->lisp value
                        :key-function (lambda (key)
                                        (intern (string-upcase key) :keyword))
                        :true-value t
                        :false-value nil
                        :null-value nil
                        :depth depth
                        :max-depth 64)
    (json-schema-error (condition)
      (%data-error "~A" (json-schema-error-reason condition)))))

(defun %data->json (value)
  "Convert simple Lisp data to JSON values for requests/tests."
  (lisp-value->json value
                    :key-function (lambda (key)
                                    (json-key->string key :underscore-p nil))
                    :plist-predicate #'json-plist-with-symbol-keys-p
                    :true-value :true
                    :nil-value :null
                    :preserve-json-keywords-p t))

(defun %json-null-p (value)
  (json-null-p value))

(defun %schema-field (schema key &optional default)
  (schema-field schema key default))

(defun %json-boolean-p (value)
  (json-boolean-p value))

(defun %json-type-matches-p (type value)
  (json-type-matches-p type value))

(defun %schema-type-list (schema)
  (handler-case (schema-type-list schema)
    (json-schema-error (condition)
      (%data-error "~A" (json-schema-error-reason condition)))))

(defun %schema-single-type (schema)
  (handler-case (schema-single-type schema)
    (json-schema-error (condition)
      (%data-error "~A" (json-schema-error-reason condition)))))

(defun %schema-cl-type (schema)
  (handler-case (schema-cl-type schema)
    (json-schema-error (condition)
      (%data-error "~A" (json-schema-error-reason condition)))))

(defun %schema-property-keyword (name)
  (handler-case (schema-property-keyword name)
    (json-schema-error (condition)
      (%data-error "~A" (json-schema-error-reason condition)))))

(defun %schema-properties (schema)
  (handler-case (schema-properties schema)
    (json-schema-error (condition)
      (%data-error "~A" (json-schema-error-reason condition)))))

(defun %schema-property-description (schema)
  (schema-property-description schema))

(defun %schema-default-present-p (schema)
  (schema-default-present-p schema))

(defun %json->cl-default (value)
  (handler-case (json->cl-default value)
    (json-schema-error (condition)
      (%data-error "~A" (json-schema-error-reason condition)))))

(defun %json-equal-p (left right)
  (json-equal-p left right))

(defun %validate-json-schema-value (schema value &key (path "$") (depth 0))
  (handler-case (validate-json-schema-value schema value :path path :depth depth)
    (json-schema-error (condition)
      (%data-error "~A" (json-schema-error-reason condition)))))

(defun %cl-value->json (value schema &optional (depth 0))
  (handler-case (cl-value->json value schema depth)
    (json-schema-error (condition)
      (%data-error "~A" (json-schema-error-reason condition)))))

(defun %tool-args->json (arguments schema)
  (handler-case (tool-args->json arguments schema)
    (json-schema-error (condition)
      (%data-error "~A" (json-schema-error-reason condition)))))

(defun %pathname->file-uri (pathname)
  (let* ((canonical (handler-case (truename pathname)
                      (error (condition)
                        (error 'invalid-integration-config
                               :reason (format nil "Path ~S cannot be resolved: ~A"
                                               pathname condition)))))
         (path (namestring canonical))
         (octets (sb-ext:string-to-octets path :external-format :utf-8)))
    (with-output-to-string (out)
      (write-string "file://" out)
      (loop for byte across octets
            for char = (code-char byte)
            do (if (or (and (>= byte (char-code #\A)) (<= byte (char-code #\Z)))
                       (and (>= byte (char-code #\a)) (<= byte (char-code #\z)))
                       (and (>= byte (char-code #\0)) (<= byte (char-code #\9)))
                       (member char '(#\- #\. #\_ #\~ #\/) :test #'char=))
                   (write-char char out)
                   (format out "%~2,'0X" byte))))))

(defun %url-decode-octets (text)
  (let ((octets (make-array 0 :element-type '(unsigned-byte 8)
                              :adjustable t :fill-pointer 0))
        (index 0)
        (length (length text)))
    (loop while (< index length)
          for char = (char text index)
          do (cond
               ((char= char #\%)
                (when (> (+ index 2) (1- length))
                  (%data-error "Invalid percent escape in URI ~S." text))
                (let ((high (digit-char-p (char text (1+ index)) 16))
                      (low (digit-char-p (char text (+ index 2)) 16)))
                  (unless (and high low)
                    (%data-error "Invalid percent escape in URI ~S." text))
                  (vector-push-extend (+ (* high 16) low) octets))
                (incf index 3))
               (t
                (let ((octet (char-code char)))
                  (when (> octet 127)
                    (%data-error "Unescaped non-ASCII character in URI ~S." text))
                  (vector-push-extend octet octets))
                (incf index))))
    octets))

(defun %file-uri->pathname (uri)
  (unless (and (stringp uri)
               (uiop:string-prefix-p "file://" uri))
    (%data-error "Expected a file:// URI, got ~S." uri))
  (let ((rest (subseq uri (length "file://"))))
    (unless (and (plusp (length rest)) (char= (char rest 0) #\/))
      (%data-error "File URI must use an absolute local path: ~S." uri))
    (let* ((octets (%url-decode-octets rest))
           (path (handler-case (sb-ext:octets-to-string octets :external-format :utf-8)
                   (error (condition)
                     (%data-error "Invalid UTF-8 in file URI ~S: ~A" uri condition)))))
      (when (position #\Null path)
        (%data-error "File URI must not contain NUL characters."))
      (handler-case (pathname path)
        (error (condition)
          (%data-error "Invalid file URI path ~S: ~A" uri condition))))))

(defun %canonical-directory (designator context)
  (unless (or (stringp designator) (pathnamep designator))
    (error 'invalid-integration-config
           :reason (format nil "~A must be a string or pathname, got ~S."
                           context designator)))
  (handler-case
      (let ((pathname (uiop:ensure-directory-pathname designator)))
        (unless (eq :absolute (first (pathname-directory pathname)))
          (error 'invalid-integration-config
                 :reason (format nil "~A must be an absolute directory path, got ~S."
                                 context designator)))
        (let ((true (truename pathname)))
          (when (pathname-name true)
            (error 'invalid-integration-config
                   :reason (format nil "~A must be a directory: ~S." context designator)))
          (uiop:ensure-directory-pathname true)))
    (invalid-integration-config (condition) (error condition))
    (error (condition)
      (error 'invalid-integration-config
             :reason (format nil "~A is not an existing directory ~S: ~A"
                             context designator condition)))))

(defun %pathname-under-directory-p (pathname directory)
  (let ((target-directory (pathname-directory pathname))
        (root-directory (pathname-directory directory)))
    (and (listp target-directory)
         (listp root-directory)
         (>= (length target-directory) (length root-directory))
         (equal (subseq target-directory 0 (length root-directory))
                root-directory))))

(defun %canonical-existing-file (path context)
  (unless (or (stringp path) (pathnamep path))
    (error 'invalid-integration-config
           :reason (format nil "~A must be a string or pathname, got ~S." context path)))
  (handler-case
      (let ((pathname (pathname path)))
        (unless (eq :absolute (first (pathname-directory pathname)))
          (error 'invalid-integration-config
                 :reason (format nil "~A must be an absolute path, got ~S." context path)))
        (let* ((probe (probe-file pathname))
               (true (and probe (truename probe))))
          (unless (and true (pathname-name true))
            (error 'invalid-integration-config
                   :reason (format nil "~A does not exist or is not a regular file: ~S."
                                   context path)))
          true))
    (invalid-integration-config (condition) (error condition))
    (error (condition)
      (error 'invalid-integration-config
             :reason (format nil "Invalid ~A ~S: ~A" context path condition)))))

(defun %normalize-environment (environment)
  (let ((entries (or environment (list (cons :lang "C")))))
    (unless (listp entries)
      (error 'invalid-integration-config
             :reason "Integration :ENVIRONMENT must be an alist of (KEYWORD . STRING)."))
    (dolist (entry entries)
      (unless (and (consp entry)
                   (keywordp (car entry))
                   (stringp (cdr entry))
                   (not (position #\Null (cdr entry))))
        (error 'invalid-integration-config
               :reason (format nil "Invalid environment entry ~S (expected (KEYWORD . STRING))."
                               entry))))
    entries))

(defun %validate-string-list (value context &key allow-empty)
  (let ((items (cond ((null value) '())
                     ((stringp value) nil)
                     ((%proper-list-p value) value)
                     (t nil))))
    (when (null items)
      (if (null value)
          (setf items '())
          (error 'invalid-integration-config
                 :reason (format nil "~A must be a list of strings, got ~S." context value))))
    (dolist (item items)
      (unless (and (stringp item)
                   (not (position #\Null item))
                   (or allow-empty (not (string= item ""))))
        (error 'invalid-integration-config
               :reason (format nil "~A entries must be ~:[non-empty ~;~]strings without NUL, got ~S."
                               context allow-empty item))))
    items))

(defun %validate-header-alist (headers)
  (let ((entries (or headers '())))
    (unless (%proper-list-p entries)
      (error 'invalid-integration-config
             :reason "HTTP headers must be an alist of (STRING . STRING)."))
    (dolist (entry entries)
      (unless (and (consp entry)
                   (stringp (car entry))
                   (plusp (length (car entry)))
                   (stringp (cdr entry))
                   (not (position #\Newline (car entry)))
                   (not (position #\Return (car entry)))
                   (not (position #\Newline (cdr entry)))
                   (not (position #\Return (cdr entry))))
        (error 'invalid-integration-config
               :reason (format nil "Invalid HTTP header entry ~S." entry))))
    (mapcar (lambda (entry) (cons (copy-seq (car entry)) (copy-seq (cdr entry))))
            entries)))

(defun %cancellation-requested-p (token)
  (cond
    ((null token) nil)
    (t
     (handler-case
         (not (null (tool-cancellation-requested-p token)))
       (error () t)))))

(defun %deadline-from-timeout (timeout)
  (when timeout
    (+ (get-internal-real-time)
       (round (* timeout internal-time-units-per-second)))))

(defun %deadline-expired-p (deadline)
  (and deadline (>= (get-internal-real-time) deadline)))

(defun %base64-encode-string (text)
  "Encode TEXT's UTF-8 octets as standard base64 without line breaks."
  (let* ((octets (sb-ext:string-to-octets text :external-format :utf-8))
         (alphabet "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/")
         (length (length octets)))
    (with-output-to-string (out)
      (loop for index from 0 below length by 3
            do (let* ((b0 (aref octets index))
                      (b1 (if (< (1+ index) length) (aref octets (1+ index)) 0))
                      (b2 (if (< (+ index 2) length) (aref octets (+ index 2)) 0))
                      (n (logior (ash b0 16) (ash b1 8) b2)))
                 (write-char (char alphabet (ldb (byte 6 18) n)) out)
                 (write-char (char alphabet (ldb (byte 6 12) n)) out)
                 (write-char (if (< (1+ index) length)
                                 (char alphabet (ldb (byte 6 6) n))
                                 #\=)
                             out)
                 (write-char (if (< (+ index 2) length)
                                 (char alphabet (ldb (byte 6 0) n))
                                 #\=)
                             out))))))

(defun %form-urlencode (text)
  "Percent-encode TEXT as UTF-8 application/x-www-form-urlencoded data."
  (let ((octets (sb-ext:string-to-octets text :external-format :utf-8)))
    (with-output-to-string (out)
      (loop for byte across octets
            for char = (code-char byte)
            do (if (or (and (>= byte (char-code #\A)) (<= byte (char-code #\Z)))
                       (and (>= byte (char-code #\a)) (<= byte (char-code #\z)))
                       (and (>= byte (char-code #\0)) (<= byte (char-code #\9)))
                       (member char '(#\- #\. #\_ #\~) :test #'char=))
                   (write-char char out)
                   (format out "%~2,'0X" byte))))))

(defun %json-boolean-true-p (value)
  (or (eq value t) (eq value :true)))
