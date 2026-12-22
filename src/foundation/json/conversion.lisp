(in-package #:ailh-json)

;;; Shared JSON key/value conversion and JSON Schema subset validation

(defun %json-proper-list-p (object)
  (let ((slow object) (fast object))
    (loop
      (cond ((null fast) (return t))
            ((not (consp fast)) (return nil)))
      (setf fast (cdr fast))
      (cond ((null fast) (return t))
            ((not (consp fast)) (return nil)))
      (setf fast (cdr fast) slow (cdr slow))
      (when (eq slow fast) (return nil)))))

(defun %json-plist-p (object)
  (and (%json-proper-list-p object) (evenp (length object))))

(defun %json-schema-fail (control &rest arguments)
  (error 'json-schema-error
         :reason (apply #'format nil control arguments)))

(defun %json-object (value context)
  (unless (json-object-p value)
    (%json-schema-fail "~A must be a JSON object, got ~S." context value))
  value)

(defun %json-array (value context)
  (unless (json-array-p value)
    (%json-schema-fail "~A must be a JSON array, got ~S." context value))
  value)

(defun json-key-to-keyword (key)
  "Convert a JSON object string KEY to an uppercase hyphenated keyword."
  (unless (stringp key)
    (%json-schema-fail "JSON object key must be a string, got ~S." key))
  (intern (string-upcase (substitute #\- #\_ key)) :keyword))

(defun json-key-to-string (key &key (underscore-p t))
  "Convert a Lisp KEY (keyword, symbol, or string) to a lowercase JSON key."
  (let ((name (cond
                ((keywordp key) (symbol-name key))
                ((symbolp key) (symbol-name key))
                ((stringp key) key)
                (t (princ-to-string key)))))
    (string-downcase (if underscore-p
                         (substitute #\_ #\- name)
                         name))))

(defun json-null-p (value)
  "Return true when VALUE represents JSON null."
  (or (null value) (eq value :null)))

(defun json-boolean-p (value)
  "Return true when VALUE is a JSON boolean (T or :FALSE)."
  (member value '(:true :false t nil) :test #'eq))

(defun json-type-matches-p (type value)
  "Return true when JSON TYPE matches VALUE's runtime type."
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

(defun json-equal-p (left right)
  "Return true when LEFT and RIGHT are structurally equal JSON values."
  (cond
    ((and (numberp left) (numberp right)) (= left right))
    ((and (stringp left) (stringp right)) (string= left right))
    ((and (eq left :true) (eq right :true)) t)
    ((and (eq left :false) (eq right :false)) t)
    ((and (eq left :null) (eq right :null)) t)
    (t (equal left right))))

(defun json-plist-with-symbol-keys-p (value)
  "Return true when VALUE is a proper even-length plist with symbol keys."
  (and (consp value)
       (%json-proper-list-p value)
       (evenp (length value))
       (loop for (key nil) on value by #'cddr always (symbolp key))))

(defun lisp-value-to-json (value &key
                                 (key-function #'json-key-to-string)
                                 (keyword-function
                                   (lambda (value)
                                     (string-downcase (symbol-name value))))
                                 (symbol-function
                                   (lambda (value)
                                     (string-downcase (symbol-name value))))
                                 (plist-predicate #'json-plist-with-symbol-keys-p)
                                 (true-value t)
                                 (nil-value :null)
                                 (preserve-json-keywords-p t)
                                 (vector-as-json-array-p t)
                                 (pathname-as-string-p nil)
                                 (character-as-string-p nil)
                                 (unknown-function #'princ-to-string))
  "Convert Lisp VALUE to JSON encoder values with configurable conventions."
  (cond
    ((or (json-object-p value) (json-array-p value)) value)
    ((or (stringp value) (numberp value)) value)
    ((eq value t) true-value)
    ((null value) nil-value)
    ((keywordp value)
     (if (and preserve-json-keywords-p
              (member value '(:true :false :null) :test #'eq))
         value
         (funcall keyword-function value)))
    ((symbolp value) (funcall symbol-function value))
    ((and pathname-as-string-p (pathnamep value)) (namestring value))
    ((and character-as-string-p (characterp value)) (string value))
    ((and vector-as-json-array-p (vectorp value))
     (make-json-array (map 'list
                           (lambda (item)
                             (lisp-value-to-json
                              item
                              :key-function key-function
                              :keyword-function keyword-function
                              :symbol-function symbol-function
                              :plist-predicate plist-predicate
                              :true-value true-value
                              :nil-value nil-value
                              :preserve-json-keywords-p preserve-json-keywords-p
                              :vector-as-json-array-p vector-as-json-array-p
                              :pathname-as-string-p pathname-as-string-p
                              :character-as-string-p character-as-string-p
                              :unknown-function unknown-function))
                           value)))
    ((listp value)
     (if (funcall plist-predicate value)
         (make-json-object
          (loop for (key item) on value by #'cddr
                collect (cons (funcall key-function key)
                              (lisp-value-to-json
                               item
                               :key-function key-function
                               :keyword-function keyword-function
                               :symbol-function symbol-function
                               :plist-predicate plist-predicate
                               :true-value true-value
                               :nil-value nil-value
                               :preserve-json-keywords-p preserve-json-keywords-p
                               :vector-as-json-array-p vector-as-json-array-p
                               :pathname-as-string-p pathname-as-string-p
                               :character-as-string-p character-as-string-p
                               :unknown-function unknown-function))))
         (if (%json-proper-list-p value)
             (make-json-array
              (mapcar (lambda (item)
                        (lisp-value-to-json
                         item
                         :key-function key-function
                         :keyword-function keyword-function
                         :symbol-function symbol-function
                         :plist-predicate plist-predicate
                         :true-value true-value
                         :nil-value nil-value
                         :preserve-json-keywords-p preserve-json-keywords-p
                         :vector-as-json-array-p vector-as-json-array-p
                         :pathname-as-string-p pathname-as-string-p
                         :character-as-string-p character-as-string-p
                         :unknown-function unknown-function))
                      value))
             (funcall unknown-function value))))
    (t (funcall unknown-function value))))

(defun json-value-to-lisp (value &key
                                  (key-function #'json-key-to-keyword)
                                  (true-value t)
                                  (false-value nil)
                                  (null-value nil)
                                  (depth 0)
                                  (max-depth 64))
  "Convert JSON VALUE to safe Lisp data using KEY-FUNCTION for object keys."
  (when (> depth max-depth)
    (%json-schema-fail "JSON nesting depth exceeds ~D." max-depth))
  (cond
    ((json-object-p value)
     (loop for (key . item) in (json-object-entries value)
           append (list (funcall key-function key)
                        (json-value-to-lisp item
                                          :key-function key-function
                                          :true-value true-value
                                          :false-value false-value
                                          :null-value null-value
                                          :depth (1+ depth)
                                          :max-depth max-depth))))
    ((json-array-p value)
     (mapcar (lambda (item)
               (json-value-to-lisp item
                                 :key-function key-function
                                 :true-value true-value
                                 :false-value false-value
                                 :null-value null-value
                                 :depth (1+ depth)
                                 :max-depth max-depth))
             (json-array-items value)))
    ((eq value :true) true-value)
    ((eq value :false) false-value)
    ((eq value :null) null-value)
    ((or (stringp value) (numberp value)) value)
    (t value)))



(defun %schema-field (schema key &optional default)
  (if schema
      (json-object-get schema key default)
      default))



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
               (%json-schema-fail "JSON schema type array must contain strings."))
             items))
          (t (%json-schema-fail "JSON schema type must be a string or array of strings.")))))))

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
    (%json-schema-fail "Schema property name must be a non-empty string, got ~S." name))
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
                    (%json-schema-fail "Schema property name must be a non-empty string."))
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
                           (%json-schema-fail "Schema required entries must be strings."))
                         items))
                      (t
                       (%json-schema-fail "Schema required must be a JSON array of strings.")))))
              (dolist (name required-names)
                (unless (assoc name entries :test #'string=)
                  (%json-schema-fail "Schema required property ~S is not declared in properties." name)))
              (let ((seen '()))
                (dolist (entry entries)
                  (let ((keyword (%schema-property-keyword (car entry))))
                    (when (member keyword seen :test #'eq)
                      (%json-schema-fail "Schema properties map to duplicate tool parameter ~S."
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

(defun %json-to-cl-default (value)
  (cond
    ((json-object-p value)
     (loop for (key . item) in (json-object-entries value)
           append (list (%schema-property-keyword key) (%json-to-cl-default item))))
    ((json-array-p value)
     (mapcar #'%json-to-cl-default (json-array-items value)))
    ((eq value :true) t)
    ((eq value :false) nil)
    ((eq value :null) nil)
    ((or (stringp value) (numberp value)) value)
    (t value)))

(defun %validate-json-schema-value (schema value &key (path "$") (depth 0))
  "Validate JSON VALUE against the supported JSON Schema subset in SCHEMA."
  (when (> depth 64)
    (%json-schema-fail "JSON schema validation depth exceeded at ~A." path))
  (when schema
    (%json-object schema (format nil "Schema at ~A" path))
    (let ((types (%schema-type-list schema)))
      (when (and types
                 (not (some (lambda (type) (json-type-matches-p type value))
                            types)))
        (%json-schema-fail "Value at ~A does not match schema type ~S." path types)))
    (when (json-object-has-key-p schema "enum")
      (let ((enum (%schema-field schema "enum")))
        (%json-array enum (format nil "Schema enum at ~A" path))
        (unless (some (lambda (candidate)
                        (json-equal-p candidate value))
                      (json-array-items enum))
          (%json-schema-fail "Value at ~A is not in the schema enum." path))))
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
               (%json-schema-fail "Object at ~A is missing required field ~S." path name))))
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
                (%json-schema-fail "Object at ~A has disallowed additional property ~S."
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
           (%json-schema-fail "Schema minItems at ~A must be an integer." path))
         (when (and max-items (not (integerp max-items)))
           (%json-schema-fail "Schema maxItems at ~A must be an integer." path))
         (when (and min-items (< (length array) min-items))
           (%json-schema-fail "Array at ~A has fewer than ~D items." path min-items))
         (when (and max-items (> (length array) max-items))
           (%json-schema-fail "Array at ~A has more than ~D items." path max-items))
         (when items
           (when (json-array-p items)
             (%json-schema-fail "Schema tuple items at ~A are not supported." path))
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
           (%json-schema-fail "Schema minLength at ~A must be an integer." path))
         (when (and max-length (not (integerp max-length)))
           (%json-schema-fail "Schema maxLength at ~A must be an integer." path))
         (when (and min-length (< (length value) min-length))
           (%json-schema-fail "String at ~A is shorter than ~D." path min-length))
         (when (and max-length (> (length value) max-length))
           (%json-schema-fail "String at ~A is longer than ~D." path max-length))))
      ((realp value)
       (let ((minimum (%schema-field schema "minimum" nil))
             (maximum (%schema-field schema "maximum" nil)))
         (when (and minimum (not (realp minimum)))
           (%json-schema-fail "Schema minimum at ~A must be numeric." path))
         (when (and maximum (not (realp maximum)))
           (%json-schema-fail "Schema maximum at ~A must be numeric." path))
         (when (and minimum (< value minimum))
           (%json-schema-fail "Number at ~A is below minimum ~A." path minimum))
         (when (and maximum (> value maximum))
           (%json-schema-fail "Number at ~A exceeds maximum ~A." path maximum))))))
  value)

(defun %cl-value-to-json (value schema &optional (depth 0))
  "Convert a CL tool argument VALUE to JSON using SCHEMA type information."
  (when (> depth 64)
    (%json-schema-fail "Tool argument nesting depth exceeds 64."))
  (when (and (null value)
             (let ((types (%schema-type-list schema)))
               (and types (member "null" types :test #'string=))))
    (return-from %cl-value-to-json :null))
  (let* ((type (or (%schema-single-type schema)
                   (cond
                     ((json-object-p value) "object")
                     ((json-array-p value) "array")
                     ((stringp value) "string")
                     ((integerp value) "integer")
                     ((realp value) "number")
                     ((eq value t) "boolean")
                     ((and (%json-plist-p value) value
                           (loop for (key nil) on value by #'cddr always (symbolp key)))
                      "object")
                     ((%json-proper-list-p value) "array")
                     (t nil)))))
    (cond
      ((and type (string= type "string"))
       (unless (stringp value)
         (%json-schema-fail "Expected string value, got ~S." value))
       (copy-seq value))
      ((and type (string= type "integer"))
       (unless (integerp value)
         (%json-schema-fail "Expected integer value, got ~S." value))
       value)
      ((and type (string= type "number"))
       (unless (and (realp value)
                    (or (not (floatp value))
                        #+sbcl (not (or (sb-ext:float-nan-p value)
                                        (sb-ext:float-infinity-p value)))
                        #-sbcl t))
         (%json-schema-fail "Expected finite number value, got ~S." value))
       value)
      ((and type (string= type "boolean"))
       (cond
         ((or (eq value t) (eq value :true)) :true)
         ((or (null value) (eq value :false)) :false)
         (t (%json-schema-fail "Expected boolean value, got ~S." value))))
      ((and type (string= type "null"))
       (if (null value) :null (%json-schema-fail "Expected NIL null value, got ~S." value)))
      ((and type (string= type "array"))
       (cond
         ((json-array-p value) value)
         ((or (%json-proper-list-p value) (vectorp value))
          (let ((items (if (vectorp value) (coerce value 'list) value))
                (item-schema (%schema-field schema "items" nil)))
            (make-json-array
             (mapcar (lambda (item)
                       (%cl-value-to-json item item-schema (1+ depth)))
                     items))))
         (t (%json-schema-fail "Expected list/array value, got ~S." value))))
      ((and type (string= type "object"))
       (cond
         ((json-object-p value) value)
         ((and (%json-plist-p value)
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
                                 (%cl-value-to-json item property-schema (1+ depth)))))))
         (t (%json-schema-fail "Expected property-list/object value, got ~S." value))))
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
         ((and (%json-plist-p value)
               (loop for (key nil) on value by #'cddr always (symbolp key)))
          (%cl-value-to-json value (make-json-object
                                  (list (cons "type" "object")))
                           (1+ depth)))
         ((%json-proper-list-p value)
          (%cl-value-to-json value (make-json-object
                                  (list (cons "type" "array")))
                           (1+ depth)))
         (t (%json-schema-fail "Unsupported tool argument value ~S." value)))))))

(defun %tool-args-to-json (arguments schema)
  "Convert normalized tool ARGUMENTS plist to a JSON object validated by SCHEMA."
  (let ((object (%cl-value-to-json arguments schema)))
    (unless (json-object-p object)
      (%json-schema-fail "Tool arguments must convert to a JSON object."))
    (%validate-json-schema-value schema object)
    object))
(defun schema-field (schema key &optional default)
  "Return field KEY from SCHEMA, or DEFAULT when absent."
  (%schema-field schema key default))

(defun schema-type-list (schema)
  "Return the allowed JSON type names for SCHEMA."
  (%schema-type-list schema))

(defun schema-single-type (schema)
  "Return the single declared JSON type name for SCHEMA, if any."
  (%schema-single-type schema))

(defun schema-property-keyword (name)
  "Convert property name NAME to its keyword form."
  (%schema-property-keyword name))

(defun schema-properties (schema)
  "Return the property schema plist for SCHEMA."
  (%schema-properties schema))

(defun schema-property-description (schema)
  "Return the human-readable description of SCHEMA."
  (%schema-property-description schema))

(defun schema-default-present-p (schema)
  "Return true when JSON SCHEMA declares a default value."
  (%schema-default-present-p schema))

(defun schema-cl-type (schema)
  "Return the CL type corresponding to JSON SCHEMA's declared type."
  (%schema-cl-type schema))

(defun json-to-cl-default (value)
  "Convert a decoded JSON VALUE into a safe CL default value."
  (%json-to-cl-default value))

(defun validate-json-schema-value (schema value &key (path "$") (depth 0))
  "Validate JSON VALUE against SCHEMA, signaling on mismatch."
  (%validate-json-schema-value schema value :path path :depth depth))

(defun cl-value-to-json (value schema &optional (depth 0))
  "Convert CL VALUE to a JSON value validated against SCHEMA."
  (%cl-value-to-json value schema depth))

(defun tool-args-to-json (arguments schema)
  "Convert tool ARGUMENTS plist to JSON validated against SCHEMA."
  (%tool-args-to-json arguments schema))
