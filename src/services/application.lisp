(in-package #:ailh-services)

;;; Application service model, component composition, and construction

(defclass application-component ()
  ((host :initarg :host :reader component-host)
   (profile :initarg :profile :initform nil :reader component-profile)
   (runtime :initarg :runtime :initform nil :reader component-runtime))
  (:documentation "Base class for application service components."))

(defclass application-session-service (application-component) ())
(defclass application-agent-service (application-component) ())
(defclass application-approval-service (application-component) ())
(defclass application-orchestration-service (application-component) ())
(defclass application-management-service (application-component) ())
(defclass application-diagnostics-service (application-component) ())
(defclass application-event-service (application-component) ())
(defclass application-transport-service (application-component) ())
(defclass application-export-service (application-component) ())

(defclass application-service ()
  ((host :initarg :host :reader application-service-host)
   (profile :initarg :profile :initform nil :reader application-service-profile)
   (bootstrap-host :initarg :bootstrap-host :initform nil
                   :reader %application-service-bootstrap-host)
   (runtime :initarg :runtime :reader application-service-runtime)
   (session :reader application-service-session-component)
   (agent :reader application-service-agent-component)
   (approval :reader application-service-approval-component)
   (orchestration :reader application-service-orchestration-component)
   (management :reader application-service-management-component)
   (diagnostics :reader application-service-diagnostics-component)
   (events :reader application-service-events-component)
   (transport :reader application-service-transport-component)
   (export :reader application-service-export-component))
  (:documentation "Application facade over control, runtime, management, observability, and export services."))

(defun %component (class service)
  (make-instance class
                 :host (application-service-host service)
                 :profile (application-service-profile service)
                 :runtime (application-service-runtime service)))

(defun %make-bootstrap-host-control-host
    (bootstrap-host &key require-auth auth-token)
  (let ((token (or auth-token
                   (uiop:getenv "AILISP_HARNESS_CONTROL_TOKEN"))))
    (when (and require-auth (or (null token) (zerop (length token))))
      (error 'invalid-cli-arguments
             :reason "serve requires --auth-token or AILISP_HARNESS_CONTROL_TOKEN."))
    (unless bootstrap-host
      (error 'invalid-headless-profile
             :reason "A headless profile with a bootstrap host is required to compose a control host."))
    (let ((builder (bootstrap-resolve-service
                    bootstrap-host +host-control-host-factory-service-id+
                    :contract-version +host-service-contract-version+)))
      (funcall builder :auth-token token))))

(defun %bootstrap-host-runtime (bootstrap-host)
  (when (and bootstrap-host
             (bootstrap-service-bound-p bootstrap-host +host-runtime-service-id+))
    (bootstrap-resolve-service bootstrap-host
                               +host-runtime-service-id+
                               :contract-version +host-service-contract-version+)))

(defun make-application-service (&key host profile runtime bootstrap-host
                                     require-auth auth-token)
  "Create an application service facade around HOST, PROFILE, or BOOTSTRAP-HOST.

When HOST is NIL, it is composed from PROFILE or BOOTSTRAP-HOST through the
bootstrap host's :HOST/CONTROL-HOST-FACTORY service. RUNTIME defaults to the
profile/runtime host service or context runtime."
  (let* ((effective-bootstrap-host
           (or bootstrap-host
               (and profile (headless-profile-bootstrap-host profile))))
         (effective-host
           (or host
               (if profile
                   (make-profile-control-host profile
                                              :require-auth require-auth
                                              :auth-token auth-token)
                   (%make-bootstrap-host-control-host
                    effective-bootstrap-host
                    :require-auth require-auth
                    :auth-token auth-token))))
         (effective-runtime
           (or runtime
               (and profile (headless-profile-runtime profile))
               (%bootstrap-host-runtime effective-bootstrap-host)
               (let ((context (control-host-context effective-host)))
                 (and context (context-runtime context)))))
         (service
           (make-instance 'application-service
                          :host effective-host
                          :profile profile
                          :bootstrap-host effective-bootstrap-host
                          :runtime effective-runtime)))
    (setf (slot-value service 'session) (%component 'application-session-service service)
          (slot-value service 'agent) (%component 'application-agent-service service)
          (slot-value service 'approval) (%component 'application-approval-service service)
          (slot-value service 'orchestration)
          (%component 'application-orchestration-service service)
          (slot-value service 'management) (%component 'application-management-service service)
          (slot-value service 'diagnostics) (%component 'application-diagnostics-service service)
          (slot-value service 'events) (%component 'application-event-service service)
          (slot-value service 'transport) (%component 'application-transport-service service)
          (slot-value service 'export) (%component 'application-export-service service))
    service))

(defun make-profile-control-host (profile &key require-auth auth-token)
  (let ((token (or auth-token
                   (uiop:getenv "AILISP_HARNESS_CONTROL_TOKEN")
                   (and profile (headless-profile-auth-token profile)))))
    (%make-bootstrap-host-control-host
     (and profile (headless-profile-bootstrap-host profile))
     :require-auth require-auth
     :auth-token token)))

(defun make-profile-application-service (profile &key require-auth auth-token)
  "Build an application service using PROFILE's context, kernel, plane, backend and runtime."
  (let* ((token (or auth-token
                    (uiop:getenv "AILISP_HARNESS_CONTROL_TOKEN")
                    (headless-profile-auth-token profile)))
         (host (make-profile-control-host profile
                                          :require-auth require-auth
                                          :auth-token token)))
    (make-application-service :host host
                              :profile profile
                              :bootstrap-host (headless-profile-bootstrap-host profile)
                              :runtime (headless-profile-runtime profile))))

(defun application-service-bootstrap-host (service)
  "Return SERVICE's capability-free BOOTSTRAP-HOST, or NIL when unavailable."
  (let* ((service (ensure-application-service service))
         (profile (application-service-profile service)))
    (or (%application-service-bootstrap-host service)
        (and profile (headless-profile-bootstrap-host profile)))))

(defun application-service-launch-mode
    (service mode &key launcher arguments (services nil services-supplied-p))
  "Launch host MODE for SERVICE through its bootstrap host.

LAUNCHER is called as (LAUNCHER BOOTSTRAP-HOST ARGUMENTS); when omitted, a
launcher registered on the bootstrap host with BOOTSTRAP-REGISTER-MODE is used.
Required host services for MODE are resolved through the bootstrap host unless
SERVICES overrides the service specification plist."
  (let ((host (application-service-bootstrap-host service)))
    (unless host
      (error 'invalid-cli-arguments
             :reason "Application service has no bootstrap host for mode launch."))
    (bootstrap-launch-mode host mode
                           :launcher launcher
                           :arguments arguments
                           :services (if services-supplied-p
                                         services
                                         (application-mode-required-services
                                          mode)))))

(defun application-service-resolve-host-service
    (service service-id &key contract-version)
  "Resolve SERVICE-ID from SERVICE's bootstrap host kernel service registry."
  (let ((host (application-service-bootstrap-host service)))
    (unless host
      (error 'invalid-cli-arguments
             :reason "Application service has no bootstrap host for service resolution."))
    (bootstrap-resolve-service host service-id
                               :contract-version contract-version)))

(defun application-service-mode-services (service)
  "Return the resolved host service plist for SERVICE's current/last mode launch."
  (let ((host (application-service-bootstrap-host service)))
    (and host (bootstrap-host-mode-services host))))

(defun ensure-application-service (value)
  "Coerce VALUE (an application service, profile, bootstrap/control host) to an application service."
  (cond
    ((typep value 'application-service) value)
    ((typep value 'headless-profile) (make-profile-application-service value))
    ((typep value 'bootstrap-host)
     (make-application-service :bootstrap-host value))
    ((typep value 'control-host) (make-application-service :host value))
    (t (error 'invalid-cli-arguments
              :reason (format nil "Cannot coerce ~S to an application service." value)))))

(defun %service-host (service)
  (check-type service application-service)
  (application-service-host service))
