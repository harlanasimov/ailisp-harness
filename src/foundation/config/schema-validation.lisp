(in-package #:ailh-config)

;;; Validation

(defvar *config-error-layer* nil)
(defvar *config-error-source* nil)
(defvar *config-error-domain* nil)
(defvar *config-error-key* nil)

(defun config-current-error-context ()
  "Return the active configuration validation context plist, or NIL."
  (when (or *config-error-layer* *config-error-source*
            *config-error-domain* *config-error-key*)
    (list :domain *config-error-domain*
          :key *config-error-key*
          :layer *config-error-layer*
          :source *config-error-source*)))

(defun %config-failure (error-function domain key format-control &rest arguments)
  (let* ((reason (apply #'format nil format-control arguments))
         (layer *config-error-layer*)
         (source *config-error-source*)
         (detailed (if (or layer source)
                       (format nil "~A [layer ~S, key ~S~@[, source ~A~]]"
                               reason layer key source)
                       reason)))
    (if error-function
        (let ((*config-error-domain* domain)
              (*config-error-key* key)
              (*config-error-layer* layer)
              (*config-error-source* source))
          (funcall error-function "~A" detailed))
        (error 'invalid-configuration
               :domain domain :key key :layer layer :source source
               :reason detailed))))

(defun %check-numeric-constraints (field value error-function domain key)
  (let ((minimum (config-field-minimum field))
        (maximum (config-field-maximum field))
        (min-exclusive (config-field-minimum-exclusive-p field))
        (max-exclusive (config-field-maximum-exclusive-p field)))
    (when (and minimum
               (if min-exclusive (<= value minimum) (< value minimum)))
      (%config-failure error-function domain key
                       "Value ~S for ~S must be ~A ~D."
                       value key (if min-exclusive ">" ">=") minimum))
    (when (and maximum
               (if max-exclusive (>= value maximum) (> value maximum)))
      (%config-failure error-function domain key
                       "Value ~S for ~S must be ~A ~D."
                       value key (if max-exclusive "<" "<=") maximum))))

(defun %validate-config-type (field value error-function domain key)
  (let ((type (config-field-type field))
        (min-length (%config-field-min-length field))
        (max-length (%config-field-max-length field)))
    (case type
      (:any t)
      (:boolean (unless (member value '(t nil) :test #'eq)
                  (%config-failure error-function domain key
                                   "~S must be T or NIL, got ~S." key value)))
      ((:integer :positive-integer :non-negative-integer)
       (unless (integerp value)
         (%config-failure error-function domain key
                          "~S must be an integer, got ~S." key value))
       (when (eq type :positive-integer)
         (when (< value 1)
           (%config-failure error-function domain key
                            "~S must be a positive integer, got ~S." key value)))
       (when (eq type :non-negative-integer)
         (when (< value 0)
           (%config-failure error-function domain key
                            "~S must be a non-negative integer, got ~S." key value)))
       (%check-numeric-constraints field value error-function domain key))
      (:real
       (unless (realp value)
         (%config-failure error-function domain key
                          "~S must be a real number, got ~S." key value))
       (%check-numeric-constraints field value error-function domain key))
      ((:string :path :directory)
       (unless (or (stringp value) (and (eq type :path) (pathnamep value)))
         (%config-failure error-function domain key
                          "~S must be a string~:[~; or pathname~], got ~S."
                          key (eq type :path) value))
       (when (and min-length (< (length value) min-length))
         (%config-failure error-function domain key
                          "~S must have length >= ~D." key min-length))
       (when (and max-length (> (length value) max-length))
         (%config-failure error-function domain key
                          "~S must have length <= ~D." key max-length)))
      (:keyword
       (unless (keywordp value)
         (%config-failure error-function domain key
                          "~S must be a keyword, got ~S." key value)))
      (:symbol
       (unless (and value (symbolp value))
         (%config-failure error-function domain key
                          "~S must be a non-nil symbol, got ~S." key value)))
      (:enum
       (unless (member value (config-field-choices field) :test #'eq)
         (%config-failure error-function domain key
                          "~S must be one of ~{~S~^, ~}, got ~S."
                          key (config-field-choices field) value)))
      (:list
       (unless (%proper-list-p value)
         (%config-failure error-function domain key
                          "~S must be a proper list, got ~S." key value))
       (when (config-field-element-type field)
         (dolist (item value)
           (unless (config-type-accepts-p (config-field-element-type field) item)
             (%config-failure error-function domain key
                              "~S entries must satisfy ~S, got ~S."
                              key (config-field-element-type field) item)))))
      (:string-list
       (unless (and (%proper-list-p value) (every #'stringp value))
         (%config-failure error-function domain key
                          "~S must be a list of strings, got ~S." key value)))
      (:keyword-list
       (unless (and (%proper-list-p value) (every #'keywordp value))
         (%config-failure error-function domain key
                          "~S must be a list of keywords, got ~S." key value)))
      (:plist
       (unless (%proper-plist-p value)
         (%config-failure error-function domain key
                          "~S must be a property list, got ~S." key value)))
      (otherwise t))))

(defun %apply-field-normalizer (registry field value context error-function domain key)
  (declare (ignore registry))
  (let ((normalizer (config-field-normalizer field)))
    (when (and (null value) (config-field-allow-nil-p field))
      (return-from %apply-field-normalizer nil))
    (cond
      ((null normalizer) value)
      ((eq normalizer :keyword)
       (let ((result
               (handler-case (config-normalize-keyword value (config-field-choices field))
                 (invalid-configuration (condition)
                   (%config-failure error-function domain key "~A"
                                    (config-error-reason condition))))))
         result))
      ((eq normalizer :boolean)
       (if (member value '(t nil) :test #'eq)
           value
           (%config-failure error-function domain key
                            "~S must be T or NIL, got ~S." key value)))
      ((eq normalizer :domain-list)
       (handler-case (config-normalize-domain-list value)
         (invalid-configuration (condition)
           (%config-failure error-function domain key "~A"
                            (config-error-reason condition)))))
      ((eq normalizer :http-url)
       (handler-case (config-normalize-http-url value :allow-nil (config-field-allow-nil-p field))
         (invalid-configuration (condition)
           (%config-failure error-function domain key "~A"
                            (config-error-reason condition)))))
      ((eq normalizer :env-var-name)
       (handler-case (config-normalize-env-var-name value :allow-nil (config-field-allow-nil-p field))
         (invalid-configuration (condition)
           (%config-failure error-function domain key "~A"
                            (config-error-reason condition)))))
      ((eq normalizer :safe-relative-directory)
       (handler-case (config-normalize-safe-relative-directory value)
         (invalid-configuration (condition)
           (%config-failure error-function domain key "~A"
                            (config-error-reason condition)))))
      ((eq normalizer :path-or-path-list)
       (handler-case (config-normalize-path-or-path-list value)
         (invalid-configuration (condition)
           (%config-failure error-function domain key "~A"
                            (config-error-reason condition)))))
      ((or (functionp normalizer) (and (symbolp normalizer) (fboundp normalizer)))
       (handler-case
           (funcall normalizer value context)
         (invalid-configuration (condition)
           (%config-failure error-function domain key "~A"
                            (config-error-reason condition)))
         (error (condition)
           (%config-failure error-function domain key "~A" condition))))
      (t
       (%config-failure error-function domain key
                        "Unsupported normalizer ~S for ~S." normalizer key)))))

(defun config-normalize-value (registry domain key value
                               &key error-function (validate-children t)
                                 base-directory layer source)
  "Validate and normalize one configuration VALUE for DOMAIN's KEY."
  (let* ((dom (config-schema-domain registry domain))
         (field (config-domain-field dom key registry))
         (*config-error-layer* (or layer *config-error-layer*))
         (*config-error-source* (or source *config-error-source*))
         (*config-error-domain* domain)
         (*config-error-key* key))
    (unless field
      (%schema-invalid 'invalid-config-field
                       :domain domain :key key
                       :reason "Configuration field is not registered."))
    (when (and (null value)
               (not (config-field-allow-nil-p field))
               (not (config-type-accepts-p (config-field-type field) nil)))
      (%config-failure error-function domain key
                       "~S must not be NIL." key))
    (let* ((context (list :registry registry :domain domain :key key
                          :base-directory base-directory
                          :error-function error-function))
           (normalized (%apply-field-normalizer registry field value context
                                                error-function domain key)))
      (unless (and (null normalized) (config-field-allow-nil-p field))
        (%validate-config-type field normalized error-function domain key))
      (let ((validator (%config-field-validator field)))
        (when validator
          (handler-case
              (setf normalized (funcall validator normalized context))
            (invalid-configuration (condition)
              (%config-failure error-function domain key "~A"
                               (config-error-reason condition))))))
      (cond
        ((and validate-children
              normalized
              (config-field-child-domain field)
              (%proper-plist-p normalized))
         (normalize-config-plist registry (config-field-child-domain field) normalized
                                 :error-function error-function
                                 :allow-control-p t
                                 :validate-children t
                                 :base-directory base-directory
                                 :layer *config-error-layer*
                                 :source *config-error-source*))
        ((and validate-children
              (config-field-item-domain field)
              (%proper-list-p normalized))
         (mapcar (lambda (item)
                   (if (%proper-plist-p item)
                       (normalize-config-plist registry (config-field-item-domain field) item
                                               :error-function error-function
                                               :allow-control-p t
                                               :validate-children t
                                               :base-directory base-directory
                                               :layer *config-error-layer*
                                               :source *config-error-source*)
                       item))
                 normalized))
        (t normalized)))))
(defun %validate-plist-shape (plist domain error-function)
  (unless (%proper-plist-p plist)
    (%config-failure error-function domain nil
                     "Configuration must be an even-length property list, got ~S." plist)))

(defun normalize-config-plist (registry domain plist
                               &key error-function (allow-control-p t)
                                 (validate-children t) (include-defaults nil)
                                 (base-directory nil) description layer source)
  "Validate and normalize configuration PLIST against DOMAIN.

Returns a fresh property list with normalized values, preserving supplied key
order, then appending schema defaults when INCLUDE-DEFAULTS is true. Unknown,
duplicate, non-keyword, control, or invalid values fail closed through
ERROR-FUNCTION or INVALID-CONFIGURATION. LAYER and SOURCE attribute failures
to a named configuration layer and source, including in child validation."
  (check-type registry config-schema-registry)
  (let* ((dom (config-schema-domain registry domain))
         (label (or description domain))
         (*config-error-layer* (or layer *config-error-layer*))
         (*config-error-source* (or source *config-error-source*))
         (*config-error-domain* domain))
    (%validate-plist-shape plist domain error-function)
    (let ((seen (make-hash-table :test #'eq))
          (result '()))
      (loop for (key value) on plist by #'cddr
            do (unless (keywordp key)
                 (%config-failure error-function domain key
                                  "~A key ~S must be a keyword." label key))
               (when (gethash key seen)
                 (%config-failure error-function domain key
                                  "Duplicate ~A key ~S." label key))
               (setf (gethash key seen) t)
               (let ((field (config-domain-field dom key registry)))
                 (unless field
                   (%config-failure error-function domain key
                                    "Unknown ~A key ~S." label key))
                 (when (and (config-field-control-p field) (not allow-control-p))
                   (%config-failure error-function domain key
                                    "Control key ~S is not allowed here." key))
                 (let ((normalized
                         (config-normalize-value
                          registry domain key value
                          :error-function error-function
                          :validate-children validate-children
                          :base-directory base-directory
                          :layer *config-error-layer*
                          :source *config-error-source*)))
                   (setf result (append result (list key normalized))))))
      (dolist (field (config-domain-fields dom registry))
        (when (and (config-field-required-p field)
                   (not (gethash (config-field-key field) seen)))
          (%config-failure error-function domain (config-field-key field)
                           "Required configuration key ~S is missing."
                           (config-field-key field))))
      (when include-defaults
        (dolist (field (config-domain-fields dom registry))
          (let ((key (config-field-key field)))
            (when (and (config-field-default-supplied-p field)
                       (not (gethash key seen)))
              (setf result (append result (list key (copy-tree (config-field-default field)))))))))
      result)))

(defun validate-config-plist (registry domain plist
                              &key error-function (allow-control-p t)
                                (validate-children t) base-directory description
                                  layer source)
  "Validate PLIST against DOMAIN and return the normalized plist."
  (normalize-config-plist registry domain plist
                          :error-function error-function
                          :allow-control-p allow-control-p
                          :validate-children validate-children
                          :include-defaults nil
                          :base-directory base-directory
                          :description description
                          :layer layer :source source))

(defun validate-config-keys (registry domain plist
                             &key (allow-control-p t) error-function description
                               layer source)
  "Validate only PLIST shape/keys/duplicates against DOMAIN, returning PLIST."
  (check-type registry config-schema-registry)
  (let* ((dom (config-schema-domain registry domain))
         (label (or description domain))
         (*config-error-layer* (or layer *config-error-layer*))
         (*config-error-source* (or source *config-error-source*))
         (*config-error-domain* domain)
         (seen (make-hash-table :test #'eq)))
    (%validate-plist-shape plist domain error-function)
    (loop for (key nil) on plist by #'cddr
          do (unless (keywordp key)
               (%config-failure error-function domain key
                                "~A key ~S must be a keyword." label key))
             (when (gethash key seen)
               (%config-failure error-function domain key
                                "Duplicate ~A key ~S." label key))
             (setf (gethash key seen) t)
             (let ((field (config-domain-field dom key registry)))
               (unless field
                 (%config-failure error-function domain key
                                  "Unknown ~A key ~S." label key))
               (when (and (config-field-control-p field) (not allow-control-p))
                 (%config-failure error-function domain key
                                  "Control key ~S is not allowed here." key))))
    (copy-list plist)))

(defun config-effective-values (registry domain supplied
                                &key error-function (allow-control-p t)
                                  base-directory layer source)
  "Return schema-ordered effective values: defaults overlaid with SUPPLIED."
  (check-type registry config-schema-registry)
  (let* ((dom (config-schema-domain registry domain))
         (normalized (validate-config-plist registry domain supplied
                                            :error-function error-function
                                            :allow-control-p allow-control-p
                                            :validate-children t
                                            :base-directory base-directory
                                            :layer layer :source source))
         (provided (make-hash-table :test #'eq))
         (result '()))
    (loop for (key value) on normalized by #'cddr
          do (setf (gethash key provided) value))
    (dolist (field (config-domain-fields dom registry))
      (let ((key (config-field-key field)))
        (cond
          ((nth-value 1 (gethash key provided))
           (setf result (append result
                                (list key (gethash key provided)))))
          ((config-field-default-supplied-p field)
           (setf result (append result
                                (list key (copy-tree (config-field-default field)))))))))
    result))
