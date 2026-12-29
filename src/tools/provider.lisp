(in-package #:ailh-tools)

;;; RFC-0022 tool provider and binding model

(defparameter +tool-provider-kinds+
  '(:builtin :native :plugin :mcp :lsp :remote :custom)
  "Supported tool provider kinds.")

(defparameter +tool-provider-statuses+
  '(:available :degraded :unavailable :disabled)
  "Supported tool provider lifecycle statuses.")

(defclass tool-provider ()
  ((id :initarg :id :reader tool-provider-id)
   (name :initarg :name :initform nil :reader tool-provider-name)
   (version :initarg :version :initform "1.0.0" :reader tool-provider-version)
   (kind :initarg :kind :initform :native :reader tool-provider-kind)
   (status :initarg :status :initform :available :accessor tool-provider-status)
   (capabilities :initarg :capabilities :initform nil
                 :reader tool-provider-capabilities)
   (tool-ids :initarg :tool-ids :initform nil :reader tool-provider-tool-ids)
   (config :initarg :config :initform nil :reader tool-provider-config)
   (metadata :initarg :metadata :initform nil :reader tool-provider-metadata)
   (health-check :initarg :health-check :initform nil
                 :reader tool-provider-health-check)
   (executable-p :initarg :executable-p :initform nil
                 :reader tool-provider-executable-p)
   (security-profile :initarg :security-profile :initform nil
                     :reader tool-provider-security-profile))
  (:documentation "Provider-independent descriptor for a source of tool implementations.

Providers are descriptive and health-inspectable; binding a provider never
grants permissions or bypasses the guarded tool execution pipeline."))

(defun %callable-or-nil-p (value)
  (or (null value)
      (functionp value)
      (and (symbolp value) (fboundp value))))

(defun %normalize-callable (value)
  (cond ((null value) nil)
        ((functionp value) value)
        ((and (symbolp value) (fboundp value)) (symbol-function value))
        (t value)))

(defun make-tool-provider (&key id (name nil) (version "1.0.0") (kind :native)
                                (status :available) capabilities tool-ids
                                config metadata health-check
                                (executable-p nil) security-profile)
  "Create and validate a TOOL-PROVIDER descriptor."
  (unless (and id (symbolp id))
    (error 'invalid-tool-provider
           :reason (format nil "Provider id must be a non-nil symbol, got ~S." id)))
  (unless (and (stringp version) (plusp (length version)))
    (error 'invalid-tool-provider
           :reason (format nil "Provider version must be a non-empty string, got ~S."
                           version)))
  (unless (member kind +tool-provider-kinds+ :test #'eq)
    (error 'invalid-tool-provider
           :reason (format nil "Unsupported provider kind ~S." kind)))
  (unless (member status +tool-provider-statuses+ :test #'eq)
    (error 'invalid-tool-provider
           :reason (format nil "Unsupported provider status ~S." status)))
  (unless (and (listp capabilities)
               (every (lambda (item) (and item (symbolp item))) capabilities))
    (error 'invalid-tool-provider
           :reason "Provider capabilities must be a list of non-nil symbols."))
  (unless (and (listp tool-ids)
               (every (lambda (item) (and item (symbolp item))) tool-ids))
    (error 'invalid-tool-provider
           :reason "Provider tool ids must be a list of non-nil symbols."))
  (unless (and (listp config)
               (handler-case (evenp (length config)) (type-error () nil)))
    (error 'invalid-tool-provider
           :reason "Provider config must be a property list."))
  (unless (and (listp metadata)
               (handler-case (evenp (length metadata)) (type-error () nil)))
    (error 'invalid-tool-provider
           :reason "Provider metadata must be a property list."))
  (unless (%callable-or-nil-p health-check)
    (error 'invalid-tool-provider
           :reason (format nil "Provider health check must be callable or NIL, got ~S."
                           health-check)))
  (make-instance 'tool-provider
                 :id id
                 :name (or name (symbol-name id))
                 :version version
                 :kind kind
                 :status status
                 :capabilities (copy-list capabilities)
                 :tool-ids (copy-list tool-ids)
                 :config (copy-list config)
                 :metadata (copy-list metadata)
                 :health-check (%normalize-callable health-check)
                 :executable-p (not (null executable-p))
                 :security-profile
                 (if security-profile (copy-tree security-profile) nil)))

(defun tool-provider-supports-capability-p (provider capability)
  "Return true when PROVIDER declares CAPABILITY or does not restrict capabilities."
  (check-type provider tool-provider)
  (let ((capabilities (tool-provider-capabilities provider)))
    (or (null capabilities)
        (member capability capabilities :test #'eq)
        (member :* capabilities :test #'eq))))

(defun tool-provider-supports-all-capabilities-p (provider capabilities)
  "Return true when PROVIDER supports every capability in CAPABILITIES."
  (every (lambda (capability)
           (tool-provider-supports-capability-p provider capability))
         capabilities))

(defgeneric inspect-tool-provider (provider context)
  (:documentation "Return a read-only inspection plist for PROVIDER under CONTEXT."))

(defgeneric check-tool-provider-health (provider context)
  (:documentation "Check PROVIDER health under CONTEXT without executing tools.

Returns :HEALTHY, :DEGRADED, or :UNAVAILABLE."))

(defmethod check-tool-provider-health ((provider tool-provider) context)
  (let ((status (tool-provider-status provider))
        (check (tool-provider-health-check provider)))
    (cond ((eq status :disabled) :unavailable)
          ((eq status :unavailable) :unavailable)
          ((null check) (if (eq status :available) :healthy :degraded))
          (t (handler-case
                 (let ((result (funcall check provider context)))
                   (cond ((member result '(:healthy :ok :available t) :test #'eq)
                          :healthy)
                         ((member result '(:degraded :unavailable :failed :error)
                                  :test #'eq)
                          (if (eq result :degraded) :degraded :unavailable))
                         ((and (listp result)
                               (handler-case (evenp (length result)) (type-error () nil)))
                          (case (getf result :status)
                            ((:healthy :ok :available) :healthy)
                            (:degraded :degraded)
                            (otherwise :unavailable)))
                         (t :degraded)))
               (error () :unavailable))))))

(defmethod inspect-tool-provider ((provider tool-provider) context)
  (list :provider-id (tool-provider-id provider)
        :name (tool-provider-name provider)
        :version (tool-provider-version provider)
        :kind (tool-provider-kind provider)
        :status (tool-provider-status provider)
        :health (check-tool-provider-health provider context)
        :capabilities (copy-list (tool-provider-capabilities provider))
        :tool-ids (copy-list (tool-provider-tool-ids provider))
        :executable-p (tool-provider-executable-p provider)
        :configuration (copy-list (tool-provider-config provider))
        :security-profile (copy-tree (tool-provider-security-profile provider))
        :metadata (copy-list (tool-provider-metadata provider))))

(defun tool-provider-data (provider)
  (list :id (tool-provider-id provider)
        :name (tool-provider-name provider)
        :version (tool-provider-version provider)
        :kind (tool-provider-kind provider)
        :status (tool-provider-status provider)
        :capabilities (copy-list (tool-provider-capabilities provider))
        :tool-ids (copy-list (tool-provider-tool-ids provider))
        :config (copy-list (tool-provider-config provider))
        :metadata (copy-list (tool-provider-metadata provider))
        :executable-p (tool-provider-executable-p provider)
        :security-profile (copy-tree (tool-provider-security-profile provider))))

(defun tool-provider-from-data (data)
  (unless (and (listp data) (handler-case (evenp (length data)) (type-error () nil)))
    (error 'invalid-tool-provider
           :reason "Provider data must be a property list."))
  (make-tool-provider
   :id (getf data :id)
   :name (getf data :name)
   :version (or (getf data :version) "1.0.0")
   :kind (or (getf data :kind) :native)
   :status (or (getf data :status) :available)
   :capabilities (getf data :capabilities)
   :tool-ids (getf data :tool-ids)
   :config (getf data :config)
   :metadata (getf data :metadata)
   :executable-p (getf data :executable-p)
   :security-profile (getf data :security-profile)))

(defclass tool-binding ()
  ((id :initarg :id :reader tool-binding-id)
   (tool-id :initarg :tool-id :reader tool-binding-tool-id)
   (provider-id :initarg :provider-id :reader tool-binding-provider-id)
   (tool-version :initarg :tool-version :initform nil
                 :reader tool-binding-tool-version)
   (priority :initarg :priority :initform 100 :reader tool-binding-priority)
   (enabled-p :initarg :enabled-p :initform t :accessor tool-binding-enabled-p)
   (status :initarg :status :initform :bound :accessor tool-binding-status)
   (config :initarg :config :initform nil :reader tool-binding-config)
   (metadata :initarg :metadata :initform nil :reader tool-binding-metadata))
  (:documentation "Binding of a tool definition to a TOOL-PROVIDER.

Priorities are deterministic failover hints. A binding never bypasses tool
permissions, approval, sandbox, or security policy checks."))

(defun make-tool-binding (&key id tool-id provider-id tool-version
                               (priority 100) (enabled-p t) (status :bound)
                               config metadata)
  "Create and validate a TOOL-BINDING."
  (unless (and tool-id (symbolp tool-id))
    (error 'invalid-tool-binding
           :reason (format nil "Binding tool id must be a non-nil symbol, got ~S."
                           tool-id)))
  (unless (and provider-id (symbolp provider-id))
    (error 'invalid-tool-binding
           :reason (format nil "Binding provider id must be a non-nil symbol, got ~S."
                           provider-id)))
  (unless (and (realp priority))
    (error 'invalid-tool-binding
           :reason (format nil "Binding priority must be a real number, got ~S."
                           priority)))
  (unless (member status '(:bound :unbound :failed :disabled) :test #'eq)
    (error 'invalid-tool-binding
           :reason (format nil "Unsupported binding status ~S." status)))
  (make-instance 'tool-binding
                 :id (or id (intern (format nil "~A-~A"
                                            (symbol-name tool-id)
                                            (symbol-name provider-id))
                                    *package*))
                 :tool-id tool-id
                 :provider-id provider-id
                 :tool-version tool-version
                 :priority priority
                 :enabled-p (not (null enabled-p))
                 :status status
                 :config (if config (copy-list config) nil)
                 :metadata (if metadata (copy-list metadata) nil)))

(defun tool-binding-data (binding)
  (list :id (tool-binding-id binding)
        :tool-id (tool-binding-tool-id binding)
        :provider-id (tool-binding-provider-id binding)
        :tool-version (tool-binding-tool-version binding)
        :priority (tool-binding-priority binding)
        :enabled-p (tool-binding-enabled-p binding)
        :status (tool-binding-status binding)
        :config (copy-list (tool-binding-config binding))
        :metadata (copy-list (tool-binding-metadata binding))))

(defun tool-binding-from-data (data)
  (unless (and (listp data) (handler-case (evenp (length data)) (type-error () nil)))
    (error 'invalid-tool-binding
           :reason "Binding data must be a property list."))
  (make-tool-binding :id (getf data :id)
                     :tool-id (getf data :tool-id)
                     :provider-id (getf data :provider-id)
                     :tool-version (getf data :tool-version)
                     :priority (or (getf data :priority) 100)
                     :enabled-p (if (member :enabled-p data) (getf data :enabled-p) t)
                     :status (or (getf data :status) :bound)
                     :config (getf data :config)
                     :metadata (getf data :metadata)))

(defclass tool-provider-registry ()
  ((providers :initform (make-hash-table :test #'eq)
              :reader %provider-registry-providers)
   (provider-order :initform '() :accessor %provider-registry-order)
   (bindings :initform (make-hash-table :test #'equal)
             :reader %provider-registry-bindings)
   (binding-order :initform '() :accessor %provider-registry-binding-order))
  (:documentation "Registry of RFC-0022 tool providers and tool bindings.

This is a domain registry, not the generic RFC-0004 service registry or the
RFC-0029 capability catalog."))

(defun make-tool-provider-registry (&key providers bindings)
  "Create a TOOL-PROVIDER-REGISTRY populated with PROVIDERS and BINDINGS."
  (let ((registry (make-instance 'tool-provider-registry)))
    (dolist (provider providers registry)
      (register-tool-provider registry provider))
    (dolist (binding bindings registry)
      (register-tool-binding registry binding))))

(defgeneric register-tool-provider (registry provider &key context)
  (:documentation "Register PROVIDER in REGISTRY and return PROVIDER."))

(defmethod register-tool-provider ((registry tool-provider-registry) provider
                                   &key context)
  (declare (ignore context))
  (check-type provider tool-provider)
  (let ((id (tool-provider-id provider)))
    (when (nth-value 1 (gethash id (%provider-registry-providers registry)))
      (error 'duplicate-tool-provider :provider-id id))
    (setf (gethash id (%provider-registry-providers registry)) provider)
    (setf (%provider-registry-order registry)
          (append (%provider-registry-order registry) (list provider)))
    provider))

(defun tool-provider-registry-remove (registry provider-id)
  "Remove PROVIDER-ID and its bindings from REGISTRY."
  (check-type registry tool-provider-registry)
  (let ((provider (gethash provider-id (%provider-registry-providers registry))))
    (when provider
      (remhash provider-id (%provider-registry-providers registry))
      (setf (%provider-registry-order registry)
            (remove provider (%provider-registry-order registry) :test #'eq))
      (maphash (lambda (tool-id bindings)
                 (let ((remaining
                         (remove-if (lambda (binding)
                                      (eq provider-id
                                          (tool-binding-provider-id binding)))
                                    bindings)))
                   (if remaining
                       (setf (gethash tool-id (%provider-registry-bindings registry))
                             remaining)
                       (progn
                         (remhash tool-id (%provider-registry-bindings registry))
                         (setf (%provider-registry-binding-order registry)
                               (remove tool-id
                                       (%provider-registry-binding-order registry)
                                       :test #'eq))))))
               (%provider-registry-bindings registry))
      t)))

(defgeneric find-tool-provider (registry provider-id &key context)
  (:documentation "Return the provider PROVIDER-ID in REGISTRY, or NIL."))

(defmethod find-tool-provider ((registry tool-provider-registry) provider-id
                               &key context)
  (declare (ignore context))
  (gethash provider-id (%provider-registry-providers registry)))

(defun list-tool-providers (registry)
  "Return providers in REGISTRY in registration order."
  (check-type registry tool-provider-registry)
  (copy-list (%provider-registry-order registry)))

(defgeneric register-tool-binding (registry binding &key context)
  (:documentation "Register BINDING in REGISTRY and return BINDING."))

(defmethod register-tool-binding ((registry tool-provider-registry) binding
                                  &key context)
  (declare (ignore context))
  (check-type binding tool-binding)
  (let* ((binding-id (tool-binding-id binding))
         (tool-id (tool-binding-tool-id binding))
         (provider-id (tool-binding-provider-id binding)))
    (unless (find-tool-provider registry provider-id)
      (error 'unknown-tool-provider :provider-id provider-id))
    (dolist (existing-tool-id (%provider-registry-binding-order registry))
      (dolist (existing (gethash existing-tool-id
                                 (%provider-registry-bindings registry)))
        (when (eq binding-id (tool-binding-id existing))
          (error 'duplicate-tool-binding :binding-id binding-id))))
    (let ((existing (gethash tool-id (%provider-registry-bindings registry))))
      (setf (gethash tool-id (%provider-registry-bindings registry))
            (append existing (list binding))))
    (unless (member tool-id (%provider-registry-binding-order registry) :test #'eq)
      (setf (%provider-registry-binding-order registry)
            (append (%provider-registry-binding-order registry) (list tool-id))))
    binding))

(defgeneric unbind-tool (registry tool-id &rest arguments)
  (:documentation "Remove bindings for TOOL-ID and return the removed count."))

(defmethod unbind-tool ((registry tool-provider-registry) tool-id &rest arguments)
  (check-type registry tool-provider-registry)
  (let* ((options (cond ((null arguments) nil)
                        ((and (= (length arguments) 1)
                              (listp (first arguments))
                              (handler-case (evenp (length (first arguments)))
                                (type-error () nil)))
                         (first arguments))
                        ((and (keywordp (first arguments))
                              (handler-case (evenp (length arguments))
                                (type-error () nil)))
                         arguments)
                        ((handler-case (evenp (length (rest arguments)))
                           (type-error () nil))
                         (rest arguments))
                        (t nil)))
         (positional-provider (unless (or (null arguments)
                                          (keywordp (first arguments))
                                          (and (listp (first arguments))
                                               (handler-case
                                                   (evenp (length (first arguments)))
                                                 (type-error () nil))))
                                (first arguments)))
         (binding-id (getf options :binding-id))
         (context (getf options :context)))
    (declare (ignore context))
    (let* ((provider-id
             (or (getf options :provider-id)
                 (getf options :provider)
                 (and positional-provider
                      (if (typep positional-provider 'tool-provider)
                          (tool-provider-id positional-provider)
                          positional-provider))))
           (bindings (gethash tool-id (%provider-registry-bindings registry)))
           (kept (remove-if (lambda (binding)
                              (and (or (null binding-id)
                                       (eq binding-id (tool-binding-id binding)))
                                   (or (null provider-id)
                                       (eq provider-id
                                           (tool-binding-provider-id binding)))))
                            bindings))
           (removed (- (length bindings) (length kept))))
      (if kept
          (setf (gethash tool-id (%provider-registry-bindings registry)) kept)
          (progn
            (remhash tool-id (%provider-registry-bindings registry))
            (setf (%provider-registry-binding-order registry)
                  (remove tool-id (%provider-registry-binding-order registry)
                          :test #'eq))))
      removed)))

(defun tool-provider-registry-bindings (registry &optional tool-id)
  "Return bindings in REGISTRY, optionally limited to TOOL-ID."
  (check-type registry tool-provider-registry)
  (if tool-id
      (copy-list (gethash tool-id (%provider-registry-bindings registry)))
      (let ((result '()))
        (dolist (id (%provider-registry-binding-order registry)
                  (nreverse result))
          (dolist (binding (gethash id (%provider-registry-bindings registry)))
            (push binding result))))))

(defun %binding-provider-usable-p (registry binding &optional context)
  (and (tool-binding-enabled-p binding)
       (eq (tool-binding-status binding) :bound)
       (let ((provider (find-tool-provider
                        registry (tool-binding-provider-id binding))))
         (and provider
              (member (check-tool-provider-health provider context)
                      '(:healthy :degraded) :test #'eq)))))

(defun select-tool-provider (registry tool-id &key version capabilities context)
  "Return the highest-priority usable provider/binding for TOOL-ID.

VERSION and CAPABILITIES filter bindings. Returns NIL when no compatible
provider is usable; this never authorizes tool execution."
  (check-type registry tool-provider-registry)
  (let* ((candidates
           (loop for binding in (tool-provider-registry-bindings registry tool-id)
                 for provider = (find-tool-provider
                                 registry (tool-binding-provider-id binding))
                 when (and provider
                           (if version
                               (or (null (tool-binding-tool-version binding))
                                   (string= version
                                            (tool-binding-tool-version binding)))
                               t)
                           (tool-provider-supports-all-capabilities-p
                            provider capabilities)
                           (%binding-provider-usable-p registry binding context))
                   collect (cons binding provider))))
    (let ((ordered
            (sort candidates
                  (lambda (left right)
                    (let ((lp (tool-binding-priority (car left)))
                          (rp (tool-binding-priority (car right))))
                      (if (= lp rp)
                          (string< (symbol-name
                                    (tool-binding-provider-id (car left)))
                                   (symbol-name
                                    (tool-binding-provider-id (car right))))
                          (< lp rp)))))))
      (when ordered
        (let* ((pair (car ordered))
               (binding (car pair))
               (provider (cdr pair)))
          (values provider binding))))))

(defun tool-provider-failover-order (registry tool-id &key version capabilities context)
  "Return all usable providers for TOOL-ID in deterministic failover order."
  (check-type registry tool-provider-registry)
  (let ((candidates
          (loop for binding in (tool-provider-registry-bindings registry tool-id)
                for provider = (find-tool-provider
                                registry (tool-binding-provider-id binding))
                when (and provider
                          (if version
                              (or (null (tool-binding-tool-version binding))
                                  (string= version
                                           (tool-binding-tool-version binding)))
                              t)
                          (tool-provider-supports-all-capabilities-p
                           provider capabilities)
                          (%binding-provider-usable-p registry binding context))
                  collect (list :binding binding :provider provider))))
    (mapcar (lambda (entry) (getf entry :provider))
            (sort candidates
                  (lambda (left right)
                    (< (tool-binding-priority (getf left :binding))
                       (tool-binding-priority (getf right :binding))))))))

(defgeneric tool-provider-health (provider &optional context)
  (:documentation "Return the health status of PROVIDER as :HEALTHY, :DEGRADED, or :UNAVAILABLE."))

(defmethod tool-provider-health ((provider tool-provider) &optional context)
  (check-tool-provider-health provider context))

(defgeneric tool-provider-register (registry provider &key context)
  (:documentation "Register PROVIDER in REGISTRY and return PROVIDER."))

(defmethod tool-provider-register ((registry tool-provider-registry) provider
                                   &key context)
  (register-tool-provider registry provider :context context))

(defgeneric tool-provider-bind (registry tool-id provider-id
                                &key configuration context)
  (:documentation "Bind TOOL-ID to PROVIDER-ID in REGISTRY and return the binding."))

(defmethod tool-provider-bind ((registry tool-provider-registry)
                               tool-id provider-id &key configuration context)
  (let* ((configuration (or configuration nil))
         (binding-id (or (getf configuration :binding-id)
                         (intern (format nil "~A-~A"
                                         (symbol-name tool-id)
                                         (symbol-name provider-id))
                                 *package*))))
    (register-tool-binding
     registry
     (make-tool-binding
      :id binding-id
      :tool-id tool-id
      :provider-id provider-id
      :tool-version (getf configuration :tool-version)
      :priority (or (getf configuration :priority) 100)
      :enabled-p (if (member :enabled-p configuration)
                     (getf configuration :enabled-p)
                     t)
      :status (or (getf configuration :status) :bound)
      :config (getf configuration :config)
      :metadata (getf configuration :metadata))
     :context context)))

(defgeneric tool-provider-select (registry tool-id &key constraints context)
  (:documentation "Select a compatible provider for TOOL-ID under CONSTRAINTS."))

(defmethod tool-provider-select ((registry tool-provider-registry) tool-id
                                 &key constraints context)
  (let ((constraints (or constraints nil)))
    (select-tool-provider
     registry tool-id
     :version (getf constraints :version)
     :capabilities (getf constraints :capabilities)
     :context context)))

(defgeneric bind-tool (registry tool-id provider &key configuration context)
  (:documentation "Bind TOOL-ID to PROVIDER in REGISTRY."))

(defmethod bind-tool ((registry tool-provider-registry) tool-id provider
                      &key configuration context)
  (let ((provider-id (if (typep provider 'tool-provider)
                         (tool-provider-id provider)
                         provider)))
    (tool-provider-bind registry tool-id provider-id
                        :configuration configuration :context context)))

(defgeneric select-tool (engine task-context &optional candidates)
  (:documentation "Select the best tool candidate for TASK-CONTEXT."))

(defmethod select-tool (engine task-context &optional candidates)
  (declare (ignore engine))
  (let* ((needle (cond ((stringp task-context) (string-upcase task-context))
                       ((and (listp task-context)
                             (handler-case (evenp (length task-context))
                               (type-error () nil)))
                        (let ((query (getf task-context :query)))
                          (and query (string-upcase query))))
                       (t nil)))
         (items (or candidates '())))
    (let ((scored
            (loop for candidate in items
                  for tool-id = (cond ((typep candidate 'tool-discovery-result)
                                       (symbol-name
                                        (tool-discovery-result-tool-id
                                         candidate)))
                                      ((typep candidate 'tool-definition)
                                       (symbol-name
                                        (tool-definition-id candidate)))
                                      ((symbolp candidate)
                                       (symbol-name candidate))
                                      (t (format nil "~A" candidate)))
                  for score = (+ (if (and needle
                                          (search needle
                                                  (string-upcase tool-id)))
                                     20 0)
                                 (if (typep candidate 'tool-discovery-result)
                                     (tool-discovery-result-score candidate)
                                     0))
                  collect (cons score candidate))))
      (cdr (first (sort scored #'> :key #'car))))))
