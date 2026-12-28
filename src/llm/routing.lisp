(in-package #:ailh-llm)

;;; Model routing and provider fallback

(defclass model-route-target ()
  ((provider-id :initarg :provider-id
                :reader model-route-target-provider-id)
   (model :initarg :model
          :initform nil
          :reader model-route-target-model)
   (requires :initarg :requires
             :initform nil
             :reader model-route-target-requires))
  (:documentation "One ordered target in a model route."))

(defparameter +model-route-target-keys+
  (config-schema-domain-keys (default-config-schema-registry) :model-route-target))

(defparameter +model-route-config-keys+
  (config-schema-domain-keys (default-config-schema-registry) :model-route))

(defparameter +model-route-fallback-kinds+
  '(:timeout :rate-limit :transient :response :unexpected :authentication
    :unknown-provider
    :authorization :quota-exceeded :provider-unavailable :provider-timeout
    :server-error :transport :content-filter :parse-error :internal
    :unsupported-capability :context-length)
  "Provider failure kinds and RFC-0006 categories eligible for route fallback.")

(defparameter +model-route-default-fallback-on+
  '(:timeout :rate-limit :transient :response :unexpected :authentication
    :unknown-provider
    :authorization :quota-exceeded :provider-unavailable :provider-timeout
    :server-error :transport :content-filter :parse-error :internal)
  "Default failure kinds/categories that trigger fallback to the next route target.")

(defparameter +model-route-max-targets+ 16)

