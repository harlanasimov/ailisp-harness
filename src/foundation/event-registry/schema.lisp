(in-package #:ailh-event-registry)

(defparameter +event-payload-schema-atomic-types+
  '(:any :null :string :keyword :symbol :boolean :integer :number :real
    :list :plist :vector :cons)
  "Atomic type keywords accepted by event payload schemas.")

(defparameter +event-payload-schema-max-depth+ 32)

(defun %event-proper-list-p (value)
  (and (listp value)
       (handler-case (progn (length value) t)
         (type-error () nil))))

(defun %event-schema-option-value (options key default)
  (let ((tail (member key options :test #'eq)))
    (if tail
        (second tail)
        default)))

(defun %event-schema-option-present-p (options key)
  (not (null (member key options :test #'eq))))

(defun %event-schema-validate-field-spec (field type depth)
  (unless (and (%event-proper-list-p field)
               (>= (length field) 2)
               (keywordp (first field))
               (evenp (length (cddr field))))
    (%invalid-entry type
                    "Event payload schema field spec must be (KEY SCHEMA ...), got ~S."
                    field))
  (let ((options (cddr field)))
    (unless (%event-proper-list-p options)
      (%invalid-entry type "Event payload field options must be a proper list, got ~S."
                      options))
    (loop for (option value) on options by #'cddr
          do (cond
               ((eq option :required-p)
                (unless (member value '(t nil) :test #'eq)
                  (%invalid-entry type
                                  "Event payload field :REQUIRED-P must be T or NIL, got ~S."
                                  value)))
               (t
                (%invalid-entry type
                                "Unknown event payload field option ~S." option))))
    (%event-schema-valid-p (second field) type (1+ depth))))

(defun %event-schema-validate-options (options type depth)
  (unless (%event-proper-list-p options)
    (%invalid-entry type "Event payload schema options must be a proper list, got ~S."
                    options))
  (unless (evenp (length options))
    (%invalid-entry type "Event payload schema options must be a property list, got ~S."
                    options))
  (loop for (key value) on options by #'cddr
        do (cond
             ((eq key :tag)
              (unless (or (null value) (keywordp value))
                (%invalid-entry type
                                "Event payload schema :TAG must be NIL or a keyword, got ~S."
                                value)))
             ((eq key :allow-unknown-p)
              (unless (member value '(t nil) :test #'eq)
                (%invalid-entry type
                                "Event payload schema :ALLOW-UNKNOWN-P must be T or NIL, got ~S."
                                value)))
             ((eq key :fields)
              (unless (%event-proper-list-p value)
                (%invalid-entry type
                                "Event payload schema :FIELDS must be a proper list, got ~S."
                                value))
              (dolist (field value)
                (%event-schema-validate-field-spec field type depth)))
             (t
              (%invalid-entry type "Unknown event payload schema option ~S." key))))
  (%event-schema-option-value options :fields '()))

(defun %event-schema-valid-p (schema type &optional (depth 0))
  (when (> depth +event-payload-schema-max-depth+)
    (%invalid-entry type "Event payload schema nesting exceeds ~D levels."
                    +event-payload-schema-max-depth+))
  (cond
    ((keywordp schema)
     (unless (member schema +event-payload-schema-atomic-types+ :test #'eq)
       (%invalid-entry type "Unknown event payload schema type ~S." schema))
     t)
    ((consp schema)
     (let ((operator (first schema)))
       (cond
         ((member operator '(:or :and) :test #'eq)
          (unless (cdr schema)
            (%invalid-entry type "Event payload schema ~S needs at least one branch."
                            operator))
          (dolist (branch (rest schema))
            (%event-schema-valid-p branch type (1+ depth)))
          t)
         ((member operator '(:list-of :vector-of) :test #'eq)
          (unless (and (= (length schema) 2)
                       (not (null (second schema))))
            (%invalid-entry type "Event payload schema ~S expects exactly one schema."
                            operator))
          (%event-schema-valid-p (second schema) type (1+ depth))
          t)
         ((eq operator :enum)
          (unless (cdr schema)
            (%invalid-entry type "Event payload schema :ENUM needs at least one value."))
          t)
         ((eq operator :plist)
          (%event-schema-validate-options (rest schema) type depth)
          t)
         ((member operator '(:predicate :function :class) :test #'eq)
          (%invalid-entry type "Event payload schema operator ~S is not supported." operator))
         (t
          (%invalid-entry type "Unknown event payload schema form ~S." schema)))))
    (t
     (%invalid-entry type "Event payload schema must be a keyword or list, got ~S." schema))))

(defun validate-event-payload-schema-spec (schema type)
  "Validate SCHEMA as an event payload schema for event TYPE."
  (when schema
    (%event-schema-valid-p schema type))
  schema)

(defun %event-schema-fail (type path reason)
  (error 'invalid-event-payload
         :type type
         :path path
         :schema nil
         :reason reason))

(defun %event-schema-proper-plist-p (value)
  (and (%event-proper-list-p value)
       (evenp (length value))))

(defun %event-schema-atomic-valid-p (type value)
  (case type
    (:any t)
    (:null (null value))
    (:string (stringp value))
    (:keyword (keywordp value))
    (:symbol (and value (symbolp value)))
    (:boolean (member value '(t nil) :test #'eq))
    (:integer (integerp value))
    (:number (numberp value))
    (:real (realp value))
    (:list (%event-proper-list-p value))
    (:plist (%event-schema-proper-plist-p value))
    (:vector (vectorp value))
    (:cons (consp value))
    (otherwise nil)))

(defun %validate-event-schema-plist (schema value type path depth)
  (let* ((options (rest schema))
         (tag (%event-schema-option-value options :tag nil))
         (fields (%event-schema-option-value options :fields '()))
         (allow-unknown-p (%event-schema-option-value options :allow-unknown-p t))
         (body value))
    (when tag
      (unless (and (%event-proper-list-p value)
                   (consp value)
                   (eq (first value) tag))
        (%event-schema-fail type path
                            (format nil "Payload must start with tag ~S, got ~S."
                                    tag value)))
      (setf body (rest value)))
    (unless (%event-schema-proper-plist-p body)
      (%event-schema-fail type path
                          (format nil "Payload body at ~A must be a property list, got ~S."
                                  path body)))
    (let ((present-keys (loop for (key nil) on body by #'cddr collect key)))
      (when (and (not allow-unknown-p) fields)
        (let ((allowed (mapcar #'first fields)))
          (dolist (key present-keys)
            (unless (member key allowed :test #'eq)
              (%event-schema-fail type path
                                  (format nil "Unknown payload field ~S at ~A."
                                          key path))))))
      (dolist (field fields)
        (let* ((key (first field))
               (field-schema (second field))
               (required-p
                 (not (null (%event-schema-option-value
                             (cddr field) :required-p nil))))
               (present-p (not (null (member key present-keys :test #'eq)))))
          (cond
            ((and required-p (not present-p))
             (%event-schema-fail type path
                                 (format nil "Missing required payload field ~S at ~A."
                                         key path)))
            (present-p
             (%validate-event-schema-value
              field-schema (getf body key) type
              (format nil "~A.~(~A~)" path key)
              (1+ depth)))))))))

(defun %validate-event-schema-value (schema value type path depth)
  (when (> depth +event-payload-schema-max-depth+)
    (%event-schema-fail type path
                        (format nil "Payload schema nesting exceeded at ~A." path)))
  (cond
    ((keywordp schema)
     (unless (%event-schema-atomic-valid-p schema value)
       (%event-schema-fail type path
                           (format nil "Value ~S does not match schema type ~S."
                                   value schema))))
    ((consp schema)
     (let ((operator (first schema)))
       (case operator
         (:or
          (unless (some (lambda (branch)
                          (handler-case
                              (progn
                                (%validate-event-schema-value
                                 branch value type path (1+ depth))
                                t)
                            (invalid-event-payload () nil)))
                        (rest schema))
            (%event-schema-fail type path
                                (format nil "Value ~S does not match any branch of ~S."
                                        value schema))))
         (:and
          (dolist (branch (rest schema))
            (%validate-event-schema-value branch value type path (1+ depth))))
         (:list-of
          (unless (%event-proper-list-p value)
            (%event-schema-fail type path
                                (format nil "Value ~S is not a proper list." value)))
          (loop for item in value
                for index from 0
                do (%validate-event-schema-value
                    (second schema) item type
                    (format nil "~A[~D]" path index)
                    (1+ depth))))
         (:vector-of
          (unless (vectorp value)
            (%event-schema-fail type path
                                (format nil "Value ~S is not a vector." value)))
          (loop for item across value
                for index from 0
                do (%validate-event-schema-value
                    (second schema) item type
                    (format nil "~A[~D]" path index)
                    (1+ depth))))
         (:enum
          (unless (member value (rest schema) :test #'equal)
            (%event-schema-fail type path
                                (format nil "Value ~S is not one of ~S."
                                        value (rest schema)))))
         (:plist
          (%validate-event-schema-plist schema value type path depth))
         (t
          (%event-schema-fail type path
                              (format nil "Unknown payload schema operator ~S."
                                      operator))))))
    (t
     (%event-schema-fail type path
                         (format nil "Malformed payload schema ~S." schema)))))

(defun validate-event-payload-schema (schema payload &key (type :unknown) (path "$"))
  "Validate PAYLOAD against event payload SCHEMA, returning PAYLOAD.

Signals INVALID-EVENT-PAYLOAD with TYPE, PATH, and REASON on mismatch."
  (validate-event-payload-schema-spec schema type)
  (when schema
    (%validate-event-schema-value schema payload type path 0))
  payload)

(defun event-payload-schema-valid-p (schema payload &key (type :unknown))
  "Return true when PAYLOAD satisfies event payload SCHEMA."
  (handler-case
      (progn
        (validate-event-payload-schema schema payload :type type)
        t)
    (invalid-event-payload () nil)))
