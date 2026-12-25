(in-package #:ailh-event-catalog)

(defclass event-descriptor (event-contract)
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
   (dispatch-mode :initarg :dispatch-mode
                  :initform nil
                  :reader event-descriptor-dispatch-mode)
   (payload-schema :initarg :payload-schema
                   :initform nil
                   :accessor %event-descriptor-payload-schema-slot)
   (metadata :initarg :metadata
             :initform nil
             :reader event-descriptor-metadata))
  (:documentation "Versioned metadata, payload schema, dispatch mode, and codec for one registered event type."))

(defun %normalize-declared-dispatch-mode (mode)
  (if (eq mode :waterfall) :cascade mode))

(defmethod event-contract-type ((descriptor event-descriptor))
  (event-descriptor-type descriptor))

(defmethod validate-event-contract-dispatch ((descriptor event-descriptor) type mode payload)
  (let ((declared (event-descriptor-dispatch-mode descriptor)))
    (when declared
      (unless (eq (%normalize-declared-dispatch-mode declared)
                  (%normalize-declared-dispatch-mode mode))
        (error 'event-contract-violation
               :type type
               :expected declared
               :actual mode
               :reason "Dispatched event mode does not match the descriptor contract."))))
  (let ((schema (%event-descriptor-payload-schema-slot descriptor)))
    (when schema
      (validate-event-payload-schema schema payload :type type)))
  nil)

(defun event-descriptor-upcasters (descriptor)
  "Return the ordered upcasters registered on DESCRIPTOR."
  (check-type descriptor event-descriptor)
  (reverse (copy-list (%event-descriptor-upcasters descriptor))))

(defun event-descriptor-payload-schema (descriptor)
  "Return a fresh copy of DESCRIPTOR's payload schema, or NIL."
  (check-type descriptor event-descriptor)
  (copy-tree (%event-descriptor-payload-schema-slot descriptor)))

(defun event-descriptor-key-event-p (descriptor)
  "Return true when DESCRIPTOR declares key-event contract invariants."
  (check-type descriptor event-descriptor)
  (not (null (getf (event-descriptor-metadata descriptor) :key-event-p))))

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

