(in-package #:ailh-services)

;;; Capability host composition and kernel-service resolution for host modes

(defparameter +host-service-contract-version+ "1.0"
  "Contract version for host-provided services resolved through the bootstrap host.")

(defparameter +host-control-plane-service-id+ :host/control-plane
  "Kernel service id for the host control plane.")

(defparameter +host-session-backend-service-id+ :host/session-backend
  "Kernel service id for the host session backend.")

(defparameter +host-runtime-service-id+ :host/runtime
  "Kernel service id for the host runtime.")

(defparameter +host-control-host-factory-service-id+ :host/control-host-factory
  "Kernel service id for the factory that composes control hosts on demand.")

(defun compose-host-control-plane ()
  "Create the control plane used by a composed headless host."
  (make-control-plane))

(defun compose-host-session-backend (directory)
  "Create a file session backend for DIRECTORY, or a memory backend when NIL."
  (application-make-session-backend directory))

(defun compose-host-runtime (context &key config id scope service-registry)
  "Create the runtime for CONTEXT from CONFIG or a default config named ID.

SCOPE optionally supplies the runtime root scope used to resolve scoped
plugin contributions for agents created without an explicit agent scope.
SERVICE-REGISTRY supplies the kernel service registry used to resolve
plugin-provided core services through their service contracts."
  (make-runtime
   :context context
   :scope scope
   :service-registry service-registry
   :config (or config (make-runtime-config :id (or id "default")))))

(defun %bootstrap-host-runtime (bootstrap-host)
  "Return BOOTSTRAP-HOST's :HOST/RUNTIME service, or NIL when unbound."
  (when (and bootstrap-host
             (bootstrap-service-bound-p bootstrap-host +host-runtime-service-id+))
    (bootstrap-resolve-service bootstrap-host
                               +host-runtime-service-id+
                               :contract-version +host-service-contract-version+)))

(defun %host-service-provider-rows (plugin-states)
  (mapcar (lambda (state)
            (list :plugin-id (getf state :id)
                  :status (getf state :status)
                  :service-providers (copy-tree (getf state :service-providers))
                  :service-contracts (copy-tree (getf state :service-contracts))))
          plugin-states))

(defun %host-waiting-reason-rows (plugin-states)
  (loop for state in plugin-states
        for waiting = (copy-tree (getf state :waiting-reasons))
        for degraded = (copy-tree (getf state :degraded-reasons))
        when (or waiting degraded)
          collect (list :plugin-id (getf state :id)
                        :status (getf state :status)
                        :waiting-reasons waiting
                        :degraded-reasons degraded)))

(defun %inspect-object-type-name (value)
  (let ((type (type-of value)))
    (cond
      ((symbolp type) (symbol-name type))
      ((and (consp type) (symbolp (car type))) (symbol-name (car type)))
      (t "OBJECT"))))

(defun %inspect-safe-value (value &optional (depth 0))
  "Return a detached printable/wire-safe copy of VALUE for public inspect output.

Opaque objects are represented by a stable type marker without identity or
memory addresses so repeated inspect calls remain equal and serializable."
  (when (> depth 64)
    (return-from %inspect-safe-value "[truncated]"))
  (cond
    ((or (null value) (eq value t) (keywordp value)) value)
    ((stringp value) (copy-seq value))
    ((numberp value) value)
    ((characterp value) (string value))
    ((pathnamep value) (namestring value))
    ((symbolp value)
     (intern (string-upcase (symbol-name value)) :keyword))
    ((consp value)
     (let ((length (handler-case (list-length value) (error () nil))))
       (if (and length (<= length 100000))
           (mapcar (lambda (item) (%inspect-safe-value item (1+ depth)))
                   value)
           (format nil "#<LIST>"))))
    (t (format nil "#<~A>" (%inspect-object-type-name value)))))

(defun %host-environment-inspect-data (host)
  "Return public inspect/diagnostics data for bootstrap HOST."
  (let* ((kernel (bootstrap-host-kernel host))
         (snapshot (and kernel (make-kernel-snapshot kernel)))
         (plugin-states (and snapshot (kernel-snapshot-plugin-states snapshot)))
         (composition (bootstrap-host-active-composition host))
         (plan (bootstrap-host-composition-plan host))
         (lock (bootstrap-host-composition-lock-manifest host))
         (plugin-tree (or (and plan (composition-plan-plugin-tree plan))
                          (and composition (composition-plugin-tree composition))
                          (bootstrap-host-active-plugin-tree host)
                          (bootstrap-plugin-tree host)))
         (runtime (when (bootstrap-service-bound-p
                         host +host-runtime-service-id+)
                    (bootstrap-resolve-service
                     host +host-runtime-service-id+
                     :contract-version +host-service-contract-version+)))
         (effective-profile (and composition (copy-tree (composition-configuration composition))))
         (effective-runtime (and runtime
                                 (copy-tree (runtime-effective-config runtime))))
         (plugin-composition (bootstrap-host-plugin-composition host)))
    (bootstrap-redact-profile-values
     (list :plugin-tree (%inspect-safe-value plugin-tree)
           :plugin-composition (%inspect-safe-value plugin-composition)
           :composition
           (%inspect-safe-value
            (and composition
                 (list :id (composition-id composition)
                       :profile-version
                       (composition-profile-version composition)
                       :state (composition-state composition)
                       :source (composition-source composition)
                       :environment-name
                       (composition-environment-name composition)
                       :activation-order
                       (composition-activation-order composition)
                       :governance
                       (composition-governance-report composition))))
           :lock-manifest
           (%inspect-safe-value
            (and lock (composition-lock-manifest-to-plist lock)))
           :composition-plan
           (%inspect-safe-value
            (and plan
                 (list :state (composition-plan-state plan)
                       :activation-order
                       (composition-plan-activation-order plan)
                       :bundle-order (composition-plan-bundle-order plan))))
           :service-providers
           (%inspect-safe-value (%host-service-provider-rows plugin-states))
           :waiting-reasons
           (%inspect-safe-value (%host-waiting-reason-rows plugin-states))
           :effective-config
           (%inspect-safe-value
            (list :profile effective-profile
                  :runtime effective-runtime
                  :plugin-tree plugin-tree
                  :composition
                  (and composition
                       (list :id (composition-id composition)
                             :profile-version
                             (composition-profile-version composition)
                             :state (composition-state composition)
                             :effective-configuration
                             (composition-configuration composition)))))
           :health (%inspect-safe-value (bootstrap-host-health host))
           :diagnostics
           (%inspect-safe-value
            (bootstrap-host-diagnostics host :stage :inspect))))))

(defun compose-host-control-host (host auth-token)
  "Compose a control host from HOST's resolved host services."
  (let* ((plane (bootstrap-resolve-service
                 host +host-control-plane-service-id+
                 :contract-version +host-service-contract-version+))
         (session-backend (bootstrap-resolve-service
                           host +host-session-backend-service-id+
                           :contract-version +host-service-contract-version+))
         (runtime (bootstrap-resolve-service
                   host +host-runtime-service-id+
                   :contract-version +host-service-contract-version+))
         (context (bootstrap-host-context host))
         (factory (and runtime (runtime-make-agent-factory runtime)))
         (environment-provider (lambda ()
                                 (%host-environment-inspect-data host)))
         (service-resolver
           (lambda (service-id &key contract-version)
             (when (bootstrap-service-bound-p host service-id)
               (bootstrap-resolve-service host service-id
                                          :contract-version contract-version)))))
    (if auth-token
        (make-control-host :plane plane
                           :session-backend session-backend
                           :context context
                           :agent-factory factory
                           :environment-provider environment-provider
                           :service-resolver service-resolver
                           :auth-token auth-token)
        (make-control-host :plane plane
                           :session-backend session-backend
                           :context context
                           :agent-factory factory
                           :environment-provider environment-provider
                           :service-resolver service-resolver))))

(defun %ensure-host-value-service (host service-id value)
  (let ((current
          (when (bootstrap-service-bound-p host service-id)
            (handler-case
                (bootstrap-resolve-service
                 host service-id
                 :contract-version +host-service-contract-version+)
              (error () nil)))))
    (unless (and current (eq current value))
      (bootstrap-register-service
       host service-id
       :value value
       :contract-version +host-service-contract-version+
       :replace t))))

(defun compose-host-profile-services
    (host &key runtime session-backend control-plane)
  "Register the standard profile host services on HOST and return HOST.

Registrations are idempotent for services previously registered through the
bootstrap host service API; only changed values are replaced. Control host
construction is deferred behind the control-host factory service so host modes
resolve it through service resolution instead of assembling control components
in entrypoints."
  (%ensure-host-value-service host +host-control-plane-service-id+ control-plane)
  (%ensure-host-value-service host +host-session-backend-service-id+ session-backend)
  (%ensure-host-value-service host +host-runtime-service-id+ runtime)
  (unless (bootstrap-service-bound-p host +host-control-host-factory-service-id+)
    (bootstrap-register-service
     host +host-control-host-factory-service-id+
     :value (lambda (&key auth-token)
              (compose-host-control-host host auth-token))
     :contract-version +host-service-contract-version+))
  host)

(defun compose-host-runtime-for-overrides (context config &key service-registry)
  "Create a runtime for CONTEXT and CONFIG, used for CLI/service overrides."
  (compose-host-runtime context
                        :config config
                        :service-registry service-registry))

;;; Runtime config to core plugin row translation

(defun compose-runtime-profile-plugin-tree
    (tree config &key context provider-id model
                      catalog override-runtime-keys-p
                      (core-catalog (default-core-plugin-catalog)))
  "Apply runtime-derived configuration defaults to profile plugin TREE.

Runtime values are projected once and generic descriptor-declared bindings
compose row config defaults; explicit row configuration takes precedence.
CATALOG resolves external plugin descriptors when supplied; CORE-CATALOG
resolves built-in descriptors. Rows are not added or removed here; capability
selection comes from the profile plugin tree."
  (compose-plugin-tree-config-defaults
   tree
   (runtime-plugin-config-values config context
                                 :provider-id provider-id :model model)
   :override-runtime-keys-p override-runtime-keys-p
   :descriptor-resolver
   (lambda (plugin-id)
     (or (and catalog
              (catalog-find-descriptor catalog plugin-id))
         (and core-catalog
              (core-plugin-catalog-find-descriptor core-catalog plugin-id))))))

(defun %normalize-host-mode-service-name (mode)
  (cond
    ((keywordp mode) mode)
    ((and (stringp mode) (plusp (length mode)))
     (intern (string-upcase (substitute #\- #\_ mode)) :keyword))
    ((and (symbolp mode) mode)
     (intern (string-upcase (substitute #\- #\_ (symbol-name mode))) :keyword))
    (t mode)))

(defun application-mode-required-services (mode)
  "Return host service requirements for MODE as a service-id/version plist.

Headless/TUI modes resolve runtime and session backend services; serve,
control, socket, ACP, and SDK modes additionally resolve control plane and
control-host factory services."
  (let ((normalized (%normalize-host-mode-service-name mode)))
    (case normalized
      ((:headless :tui)
       (list +host-runtime-service-id+ +host-service-contract-version+
             +host-session-backend-service-id+ +host-service-contract-version+))
      ((:serve :control :socket :acp :sdk)
       (list +host-runtime-service-id+ +host-service-contract-version+
             +host-session-backend-service-id+ +host-service-contract-version+
             +host-control-plane-service-id+ +host-service-contract-version+
             +host-control-host-factory-service-id+ +host-service-contract-version+))
      (otherwise
       (list +host-runtime-service-id+ +host-service-contract-version+
             +host-session-backend-service-id+ +host-service-contract-version+)))))

(defun close-service-hosts (hosts)
  "Shut down each bootstrap HOST in HOSTS, ignoring individual errors."
  (dolist (host hosts)
    (when host
      (ailh-kernel:with-cleanup-errors-ignored
        (bootstrap-shutdown host)))))