(defun %model-route-contains-control-char-p (string)
  (or (position #\Null string)
      (position #\Newline string)
      (position #\Return string)))

(defun %route-invalid (format-control &rest arguments)
  (error 'invalid-model-route
         :reason (apply #'format nil format-control arguments)))

(defun %route-proper-plist-p (value)
  (and (config-proper-plist-p value)
       (or (null value) (keywordp (car value)))))

(defun %route-feature-list (value)
  (unless (or (null value) (listp value))
    (%route-invalid "Route target :requires must be a list of feature keywords, got ~S."
                    value))
  (when (> (length value) 32)
    (%route-invalid "Route target :requires has too many features."))
  (let ((seen '()))
    (dolist (feature value)
      (unless (member feature +model-capability-feature-keywords+ :test #'eq)
        (%route-invalid "Unknown model route feature ~S." feature))
      (when (member feature seen :test #'eq)
        (%route-invalid "Duplicate model route feature ~S." feature))
      (push feature seen))
    (nreverse seen)))

(defun make-model-route-target (&key provider-id model requires)
  "Create a validated route target for PROVIDER-ID with optional MODEL and feature REQUIREs."
  (unless (and (symbolp provider-id) provider-id)
    (%route-invalid "Route target provider id must be a non-nil symbol, got ~S."
                    provider-id))
  (when (and model
             (not (and (stringp model)
                       (plusp (length model))
                       (not (%model-route-contains-control-char-p model)))))
    (%route-invalid "Route target model must be NIL or a non-empty single-line string."))
  (make-instance 'model-route-target
                 :provider-id provider-id
                 :model model
                 :requires (%route-feature-list requires)))

(defun model-route-target-data (target)
  "Return a safe plist for TARGET."
  (check-type target model-route-target)
  (append
   (list :provider-id (model-route-target-provider-id target)
         :requires (copy-list (model-route-target-requires target)))
   (when (model-route-target-model target)
     (list :model (model-route-target-model target)))))

(defun %normalize-route-target (entry)
  (cond
    ((typep entry 'model-route-target) entry)
    ((%route-proper-plist-p entry)
     (validate-config-keys (default-config-schema-registry) :model-route-target entry
                           :error-function (lambda (control &rest args)
                                             (%route-invalid "~A"
                                                             (apply #'format nil control args))))
     (apply #'make-model-route-target entry))
    (t
     (%route-invalid "Model route target must be a plist or MODEL-ROUTE-TARGET, got ~S."
                     entry))))

(defun %normalize-route-fallback-on (value default)
  (let ((effective (if value value default)))
    (unless (or (null effective) (listp effective))
      (%route-invalid "Model route :fallback-on must be a list of keywords."))
    (let ((seen '()))
      (dolist (kind effective)
        (unless (member kind +model-route-fallback-kinds+ :test #'eq)
          (%route-invalid "Unknown model route fallback kind ~S." kind))
        (when (member kind seen :test #'eq)
          (%route-invalid "Duplicate model route fallback kind ~S." kind))
        (push kind seen))
      (nreverse seen))))

(defclass routing-provider (llm-provider)
  ((targets :initarg :targets
            :reader routing-provider-targets)
   (fallback-on :initarg :fallback-on
                :initform +model-route-default-fallback-on+
                :reader routing-provider-fallback-on)
   (registry :initarg :registry
             :reader %routing-provider-registry)
   (on-fallback :initarg :on-fallback
                :initform nil
                :reader %routing-provider-on-fallback)
   (last-attempts :initform nil
                  :accessor %routing-provider-last-attempts))
  (:documentation "Provider that tries ordered target providers with bounded fallback."))

(defmethod initialize-instance :after ((provider routing-provider) &key)
  (let* ((id (provider-id provider))
         (targets (routing-provider-targets provider))
         (registry (%routing-provider-registry provider))
         (fallback-on (routing-provider-fallback-on provider)))
    (unless (and (symbolp id) id)
      (%route-invalid "Routing provider id must be a non-nil symbol."))
    (unless (and (listp targets) targets (<= (length targets) +model-route-max-targets+))
      (%route-invalid "Routing provider ~S requires 1 to ~D targets." id +model-route-max-targets+))
    (unless registry
      (%route-invalid "Routing provider ~S requires a provider registry." id))
    (let ((normalized (mapcar #'%normalize-route-target targets)))
      (dolist (target normalized)
        (when (eq (model-route-target-provider-id target) id)
          (%route-invalid "Routing provider ~S cannot target itself." id)))
      (setf (slot-value provider 'targets) normalized))
    (unless (or (null fallback-on) (listp fallback-on))
      (%route-invalid "Routing provider ~S :fallback-on must be a list." id))
    (setf (slot-value provider 'fallback-on)
          (%normalize-route-fallback-on fallback-on '()))
    (let ((callback (%routing-provider-on-fallback provider)))
      (when (and callback (not (functionp callback)))
        (%route-invalid "Routing provider ~S :on-fallback must be NIL or a function." id)))))

(defun make-routing-provider (&key id targets (fallback-on :default fallback-on-supplied-p)
                                        registry on-fallback)
  "Create a validated ROUTING-PROVIDER resolving targets from REGISTRY.

TARGETS may contain plists or MODEL-ROUTE-TARGET instances. FALLBACK-ON
defaults to timeout/rate-limit/transient/response/unexpected/authentication/
unknown-provider when omitted; pass NIL to disable fallback."
  (make-instance 'routing-provider
                 :id id
                 :targets targets
                 :fallback-on (if fallback-on-supplied-p
                                  fallback-on
                                  +model-route-default-fallback-on+)
                 :registry registry
                 :on-fallback on-fallback))

(defun %routing-default-model-from-targets (provider)
  (loop for target in (routing-provider-targets provider)
        for target-provider =
          (provider-registry-find
           (%routing-provider-registry provider)
           (model-route-target-provider-id target))
        for model = (or (model-route-target-model target)
                        (when (and target-provider
                                   (not (typep target-provider 'routing-provider)))
                          (getf (provider-config-summary target-provider) :model)))
        when model return model))

(defun routing-provider-default-model (provider)
  "Return the first configured model in PROVIDER's targets, or NIL."
  (check-type provider routing-provider)
  (%routing-default-model-from-targets provider))

(defun routing-provider-last-attempts (provider)
  "Return the latest invocation attempt descriptors for PROVIDER."
  (check-type provider routing-provider)
  (copy-tree (%routing-provider-last-attempts provider)))

(defun %routing-target-summaries (targets)
  (mapcar #'model-route-target-data targets))

(defmethod provider-config-summary ((provider routing-provider))
  (list :kind :routing
        :provider-id (provider-id provider)
        :model (routing-provider-default-model provider)
        :targets (%routing-target-summaries (routing-provider-targets provider))
        :fallback-on (copy-list (routing-provider-fallback-on provider))
        :credential-available-p (provider-credential-available-p provider)))

(defun %routing-target-providers (provider)
  (let ((result '()))
    (dolist (target (routing-provider-targets provider))
      (let ((target-provider (provider-registry-find
                              (%routing-provider-registry provider)
                              (model-route-target-provider-id target))))
        (when (and target-provider
                   (not (typep target-provider 'routing-provider)))
          (push target-provider result))))
    (nreverse result)))

(defmethod provider-model-capabilities ((provider routing-provider))
  (let ((models '())
        (seen (make-hash-table :test #'equal)))
    (dolist (target-provider (%routing-target-providers provider))
      (dolist (capability (provider-model-capabilities target-provider))
        (let ((name (model-capability-model capability)))
          (unless (gethash name seen)
            (setf (gethash name seen) t)
            (setf models (append models (list capability)))))))
    models))

(defmethod provider-model-capability ((provider routing-provider) model)
  (check-type model string)
  (loop for target-provider in (%routing-target-providers provider)
        for capability = (provider-model-capability target-provider model)
        when capability return capability))

(defmethod provider-adapter-features ((provider routing-provider))
  (let ((features '()))
    (dolist (target-provider (%routing-target-providers provider))
      (dolist (feature (provider-adapter-features target-provider))
        (unless (member feature features :test #'eq)
          (setf features (append features (list feature))))))
    features))

(defmethod provider-credential-available-p ((provider routing-provider))
  (some #'provider-credential-available-p (%routing-target-providers provider)))

(defmethod provider-capability-catalog ((provider routing-provider))
  (let* ((summary (provider-config-summary provider))
         (models (%provider-catalog-models provider))
         (adapter-features (provider-adapter-features provider)))
    (list :provider-id (provider-id provider)
          :kind :routing
          :default-model (getf summary :model)
          :summary summary
          :credential-available-p (provider-credential-available-p provider)
          :targets (getf summary :targets)
          :fallback-on (getf summary :fallback-on)
          :adapter-features adapter-features
          :models models
          :model-count (length models)
          :features (%merge-features
                     adapter-features
                     (mapcan #'model-capability-features
                             (provider-model-capabilities provider))))))

(defun %routing-target-request (route target request)
  (let* ((target-provider
           (handler-case
               (let ((provider (provider-registry-find
                                (%routing-provider-registry route)
                                (model-route-target-provider-id target))))
                 (unless provider
                   (error 'unknown-provider
                          :provider-id (model-route-target-provider-id target)))
                 (when (typep provider 'routing-provider)
                   (%route-invalid "Routing provider ~S cannot target routing provider ~S."
                                   (provider-id route)
                                   (model-route-target-provider-id target)))
                 provider)
             (unknown-provider (condition)
               (error condition))))
         (effective-model
           (or (model-route-target-model target)
               (getf (provider-config-summary target-provider) :model)
               (completion-request-model request)))
         (requires (model-route-target-requires target))
         (capability (and requires
                          (stringp effective-model)
                          (provider-model-capability target-provider effective-model))))
    (when requires
      (unless capability
        (return-from %routing-target-request
          (values nil target-provider effective-model :missing-capability)))
      (dolist (feature requires)
        (unless (model-capability-feature-p capability feature)
          (return-from %routing-target-request
            (values nil target-provider effective-model
                    (list :missing-feature feature))))))
    (values
     (if (and (stringp effective-model)
              (not (string= effective-model (completion-request-model request))))
         (make-model-request
          :request-id (completion-request-id request)
          :model effective-model
          :messages (completion-request-messages request)
          :temperature (completion-request-temperature request)
          :max-tokens (completion-request-max-tokens request)
          :tools (completion-request-tools request)
          :tool-choice (completion-request-tool-choice request)
          :response-format (copy-tree (completion-request-response-format request))
          :sampling (copy-tree (completion-request-sampling request))
          :limits (copy-tree (completion-request-limits request))
          :modalities (copy-list (completion-request-modalities request))
          :metadata (copy-tree (completion-request-metadata request))
          :extensions (copy-tree (completion-request-extensions request)))
         request)
     target-provider
     effective-model
     nil)))

(defun %routing-condition-kind (condition)
  (cond
    ((typep condition 'provider-error) (provider-error-kind condition))
    ((typep condition 'unknown-provider) :unknown-provider)
    (t :unexpected)))

(defun %routing-condition-record (condition)
  (list :kind (%routing-condition-kind condition)
        :condition-type (prin1-to-string (type-of condition))
        :code (and (typep condition 'provider-error)
                   (provider-error-code condition))))

(defun %routing-attempt-record (index target provider-id model status &key reason condition)
  (declare (ignore target))
  (append
   (list :target-index index
         :provider-id provider-id
         :model model
         :status status
         :reason reason)
   (when condition
     (%routing-condition-record condition))))

(defun %routing-notify-fallback (route condition from-target to-target index
                                 &key reason)
  (let ((callback (%routing-provider-on-fallback route)))
    (when callback
      (funcall callback
               (list :route-id (provider-id route)
                     :from-provider-id (model-route-target-provider-id from-target)
                     :to-provider-id (model-route-target-provider-id to-target)
                     :attempt index
                     :reason (or reason (%routing-condition-kind condition))
                     :condition-kind (%routing-condition-kind condition))))))

(defun %parse-model-route-config-plist (plist)
  (unless (%route-proper-plist-p plist)
    (%route-invalid "Model route configuration must be a property list."))
  (validate-config-keys (default-config-schema-registry) :model-route plist
                        :error-function (lambda (control &rest args)
                                          (%route-invalid "~A"
                                                          (apply #'format nil control args))))
  (let* ((id (getf plist :id))
         (targets (getf plist :targets))
         (fallback-on-p (loop for (key nil) on plist by #'cddr thereis (eq key :fallback-on)))
         (fallback-on (if fallback-on-p
                          (getf plist :fallback-on)
                          +model-route-default-fallback-on+)))
    (unless (and (symbolp id) id)
      (%route-invalid "Model route :id must be a non-nil symbol."))
    (unless (and (listp targets)
                 targets
                 (handler-case (progn (length targets) t)
                   (type-error () nil)))
      (%route-invalid "Model route ~S requires a non-empty :targets list." id))
    (when (> (length targets) +model-route-max-targets+)
      (%route-invalid "Model route ~S has more than ~D targets." id +model-route-max-targets+))
    (list :id id
          :targets (mapcar #'%normalize-route-target targets)
          :fallback-on (%normalize-route-fallback-on fallback-on '()))))

(defun make-routing-provider-from-config (config &key registry on-fallback)
  "Create a ROUTING-PROVIDER from declarative CONFIG."
  (let* ((parsed (%parse-model-route-config-plist config))
         (id (getf parsed :id))
         (targets (getf parsed :targets))
         (fallback-on (getf parsed :fallback-on)))
    (dolist (target targets)
      (when (eq (model-route-target-provider-id target) id)
        (%route-invalid "Model route ~S cannot target itself." id)))
    (make-routing-provider
     :id id
     :targets targets
     :fallback-on fallback-on
     :registry registry
     :on-fallback on-fallback)))

(defun %validate-route-targets-installed (route)
  (let ((registry (%routing-provider-registry route)))
    (dolist (target (routing-provider-targets route))
      (let* ((target-id (model-route-target-provider-id target))
             (provider (provider-registry-find registry target-id)))
        (unless provider
          (%route-invalid "Model route ~S references unknown provider ~S."
                          (provider-id route) target-id))
        (when (typep provider 'routing-provider)
          (%route-invalid "Model route ~S cannot target routing provider ~S."
                          (provider-id route) target-id)))))
  route)

(defun %route-diagnostics-callback (context)
  (lambda (event)
    (let ((sink (context-diagnostics-sink context)))
      (when sink
        (diagnostics-write
         sink :warn
         (format nil "Model route ~A falling back from ~A to ~A after ~A."
                 (getf event :route-id)
                 (getf event :from-provider-id)
                 (getf event :to-provider-id)
                 (getf event :reason))
         :data event)))))

(defun install-model-routes-from-config (context configs)
  "Install all model route configurations in CONFIGS into CONTEXT's provider registry.
Returns the list of installed ROUTING-PROVIDER instances."
  (check-type context context)
  (unless (or (null configs)
              (and (listp configs)
                   (handler-case (progn (length configs) t)
                     (type-error () nil))))
    (%route-invalid "Profile :model-routes must be a list of route configuration plists."))
  (let ((registry
          (multiple-value-bind (existing found-p)
              (context-resolve-service context :provider-registry)
            (cond
              (found-p existing)
              ((context-service-registry context)
               (error 'provider-registry-missing))
              (t
               (install-provider-registry
                context (make-provider-registry))))))
        (installed '()))
    (dolist (config configs)
      (let* ((route (make-routing-provider-from-config
                     config :registry registry
                     :on-fallback (%route-diagnostics-callback context))))
        (%validate-route-targets-installed route)
        (provider-registry-register registry route)
        (setf installed (append installed (list route)))))
    installed))

(defun install-model-route-from-config (context config)
  "Install one model route CONFIG into CONTEXT's provider registry."
  (first (install-model-routes-from-config context (list config))))
