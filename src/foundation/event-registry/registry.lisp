(in-package #:ailh-event-registry)

(defclass event-descriptor ()
  ((type :initarg :type
         :reader event-descriptor-type)
   (version :initarg :version
            :initform 1
            :reader event-descriptor-version)
   (class-name :initarg :class-name
               :initform nil
               :reader event-descriptor-class-name)
   (encoder :initarg :encoder
            :initform nil
            :reader event-descriptor-encoder)
   (decoder :initarg :decoder
            :initform nil
            :reader event-descriptor-decoder)
   (upcasters :initform '()
              :accessor %event-descriptor-upcasters)
   (metadata :initarg :metadata
             :initform nil
             :reader event-descriptor-metadata))
  (:documentation "Versioned metadata and codec for one registered event type."))

(defun event-descriptor-upcasters (descriptor)
  "Return the ordered upcasters registered on DESCRIPTOR."
  (check-type descriptor event-descriptor)
  (reverse (copy-list (%event-descriptor-upcasters descriptor))))

(defclass event-handler ()
  ((kind :initarg :kind
         :reader event-handler-kind)
   (type :initarg :type
         :reader event-handler-type)
   (name :initarg :name
         :initform nil
         :reader event-handler-name)
   (function :initarg :function
             :reader event-handler-function)
   (priority :initarg :priority
             :initform 0
             :reader event-handler-priority)
   (metadata :initarg :metadata
             :initform nil
             :reader event-handler-metadata))
  (:documentation "Registered consumer handler for projections, telemetry, control, NDJSON, or extensions."))

(defclass event-registry ()
  ((descriptors :initform (make-hash-table :test #'eq)
                :reader %event-descriptors)
   (handlers :initform (make-hash-table :test #'equal)
             :reader %event-handlers))
  (:documentation "Event type descriptors, upcasters, and consumer handlers."))

(defun make-event-registry ()
  "Create an empty EVENT-REGISTRY."
  (make-instance 'event-registry))

(defvar *event-registry* (make-event-registry)
  "Default event registry populated by built-in and loaded subsystem registrations.")

(defun current-event-registry ()
  "Return the current event registry special variable value."
  *event-registry*)

(defmacro with-event-registry ((registry) &body body)
  "Evaluate BODY with REGISTRY bound as *EVENT-REGISTRY*."
  `(let ((*event-registry* ,registry))
     ,@body))

(defun %registry (registry)
  (check-type registry event-registry)
  registry)

(defun %validate-upcasters (upcasters current-version type)
  (unless (or (null upcasters) (listp upcasters))
    (%invalid-entry type "Upcasters must be a list, got ~S." upcasters))
  (dolist (entry upcasters)
    (unless (and (consp entry)
                 (integerp (car entry))
                 (plusp (car entry))
                 (< (car entry) current-version)
                 (functionp (cdr entry)))
      (%invalid-entry type
                      "Upcaster entry must be (from-version . function) with from-version below ~D, got ~S."
                      current-version entry)))
  upcasters)

(defun register-event-type (registry &key type version class-name encoder decoder
                                          upcasters metadata (replace nil))
  "Register event TYPE in REGISTRY and return its EVENT-DESCRIPTOR."
  (%registry registry)
  (unless (and type (keywordp type))
    (%invalid-entry type "Event type must be a keyword, got ~S." type))
  (let ((effective-version (or version 1)))
    (unless (and (integerp effective-version) (plusp effective-version))
      (%invalid-entry type "Event version must be a positive integer, got ~S."
                      effective-version))
    (when (and encoder (not (functionp encoder)))
      (%invalid-entry type "Event encoder must be NIL or a function, got ~S." encoder))
    (when (and decoder (not (functionp decoder)))
      (%invalid-entry type "Event decoder must be NIL or a function, got ~S." decoder))
    (%validate-metadata metadata type)
    (%validate-upcasters upcasters effective-version type)
    (let ((existing (gethash type (%event-descriptors registry))))
      (when (and existing (not replace))
        (error 'duplicate-event-type
               :type type
               :existing-version (event-descriptor-version existing)
               :reason (format nil "Event type ~S is already registered at version ~D."
                               type (event-descriptor-version existing))))
      (when (and existing replace
                 (< effective-version (event-descriptor-version existing)))
        (error 'event-version-conflict
               :type type
               :version effective-version
               :current-version (event-descriptor-version existing)
               :reason (format nil "Cannot replace event type ~S version ~D with lower version ~D."
                               type (event-descriptor-version existing) effective-version))))
    (let ((descriptor
            (make-instance 'event-descriptor
                           :type type
                           :version effective-version
                           :class-name class-name
                           :encoder encoder
                           :decoder decoder
                           :metadata metadata)))
      (dolist (entry upcasters)
        (push entry (%event-descriptor-upcasters descriptor)))
      (setf (gethash type (%event-descriptors registry)) descriptor)
      descriptor)))

(defun register-event-upcaster (registry type from-version function)
  "Register an upcaster transforming payload version FROM-VERSION to the next version."
  (%registry registry)
  (let ((descriptor (gethash type (%event-descriptors registry))))
    (unless descriptor
      (error 'unknown-event-type :type type))
    (unless (and (integerp from-version) (plusp from-version))
      (%invalid-entry type "Upcaster version must be a positive integer, got ~S."
                      from-version))
    (when (>= from-version (event-descriptor-version descriptor))
      (error 'event-version-conflict
             :type type
             :version from-version
             :current-version (event-descriptor-version descriptor)
             :reason (format nil "Upcaster version ~D must be below current version ~D."
                             from-version (event-descriptor-version descriptor))))
    (unless (functionp function)
      (%invalid-entry type "Upcaster must be a function, got ~S." function))
    (dolist (existing (%event-descriptor-upcasters descriptor))
      (when (= (car existing) from-version)
        (error 'duplicate-event-upcaster
               :type type
               :from-version from-version
               :reason (format nil "An upcaster from version ~D already exists."
                               from-version))))
    (push (cons from-version function) (%event-descriptor-upcasters descriptor))
    descriptor))

(defun find-event-descriptor (registry type)
  "Return the descriptor for TYPE, or NIL."
  (%registry registry)
  (gethash type (%event-descriptors registry)))

(defun %require-event-descriptor (registry type)
  (or (find-event-descriptor registry type)
      (error 'unknown-event-type :type type)))

(defun event-registry-descriptor-count (registry)
  "Return the number of event descriptors in REGISTRY."
  (%registry registry)
  (hash-table-count (%event-descriptors registry)))

(defun event-registry-types (registry &key (sorted t))
  "Return registered event type keywords."
  (%registry registry)
  (let ((types '()))
    (maphash (lambda (type value)
               (declare (ignore value))
               (push type types))
             (%event-descriptors registry))
    (if sorted
        (sort types #'string< :key #'symbol-name)
        types)))

(defun %handler-key (kind type)
  (cons kind type))

(defun %handler-equal-p (handler kind type name)
  (and (eq (event-handler-kind handler) kind)
       (eq (event-handler-type handler) type)
       (equal (event-handler-name handler) name)))

(defun register-event-handler (registry kind type function &key name (priority 0)
                                                             metadata (replace t))
  "Register consumer FUNCTION for KIND and event TYPE, returning its EVENT-HANDLER."
  (%registry registry)
  (unless (and kind (keywordp kind))
    (%invalid-entry type "Handler kind must be a keyword, got ~S." kind))
  (unless (and type (keywordp type))
    (%invalid-entry type "Handler event type must be a keyword, got ~S." type))
  (unless (functionp function)
    (%invalid-entry type "Event handler must be a function, got ~S." function))
  (unless (realp priority)
    (%invalid-entry type "Event handler priority must be real, got ~S." priority))
  (%validate-metadata metadata type)
  (let* ((key (%handler-key kind type))
         (existing (gethash key (%event-handlers registry)))
         (handler (make-instance 'event-handler
                                 :kind kind
                                 :type type
                                 :name name
                                 :function function
                                 :priority priority
                                 :metadata metadata)))
    (when (and (find-if (lambda (candidate)
                          (%handler-equal-p candidate kind type name))
                        existing)
               (not replace))
      (%invalid-entry type "Handler ~S for ~S ~S is already registered."
                      name kind type))
    (setf (gethash key (%event-handlers registry))
          (sort (cons handler
                      (remove-if (lambda (candidate)
                                   (and replace
                                        (%handler-equal-p candidate kind type name)))
                                 existing))
                #'>
                :key #'event-handler-priority))
    handler))

(defun event-registry-handlers (registry kind type &key name)
  "Return handlers for KIND and TYPE in descending priority order."
  (%registry registry)
  (let ((handlers (gethash (%handler-key kind type) (%event-handlers registry))))
    (if name
        (remove-if-not (lambda (handler) (equal (event-handler-name handler) name))
                       handlers)
        handlers)))

(defun find-event-handler (registry kind type &key name (fallback-p t))
  "Return the highest-priority handler for KIND/TYPE, optionally using :DEFAULT TYPE."
  (or (first (event-registry-handlers registry kind type :name name))
      (when (and fallback-p (not (eq type :default)))
        (first (event-registry-handlers registry kind :default :name name)))))

(defun event-registry-handler-count (registry &key kind type)
  "Return the number of live handlers in REGISTRY."
  (%registry registry)
  (let ((count 0))
    (maphash (lambda (key handlers)
               (when (and (or (null kind) (eq (car key) kind))
                          (or (null type) (eq (cdr key) type)))
                 (incf count (length handlers))))
             (%event-handlers registry))
    count))

(defun event-registry-handlers-for-kind (registry kind)
  "Return keyword types having at least one handler for KIND."
  (%registry registry)
  (let ((types '()))
    (maphash (lambda (key value)
               (declare (ignore value))
               (when (eq (car key) kind)
                 (push (cdr key) types)))
             (%event-handlers registry))
    (sort (remove-duplicates types :test #'eq) #'string< :key #'symbol-name)))

(defun event-registry-dump (registry)
  "Return a deterministic introspection plist for REGISTRY."
  (%registry registry)
  (list :types
        (mapcar (lambda (type)
                  (let ((descriptor (find-event-descriptor registry type)))
                    (list :type type
                          :version (event-descriptor-version descriptor)
                          :class-name (event-descriptor-class-name descriptor)
                          :encoder-p (not (null (event-descriptor-encoder descriptor)))
                          :decoder-p (not (null (event-descriptor-decoder descriptor)))
                          :upcasters
                          (mapcar #'car (event-descriptor-upcasters descriptor))
                          :metadata (copy-list
                                     (event-descriptor-metadata descriptor)))))
                (event-registry-types registry))
        :handler-kinds
        (let ((kinds '()))
          (maphash (lambda (key value)
                     (declare (ignore value))
                     (push (car key) kinds))
                   (%event-handlers registry))
          (sort (remove-duplicates kinds :test #'eq) #'string< :key #'symbol-name))))

(defun %apply-upcasters (descriptor payload version)
  (let ((current (event-descriptor-version descriptor)))
    (when (> version current)
      (error 'invalid-event-version
             :type (event-descriptor-type descriptor)
             :value version
             :current current))
    (loop while (< version current)
          do (let ((upcaster
                     (cdr (assoc version
                                 (reverse (%event-descriptor-upcasters descriptor))))))
               (unless upcaster
                 (error 'invalid-event-version
                        :type (event-descriptor-type descriptor)
                        :value version
                        :current current))
               (setf payload (funcall upcaster payload)
                     version (1+ version))))
    payload))

(defun upcast-event-payload (registry type payload &key (version 1))
  "Apply registered upcasters to PAYLOAD of TYPE from VERSION to current.

Returns (VALUES payload current-version)."
  (%registry registry)
  (unless (and (integerp version) (plusp version))
    (error 'invalid-event-version
           :type type
           :value version
           :current (let ((descriptor (find-event-descriptor registry type)))
                      (and descriptor (event-descriptor-version descriptor)))))
  (let ((descriptor (%require-event-descriptor registry type)))
    (values (%apply-upcasters descriptor payload version)
            (event-descriptor-version descriptor))))

(defun encode-event-payload (registry type event)
  "Encode EVENT using TYPE's registered encoder, returning (VALUES payload version)."
  (%registry registry)
  (let* ((descriptor (%require-event-descriptor registry type))
         (encoder (event-descriptor-encoder descriptor)))
    (unless encoder
      (%invalid-entry type "Event type ~S has no registered encoder." type))
    (values (funcall encoder event)
            (event-descriptor-version descriptor))))

(defun decode-event-payload (registry type payload &key (version 1) sequence turn step)
  "Decode PAYLOAD for TYPE at VERSION, applying registered upcasters to current version."
  (%registry registry)
  (unless (and (integerp version) (plusp version))
    (error 'invalid-event-version
           :type type
           :value version
           :current (let ((descriptor (find-event-descriptor registry type)))
                      (and descriptor (event-descriptor-version descriptor)))))
  (let* ((descriptor (%require-event-descriptor registry type))
         (decoder (event-descriptor-decoder descriptor)))
    (unless decoder
      (%invalid-entry type "Event type ~S has no registered decoder." type))
    (funcall decoder
             (%apply-upcasters descriptor payload version)
             sequence turn step)))

(defun encode-event-envelope (registry type event &key id metadata correlation-id
                                                      causation-id occurred-at)
  "Encode EVENT for TYPE and wrap it in an EVENT-ENVELOPE at the current descriptor version."
  (multiple-value-bind (payload version)
      (encode-event-payload registry type event)
    (make-event-envelope
     :id id
     :type type
     :version version
     :payload payload
     :metadata metadata
     :correlation-id correlation-id
     :causation-id causation-id
     :occurred-at occurred-at)))

(defun decode-event-envelope (registry envelope &key sequence turn step)
  "Decode EVENT-ENVELOPE with the registered decoder and apply registered upcasters."
  (%registry registry)
  (check-type envelope event-envelope)
  (decode-event-payload registry
                        (event-envelope-type envelope)
                        (event-envelope-payload envelope)
                        :version (event-envelope-version envelope)
                        :sequence sequence
                        :turn turn
                        :step step))

(defun dispatch-event-handlers (registry kind type arguments &key name)
  "Invoke all handlers for KIND/TYPE with ARGUMENTS and return their results in order."
  (%registry registry)
  (mapcar (lambda (handler)
            (apply (event-handler-function handler) arguments))
          (event-registry-handlers registry kind type :name name)))

(defun call-event-handler (registry kind type arguments &key name default (fallback-p t))
  "Invoke the highest-priority handler for KIND/TYPE or return DEFAULT.

When DEFAULT is not supplied and no handler exists, NIL is returned."
  (%registry registry)
  (let ((handler (find-event-handler registry kind type
                                     :name name :fallback-p fallback-p)))
    (if handler
        (apply (event-handler-function handler) arguments)
        default)))
