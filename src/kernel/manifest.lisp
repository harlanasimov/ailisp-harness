(in-package #:ailh-kernel)

(defparameter +supported-plugin-manifest-version+ 2
  "Current plugin manifest schema version.")

(defparameter +plugin-manifest-max-bytes+ (* 1024 1024)
  "Maximum manifest file size in bytes accepted by LOAD-PLUGIN-DESCRIPTOR.")

(defparameter +plugin-manifest-max-depth+ 32
  "Maximum manifest S-expression nesting depth.")

(defparameter +plugin-manifest-max-nodes+ 16384
  "Maximum number of cons/number/symbol/string nodes in a manifest.")

(defparameter +plugin-manifest-max-string-length+ (* 1024 1024)
  "Maximum string or symbol-name length in a manifest.")

(defparameter +plugin-source-type-built-in+ :built-in
  "Source type for descriptors supplied by the built-in core plugin catalog.")

(defparameter +plugin-source-type-external+ :external
  "Source type for descriptors loaded from external manifests or plugin stores.")

(defparameter +plugin-source-types+
  (list +plugin-source-type-built-in+ +plugin-source-type-external+))

(defparameter +plugin-lifecycle-stages+
  '(:resolve :initialize :activate :deactivate :stop :unload :health :migrate)
  "Lifecycle stages accepted as manifest entry-point declarations.")

(defparameter +default-plugin-lifecycle-entry-points+
  '(:resolve "AILH-KERNEL:PLUGIN-RESOLVE"
    :initialize "AILH-KERNEL:PLUGIN-INITIALIZE"
    :activate "AILH-KERNEL:PLUGIN-ACTIVATE"
    :deactivate "AILH-KERNEL:PLUGIN-DEACTIVATE"
    :stop "AILH-KERNEL:PLUGIN-STOP"
    :unload "AILH-KERNEL:PLUGIN-UNLOAD"
    :health "AILH-KERNEL:PLUGIN-HEALTH")
  "Default entry points used when a manifest omits a lifecycle stage.")

