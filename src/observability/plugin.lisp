(in-package #:ailh-observability)

;;; Observability core plugin and service contract

(defconstant +observability-service-context-key+ :ailh-observability/service
  "Context key under which the observability service is installed.")

(defparameter +observability-service-contract-version+ "1.0"
  "Contract version for the :OBSERVABILITY-HOOKS service.")

(defun %observability-plugin-invalid (reason)
  (error 'observability-error :reason reason))

(defun %observability-service-name-valid-p (value)
  (and (stringp value)
       (plusp (length value))
       (not (position #\Newline value))
       (not (position #\Return value))))

(defclass observability-service ()
  ((name :initarg :name
         :initform "ailisp-harness"
         :reader observability-service-name)
   (provenance-enabled-p :initarg :provenance-enabled-p
                         :initform t
                         :reader observability-service-provenance-enabled-p)
   (cost-enabled-p :initarg :cost-enabled-p
                   :initform t
                   :reader observability-service-cost-enabled-p)
   (otlp-endpoint :initarg :otlp-endpoint
                  :initform nil
                  :reader %observability-service-otlp-endpoint)
   (provenance-hooks :initarg :provenance-hooks
                     :initform nil
                     :reader %observability-service-provenance-hooks)
   (cost-hooks :initarg :cost-hooks
               :initform nil
               :reader %observability-service-cost-hooks))
  (:documentation "Observability hook service provided by the core observability plugin.

The service is a plain CLOS value exposed through the kernel service registry
and context key, with optional provenance/cost collection and OTLP endpoint
configuration while keeping existing stateless observability APIs compatible."))

(defun make-observability-service
    (&key (name "ailisp-harness") (provenance-enabled-p t) (cost-enabled-p t)
          otlp-endpoint provenance-hooks cost-hooks)
  "Create and validate an OBSERVABILITY-SERVICE."
  (unless (%observability-service-name-valid-p name)
    (%observability-plugin-invalid
     (format nil "Observability service name must be a non-empty single-line string, got ~S."
             name)))
  (unless (member provenance-enabled-p '(t nil) :test #'eq)
    (%observability-plugin-invalid
     (format nil "Observability :provenance-enabled must be T or NIL, got ~S."
             provenance-enabled-p)))
  (unless (member cost-enabled-p '(t nil) :test #'eq)
    (%observability-plugin-invalid
     (format nil "Observability :cost-enabled must be T or NIL, got ~S."
             cost-enabled-p)))
  (when (and otlp-endpoint
             (not (and (stringp otlp-endpoint)
                       (plusp (length otlp-endpoint))
                       (not (position #\Newline otlp-endpoint))
                       (not (position #\Return otlp-endpoint)))))
    (%observability-plugin-invalid
     (format nil "Observability :otlp-endpoint must be NIL or a non-empty single-line string, got ~S."
             otlp-endpoint)))
  (make-instance 'observability-service
                 :name (copy-seq name)
                 :provenance-enabled-p (not (null provenance-enabled-p))
                 :cost-enabled-p (not (null cost-enabled-p))
                 :otlp-endpoint (and otlp-endpoint (copy-seq otlp-endpoint))
                 :provenance-hooks (normalize-provenance-hooks provenance-hooks)
                 :cost-hooks (normalize-cost-hooks cost-hooks)))

(defun observability-service-otlp-configured-p (service)
  "Return true when SERVICE has an OTLP endpoint configured."
  (check-type service observability-service)
  (not (null (%observability-service-otlp-endpoint service))))

(defun observability-service-report (service)
  "Return a safe diagnostic plist describing SERVICE."
  (check-type service observability-service)
  (list :name (observability-service-name service)
        :provenance-enabled-p (observability-service-provenance-enabled-p service)
        :cost-enabled-p (observability-service-cost-enabled-p service)
        :otlp-configured-p (observability-service-otlp-configured-p service)
        :provenance-hook-count (length (%observability-service-provenance-hooks service))
        :cost-hook-count (length (%observability-service-cost-hooks service))))

(defun observability-service-collect-provenance
    (service events &key hooks session-id)
  "Collect provenance records using SERVICE's enabled hooks plus HOOKS."
  (check-type service observability-service)
  (when (observability-service-provenance-enabled-p service)
    (collect-provenance-records
     events
     :hooks (append (copy-list (%observability-service-provenance-hooks service))
                    hooks)
     :session-id session-id)))

(defun observability-service-collect-cost
    (service events &key hooks session-id)
  "Collect cost records using SERVICE's enabled hooks plus HOOKS."
  (check-type service observability-service)
  (when (observability-service-cost-enabled-p service)
    (collect-cost-records
     events
     :hooks (append (copy-list (%observability-service-cost-hooks service))
                    hooks)
     :session-id session-id)))

(defun install-observability-service (context service)
  "Install SERVICE in CONTEXT under the observability service key."
  (check-type context context)
  (check-type service observability-service)
  (context-set context +observability-service-context-key+ service)
  service)

(defun context-observability-service (context)
  "Return the observability service resolved for CONTEXT.

Resolution uses CONTEXT's authoritative service registry when bound and only
falls back to the legacy context key for standalone compatibility contexts."
  (check-type context context)
  (multiple-value-bind (service found-p)
      (context-resolve-service context :observability-hooks
                               :compatibility-key +observability-service-context-key+)
    (if found-p
        service
        (%observability-plugin-invalid
         "No observability service is installed in the context."))))

(defclass observability-plugin (plugin)
  ((service :initarg :service
            :initform nil
            :accessor observability-plugin-service))
  (:documentation "Core observability plugin providing the :OBSERVABILITY-HOOKS service.

The plugin validates shared config specs, publishes its service in the kernel
service registry and context, attaches context cleanup to its plugin scope, and
reports health and structured diagnostics."))

(defmethod plugin-config-spec ((plugin observability-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :service-name
                          :type 'string
                          :default "ailisp-harness")
        (make-config-spec :provenance-enabled
                          :type '(member t nil)
                          :default t)
        (make-config-spec :cost-enabled
                          :type '(member t nil)
                          :default t)
        (make-config-spec :otlp-endpoint
                          :type '(or null string)
                          :default nil)))

(defun make-observability-core-plugin
    (&key (id :core/observability) (version +ailisp-harness-version+)
          (service-name nil service-name-supplied-p)
          (provenance-enabled nil provenance-enabled-supplied-p)
          (cost-enabled nil cost-enabled-supplied-p)
          (otlp-endpoint nil otlp-endpoint-supplied-p))
  "Create the built-in core observability plugin."
  (make-instance 'observability-plugin
                 :id id
                 :name "Core observability plugin"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :service-contracts
                 (list (list :id :observability-hooks
                             :version +observability-service-contract-version+))
                 :config
                 (append
                  (when service-name-supplied-p
                    (list :service-name service-name))
                  (when provenance-enabled-supplied-p
                    (list :provenance-enabled provenance-enabled))
                  (when cost-enabled-supplied-p
                    (list :cost-enabled cost-enabled))
                  (when otlp-endpoint-supplied-p
                    (list :otlp-endpoint otlp-endpoint)))))

(defmethod plugin-initialize ((plugin observability-plugin) context)
  (declare (ignore context))
  (setf (observability-plugin-service plugin)
        (make-observability-service
         :name (plugin-config-value plugin :service-name)
         :provenance-enabled-p (plugin-config-value plugin :provenance-enabled)
         :cost-enabled-p (plugin-config-value plugin :cost-enabled)
         :otlp-endpoint (plugin-config-value plugin :otlp-endpoint)))
  plugin)

(defmethod plugin-start ((plugin observability-plugin) context)
  (let ((service (or (observability-plugin-service plugin)
                     (progn
                       (plugin-initialize plugin context)
                       (observability-plugin-service plugin)))))
    (plugin-register-effect
     (lambda ()
       (when (eq (context-get context +observability-service-context-key+ nil)
                 service)
         (context-remove context +observability-service-context-key+)))
     :description "remove observability service from kernel context")
    (install-observability-service context service)
    (plugin-provide-service :observability-hooks
                            :value service
                            :scope :singleton
                            :contract-version +observability-service-contract-version+)
    (diagnostics-emit context :info
                      (format nil "Observability core plugin ~S started."
                              (plugin-id plugin))
                      :data (append (list :plugin-id (plugin-id plugin)
                                          :service-id :observability-hooks)
                                    (observability-service-report service)))
    plugin))

(defmethod plugin-stop ((plugin observability-plugin) context)
  (let ((service (observability-plugin-service plugin)))
    (when service
      (when (eq (context-get context +observability-service-context-key+ nil)
                service)
        (context-remove context +observability-service-context-key+))
      (diagnostics-emit context :info
                        (format nil "Observability core plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :observability-hooks))))
  (setf (observability-plugin-service plugin) nil)
  plugin)

(defmethod plugin-dispose ((plugin observability-plugin) context)
  (declare (ignore context))
  (setf (observability-plugin-service plugin) nil)
  plugin)

(defmethod plugin-health ((plugin observability-plugin) context)
  (let ((service (observability-plugin-service plugin)))
    (if (and service
             (context-has-p context +observability-service-context-key+)
             (eq (context-get context +observability-service-context-key+ nil)
                 service))
        :healthy
        :degraded)))
