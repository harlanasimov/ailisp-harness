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
  (when (> depth 64)
    (%data-error "JSON nesting depth exceeds 64."))
  (cond
    ((json-object-p value)
     (loop for (key . item) in (json-object-entries value)
           append (list (intern (string-upcase key) :keyword)
                        (%json->data item (1+ depth)))))
    ((json-array-p value)
     (mapcar (lambda (item) (%json->data item (1+ depth)))
             (json-array-items value)))
    ((eq value :true) t)
    ((eq value :false) nil)
    ((eq value :null) nil)
    ((or (stringp value) (numberp value)) value)
    (t value)))

(defun %data->json (value)
  "Convert simple Lisp data to JSON values for requests/tests."
  (cond
    ((json-object-p value) value)
    ((json-array-p value) value)
    ((stringp value) value)
    ((numberp value) value)
    ((eq value t) :true)
    ((eq value :true) :true)
    ((eq value :false) :false)
    ((eq value :null) :null)
    ((null value) :null)
    ((keywordp value) (string-downcase (symbol-name value)))
    ((symbolp value) (string-downcase (symbol-name value)))
    ((and (%proper-list-p value)
          (evenp (length value))
          (loop for (key nil) on value by #'cddr always (symbolp key)))
     (make-json-object
      (loop for (key item) on value by #'cddr
            collect (cons (string-downcase (symbol-name key))
                          (%data->json item)))))
    ((%proper-list-p value)
     (make-json-array (mapcar #'%data->json value)))
    ((vectorp value)
     (make-json-array (map 'list #'%data->json value)))
    (t (princ-to-string value))))

(defun %json-null-p (value)
  (or (null value) (eq value :null)))

(defun %schema-field (schema key &optional default)
  (if schema
      (json-object-get schema key default)
      default))

(defun %json-boolean-p (value)
  (member value '(:true :false t nil) :test #'eq))

(defun %json-type-matches-p (type value)
  (cond
    ((string= type "object") (json-object-p value))
    ((string= type "array") (json-array-p value))
    ((string= type "string") (stringp value))
    ((string= type "integer") (integerp value))
    ((string= type "number") (and (realp value)
                                  (or (not (floatp value))
                                      #+sbcl (not (or (sb-ext:float-nan-p value)
                                                      (sb-ext:float-infinity-p value)))
                                      #-sbcl t)))
    ((string= type "boolean") (member value '(:true :false) :test #'eq))
    ((string= type "null") (eq value :null))
    (t nil)))

(defun %schema-type-list (schema)
  (when schema
    (%json-object schema "JSON schema")
    (when (json-object-has-key-p schema "type")
      (let ((type (json-object-get schema "type")))
        (cond
          ((stringp type) (list type))
          ((json-array-p type)
           (let ((items (json-array-items type)))
             (unless (and items (every #'stringp items))
               (%data-error "JSON schema type array must contain strings."))
             items))
          (t (%data-error "JSON schema type must be a string or array of strings.")))))))

(defun %schema-single-type (schema)
  (let ((types (%schema-type-list schema)))
    (or (find-if (lambda (type) (not (string= type "null"))) types)
        (first types))))

(defun %schema-cl-type (schema)
  (let ((type (%schema-single-type schema)))
    (cond
      ((null type) t)
      ((string= type "string") 'string)
      ((string= type "integer") 'integer)
      ((string= type "number") 'real)
      ((string= type "boolean") '(member t nil))
      ((string= type "array") 'list)
      ((string= type "object") 'list)
      ((string= type "null") 'null)
      (t t))))

(defun %schema-property-keyword (name)
  (unless (and (stringp name) (plusp (length name)))
    (%data-error "Schema property name must be a non-empty string, got ~S." name))
  (intern (string-upcase name) :keyword))

(defun %schema-properties (schema)
  "Return (values entries required-names) for SCHEMA.

ENTRIES is a list of (name . subschema) in declaration order. Subschemas are
JSON objects (or empty schemas when absent)."
  (if (null schema)
      (values '() '())
      (progn
        (%json-object schema "JSON schema")
        (let ((properties (json-object-get schema "properties" nil))
              (required (json-object-get schema "required" nil)))
          (let ((entries '()))
            (when properties
              (%json-object properties "Schema properties")
              (dolist (entry (json-object-entries properties))
                (let ((name (car entry))
                      (subschema (cdr entry)))
                  (unless (and (stringp name) (plusp (length name)))
                    (%data-error "Schema property name must be a non-empty string."))
                  (when subschema
                    (%json-object subschema
                                  (format nil "Schema for property ~S" name)))
                  (push (cons name subschema) entries))))
            (setf entries (nreverse entries))
            (let ((required-names
                    (cond
                      ((null required) '())
                      ((json-array-p required)
                       (let ((items (json-array-items required)))
                         (unless (every #'stringp items)
                           (%data-error "Schema required entries must be strings."))
                         items))
                      (t
                       (%data-error "Schema required must be a JSON array of strings.")))))
              (dolist (name required-names)
                (unless (assoc name entries :test #'string=)
                  (%data-error "Schema required property ~S is not declared in properties." name)))
              (let ((seen '()))
                (dolist (entry entries)
                  (let ((keyword (%schema-property-keyword (car entry))))
                    (when (member keyword seen :test #'eq)
                      (%data-error "Schema properties map to duplicate tool parameter ~S."
                                   keyword))
                    (push keyword seen))))
              (values entries required-names)))))))

(defun %schema-property-description (schema)
  (if (and schema (json-object-has-key-p schema "description"))
      (let ((description (json-object-get schema "description")))
        (if (stringp description) description ""))
      ""))

(defun %schema-default-present-p (schema)
  (and schema (json-object-has-key-p schema "default")))

(defun %json->cl-default (value)
  (cond
    ((json-object-p value)
     (loop for (key . item) in (json-object-entries value)
           append (list (%schema-property-keyword key) (%json->cl-default item))))
    ((json-array-p value)
     (mapcar #'%json->cl-default (json-array-items value)))
    ((eq value :true) t)
    ((eq value :false) nil)
    ((eq value :null) nil)
    ((or (stringp value) (numberp value)) value)
    (t value)))

(defun %json-equal-p (left right)
  (cond
    ((and (numberp left) (numberp right)) (= left right))
    ((and (stringp left) (stringp right)) (string= left right))
    ((and (eq left :true) (eq right :true)) t)
    ((and (eq left :false) (eq right :false)) t)
    ((and (eq left :null) (eq right :null)) t)
    (t (equal left right))))

(defun %validate-json-schema-value (schema value &key (path "$") (depth 0))
  "Validate JSON VALUE against the supported JSON Schema subset in SCHEMA."
  (when (> depth 64)
    (%data-error "JSON schema validation depth exceeded at ~A." path))
  (when schema
    (%json-object schema (format nil "Schema at ~A" path))
    (let ((types (%schema-type-list schema)))
      (when (and types
                 (not (some (lambda (type) (%json-type-matches-p type value))
                            types)))
        (%data-error "Value at ~A does not match schema type ~S." path types)))
    (when (json-object-has-key-p schema "enum")
      (let ((enum (%schema-field schema "enum")))
        (%json-array enum (format nil "Schema enum at ~A" path))
        (unless (some (lambda (candidate)
                        (%json-equal-p candidate value))
                      (json-array-items enum))
          (%data-error "Value at ~A is not in the schema enum." path))))
    (cond
      ((json-object-p value)
       (let ((properties (%schema-field schema "properties" nil))
             (required (%schema-field schema "required" nil))
             (additional (%schema-field schema "additionalProperties" :missing)))
         (when required
           (%json-array required (format nil "Schema required at ~A" path))
           (dolist (name (json-array-items required))
             (unless (and (stringp name)
                          (json-object-has-key-p value name))
               (%data-error "Object at ~A is missing required field ~S." path name))))
         (when properties
           (%json-object properties (format nil "Schema properties at ~A" path)))
         (dolist (entry (json-object-entries value))
           (let* ((name (car entry))
                  (item (cdr entry))
                  (property-schema
                    (and properties
                         (json-object-get properties name nil))))
             (cond
               (property-schema
                (%validate-json-schema-value
                 property-schema item
                 :path (format nil "~A.~A" path name)
                 :depth (1+ depth)))
               ((eq additional :false)
                (%data-error "Object at ~A has disallowed additional property ~S."
                             path name))
               ((json-object-p additional)
                (%validate-json-schema-value
                 additional item
                 :path (format nil "~A.~A" path name)
                 :depth (1+ depth))))))))
      ((json-array-p value)
       (let ((items (%schema-field schema "items" nil))
             (min-items (%schema-field schema "minItems" nil))
             (max-items (%schema-field schema "maxItems" nil))
             (array (json-array-items value)))
         (when (and min-items (not (integerp min-items)))
           (%data-error "Schema minItems at ~A must be an integer." path))
         (when (and max-items (not (integerp max-items)))
           (%data-error "Schema maxItems at ~A must be an integer." path))
         (when (and min-items (< (length array) min-items))
           (%data-error "Array at ~A has fewer than ~D items." path min-items))
         (when (and max-items (> (length array) max-items))
           (%data-error "Array at ~A has more than ~D items." path max-items))
         (when items
           (when (json-array-p items)
             (%data-error "Schema tuple items at ~A are not supported." path))
           (%json-object items (format nil "Schema items at ~A" path))
           (loop for item in array
                 for index from 0
                 do (%validate-json-schema-value
                     items item
                     :path (format nil "~A[~D]" path index)
                     :depth (1+ depth))))))
      ((stringp value)
       (let ((min-length (%schema-field schema "minLength" nil))
             (max-length (%schema-field schema "maxLength" nil)))
         (when (and min-length (not (integerp min-length)))
           (%data-error "Schema minLength at ~A must be an integer." path))
         (when (and max-length (not (integerp max-length)))
           (%data-error "Schema maxLength at ~A must be an integer." path))
         (when (and min-length (< (length value) min-length))
           (%data-error "String at ~A is shorter than ~D." path min-length))
         (when (and max-length (> (length value) max-length))
           (%data-error "String at ~A is longer than ~D." path max-length))))
      ((realp value)
       (let ((minimum (%schema-field schema "minimum" nil))
             (maximum (%schema-field schema "maximum" nil)))
         (when (and minimum (not (realp minimum)))
           (%data-error "Schema minimum at ~A must be numeric." path))
         (when (and maximum (not (realp maximum)))
           (%data-error "Schema maximum at ~A must be numeric." path))
         (when (and minimum (< value minimum))
           (%data-error "Number at ~A is below minimum ~A." path minimum))
         (when (and maximum (> value maximum))
           (%data-error "Number at ~A exceeds maximum ~A." path maximum))))))
  value)

(defun %cl-value->json (value schema &optional (depth 0))
  "Convert a CL tool argument VALUE to JSON using SCHEMA type information."
  (when (> depth 64)
    (%data-error "Tool argument nesting depth exceeds 64."))
  (when (and (null value)
             (let ((types (%schema-type-list schema)))
               (and types (member "null" types :test #'string=))))
    (return-from %cl-value->json :null))
  (let* ((type (or (%schema-single-type schema)
                   (cond
                     ((json-object-p value) "object")
                     ((json-array-p value) "array")
                     ((stringp value) "string")
                     ((integerp value) "integer")
                     ((realp value) "number")
                     ((eq value t) "boolean")
                     ((and (%plist-p value) value
                           (loop for (key nil) on value by #'cddr always (symbolp key)))
                      "object")
                     ((%proper-list-p value) "array")
                     (t nil)))))
    (cond
      ((and type (string= type "string"))
       (unless (stringp value)
         (%data-error "Expected string value, got ~S." value))
       (copy-seq value))
      ((and type (string= type "integer"))
       (unless (integerp value)
         (%data-error "Expected integer value, got ~S." value))
       value)
      ((and type (string= type "number"))
       (unless (and (realp value)
                    (or (not (floatp value))
                        #+sbcl (not (or (sb-ext:float-nan-p value)
                                        (sb-ext:float-infinity-p value)))
                        #-sbcl t))
         (%data-error "Expected finite number value, got ~S." value))
       value)
      ((and type (string= type "boolean"))
       (cond
         ((or (eq value t) (eq value :true)) :true)
         ((or (null value) (eq value :false)) :false)
         (t (%data-error "Expected boolean value, got ~S." value))))
      ((and type (string= type "null"))
       (if (null value) :null (%data-error "Expected NIL null value, got ~S." value)))
      ((and type (string= type "array"))
       (cond
         ((json-array-p value) value)
         ((or (%proper-list-p value) (vectorp value))
          (let ((items (if (vectorp value) (coerce value 'list) value))
                (item-schema (%schema-field schema "items" nil)))
            (make-json-array
             (mapcar (lambda (item)
                       (%cl-value->json item item-schema (1+ depth)))
                     items))))
         (t (%data-error "Expected list/array value, got ~S." value))))
      ((and type (string= type "object"))
       (cond
         ((json-object-p value) value)
         ((and (%plist-p value)
               (loop for (key nil) on value by #'cddr always (symbolp key)))
          (let ((properties (%schema-field schema "properties" nil)))
            (when properties
              (%json-object properties "Object schema properties"))
            (make-json-object
             (loop for (key item) on value by #'cddr
                   for property-name =
                     (or (and properties
                              (loop for (name nil) in (json-object-entries properties)
                                    when (string-equal (symbol-name key) name)
                                      return name))
                         (string-downcase (symbol-name key)))
                   for property-schema = (and properties
                                              (json-object-get properties property-name nil))
                   collect (cons property-name
                                 (%cl-value->json item property-schema (1+ depth)))))))
         (t (%data-error "Expected property-list/object value, got ~S." value))))
      (t
       (cond
         ((json-object-p value) value)
         ((json-array-p value) value)
         ((or (stringp value) (numberp value)) value)
         ((eq value t) :true)
         ((null value) :null)
         ((keywordp value)
          (case value
            (:true :true)
            (:false :false)
            (:null :null)
            (otherwise (string-downcase (symbol-name value)))))
         ((symbolp value) (string-downcase (symbol-name value)))
         ((and (%plist-p value)
               (loop for (key nil) on value by #'cddr always (symbolp key)))
          (%cl-value->json value (make-json-object
                                  (list (cons "type" "object")))
                           (1+ depth)))
         ((%proper-list-p value)
          (%cl-value->json value (make-json-object
                                  (list (cons "type" "array")))
                           (1+ depth)))
         (t (%data-error "Unsupported tool argument value ~S." value)))))))

(defun %tool-args->json (arguments schema)
  "Convert normalized tool ARGUMENTS plist to a JSON object validated by SCHEMA."
  (let ((object (%cl-value->json arguments schema)))
    (unless (json-object-p object)
      (%data-error "Tool arguments must convert to a JSON object."))
    (%validate-json-schema-value schema object)
    object))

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