(defclass event-catalog ()
  ((contract-registry :initarg :contract-registry
                      :reader %event-catalog-contract-registry)
   (handlers :initform (make-hash-table :test #'equal)
             :reader %event-handlers))
  (:documentation "Event descriptors, upcasters, codecs, and consumer handlers.

Descriptors are stored in the backing kernel EVENT-CONTRACT-REGISTRY, so kernel
event buses and session/domain codecs share one descriptor catalog. Handlers
belong to this catalog facade."))

(defun event-catalog-p (object)
  "Return true when OBJECT is an EVENT-CATALOG."
  (typep object 'event-catalog))

(defun event-catalog-contract-registry (catalog)
  "Return the kernel event contract registry backing CATALOG."
  (check-type catalog event-catalog)
  (%event-catalog-contract-registry catalog))

(defun make-event-catalog (&key contract-registry)
  "Create an EVENT-CATALOG.

When CONTRACT-REGISTRY is supplied descriptors are stored there. Otherwise an
isolated bare kernel EVENT-CONTRACT-REGISTRY is created so the catalog shares no
host descriptors by default."
  (when (and contract-registry
             (not (ailh-kernel:event-contract-registry-p contract-registry)))
    (error 'invalid-event-catalog-entry
           :type nil
           :reason (format nil "Catalog contract registry must be a kernel EVENT-CONTRACT-REGISTRY, got ~S."
                           contract-registry)))
  (make-instance 'event-catalog
                 :contract-registry
                 (or contract-registry
                     (ailh-kernel:make-event-contract-registry
                      :inherit-default-contracts nil :isolated t))))

(defvar *event-catalog*
  (make-instance 'event-catalog
                 :contract-registry (default-event-contract-registry))
  "Default host event catalog populated by built-in and loaded subsystem registrations.")

(defun current-event-catalog ()
  "Return the current event catalog special variable value."
  *event-catalog*)

(defmacro with-event-catalog ((catalog) &body body)
  "Evaluate BODY with CATALOG bound as *EVENT-CATALOG*."
  `(let ((*event-catalog* ,catalog))
     ,@body))

(defun %catalog (registry)
  (check-type registry event-catalog)
  registry)

(defun %event-contract-registry-for-descriptors (registry &optional scope)
  (cond
    ((ailh-kernel:event-contract-registry-p registry)
     registry)
    ((event-catalog-p registry)
     (or (and scope
              (ailh-kernel:scope-event-contract-registry scope))
         (%event-catalog-contract-registry registry)))
    (t
     (error 'invalid-event-catalog-entry
            :type nil
            :reason (format nil "Expected an EVENT-CATALOG or kernel EVENT-CONTRACT-REGISTRY, got ~S."
                            registry)))))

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

(defun %event-descriptor-contract-options (metadata dispatch-mode payload-schema encoder decoder type)
  (let* ((metadata-mode (getf metadata :dispatch-mode))
         (metadata-schema (getf metadata :payload-schema))
         (effective-mode (or dispatch-mode metadata-mode))
         (effective-schema (or payload-schema metadata-schema)))
    (when (and dispatch-mode metadata-mode
               (not (eq dispatch-mode metadata-mode)))
      (%invalid-entry type
                      "Dispatch mode ~S conflicts with metadata :DISPATCH-MODE ~S."
                      dispatch-mode metadata-mode))
    (when (and payload-schema metadata-schema
               (not (equal payload-schema metadata-schema)))
      (%invalid-entry type
                      "Payload schema conflicts with metadata :PAYLOAD-SCHEMA."))
    (unless (or (null effective-mode)
                (event-dispatch-mode-p effective-mode))
      (%invalid-entry type
                      "Event dispatch mode must be NIL or a supported kernel mode, got ~S."
                      effective-mode))
    (validate-event-payload-schema-spec effective-schema type)
    (let ((key-event-p (getf metadata :key-event-p)))
      (unless (member key-event-p '(t nil) :test #'eq)
        (%invalid-entry type "Event metadata :KEY-EVENT-P must be T or NIL, got ~S."
                        key-event-p))
      (when key-event-p
        (unless effective-schema
          (%invalid-entry type
                          "Key event descriptors must declare :PAYLOAD-SCHEMA."))
        (unless (and (symbolp (getf metadata :owner))
                     (getf metadata :owner))
          (%invalid-entry type
                          "Key event descriptors must declare an :OWNER metadata symbol."))
        (unless (and (symbolp (getf metadata :category))
                     (getf metadata :category))
          (%invalid-entry type
                          "Key event descriptors must declare a :CATEGORY metadata symbol."))
        (if (eq (getf metadata :category) :session-event)
            (unless (and encoder decoder)
              (%invalid-entry type
                              "Key session event descriptors must declare encoder and decoder."))
            (unless effective-mode
              (%invalid-entry type
                              "Key dispatch event descriptors must declare :DISPATCH-MODE.")))))
    (values effective-mode effective-schema)))

(defun register-event-type (registry &key type version class-name encoder decoder
                                          dispatch-mode payload-schema
                                          upcasters metadata (replace nil)
                                          scope owner)
  "Register event TYPE in REGISTRY and return its EVENT-DESCRIPTOR.

DISPATCH-MODE and PAYLOAD-SCHEMA declare event contract metadata; metadata keys
:DISPATCH-MODE/:PAYLOAD-SCHEMA are accepted for compatibility. Key events
(:KEY-EVENT-P T) require a dispatch mode, payload schema, owner, and category.
SCOPE and OWNER attach the reversible descriptor registration to a kernel
scope/fiber so plugin stop or scope disposal removes the contract. REGISTRY may
be an EVENT-CATALOG or a kernel EVENT-CONTRACT-REGISTRY. When REGISTRY is a
catalog and SCOPE owns an event contract registry overlay, the descriptor is
stored in that scope overlay so scoped/kernel isolation is preserved."
  (%event-contract-registry-for-descriptors registry scope)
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
    (multiple-value-bind (effective-mode effective-schema)
        (%event-descriptor-contract-options metadata dispatch-mode
                                            payload-schema encoder decoder type)
      (let* ((contract-registry
               (%event-contract-registry-for-descriptors registry scope))
             (existing (ailh-kernel:find-event-contract
                        contract-registry type)))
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
                                 type (event-descriptor-version existing) effective-version)))
        (let ((descriptor
                (make-instance 'event-descriptor
                               :type type
                               :version effective-version
                               :class-name class-name
                               :encoder encoder
                               :decoder decoder
                               :dispatch-mode effective-mode
                               :payload-schema (copy-tree effective-schema)
                               :metadata metadata)))
          (dolist (entry upcasters)
            (push entry (%event-descriptor-upcasters descriptor)))
          (ailh-kernel:register-event-contract
           contract-registry descriptor
           :replace t :scope scope :owner owner)
          descriptor)))))

(defun register-event-upcaster (registry type from-version function)
  "Register an upcaster transforming payload version FROM-VERSION to the next version."
  (%event-contract-registry-for-descriptors registry)
  (let ((descriptor (find-event-descriptor registry type)))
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
  "Return the descriptor for TYPE, or NIL.

REGISTRY may be an EVENT-CATALOG or a kernel EVENT-CONTRACT-REGISTRY."
  (ailh-kernel:find-event-contract
   (%event-contract-registry-for-descriptors registry) type))

(defun %require-event-descriptor (registry type)
  (or (find-event-descriptor registry type)
      (error 'unknown-event-type :type type)))

(defun validate-event-payload (registry type payload)
  "Validate PAYLOAD against TYPE's descriptor schema and return PAYLOAD.

When TYPE has no payload schema, PAYLOAD is returned unchanged."
  (%event-contract-registry-for-descriptors registry)
  (let* ((descriptor (%require-event-descriptor registry type))
         (schema (%event-descriptor-payload-schema-slot descriptor)))
    (when schema
      (validate-event-payload-schema schema payload :type type))
    payload))

(defun check-event-dispatch-mode (registry type mode)
  "Verify TYPE's descriptor declares MODE and return MODE.

This is a transitional explicit validation helper: kernel DISPATCH-EVENT
resolves the descriptor and validates mode and payload schema automatically.
Signals UNKNOWN-EVENT-TYPE when no descriptor exists and
EVENT-CONTRACT-VIOLATION when the declared dispatch mode differs from MODE."
  (%event-contract-registry-for-descriptors registry)
  (unless (event-dispatch-mode-p mode)
    (error 'invalid-event
           :reason (format nil "Unknown event dispatch mode ~S (expected one of ~S)."
                           mode +event-dispatch-modes+)))
  (let* ((descriptor (%require-event-descriptor registry type))
         (declared (event-descriptor-dispatch-mode descriptor)))
    (unless declared
      (error 'event-contract-violation
             :type type
             :expected mode
             :actual nil
             :reason "Event descriptor does not declare a dispatch mode."))
    (unless (eq (%normalize-declared-dispatch-mode declared)
                (%normalize-declared-dispatch-mode mode))
      (error 'event-contract-violation
             :type type
             :expected declared
             :actual mode
             :reason "Dispatched event mode does not match the descriptor contract."))
    (%normalize-declared-dispatch-mode mode)))

(defun event-catalog-descriptor-count (registry)
  "Return the number of event descriptors in REGISTRY."
  (%event-contract-registry-for-descriptors registry)
  (length (event-catalog-types registry :sorted nil)))

(defun event-catalog-types (registry &key (sorted t))
  "Return registered event type keywords."
  (let ((types (ailh-kernel:event-contract-registry-types
                (%event-contract-registry-for-descriptors registry))))
    (if sorted
        types
        (reverse types))))

(defun %handler-key (kind type)
  (cons kind type))

(defun %handler-equal-p (handler kind type name)
  (and (eq (event-handler-kind handler) kind)
       (eq (event-handler-type handler) type)
       (equal (event-handler-name handler) name)))

(defun register-event-handler (registry kind type function &key name (priority 0)
                                                             metadata (replace t))
  "Register consumer FUNCTION for KIND and event TYPE, returning its EVENT-HANDLER."
  (%catalog registry)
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

(defun event-catalog-handlers (registry kind type &key name)
  "Return handlers for KIND and TYPE in descending priority order."
  (%catalog registry)
  (let ((handlers (gethash (%handler-key kind type) (%event-handlers registry))))
    (if name
        (remove-if-not (lambda (handler) (equal (event-handler-name handler) name))
                       handlers)
        handlers)))

(defun find-event-handler (registry kind type &key name (fallback-p t))
  "Return the highest-priority handler for KIND/TYPE, optionally using :DEFAULT TYPE."
  (or (first (event-catalog-handlers registry kind type :name name))
      (when (and fallback-p (not (eq type :default)))
        (first (event-catalog-handlers registry kind :default :name name)))))

(defun event-catalog-handler-count (registry &key kind type)
  "Return the number of live handlers in REGISTRY."
  (%catalog registry)
  (let ((count 0))
    (maphash (lambda (key handlers)
               (when (and (or (null kind) (eq (car key) kind))
                          (or (null type) (eq (cdr key) type)))
                 (incf count (length handlers))))
             (%event-handlers registry))
    count))

(defun event-catalog-handlers-for-kind (registry kind)
  "Return keyword types having at least one handler for KIND."
  (%catalog registry)
  (let ((types '()))
    (maphash (lambda (key value)
               (declare (ignore value))
               (when (eq (car key) kind)
                 (push (cdr key) types)))
             (%event-handlers registry))
    (sort (remove-duplicates types :test #'eq) #'string< :key #'symbol-name)))

(defun event-catalog-dump (registry)
  "Return a deterministic introspection plist for REGISTRY."
  (%catalog registry)
  (list :types
        (mapcar (lambda (type)
                  (let ((descriptor (find-event-descriptor registry type)))
                    (list :type type
                          :version (event-descriptor-version descriptor)
                          :class-name (event-descriptor-class-name descriptor)
                          :encoder-p (not (null (event-descriptor-encoder descriptor)))
                          :decoder-p (not (null (event-descriptor-decoder descriptor)))
                          :dispatch-mode (event-descriptor-dispatch-mode descriptor)
                          :payload-schema-p
                          (not (null (%event-descriptor-payload-schema-slot descriptor)))
                          :key-event-p (event-descriptor-key-event-p descriptor)
                          :upcasters
                          (mapcar #'car (event-descriptor-upcasters descriptor))
                          :metadata (copy-list
                                     (event-descriptor-metadata descriptor)))))
                (event-catalog-types registry))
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
  (%event-contract-registry-for-descriptors registry)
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
  (%event-contract-registry-for-descriptors registry)
  (let* ((descriptor (%require-event-descriptor registry type))
         (encoder (event-descriptor-encoder descriptor)))
    (unless encoder
      (%invalid-entry type "Event type ~S has no registered encoder." type))
    (let ((payload (funcall encoder event)))
      (when (%event-descriptor-payload-schema-slot descriptor)
        (validate-event-payload registry type payload))
      (values payload (event-descriptor-version descriptor)))))

(defun decode-event-payload (registry type payload &key (version 1) sequence turn step)
  "Decode PAYLOAD for TYPE at VERSION, applying registered upcasters to current version."
  (%event-contract-registry-for-descriptors registry)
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
    (let ((upcasted (%apply-upcasters descriptor payload version)))
      (when (%event-descriptor-payload-schema-slot descriptor)
        (validate-event-payload registry type upcasted))
      (funcall decoder upcasted sequence turn step))))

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
  (%event-contract-registry-for-descriptors registry)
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
  (%catalog registry)
  (mapcar (lambda (handler)
            (apply (event-handler-function handler) arguments))
          (event-catalog-handlers registry kind type :name name)))

(defun call-event-handler (registry kind type arguments &key name default (fallback-p t))
  "Invoke the highest-priority handler for KIND/TYPE or return DEFAULT.

When DEFAULT is not supplied and no handler exists, NIL is returned."
  (%catalog registry)
  (let ((handler (find-event-handler registry kind type
                                     :name name :fallback-p fallback-p)))
    (if handler
        (apply (event-handler-function handler) arguments)
        default)))
