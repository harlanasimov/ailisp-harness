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
  (if directory
      (make-file-session-backend :directory directory)
      (make-memory-session-backend)))

(defun compose-host-runtime (context &key config id scope
                                       mcp-sampling-provider mcp-sampling-model)
  "Create the runtime for CONTEXT from CONFIG or a default config named ID.

SCOPE optionally supplies the runtime root scope used to resolve scoped
plugin contributions for agents created without an explicit agent scope."
  (apply #'make-runtime
         :context context
         :scope scope
         :config (or config (make-runtime-config :id (or id "default")))
         (append (when mcp-sampling-provider
                   (list :mcp-sampling-provider mcp-sampling-provider))
                 (when mcp-sampling-model
                   (list :mcp-sampling-model mcp-sampling-model)))))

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
         (factory (and runtime (runtime-make-agent-factory runtime))))
    (if auth-token
        (make-control-host :plane plane
                           :session-backend session-backend
                           :context context
                           :agent-factory factory
                           :auth-token auth-token)
        (make-control-host :plane plane
                           :session-backend session-backend
                           :context context
                           :agent-factory factory))))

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

(defun compose-host-runtime-for-overrides (context config)
  "Create a runtime for CONTEXT and CONFIG, used for CLI/service overrides."
  (compose-host-runtime context :config config))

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
