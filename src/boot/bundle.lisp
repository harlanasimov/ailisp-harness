(in-package #:ailh-boot)

;;; R4 — Bundle model, registry, and recursive version-aware resolution

(defparameter +bundle-default-version+ "1.0.0"
  "Default bundle version when a definition omits :VERSION.")

(defun %composition-name-key (value label error-type)
  (let ((normalized (%normalize-core-bundle-id value)))
    (unless (and normalized (symbolp normalized))
      (error error-type
             :reason (format nil "~A must be a non-nil symbol or non-empty string, got ~S."
                             label value)))
    normalized))

(defun %composition-plugin-id-key (value label error-type)
  (let ((normalized (%normalize-core-plugin-id value)))
    (unless (and normalized (symbolp normalized))
      (error error-type
             :reason (format nil "~A must be a non-nil symbol or non-empty string, got ~S."
                             label value)))
    normalized))

(defun %composition-validate-version-string (value label error-type)
  (unless (and (stringp value) (%valid-dotted-version-p value))
    (error error-type
           :reason (format nil "~A must be a dotted numeric version string, got ~S."
                           label value)))
  value)

(defun %composition-proper-keyword-plist-p (value)
  (and (config-proper-plist-p value)
       (config-safe-value-p value)
       (loop for (key nil) on value by #'cddr
             always (keywordp key))))

(defun %composition-safe-plist (value label error-type &key allow-nil)
  (cond
    ((and allow-nil (null value)) nil)
    ((%composition-proper-keyword-plist-p value) (copy-tree value))
    (t
     (error error-type
            :reason (format nil "~A must be ~@[NIL or ~]a safe property list with keyword keys, got ~S."
                            label (not allow-nil) value)))))

(defun %composition-safe-data (value label error-type)
  (unless (config-safe-value-p value)
    (error error-type
           :reason (format nil "~A must be safe Lisp data, got ~S." label value)))
  (copy-tree value))

(defun %parse-version-constraint-entry (value label error-type)
  "Parse a version constraint VALUE into a list of predicate specs."
  (cond
    ((null value) nil)
    ((and (stringp value) (plusp (length value)))
     (let ((trimmed (string-trim '(#\Space #\Tab) value)))
       (cond
         ((or (string= trimmed "*") (string= trimmed "")) nil)
         ((uiop:string-prefix-p ">=" trimmed)
          (list (list :min-version
                      (%composition-validate-version-string
                       (string-trim '(#\Space) (subseq trimmed 2))
                       (format nil "~A lower bound" label) error-type))))
         ((uiop:string-prefix-p "<=" trimmed)
          (list (list :max-version
                      (%composition-validate-version-string
                       (string-trim '(#\Space) (subseq trimmed 2))
                       (format nil "~A upper bound" label) error-type))))
         ((uiop:string-prefix-p ">" trimmed)
          (list (list :exclusive-min-version
                      (%composition-validate-version-string
                       (string-trim '(#\Space) (subseq trimmed 1))
                       (format nil "~A lower bound" label) error-type))))
         ((uiop:string-prefix-p "<" trimmed)
          (list (list :exclusive-max-version
                      (%composition-validate-version-string
                       (string-trim '(#\Space) (subseq trimmed 1))
                       (format nil "~A upper bound" label) error-type))))
         ((uiop:string-prefix-p "=" trimmed)
          (list (list :version
                      (%composition-validate-version-string
                       (string-trim '(#\Space)
                                    (if (uiop:string-prefix-p "==" trimmed)
                                        (subseq trimmed 2)
                                        (subseq trimmed 1)))
                       label error-type))))
         ((uiop:string-prefix-p "^" trimmed)
          (let ((version
                  (%composition-validate-version-string
                   (string-trim '(#\Space) (subseq trimmed 1))
                   label error-type)))
            (list (list :compatible-major version))))
         (t
          (list (list :version
                      (%composition-validate-version-string trimmed label error-type)))))))
    ((and (listp value) (keywordp (first value)))
     ;; Property-list constraint: :VERSION, :MIN-VERSION, :MAX-VERSION,
     ;; :EXCLUSIVE-MIN-VERSION, :EXCLUSIVE-MAX-VERSION.
     (let ((allowed '(:version :exact-version :min-version :max-version
                      :exclusive-min-version :exclusive-max-version
                      :compatible-major-version))
           (seen '())
           (result '()))
       (loop for (key val) on value by #'cddr
             do (unless (member key allowed :test #'eq)
                  (error error-type
                         :reason (format nil "Unknown ~A constraint key ~S." label key)))
                (when (member key seen :test #'eq)
                  (error error-type
                         :reason (format nil "Duplicate ~A constraint key ~S." label key)))
                (push key seen))
       (dolist (key '(:version :exact-version :min-version :max-version
                      :exclusive-min-version :exclusive-max-version
                      :compatible-major-version))
         (let ((raw (getf value key)))
           (when raw
             (let ((version (%composition-validate-version-string
                             raw (format nil "~A ~A" label key) error-type)))
               (push (list (cond
                             ((eq key :exact-version) :version)
                             ((eq key :compatible-major-version) :compatible-major)
                             (t key))
                           version)
                     result)))))
       (nreverse result)))
    ((and (listp value) value (every (lambda (entry)
                                       (or (stringp entry)
                                           (and (listp entry) (keywordp (first entry)))))
                                     value))
     (loop for entry in value
           append (%parse-version-constraint-entry entry label error-type)))
    (t
     (error error-type
            :reason (format nil "~A must be a version string or constraint property list, got ~S."
                            label value)))))

(defun %version-constraint-entry-matches-p (version entry)
  (destructuring-bind (kind bound) entry
    (case kind
      (:version (= (compare-versions version bound) 0))
      (:min-version (>= (compare-versions version bound) 0))
      (:max-version (<= (compare-versions version bound) 0))
      (:exclusive-min-version (> (compare-versions version bound) 0))
      (:exclusive-max-version (< (compare-versions version bound) 0))
      (:compatible-major
       (let* ((available-dot (position #\. version))
              (required-dot (position #\. bound))
              (available-major
                (parse-integer (if available-dot
                                   (subseq version 0 available-dot)
                                   version)))
              (required-major
                (parse-integer (if required-dot
                                   (subseq bound 0 required-dot)
                                   bound))))
         (and (= available-major required-major)
              (>= (compare-versions version bound) 0))))
      (otherwise nil))))

(defun version-satisfies-constraint-p (version constraint)
  "Return true when dotted numeric VERSION satisfies CONSTRAINT.

CONSTRAINT is NIL (any), a dotted version string (exact), an operator-prefixed
string (>=, <=, >, <, =, ==, ^), a constraint property list with :VERSION/
:EXACT-VERSION/:MIN-VERSION/:MAX-VERSION/:EXCLUSIVE-* keys, or a list of such
constraints (all must match). Invalid input returns NIL; registration validates
constraints explicitly."
  (let ((entries (%parse-version-constraint-entry constraint "Version" 'invalid-bundle)))
    (every (lambda (entry) (%version-constraint-entry-matches-p version entry))
           entries)))

(defun composition-version-satisfies-p (version constraint)
  "Alias for VERSION-SATISFIES-CONSTRAINT-P."
  (version-satisfies-constraint-p version constraint))

(defun %version-constraint-description (constraint)
  (cond
    ((null constraint) "any")
    ((stringp constraint) constraint)
    ((and (listp constraint) (keywordp (first constraint)))
     (let ((parts '()))
       (dolist (key '(:version :exact-version :min-version :max-version
                      :exclusive-min-version :exclusive-max-version))
         (let ((value (getf constraint key)))
           (when value
             (push (format nil "~(~A~) ~A" key value) parts))))
       (if parts (format nil "~{~A~^, ~}" (nreverse parts)) "any")))
    (t (princ-to-string constraint))))

(defun %normalize-composition-version-fields
    (plist label error-type &key (allow-exact-key :version))
  (let* ((raw-version (or (getf plist :version)
                          (getf plist :exact-version)))
         (expression-p (and (stringp raw-version)
                            (not (%valid-dotted-version-p raw-version))))
         (expression-fields
           (when expression-p
             (loop for (kind bound) in (%parse-version-constraint-entry
                                        raw-version (format nil "~A ~A" label (or allow-exact-key :version))
                                        error-type)
                   append (list (ecase kind
                                  (:version :version)
                                  (:min-version :min-version)
                                  (:max-version :max-version)
                                  (:exclusive-min-version :exclusive-min-version)
                                  (:exclusive-max-version :exclusive-max-version)
                                  (:compatible-major :compatible-major-version))
                                bound))))
         (version (unless expression-p raw-version))
         (min-version (or (getf plist :min-version)
                          (getf expression-fields :min-version)))
         (max-version (or (getf plist :max-version)
                          (getf expression-fields :max-version)))
         (exclusive-min (or (getf plist :exclusive-min-version)
                            (getf expression-fields :exclusive-min-version)))
         (exclusive-max (or (getf plist :exclusive-max-version)
                            (getf expression-fields :exclusive-max-version)))
         (compatible-major (or (getf plist :compatible-major-version)
                               (getf expression-fields :compatible-major-version))))
    (when version
      (%composition-validate-version-string
       version (format nil "~A ~A" label (or allow-exact-key :version)) error-type))
    (when min-version
      (%composition-validate-version-string min-version (format nil "~A :min-version" label) error-type))
    (when max-version
      (%composition-validate-version-string max-version (format nil "~A :max-version" label) error-type))
    (when exclusive-min
      (%composition-validate-version-string exclusive-min (format nil "~A :exclusive-min-version" label) error-type))
    (when exclusive-max
      (%composition-validate-version-string exclusive-max (format nil "~A :exclusive-max-version" label) error-type))
    (when compatible-major
      (%composition-validate-version-string compatible-major (format nil "~A :compatible-major-version" label) error-type))
    (when (and min-version max-version
               (> (compare-versions min-version max-version) 0))
      (error error-type
             :reason (format nil "~A minimum version ~A exceeds maximum version ~A."
                             label min-version max-version)))
    (append (when version (list :version version))
            (when min-version (list :min-version min-version))
            (when max-version (list :max-version max-version))
            (when exclusive-min (list :exclusive-min-version exclusive-min))
            (when exclusive-max (list :exclusive-max-version exclusive-max))
            (when compatible-major
              (list :compatible-major-version compatible-major)))))

(defun %normalize-plugin-reference (raw label error-type)
  (cond
    ((or (and raw (symbolp raw))
         (and (stringp raw) (plusp (length raw))))
     (list :id (%composition-plugin-id-key raw label error-type)
           :required t))
    ((and (listp raw) (evenp (length raw)) raw)
     (let ((plist (copy-list raw))
           (allowed '(:id :plugin :plugin-id :version :exact-version
                      :min-version :max-version :exclusive-min-version
                      :exclusive-max-version :compatible-major-version :required :configuration :config
                      :disabled))
           (seen '()))
       (loop for (key nil) on plist by #'cddr
             do (unless (member key allowed :test #'eq)
                  (error error-type
                         :reason (format nil "Unknown ~A key ~S." label key)))
                (when (member key seen :test #'eq)
                  (error error-type
                         :reason (format nil "Duplicate ~A key ~S." label key)))
                (push key seen))
       (let* ((id (%composition-plugin-id-key
                   (or (getf plist :id)
                       (getf plist :plugin)
                       (getf plist :plugin-id))
                   (format nil "~A :id" label) error-type))
              (required (let ((value (getf plist :required t)))
                          (unless (member value '(t nil) :test #'eq)
                            (error error-type
                                   :reason (format nil "~A :required must be T or NIL, got ~S."
                                                   label value)))
                          (not (null value))))
              (disabled (let ((value (getf plist :disabled nil)))
                          (unless (member value '(t nil) :test #'eq)
                            (error error-type
                                   :reason (format nil "~A :disabled must be T or NIL, got ~S."
                                                   label value)))
                          value))
              (version-fields
                (%normalize-composition-version-fields
                 plist (format nil "~A ~S" label id) error-type)))
         (let ((result (append (list :id id :required required)
                               (when disabled (list :disabled t))
                               version-fields)))
           (let ((configuration (or (getf plist :configuration)
                                    (getf plist :config))))
             (when configuration
               (setf result
                     (append result
                             (list :configuration
                                   (%composition-safe-plist
                                    configuration
                                    (format nil "~A ~S :configuration" label id)
                                    error-type))))))
           result))))
    (t
     (error error-type
            :reason (format nil "~A must be a plugin id or reference property list, got ~S."
                            label raw)))))

(defun %normalize-bundle-reference (raw label error-type)
  (cond
    ((or (and raw (symbolp raw))
         (and (stringp raw) (plusp (length raw))))
     (list :id (%composition-name-key raw label error-type)
           :required t))
    ((and (listp raw) (evenp (length raw)) raw)
     (let ((allowed '(:id :bundle :version :exact-version :min-version :max-version
                      :exclusive-min-version :exclusive-max-version :compatible-major-version :required))
           (seen '()))
       (loop for (key nil) on raw by #'cddr
             do (unless (member key allowed :test #'eq)
                  (error error-type
                         :reason (format nil "Unknown ~A key ~S." label key)))
                (when (member key seen :test #'eq)
                  (error error-type
                         :reason (format nil "Duplicate ~A key ~S." label key)))
                (push key seen))
       (let* ((id (%composition-name-key
                   (or (getf raw :id) (getf raw :bundle))
                   (format nil "~A :id" label) error-type))
              (required (let ((value (getf raw :required t)))
                          (unless (member value '(t nil) :test #'eq)
                            (error error-type
                                   :reason (format nil "~A :required must be T or NIL, got ~S."
                                                   label value)))
                          (not (null value)))))
         (append (list :id id :required required)
                 (%normalize-composition-version-fields
                  raw (format nil "~A ~S" label id) error-type)))))
    (t
     (error error-type
            :reason (format nil "~A must be a bundle id or reference property list, got ~S."
                            label raw)))))

(defun %reference-constraint-plist (reference)
  (let ((result '()))
    (dolist (key '(:version :min-version :max-version
                   :exclusive-min-version :exclusive-max-version
                   :compatible-major-version))
      (when (getf reference key)
        (setf result (append result (list key (getf reference key))))))
    result))

(defun %normalize-reference-list (value label error-type normalizer)
  (unless (or (null value) (listp value))
    (error error-type
           :reason (format nil "~A must be a list, got ~S." label value)))
  (let ((normalized '())
        (seen '()))
    (dolist (raw value (nreverse normalized))
      (let ((ref (funcall normalizer raw label error-type)))
        (when (member (getf ref :id) seen :test #'eq)
          (error error-type
                 :reason (format nil "Duplicate ~A entry ~S." label (getf ref :id))))
        (push (getf ref :id) seen)
        (push ref normalized)))))

(defclass bundle ()
  ((id :initarg :id :reader bundle-id)
   (version :initarg :version :reader bundle-version)
   (description :initarg :description :initform nil :reader bundle-description)
   (plugins :initarg :plugins :initform '() :reader %bundle-plugin-references)
   (bundles :initarg :bundles :initform '() :reader %bundle-references)
   (configuration :initarg :configuration :initform nil :reader %bundle-configuration)
   (compatibility :initarg :compatibility :initform nil :reader %bundle-compatibility)
   (initialization :initarg :initialization :initform nil :reader %bundle-initialization)
   (metadata :initarg :metadata :initform nil :reader %bundle-metadata)
   (source :initarg :source :initform nil :reader bundle-source))
  (:documentation "Versioned reusable collection of plugin references, bundle dependencies, and default configuration."))

(defun bundle-p (value)
  "Return true when VALUE is a BUNDLE."
  (typep value 'bundle))

(defun bundle-plugin-references (bundle)
  "Return BUNDLE's normalized plugin reference plists."
  (check-type bundle bundle)
  (copy-tree (%bundle-plugin-references bundle)))

(defun bundle-plugins (bundle)
  "Return BUNDLE's referenced plugin ids."
  (check-type bundle bundle)
  (mapcar (lambda (reference) (getf reference :id))
          (%bundle-plugin-references bundle)))

(defun bundle-plugin-constraints (bundle)
  "Return an alist of plugin id to normalized version constraint plist."
  (check-type bundle bundle)
  (mapcar (lambda (reference)
            (cons (getf reference :id)
                  (%reference-constraint-plist reference)))
          (%bundle-plugin-references bundle)))

(defun bundle-bundle-references (bundle)
  "Return BUNDLE's normalized dependency bundle reference plists."
  (check-type bundle bundle)
  (copy-tree (%bundle-references bundle)))

(defun bundle-bundles (bundle)
  "Return BUNDLE's dependency bundle ids."
  (check-type bundle bundle)
  (mapcar (lambda (reference) (getf reference :id))
          (%bundle-references bundle)))

(defun bundle-configuration (bundle)
  "Return a fresh copy of BUNDLE's default configuration plist."
  (check-type bundle bundle)
  (copy-tree (%bundle-configuration bundle)))

(defun bundle-compatibility (bundle)
  "Return a fresh copy of BUNDLE's compatibility metadata."
  (check-type bundle bundle)
  (copy-tree (%bundle-compatibility bundle)))

(defun bundle-initialization (bundle)
  "Return a fresh copy of BUNDLE's optional initialization metadata."
  (check-type bundle bundle)
  (copy-tree (%bundle-initialization bundle)))

(defun bundle-metadata (bundle)
  "Return a fresh copy of BUNDLE's metadata."
  (check-type bundle bundle)
  (copy-tree (%bundle-metadata bundle)))

(defun make-bundle (&key id (version +bundle-default-version+) description
                          plugins plugin-ids bundles bundle-dependencies
                          depends-on configuration compatibility
                          initialization metadata source)
  "Create and validate a BUNDLE definition."
  (let* ((normalized-id (%composition-name-key id "Bundle :id" 'invalid-bundle))
         (normalized-version
           (%composition-validate-version-string
            version (format nil "Bundle ~S :version" normalized-id)
            'invalid-bundle))
         (role (lambda (raw label error-type)
                 (declare (ignore label error-type))
                 (%normalize-plugin-reference raw "Bundle plugin reference" 'invalid-bundle)))
         (plugin-list (or plugins plugin-ids '()))
         (bundle-list (append (or bundles '())
                              (or bundle-dependencies '())
                              (or depends-on '())))
         (normalized-plugins
           (%normalize-reference-list plugin-list
                                      (format nil "Bundle ~S plugins" normalized-id)
                                      'invalid-bundle role))
         (normalized-bundles
           (%normalize-reference-list bundle-list
                                      (format nil "Bundle ~S bundles" normalized-id)
                                      'invalid-bundle
                                      #'%normalize-bundle-reference)))
    (when (and description (not (stringp description)))
      (error 'invalid-bundle
             :bundle-id normalized-id
             :reason (format nil "Bundle description must be NIL or a string, got ~S." description)))
    (when (and source (not (stringp source)))
      (error 'invalid-bundle
             :bundle-id normalized-id
             :reason (format nil "Bundle source must be NIL or a string, got ~S." source)))
    (make-instance 'bundle
                   :id normalized-id
                   :version normalized-version
                   :description description
                   :plugins normalized-plugins
                   :bundles normalized-bundles
                   :configuration
                   (%composition-safe-plist
                    configuration (format nil "Bundle ~S :configuration" normalized-id)
                    'invalid-bundle :allow-nil t)
                   :compatibility
                   (%composition-safe-plist
                    compatibility (format nil "Bundle ~S :compatibility" normalized-id)
                    'invalid-bundle :allow-nil t)
                   :initialization
                   (%composition-safe-data
                    initialization (format nil "Bundle ~S :initialization" normalized-id)
                    'invalid-bundle)
                   :metadata
                   (%composition-safe-data
                    metadata (format nil "Bundle ~S :metadata" normalized-id)
                    'invalid-bundle)
                   :source source)))

(defun parse-bundle (value &key source)
  "Coerce VALUE (a BUNDLE or property list) into a validated BUNDLE."
  (cond
    ((typep value 'bundle) value)
    ((and (listp value) (evenp (length value)) value)
     (let ((plist (copy-list value)))
       (when source (setf (getf plist :source) source))
       (apply #'make-bundle plist)))
    (t
     (error 'invalid-bundle
            :reason (format nil "Bundle definition must be a BUNDLE or property list, got ~S."
                            value)))))

(defclass bundle-registry ()
  ((bundles :initform (make-hash-table :test #'eq)
            :reader %bundle-registry-table)
   (order :initform '()
          :accessor %bundle-registry-order)
   (lock :initform (make-lock :name "bundle-registry")
         :reader %bundle-registry-lock))
  (:documentation "Registry of named BUNDLE definitions keyed by unique bundle id."))

(defun make-bundle-registry ()
  "Create an empty bundle registry."
  (make-instance 'bundle-registry))

(defun bundle-registry-p (value)
  "Return true when VALUE is a BUNDLE-REGISTRY."
  (typep value 'bundle-registry))

(defgeneric register-bundle (registry bundle &key replace)
  (:documentation "Register BUNDLE in REGISTRY; existing ids require REPLACE true.")
  (:method ((registry bundle-registry) bundle &key replace)
    (let ((normalized (parse-bundle bundle)))
      (with-lock ((%bundle-registry-lock registry))
        (let ((existing (gethash (bundle-id normalized)
                                 (%bundle-registry-table registry))))
          (when (and existing (not replace))
            (error 'duplicate-bundle
                   :bundle-id (bundle-id normalized)
                   :reason (format nil "Bundle ~S is already registered."
                                   (bundle-id normalized))))
          (unless existing
            (setf (%bundle-registry-order registry)
                  (append (%bundle-registry-order registry)
                          (list (bundle-id normalized)))))
          (setf (gethash (bundle-id normalized)
                         (%bundle-registry-table registry))
                normalized)))
      normalized)))

(defgeneric unregister-bundle (registry bundle-id)
  (:documentation "Remove BUNDLE-ID from REGISTRY and return true when removed.")
  (:method ((registry bundle-registry) bundle-id)
    (let ((id (%normalize-core-bundle-id bundle-id)))
      (with-lock ((%bundle-registry-lock registry))
        (let ((existing (gethash id (%bundle-registry-table registry))))
          (when existing
            (remhash id (%bundle-registry-table registry))
            (setf (%bundle-registry-order registry)
                  (remove id (%bundle-registry-order registry) :test #'eq))
            t))))))

(defgeneric find-bundle (registry bundle-id)
  (:documentation "Return the registered BUNDLE for BUNDLE-ID, or NIL.")
  (:method ((registry bundle-registry) bundle-id)
    (with-lock ((%bundle-registry-lock registry))
      (gethash (%normalize-core-bundle-id bundle-id)
               (%bundle-registry-table registry)))))

(defgeneric list-bundles (registry)
  (:documentation "Return registered BUNDLE definitions in registration order."))

(defmethod list-bundles ((registry bundle-registry))
  (with-lock ((%bundle-registry-lock registry))
    (loop for id in (%bundle-registry-order registry)
          for bundle = (gethash id (%bundle-registry-table registry))
          when bundle collect bundle)))

(defun bundle-registry-ids (registry)
  "Return registered bundle ids in deterministic registration order."
  (check-type registry bundle-registry)
  (with-lock ((%bundle-registry-lock registry))
    (copy-list (%bundle-registry-order registry))))

(defun %merge-bundle-plugin-references (existing incoming)
  (let* ((id (getf incoming :id))
         (existing-ref (find id existing
                             :key (lambda (entry) (getf entry :id)) :test #'eq)))
    (if (null existing-ref)
        (append existing (list incoming))
        (let* ((constraints-old (or (getf existing-ref :constraints) '()))
               (constraints-new (or (getf incoming :constraints) '()))
               (merged-config
                 (let ((old-config (getf existing-ref :configuration))
                       (new-config (getf incoming :configuration)))
                   (cond
                     ((and old-config new-config)
                      (%bootstrap-merge-plists old-config new-config))
                     (old-config old-config)
                     (t new-config)))))
          (mapcar (lambda (ref)
                    (if (eq ref existing-ref)
                        (let ((copy (copy-tree ref)))
                          (setf (getf copy :required)
                                (or (getf ref :required) (getf incoming :required))
                                (getf copy :constraints)
                                (append constraints-old constraints-new)
                                (getf copy :sources)
                                (append (or (getf ref :sources) '())
                                        (or (getf incoming :sources) '())))
                          (unless (null merged-config)
                            (setf (getf copy :configuration) merged-config))
                          copy)
                        ref))
                  existing)))))

(defun %bundle-entry (bundle)
  (list :id (bundle-id bundle)
        :version (bundle-version bundle)
        :description (bundle-description bundle)
        :compatibility (bundle-compatibility bundle)
        :source (bundle-source bundle)))

(defun %bundle-resolution-digest (result)
  (definition-digest
   (list :id (getf result :id)
         :version (getf result :version)
         :bundle-order (getf result :bundle-order)
         :resolved-bundles
         (mapcar (lambda (entry)
                   (list :id (getf entry :id)
                         :version (getf entry :version)))
                 (getf result :resolved-bundles))
         :plugin-references
         (sort (copy-list (getf result :plugin-references))
               #'string< :key (lambda (ref) (symbol-name (getf ref :id))))
         :configuration-layers
         (mapcar (lambda (layer)
                   (list :bundle-id (getf layer :bundle-id)
                         :version (getf layer :version)
                         :configuration (getf layer :configuration)))
                 (getf result :configuration-layers)))))

(defun %merge-resolved-bundle-result (base incoming)
  (let* ((base-entries (getf base :resolved-bundles))
         (incoming-entries (getf incoming :resolved-bundles))
         (merged-entries (copy-list base-entries))
         (plugin-refs (copy-list (getf base :plugin-references)))
         (layers (copy-list (getf base :configuration-layers)))
         (order (copy-list (getf base :bundle-order))))
    (dolist (entry incoming-entries)
      (unless (find (getf entry :id) merged-entries
                    :key (lambda (existing) (getf existing :id)) :test #'eq)
        (setf merged-entries (append merged-entries (list (copy-tree entry))))))
    (dolist (ref (getf incoming :plugin-references))
      (setf plugin-refs (%merge-bundle-plugin-references plugin-refs ref)))
    (dolist (layer (getf incoming :configuration-layers))
      (setf layers (append layers (list (copy-tree layer)))))
    (dolist (id (getf incoming :bundle-order))
      (unless (member id order :test #'eq)
        (setf order (append order (list id)))))
    (let ((result
            (list :resolved-bundles merged-entries
                  :bundle-order order
                  :plugin-references
                  (sort plugin-refs #'string<
                        :key (lambda (ref) (symbol-name (getf ref :id))))
                  :configuration-layers layers
                  :compatibility
                  (%bootstrap-merge-plists
                   (or (getf base :compatibility) '())
                   (or (getf incoming :compatibility) '())))))
      (setf (getf result :digest) (%bundle-resolution-digest result))
      result)))

(defun %resolve-bundle-node (registry bundle stack visiting)
  (let* ((id (bundle-id bundle)))
    (when (member id visiting :test #'eq)
      (error 'bundle-dependency-cycle
             :bundle-id id
             :cycle (append (reverse (cons id visiting)) (list id))
             :reason (format nil "Bundle dependency cycle involving ~S." id)))
    (let* ((new-visiting (cons id visiting))
           (accumulator
             (list :resolved-bundles '()
                   :bundle-order '()
                   :plugin-references '()
                   :configuration-layers '()
                   :compatibility nil)))
      (dolist (reference (%bundle-references bundle))
        (let ((dependency-id (getf reference :id)))
          (let ((dependency (find-bundle registry dependency-id)))
            (cond
              ((null dependency)
               (unless (null (getf reference :required t))
                 (error 'unknown-bundle
                        :bundle-id dependency-id
                        :dependency id
                        :reason (format nil "Bundle ~S referenced by ~S is not registered."
                                        dependency-id id))))
              (t
               (when (member dependency-id new-visiting :test #'eq)
                 (error 'bundle-dependency-cycle
                        :bundle-id id
                        :cycle (append (reverse new-visiting) (list dependency-id))
                        :reason (format nil "Bundle dependency cycle involving ~S."
                                        dependency-id)))
               (unless (%version-satisfies-reference-p
                        (bundle-version dependency) reference)
                 (error 'bundle-version-incompatible
                        :bundle-id dependency-id
                        :dependency id
                        :required-version
                        (%version-constraint-description
                         (%reference-constraint-plist reference))
                        :actual-version (bundle-version dependency)
                        :reason
                        (format nil "Bundle ~S requires ~S version ~A, found ~A."
                                id dependency-id
                                (%version-constraint-description
                                 (%reference-constraint-plist reference))
                                (bundle-version dependency))))
               (setf accumulator
                     (%merge-resolved-bundle-result
                      accumulator
                      (%resolve-bundle-node registry dependency
                                            (cons id stack)
                                            new-visiting))))))))
      (let* ((plugin-refs
               (mapcar
                (lambda (reference)
                  (let ((copy (copy-tree reference)))
                    (setf (getf copy :constraints)
                          (list (%reference-constraint-plist reference)))
                    (setf (getf copy :sources)
                          (append (or (getf copy :sources) '())
                                  (list id)))
                    copy))
                (%bundle-plugin-references bundle)))
             (layer
               (when (%bundle-configuration bundle)
                 (list :bundle-id id
                       :version (bundle-version bundle)
                       :configuration (bundle-configuration bundle))))
             (self-result
               (list :resolved-bundles (list (%bundle-entry bundle))
                     :bundle-order (list id)
                     :plugin-references plugin-refs
                     :configuration-layers (when layer (list layer))
                     :compatibility (bundle-compatibility bundle))))
        (setf accumulator
              (%merge-resolved-bundle-result accumulator self-result)))
      (let ((result (copy-tree accumulator)))
        (setf (getf result :id) id
              (getf result :version) (bundle-version bundle)
              (getf result :description) (bundle-description bundle)
              (getf result :source) (bundle-source bundle))
        (setf (getf result :digest) (%bundle-resolution-digest result))
        result))))

(defun %version-satisfies-reference-p (version reference)
  (let ((constraint (%reference-constraint-plist reference)))
    (or (null constraint)
        (version-satisfies-constraint-p version constraint))))

(defgeneric resolve-bundle (registry bundle-or-id &key constraint)
  (:documentation "Recursively resolve BUNDLE-OR-ID and return a deterministic resolution plist.")
  (:method ((registry bundle-registry) bundle-or-id &key constraint)
    (let* ((bundle
             (cond
               ((typep bundle-or-id 'bundle) bundle-or-id)
               (t (find-bundle registry bundle-or-id))))
           (id (if bundle
                   (bundle-id bundle)
                   (%composition-name-key bundle-or-id "Bundle id" 'invalid-bundle))))
      (unless bundle
        (error 'unknown-bundle
               :bundle-id id
               :reason (format nil "Bundle ~S is not registered." id)))
      (when constraint
        (unless (version-satisfies-constraint-p (bundle-version bundle) constraint)
          (error 'bundle-version-incompatible
                 :bundle-id id
                 :required-version (%version-constraint-description constraint)
                 :actual-version (bundle-version bundle)
                 :reason (format nil "Bundle ~S version ~A does not satisfy ~A."
                                 id (bundle-version bundle)
                                 (%version-constraint-description constraint)))))
      (%resolve-bundle-node registry bundle nil nil))))