(defun %plugin-manifest-safe-value-p (value)
  (let ((seen (make-hash-table :test #'eq))
        (node-count 0))
    (labels
        ((count-node ()
           (incf node-count)
           (<= node-count +plugin-manifest-max-nodes+))
         (walk-list (list depth)
           (loop for current = list then (cdr current)
                 do (cond
                      ((null current) (return t))
                      ((not (consp current)) (return (walk current depth)))
                      ((>= depth +plugin-manifest-max-depth+) (return nil))
                      ((gethash current seen) (return nil))
                      (t
                       (setf (gethash current seen) t)
                       (unless (count-node) (return nil))
                       (unless (walk (car current) (1+ depth)) (return nil))))))
         (walk (node depth)
           (cond
             ((>= depth +plugin-manifest-max-depth+) nil)
             ((or (null node) (eq node t)) t)
             ((symbolp node)
              (and (count-node)
                   (<= (length (symbol-name node))
                       +plugin-manifest-max-string-length+)))
             ((stringp node)
              (and (count-node)
                   (<= (length node)
                       +plugin-manifest-max-string-length+)))
             ((numberp node) (and (realp node) (count-node)))
             ((pathnamep node) (count-node))
             ((consp node) (and (count-node) (walk-list node depth)))
             (t nil))))
      (walk value 0))))

(defun %plugin-manifest-proper-plist-p (value)
  (handler-case
      (and (listp value) (integerp (list-length value)) (evenp (length value)))
    (error () nil)))

(defun %plugin-manifest-option-keys (plist allowed context)
  (unless (or (null plist) (%plugin-manifest-proper-plist-p plist))
    (error 'invalid-plugin-descriptor
           :source context
           :reason (format nil "Manifest declaration must be NIL or a property list, got ~S."
                           plist)))
  (let ((seen '()))
    (loop for (key nil) on plist by #'cddr
          do (unless (member key allowed :test #'eq)
               (error 'invalid-plugin-descriptor
                      :source context
                      :reason (format nil "Unknown key ~S in manifest declaration." key)))
             (when (member key seen :test #'eq)
               (error 'invalid-plugin-descriptor
                      :source context
                      :reason (format nil "Duplicate key ~S in manifest declaration." key)))
             (push key seen))
    plist))

(defun %normalize-plugin-source-type (value context)
  (let ((normalized
          (cond
            ((member value +plugin-source-types+ :test #'eq) value)
            ((and (stringp value) (plusp (length value)))
             (intern (string-upcase (substitute #\- #\_ value)) :keyword))
            ((and (symbolp value) value)
             (intern (string-upcase (substitute #\- #\_ (symbol-name value))) :keyword))
            (t nil))))
    (unless (member normalized +plugin-source-types+ :test #'eq)
      (error 'invalid-plugin-descriptor
             :source context
             :reason (format nil "Plugin source type must be one of ~{~S~^, ~}, got ~S."
                             +plugin-source-types+ value)))
    normalized))

(defun %normalize-plugin-symbol (value context label)
  (cond
    ((and value (symbolp value)) value)
    ((and (stringp value) (plusp (length value)))
     (intern (string-upcase (substitute #\- #\_ value)) :keyword))
    (t (error 'invalid-plugin-descriptor
              :source context
              :reason (format nil "~A must be a symbol or non-empty string, got ~S."
                              label value)))))

(defun %normalize-plugin-keyword-list (value context label)
  (cond
    ((null value) nil)
    ((not (listp value))
     (error 'invalid-plugin-descriptor
            :source context
            :reason (format nil "~A must be a list of keywords or strings." label)))
    (t
     (let ((normalized '())
           (seen '()))
       (dolist (item value (nreverse normalized))
         (let ((keyword
                 (cond
                   ((and item (keywordp item)) item)
                   ((and item (symbolp item))
                    (intern (string-upcase (substitute #\- #\_ (symbol-name item))) :keyword))
                   ((and (stringp item) (plusp (length item)))
                    (intern (string-upcase (substitute #\- #\_ item)) :keyword))
                   (t
                    (error 'invalid-plugin-descriptor
                           :source context
                           :reason (format nil "~A entry ~S must be a non-nil symbol or non-empty string."
                                           label item))))))
           (when (member keyword seen :test #'eq)
             (error 'invalid-plugin-descriptor
                    :source context
                    :reason (format nil "Duplicate ~A entry ~S." label keyword)))
           (push keyword seen)
           (push keyword normalized)))))))

(defun %normalize-plugin-dependency-entry (entry context label)
  (cond
    ((or (and entry (symbolp entry))
         (and (stringp entry) (plusp (length entry))))
     (list :id (%normalize-plugin-symbol entry context label)))
    ((%plugin-manifest-proper-plist-p entry)
     (let ((plist (copy-list entry)))
       (%plugin-manifest-option-keys plist '(:id :min-version :max-version) context)
       (let ((id (getf plist :id))
             (min-version (getf plist :min-version))
             (max-version (getf plist :max-version)))
         (unless id
           (error 'invalid-plugin-descriptor
                  :source context
                  :reason (format nil "~A entry is missing :ID." label)))
         (setf id (%normalize-plugin-symbol id context (format nil "~A :ID" label)))
         (dolist (bound (list (cons :min-version min-version)
                              (cons :max-version max-version)))
           (let ((value (cdr bound)))
             (when value
               (unless (stringp value)
                 (error 'invalid-plugin-descriptor
                        :source context
                        :reason (format nil "~A ~A must be a dotted numeric string, got ~S."
                                        label (car bound) value)))
               (handler-case (%validate-version-string value)
                 (invalid-version-string ()
                   (error 'invalid-plugin-descriptor
                          :source context
                          :reason (format nil "~A ~A must be a dotted numeric string, got ~S."
                                          label (car bound) value)))))))
         (when (and min-version max-version
                    (> (compare-versions min-version max-version) 0))
           (error 'invalid-plugin-descriptor
                  :source context
                  :reason "Dependency minimum version exceeds maximum version."))
         (append (list :id id)
                 (when min-version (list :min-version min-version))
                 (when max-version (list :max-version max-version))))))
    (t
     (error 'invalid-plugin-descriptor
            :source context
            :reason (format nil "~A entry must be a dependency symbol or property list, got ~S."
                            label entry)))))

(defun %normalize-plugin-dependencies (value context)
  (let ((plist (or value '())))
    (%plugin-manifest-option-keys plist '(:required :optional) context)
    (let ((required-raw (getf plist :required))
          (optional-raw (getf plist :optional)))
      (dolist (pair (list (cons :required required-raw)
                          (cons :optional optional-raw)))
        (unless (or (null (cdr pair)) (listp (cdr pair)))
          (error 'invalid-plugin-descriptor
                 :source context
                 :reason (format nil "Dependency ~S list must be NIL or a list."
                                 (car pair)))))
      (let ((required-entries
              (mapcar (lambda (entry)
                        (%normalize-plugin-dependency-entry
                         entry context "Required dependency"))
                      required-raw))
            (optional-entries
              (mapcar (lambda (entry)
                        (%normalize-plugin-dependency-entry
                         entry context "Optional dependency"))
                      optional-raw)))
        (let ((required-ids (mapcar (lambda (entry) (getf entry :id)) required-entries))
              (optional-ids (mapcar (lambda (entry) (getf entry :id)) optional-entries))
              (seen '()))
          (dolist (id (append required-ids optional-ids))
            (when (member id seen :test #'eq)
              (error 'invalid-plugin-descriptor
                     :source context
                     :reason (format nil "Duplicate declared dependency ~S." id)))
            (push id seen))
          (values required-ids
                  optional-ids
                  (remove-if (lambda (entry)
                               (and (null (getf entry :min-version))
                                    (null (getf entry :max-version))))
                             (append required-entries optional-entries))))))))

(defun %normalize-plugin-service-entry (entry context label provided-p)
  (let ((plist
          (cond
            ((or (and entry (symbolp entry))
                 (and (stringp entry) (plusp (length entry))))
             (list :id entry))
            ((%plugin-manifest-proper-plist-p entry)
             (copy-list entry))
            (t
             (error 'invalid-plugin-descriptor
                    :source context
                    :reason (format nil "~A entry must be a service id or property list, got ~S."
                                    label entry))))))
    (if provided-p
        (progn
          (%plugin-manifest-option-keys plist '(:id :version :contract-version) context)
          (let* ((id (%normalize-plugin-symbol (getf plist :id) context
                                               (format nil "~A :ID" label)))
                 (version (or (getf plist :version)
                              (getf plist :contract-version))))
            (unless version
              (error 'invalid-plugin-descriptor
                     :source context
                     :reason (format nil "~A :VERSION is required." label)))
            (unless (stringp version)
              (error 'invalid-plugin-descriptor
                     :source context
                     :reason (format nil "~A :VERSION must be a string, got ~S."
                                     label version)))
            (handler-case (%validate-version-string version)
              (invalid-version-string ()
                (error 'invalid-plugin-descriptor
                       :source context
                       :reason (format nil "~A :VERSION must be a dotted numeric string, got ~S."
                                       label version))))
            (list :id id :version version)))
        (progn
          (%plugin-manifest-option-keys plist '(:id :contract-version :version :required) context)
          (let* ((id (%normalize-plugin-symbol (getf plist :id) context
                                               (format nil "~A :ID" label)))
                 (contract-version (or (getf plist :contract-version)
                                       (getf plist :version)
                                       +default-service-injection-contract-version+))
                 (required (getf plist :required t)))
            (unless (stringp contract-version)
              (error 'invalid-plugin-descriptor
                     :source context
                     :reason (format nil "~A :CONTRACT-VERSION must be a string, got ~S."
                                     label contract-version)))
            (handler-case (%validate-version-string contract-version)
              (invalid-version-string ()
                (error 'invalid-plugin-descriptor
                       :source context
                       :reason (format nil "~A :CONTRACT-VERSION must be a dotted numeric string, got ~S."
                                       label contract-version))))
            (unless (member required '(t nil) :test #'eq)
              (error 'invalid-plugin-descriptor
                     :source context
                     :reason (format nil "~A :REQUIRED must be T or NIL, got ~S."
                                     label required)))
            (list :id id :contract-version contract-version
                  :required (not (null required))))))))

(defun %normalize-plugin-event-entry (entry context label)
  (let ((plist
          (cond
            ((or (and entry (symbolp entry))
                 (and (stringp entry) (plusp (length entry))))
             (list :type entry))
            ((%plugin-manifest-proper-plist-p entry)
             (copy-list entry))
            (t
             (error 'invalid-plugin-descriptor
                    :source context
                    :reason (format nil "~A entry must be an event type or property list, got ~S."
                                    label entry))))))
    (unless (getf plist :type)
      (error 'invalid-plugin-descriptor
             :source context
             :reason (format nil "~A entry is missing :TYPE." label)))
    (unless (%plugin-manifest-safe-value-p plist)
      (error 'invalid-plugin-descriptor
             :source context
             :reason (format nil "~A entry contains an unsafe value." label)))
    (setf (getf plist :type)
          (%normalize-plugin-symbol (getf plist :type) context
                                    (format nil "~A :TYPE" label)))
    plist))

(defun %normalize-plugin-protocol-declaration (value context label)
  "Normalize :PROVIDES or :CONSUMES declaration plist."
  (let* ((plist (or value '())))
    (%plugin-manifest-option-keys plist '(:services :events) context)
    (let ((services-raw (getf plist :services))
          (events-raw (getf plist :events)))
      (unless (or (null services-raw) (listp services-raw))
        (error 'invalid-plugin-descriptor
               :source context
               :reason (format nil "~A :SERVICES must be NIL or a list." label)))
      (unless (or (null events-raw) (listp events-raw))
        (error 'invalid-plugin-descriptor
               :source context
               :reason (format nil "~A :EVENTS must be NIL or a list." label)))
      (list :services services-raw :events events-raw))))

(defun %normalize-plugin-lifecycle (value context)
  (let ((plist (or value '())))
    (%plugin-manifest-option-keys plist +plugin-lifecycle-stages+ context)
    (let ((normalized (copy-list +default-plugin-lifecycle-entry-points+)))
      (loop for (stage function) on plist by #'cddr
            do (unless (or (functionp function)
                           (and function (symbolp function))
                           (and (stringp function) (plusp (length function))))
                 (error 'invalid-plugin-descriptor
                        :source context
                        :reason (format nil "Lifecycle stage ~S entry point must be a function, symbol, or non-empty string, got ~S."
                                        stage function)))
               (setf (getf normalized stage) function))
      normalized)))

(defun %normalize-plugin-configuration (value context)
  (cond
    ((null value) nil)
    ((%plugin-manifest-proper-plist-p value)
     (let ((copy (copy-tree value)))
       (unless (%plugin-manifest-safe-value-p copy)
         (error 'invalid-plugin-descriptor
                :source context
                :reason "Plugin configuration requirements contain an unsafe value."))
       (loop for (key nil) on copy by #'cddr
             do (unless (keywordp key)
                  (error 'invalid-plugin-descriptor
                         :source context
                         :reason (format nil "Plugin configuration requirement key must be a keyword, got ~S."
                                         key))))
       copy))
    (t
     (error 'invalid-plugin-descriptor
            :source context
            :reason "Plugin configuration requirements must be NIL or a property list."))))

(defun %normalize-plugin-descriptor-metadata (value source)
  (cond
    ((null value) nil)
    ((%plugin-manifest-proper-plist-p value)
     (let ((copy (copy-tree value))
           (seen '()))
       (loop for (key nil) on copy by #'cddr
             do (unless (and key (symbolp key))
                  (error 'invalid-plugin-descriptor
                         :source source
                         :reason
                         (format nil "Descriptor metadata key must be a non-nil symbol, got ~S."
                                 key)))
                (when (member key seen :test #'eq)
                  (error 'invalid-plugin-descriptor
                         :source source
                         :reason (format nil "Duplicate descriptor metadata key ~S." key)))
                (push key seen))
       (unless (%plugin-manifest-safe-value-p copy)
         (error 'invalid-plugin-descriptor
                :source source
                :reason "Descriptor metadata contains an unsafe value."))
       copy))
    (t
     (error 'invalid-plugin-descriptor
            :source source
            :reason "Descriptor metadata must be NIL or a property list."))))

(defun %normalize-plugin-manifest-services (provided-raw consumed-raw provided-published-raw consumed-subscribed-raw context)
  (let ((provided
          (mapcar (lambda (entry)
                    (%normalize-plugin-service-entry entry context "Provided service" t))
                  provided-raw))
        (consumed
          (mapcar (lambda (entry)
                    (%normalize-plugin-service-entry entry context "Consumed service" nil))
                  consumed-raw)))
    (let ((provided-ids '()))
      (dolist (entry provided)
        (let ((id (getf entry :id)))
          (when (member id provided-ids :test #'eq)
            (error 'invalid-plugin-descriptor
                   :source context
                   :reason (format nil "Duplicate provided service ~S." id)))
          (push id provided-ids)))
      (let ((published
              (mapcar (lambda (entry)
                        (%normalize-plugin-event-entry entry context "Published event"))
                      provided-published-raw))
            (subscribed
              (mapcar (lambda (entry)
                        (%normalize-plugin-event-entry entry context "Subscribed event"))
                      consumed-subscribed-raw)))
        (dolist (events (list (cons "Published" published)
                              (cons "Subscribed" subscribed)))
          (let ((seen '()))
            (dolist (event (cdr events))
              (let ((type (getf event :type)))
                (when (member type seen :test #'eq)
                  (error 'invalid-plugin-descriptor
                         :source context
                         :reason (format nil "Duplicate ~A event ~S."
                                         (car events) type)))
                (push type seen)))))
        (let ((required-services
                (mapcar (lambda (entry)
                          (list :id (getf entry :id)
                                :contract-version (getf entry :contract-version)))
                        (remove-if-not (lambda (entry) (getf entry :required))
                                       consumed)))
              (optional-services
                (mapcar (lambda (entry)
                          (list :id (getf entry :id)
                                :contract-version (getf entry :contract-version)))
                        (remove-if-not (lambda (entry) (not (getf entry :required)))
                                       consumed))))
          (multiple-value-bind (required-normalized optional-normalized)
              (%normalize-plugin-service-injections
               required-services optional-services provided-ids
               (lambda (reason)
                 (error 'invalid-plugin-descriptor
                        :source context
                        :reason reason)))
            (values provided consumed required-normalized optional-normalized
                    published subscribed)))))))

(defclass plugin-descriptor ()
  ((id :initarg :id :reader plugin-descriptor-id)
   (system :initarg :system :reader plugin-descriptor-system)
   (factory :initarg :factory :reader plugin-descriptor-factory)
   (description :initarg :description :initform nil :reader plugin-descriptor-description)
   (source :initarg :source :initform nil :reader plugin-descriptor-source)
   (source-type :initarg :source-type :initform :external :reader plugin-descriptor-source-type)
   (version :initarg :version :initform +ailisp-harness-version+ :reader plugin-descriptor-version)
   (kernel-min-version :initarg :kernel-min-version :initform nil
                        :reader plugin-descriptor-kernel-min-version)
   (kernel-max-version :initarg :kernel-max-version :initform nil
                        :reader plugin-descriptor-kernel-max-version)
   (manifest-version :initarg :manifest-version
                     :initform +supported-plugin-manifest-version+
                     :reader plugin-descriptor-manifest-version)
   (required-dependencies :initarg :required-dependencies :initform '()
                          :reader plugin-descriptor-required-dependencies)
   (optional-dependencies :initarg :optional-dependencies :initform '()
                          :reader plugin-descriptor-optional-dependencies)
   (dependency-requirements :initarg :dependency-requirements :initform '()
                            :reader plugin-descriptor-dependency-requirements)
   (provided-services :initarg :provided-services :initform '()
                      :reader plugin-descriptor-provided-services)
   (consumed-services :initarg :consumed-services :initform '()
                      :reader plugin-descriptor-consumed-services)
   (required-services :initarg :required-services :initform '()
                      :reader plugin-descriptor-required-services)
   (optional-services :initarg :optional-services :initform '()
                      :reader plugin-descriptor-optional-services)
   (published-events :initarg :published-events :initform '()
                     :reader plugin-descriptor-published-events)
   (subscribed-events :initarg :subscribed-events :initform '()
                      :reader plugin-descriptor-subscribed-events)
   (lifecycle-entry-points :initarg :lifecycle-entry-points :initform nil
                           :reader plugin-descriptor-lifecycle-entry-points)
   (configuration-requirements :initarg :configuration-requirements :initform nil
                               :reader plugin-descriptor-configuration-requirements)
   (capabilities :initarg :capabilities :initform nil
                 :reader plugin-descriptor-capabilities)
   (permissions :initarg :permissions :initform nil
                :reader plugin-descriptor-permissions)
   (metadata :initarg :metadata :initform nil :reader plugin-descriptor-metadata))
  (:documentation "Declarative plugin manifest and loadable definition.

A manifest declares plugin identity, version and Kernel compatibility,
required/optional dependencies, lifecycle entry points, provided and consumed
services, published and subscribed events, configuration requirements,
capabilities, and permissions. FACTORY may be a function, symbol, or string."))

(defun plugin-descriptor-kernel-compatibility (descriptor)
  "Return DESCRIPTOR's Kernel compatibility plist."
  (check-type descriptor plugin-descriptor)
  (append (when (plugin-descriptor-kernel-min-version descriptor)
            (list :min-version (plugin-descriptor-kernel-min-version descriptor)))
          (when (plugin-descriptor-kernel-max-version descriptor)
            (list :max-version (plugin-descriptor-kernel-max-version descriptor)))))

(defun %merge-requirement-entries (required optional requirements context)
  (declare (ignore context))
  (flet ((merge-entry (entry)
           (let* ((id (if (and (listp entry) (not (symbolp entry)))
                          (getf entry :id)
                          entry))
                  (matching (find-if (lambda (requirement)
                                       (eq (getf requirement :id) id))
                                     requirements)))
             (cond
               ((and (listp entry) (not (symbolp entry)))
                (append (copy-list entry)
                        (when matching
                          (append (when (getf matching :min-version)
                                    (list :min-version (getf matching :min-version)))
                                  (when (getf matching :max-version)
                                    (list :max-version (getf matching :max-version)))))))
               (matching
                (append (list :id entry)
                        (when (getf matching :min-version)
                          (list :min-version (getf matching :min-version)))
                        (when (getf matching :max-version)
                          (list :max-version (getf matching :max-version)))))
               (t entry)))))
    (values (mapcar #'merge-entry required)
            (mapcar #'merge-entry optional))))

(defun make-plugin-descriptor (&rest options
                               &key id system factory description source
                                    (source-type +plugin-source-type-external+)
                                    (version +ailisp-harness-version+)
                                    kernel-compatibility kernel-min-version
                                    kernel-max-version
                                    (manifest-version +supported-plugin-manifest-version+)
                                    dependencies required-dependencies
                                    optional-dependencies dependency-requirements
                                    lifecycle lifecycle-entry-points
                                    provides consumes
                                    provided-services consumed-services
                                    required-services
                                    optional-services
                                    published-events subscribed-events
                                    configuration configuration-requirements
                                    capabilities permissions metadata
                               &allow-other-keys)
  "Create and validate a plugin descriptor/manifest.

Canonical manifest shape uses structured fields: :KERNEL-COMPATIBILITY,
:DEPENDENCIES (:REQUIRED ... :OPTIONAL ...), :LIFECYCLE, :PROVIDES
(:SERVICES ... :EVENTS ...), :CONSUMES (:SERVICES ... :EVENTS ...),
:CONFIGURATION, :CAPABILITIES, :PERMISSIONS, and :METADATA. Flat convenience
keys for the same new fields are also accepted; legacy manifest fields are
rejected."
  (flet ((invalid (reason)
           (error 'invalid-plugin-descriptor :source source :reason reason)))
    (let ((allowed-option-keys
            '(:id :system :factory :description :source :source-type :version
              :kernel-compatibility :kernel-min-version :kernel-max-version
              :manifest-version :dependencies :required-dependencies
              :optional-dependencies :dependency-requirements :lifecycle
              :lifecycle-entry-points :provides :consumes :provided-services
              :consumed-services :required-services :optional-services
              :published-events :subscribed-events :configuration
              :configuration-requirements :capabilities :permissions :metadata)))
      (loop for (key nil) on options by #'cddr
            do (unless (member key allowed-option-keys :test #'eq)
                 (invalid (format nil "Unknown descriptor key ~S." key)))))
    (unless (and id (symbolp id))
      (invalid "Plugin id must be a non-nil symbol."))
    (unless (and (stringp system) (plusp (length system)))
      (invalid "Plugin system must be a non-empty string."))
    (unless (or (functionp factory)
                (and factory (symbolp factory))
                (and (stringp factory) (plusp (length factory))))
      (invalid "Plugin factory must be a function, symbol, or non-empty string."))
    (unless (or (null description) (stringp description))
      (invalid "Plugin description must be NIL or a string."))
    (unless (and (stringp version) (plusp (length version)))
      (invalid "Plugin version must be a non-empty dotted numeric string."))
    (handler-case (%validate-version-string version)
      (error () (invalid "Plugin version must be a dotted numeric string.")))
    (unless (and (integerp manifest-version) (plusp manifest-version))
      (invalid "Manifest version must be a positive integer."))
    (let* ((compat (or kernel-compatibility '()))
           (resolved-min (or kernel-min-version (getf compat :min-version)))
           (resolved-max (or kernel-max-version (getf compat :max-version))))
      (%plugin-manifest-option-keys
       compat '(:min-version :max-version) source)
      (dolist (entry (list (cons resolved-min ":KERNEL-COMPATIBILITY :MIN-VERSION")
                           (cons resolved-max ":KERNEL-COMPATIBILITY :MAX-VERSION")))
        (when (car entry)
          (unless (and (stringp (car entry)) (plusp (length (car entry))))
            (invalid (format nil "~A must be a dotted numeric string." (cdr entry))))
          (handler-case (%validate-version-string (car entry))
            (error () (invalid (format nil "~A must be a dotted numeric string." (cdr entry)))))))
      (when (and resolved-min resolved-max
                 (> (compare-versions resolved-min resolved-max) 0))
        (invalid "Kernel compatibility minimum version exceeds maximum version."))
      (let* ((normalized-source-type
               (%normalize-plugin-source-type source-type source))
             (normalized-metadata
               (%normalize-plugin-descriptor-metadata metadata source))
             (normalized-configuration
               (%normalize-plugin-configuration
                (or configuration configuration-requirements) source))
             (normalized-capabilities
               (%normalize-plugin-keyword-list capabilities source "Plugin capability"))
             (normalized-permissions
               (%normalize-plugin-keyword-list permissions source "Plugin permission"))
             (normalized-lifecycle
               (%normalize-plugin-lifecycle
                (or lifecycle lifecycle-entry-points) source)))
        (multiple-value-bind (merged-required merged-optional)
            (%merge-requirement-entries required-dependencies
                                        optional-dependencies
                                        dependency-requirements
                                        source)
          (let* ((resolved-dependencies
                   (or dependencies
                       (list :required merged-required
                             :optional merged-optional)))
                 (resolved-provides
                   (or provides
                       (when (or provided-services published-events)
                         (list :services provided-services
                               :events published-events))))
                 (resolved-consumes
                   (or consumes
                       (when (or consumed-services required-services
                                 optional-services subscribed-events)
                         (list
                          :services
                          (append
                           (mapcar (lambda (entry)
                                     (if (symbolp entry)
                                         (list :id entry)
                                         (copy-tree entry)))
                                   consumed-services)
                           (mapcar (lambda (entry)
                                     (append
                                      (if (symbolp entry)
                                          (list :id entry)
                                          (copy-tree entry))
                                      (list :required t)))
                                   required-services)
                           (mapcar (lambda (entry)
                                     (append
                                      (if (symbolp entry)
                                          (list :id entry)
                                          (copy-tree entry))
                                      (list :required nil)))
                                   optional-services))
                          :events subscribed-events)))))
            (multiple-value-bind (required-dependencies optional-dependencies
                                  dependency-requirements)
                (%normalize-plugin-dependencies resolved-dependencies source)
              (when (or (member id required-dependencies :test #'eq)
                        (member id optional-dependencies :test #'eq))
                (invalid (format nil "Plugin ~S cannot depend on itself." id)))
              (let* ((provides-plist
                       (%normalize-plugin-protocol-declaration
                        resolved-provides source ":PROVIDES"))
                     (consumes-plist
                       (%normalize-plugin-protocol-declaration
                        resolved-consumes source ":CONSUMES")))
                (multiple-value-bind (provided-services consumed-services
                                      required-services optional-services
                                      published-events subscribed-events)
                    (%normalize-plugin-manifest-services
                     (getf provides-plist :services)
                     (getf consumes-plist :services)
                     (getf provides-plist :events)
                     (getf consumes-plist :events)
                     source)
                  (make-instance 'plugin-descriptor
                                 :id id
                                 :system system
                                 :factory factory
                                 :description description
                                 :source source
                                 :source-type normalized-source-type
                                 :version version
                                 :kernel-min-version resolved-min
                                 :kernel-max-version resolved-max
                                 :manifest-version manifest-version
                                 :required-dependencies required-dependencies
                                 :optional-dependencies optional-dependencies
                                 :dependency-requirements dependency-requirements
                                 :provided-services provided-services
                                 :consumed-services consumed-services
                                 :required-services required-services
                                 :optional-services optional-services
                                 :published-events published-events
                                 :subscribed-events subscribed-events
                                 :lifecycle-entry-points normalized-lifecycle
                                 :configuration-requirements normalized-configuration
                                 :capabilities normalized-capabilities
                                 :permissions normalized-permissions
                                 :metadata normalized-metadata))))))))))


(defparameter +plugin-dsl-clause-keys+
  '(:id :system :factory :implementation :description :version
    :kernel-compatibility :manifest-version :dependencies :lifecycle
    :provides :consumes :configuration :capabilities :permissions :metadata)
  "Manifest-v2 clause keys accepted by DEFINE-PLUGIN.")

(defun %plugin-dsl-error (reason)
  (error 'invalid-plugin-descriptor :source 'define-plugin :reason reason))

(defun %plugin-dsl-default-id (name)
  (cond
    ((keywordp name) name)
    ((and (symbolp name) name)
     (intern (string-upcase (substitute #\- #\_ (symbol-name name))) :keyword))
    ((and (stringp name) (plusp (length name)))
     (intern (string-upcase (substitute #\- #\_ name)) :keyword))
    (t (%plugin-dsl-error
        (format nil "DEFINE-PLUGIN name must be a symbol, keyword, or non-empty string, got ~S."
                name)))))

(defun %plugin-dsl-default-system (name)
  (cond
    ((and (stringp name) (plusp (length name))) name)
    ((and (symbolp name) name)
     (let ((text (string-downcase (symbol-name name))))
       (if (plusp (length text)) text "plugin")))
    (t "plugin")))

(defun %plugin-dsl-literal-form (form)
  "Return FORM as a literal descriptor value without macro-expansion evaluation.

Explicit QUOTE/FUNCTION/LAMBDA forms are preserved so callers can bind factory
and lifecycle designators; all other forms are quoted as declarative metadata."
  (if (and (consp form)
           (member (first form) '(quote function lambda) :test #'eq))
      form
      `(quote ,form)))

(defun %plugin-dsl-implementation-factory (implementation)
  "Return a factory designator for a DEFINE-PLUGIN :IMPLEMENTATION value."
  (cond
    ((functionp implementation) implementation)
    ((and (stringp implementation) (plusp (length implementation)))
     implementation)
    ((and (symbolp implementation) implementation)
     (let ((class (find-class implementation nil)))
       (cond
         (class
          (lambda (&rest initargs)
            (apply #'make-instance class initargs)))
         ((fboundp implementation) (symbol-function implementation))
         (t (%plugin-dsl-error
             (format nil "Plugin implementation ~S is neither a class nor an fbound function."
                     implementation))))))
    (t (%plugin-dsl-error
        (format nil "Plugin implementation must be a class/function symbol, function, or non-empty string, got ~S."
                implementation)))))

(defmacro define-plugin (name &rest clauses)
  "Build a validated manifest-v2 PLUGIN-DESCRIPTOR from declarative CLAUSES.

NAME supplies the default :ID (and a default :SYSTEM string). Each clause is
a two-element list (:KEY VALUE); values are declarative metadata. :IMPLEMENTATION
maps a class or factory symbol to the descriptor :FACTORY binding. Expansion
only builds metadata and performs no lifecycle, ASDF, or platform side effects;
validation, resolution, activation, and Scope ownership happen through the
Plugin Manager."
  (let ((options '())
        (seen '()))
    (dolist (clause clauses)
      (unless (and (listp clause)
                   (integerp (list-length clause))
                   (= (length clause) 2))
        (%plugin-dsl-error
         (format nil "DEFINE-PLUGIN clause must be a two-element list (:KEY VALUE), got ~S."
                 clause)))
      (let ((key (first clause)))
        (unless (and key (keywordp key))
          (%plugin-dsl-error
           (format nil "DEFINE-PLUGIN clause key must be a keyword, got ~S." key)))
        (unless (member key +plugin-dsl-clause-keys+ :test #'eq)
          (%plugin-dsl-error
           (format nil "Unknown DEFINE-PLUGIN clause ~S." key)))
        (when (member key seen :test #'eq)
          (%plugin-dsl-error
           (format nil "Duplicate DEFINE-PLUGIN clause ~S." key)))
        (push key seen)
        (push (cons key (second clause)) options)))
    (setf options (nreverse options))
    (when (and (member :factory seen :test #'eq)
               (member :implementation seen :test #'eq))
      (%plugin-dsl-error "DEFINE-PLUGIN accepts either :FACTORY or :IMPLEMENTATION, not both."))
    (let* ((id-entry (assoc :id options))
           (system-entry (assoc :system options))
           (factory-entry (assoc :factory options))
           (implementation-entry (assoc :implementation options))
           (id-form (if id-entry
                        (%plugin-dsl-literal-form (cdr id-entry))
                        (%plugin-dsl-default-id name)))
           (system-form (if system-entry
                            (%plugin-dsl-literal-form (cdr system-entry))
                            (%plugin-dsl-default-system name)))
           (factory-form (cond
                           (factory-entry
                            (%plugin-dsl-literal-form (cdr factory-entry)))
                           (implementation-entry
                            `(%plugin-dsl-implementation-factory
                              ,(%plugin-dsl-literal-form
                                (cdr implementation-entry))))
                           (t nil)))
           (remaining (remove-if
                       (lambda (entry)
                         (member (car entry) '(:id :system :factory :implementation)
                                 :test #'eq))
                       options)))
      `(make-plugin-descriptor
         :id ,id-form
         :system ,system-form
         ,@(when factory-form (list :factory factory-form))
         ,@(loop for (key . value) in remaining
                 append (list key (%plugin-dsl-literal-form value)))))))

(defun plugin-descriptor-compatibility-report
    (descriptor &key (runtime-version +ailisp-harness-version+))
  "Return a compatibility report for DESCRIPTOR against RUNTIME-VERSION."
  (check-type descriptor plugin-descriptor)
  (let ((issues '()))
    (when (/= (plugin-descriptor-manifest-version descriptor)
              +supported-plugin-manifest-version+)
      (push (list :issue :unsupported-manifest-version
                  :message (format nil "Manifest version ~D is not supported (expected ~D)."
                                   (plugin-descriptor-manifest-version descriptor)
                                   +supported-plugin-manifest-version+)) issues))
    (when (and (plugin-descriptor-kernel-min-version descriptor)
               (< (compare-versions runtime-version
                                    (plugin-descriptor-kernel-min-version descriptor)) 0))
      (push (list :issue :runtime-too-old
                  :message (format nil "Kernel ~A is older than required minimum ~A."
                                   runtime-version
                                   (plugin-descriptor-kernel-min-version descriptor))
                  :required-version
                  (plugin-descriptor-kernel-min-version descriptor)
                  :actual-version runtime-version)
            issues))
    (when (and (plugin-descriptor-kernel-max-version descriptor)
               (> (compare-versions runtime-version
                                    (plugin-descriptor-kernel-max-version descriptor)) 0))
      (push (list :issue :runtime-too-new
                  :message (format nil "Kernel ~A is newer than supported maximum ~A."
                                   runtime-version
                                   (plugin-descriptor-kernel-max-version descriptor))
                  :required-version
                  (plugin-descriptor-kernel-max-version descriptor)
                  :actual-version runtime-version)
            issues))
    (list :ok (null issues)
          :plugin-id (plugin-descriptor-id descriptor)
          :source-type (plugin-descriptor-source-type descriptor)
          :manifest-version (plugin-descriptor-manifest-version descriptor)
          :runtime-version runtime-version
          :kernel-min-version (plugin-descriptor-kernel-min-version descriptor)
          :kernel-max-version (plugin-descriptor-kernel-max-version descriptor)
          :required-services (copy-tree (plugin-descriptor-required-services descriptor))
          :optional-services (copy-tree (plugin-descriptor-optional-services descriptor))
          :issues (nreverse issues))))

(defun validate-plugin-descriptor-compatibility
    (descriptor &key (runtime-version +ailisp-harness-version+))
  "Signal PLUGIN-COMPATIBILITY-ERROR when DESCRIPTOR is incompatible."
  (let ((report (plugin-descriptor-compatibility-report
                 descriptor :runtime-version runtime-version)))
    (unless (getf report :ok)
      (let ((first-issue (first (getf report :issues))))
        (error 'plugin-compatibility-error
               :plugin-id (plugin-descriptor-id descriptor)
               :reason (getf first-issue :message)
               :required-version (getf first-issue :required-version)
               :actual-version (getf first-issue :actual-version))))
    report))
