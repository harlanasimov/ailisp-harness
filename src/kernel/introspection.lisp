(in-package #:ailh-kernel)

(defclass plugin-info ()
  ((id :initarg :id
       :reader plugin-info-id)
   (name :initarg :name
         :reader plugin-info-name)
   (version :initarg :version
            :reader plugin-info-version)
   (status :initarg :status
           :reader plugin-info-status
           :reader plugin-info-state)
   (dependencies :initarg :dependencies
                 :reader plugin-info-dependencies)
   (optional-dependencies :initarg :optional-dependencies
                          :reader plugin-info-optional-dependencies)
   (version-requirements :initarg :version-requirements
                         :reader plugin-info-version-requirements)
   (required-service-injections :initarg :required-service-injections
                                :reader plugin-info-required-service-injections)
   (optional-service-injections :initarg :optional-service-injections
                                :reader plugin-info-optional-service-injections)
   (waiting-reasons :initarg :waiting-reasons
                    :initform nil
                    :reader plugin-info-waiting-reasons)
   (degraded-reasons :initarg :degraded-reasons
                     :initform nil
                     :reader plugin-info-degraded-reasons)
   (service-providers :initarg :service-providers
                      :initform nil
                      :reader plugin-info-service-providers)
   (owned-resources :initarg :owned-resources
                  :initform nil
                  :reader plugin-info-owned-resources)
   (config :initarg :config
           :reader plugin-info-config)
   (class-name :initarg :class-name
               :reader plugin-info-class-name))
  (:documentation "Detached snapshot describing one plugin's metadata and state.

WAITING-REASONS and DEGRADED-REASONS are structured plists describing
unavailable required dependencies/services and optional services. SERVICE-PROVIDERS
contains per-injection provider diagnostics. OWNED-EFFECTS lists detached
summaries of effects attached to the plugin's active scope when a kernel is
supplied to MAKE-PLUGIN-INFO."))

(defun kernel-plugin-owned-resources (kernel plugin-id &key (include-disposed t))
  "Return detached effect summaries owned by PLUGIN-ID's active scope in KERNEL.

Returns an empty list when the plugin has no live scope. When INCLUDE-DISPOSED
is NIL, already disposed effects are omitted."
  (check-type kernel kernel)
  (let ((scope (kernel-plugin-scope kernel plugin-id)))
    (if scope
        (scope-resource-summaries scope :include-disposed include-disposed)
        '())))

(defun make-plugin-info (plugin &optional kernel)
  "Return a detached PLUGIN-INFO snapshot of PLUGIN.

When KERNEL is supplied, include current waiting/degraded reasons, provider
diagnostics derived from KERNEL's service registry and registered plugins, and
the current plugin scope's owned effect summaries."
  (check-type plugin plugin)
  (check-type kernel (or null kernel))
  (make-instance 'plugin-info
                 :id (plugin-id plugin)
                 :name (plugin-name plugin)
                 :version (plugin-version plugin)
                 :status (plugin-state plugin)
                 :dependencies (copy-list (plugin-required-dependencies plugin))
                 :optional-dependencies (copy-list (plugin-optional-dependencies plugin))
                 :version-requirements (mapcar #'copy-list
                                               (plugin-dependency-requirements plugin))
                 :required-service-injections
                 (copy-tree (plugin-required-services plugin))
                 :optional-service-injections
                 (copy-tree (plugin-optional-services plugin))
                 :waiting-reasons (and kernel
                                       (%plugin-waiting-reasons kernel plugin))
                 :degraded-reasons (and kernel
                                        (%plugin-degraded-reasons kernel plugin))
                 :service-providers (and kernel
                                         (%plugin-service-provider-diagnostics
                                          kernel plugin))
                 :owned-resources (and kernel
                                     (kernel-plugin-owned-resources
                                      kernel (plugin-id plugin)))
                 :config (plugin-config plugin)
                 :class-name (class-name (class-of plugin))))

(defun %introspection-unique-ids (ids)
  (let ((result '()))
    (dolist (id ids (nreverse result))
      (when (and id (symbolp id) (not (member id result :test #'eq)))
        (push id result)))))

(defun %introspection-service-ids (kernel)
  (let ((ids (service-registry-ids (kernel-service-registry kernel)
                                   :include-inherited t)))
    (dolist (plugin (%kernel-plugins kernel))
      (dolist (contract (plugin-provided-services plugin))
        (when (and (listp contract) (evenp (length contract)))
          (setf ids (append ids (list (getf contract :id))))))
      (dolist (entry (append (plugin-required-services plugin)
                             (plugin-optional-services plugin)))
        (setf ids (append ids (list (getf entry :id))))))
    (%introspection-unique-ids ids)))

(defun %introspection-service-entry (kernel id provider-map)
  (let* ((definition (service-registry-find (kernel-service-registry kernel) id))
         (providers (gethash id provider-map))
         (declared-by (mapcar (lambda (entry) (plugin-id (car entry)))
                              providers)))
    (if (and definition (service-definition-available-p definition))
        (let* ((owner (service-definition-owner definition))
               (provider (and owner (kernel-find-plugin kernel owner)))
               (declared (and owner
                              (find owner providers
                                    :key (lambda (entry) (plugin-id (car entry)))
                                    :test #'eq))))
          (list :id id
                :available-p t
                :state (service-definition-state definition)
                :reason :available
                :contract-version (service-definition-contract-version definition)
                :declared-contract-version (and declared (cdr declared))
                :scope (service-definition-scope definition)
                :owner owner
                :provider-id owner
                :provider-status (and provider (plugin-state provider))
                :provider-ids declared-by
                :dependencies (copy-list
                               (service-definition-dependencies definition))
                :inject (copy-list (service-definition-inject definition))
                :value-supplied-p
                (service-definition-value-supplied-p definition)))
        (let* ((provider-entry (and (= 1 (length providers)) (first providers)))
               (provider (and provider-entry (car provider-entry)))
               (state (and definition (service-definition-state definition)))
               (reason (cond
                         (definition :service-unavailable)
                         ((> (length providers) 1) :provider-conflict)
                         ((null providers) :provider-missing)
                         ((not (%started-p provider)) :provider-not-active)
                         (t :service-not-registered))))
          (list :id id
                :available-p nil
                :state state
                :reason reason
                :contract-version (and definition
                                       (service-definition-contract-version definition))
                :declared-contract-version
                (and provider-entry (cdr provider-entry))
                :scope nil
                :owner nil
                :provider-id (and provider (plugin-id provider))
                :provider-status (and provider (plugin-state provider))
                :provider-ids declared-by
                :dependencies nil
                :inject nil
                :value-supplied-p nil)))))

(defun %introspection-consumer-edges (kernel)
  (let ((edges '())
        (missing-required '())
        (missing-optional '())
        (provider-map (%service-provider-map kernel)))
    (labels ((record (plugin required-p entry)
               (let* ((service-id (getf entry :id))
                      (diagnostic (%service-injection-provider-diagnostic
                                   kernel entry provider-map))
                      (available-p (getf diagnostic :available-p))
                      (edge (list :from service-id
                                  :to (plugin-id plugin)
                                  :from-kind :service
                                  :to-kind :plugin
                                  :kind (if required-p
                                            :requires
                                            :optionally-requires)
                                  :required-p required-p
                                  :available-p available-p
                                  :consumer-status (plugin-state plugin)
                                  :required-contract-version
                                  (getf diagnostic :required-contract-version)
                                  :provider-id (getf diagnostic :provider-id)
                                  :provider-status
                                  (getf diagnostic :provider-status)
                                  :reason (getf diagnostic :reason))))
                 (push edge edges)
                 (unless available-p
                   (let ((missing (append (list :plugin-id (plugin-id plugin)
                                                :required-p required-p)
                                          diagnostic)))
                     (if required-p
                         (push missing missing-required)
                         (push missing missing-optional)))))))
      (dolist (plugin (%kernel-plugins kernel))
        (dolist (entry (plugin-required-services plugin))
          (record plugin t entry))
        (dolist (entry (plugin-optional-services plugin))
          (record plugin nil entry))))
    (values (nreverse edges)
            (nreverse missing-required)
            (nreverse missing-optional))))

(defun %introspection-service-graph-edges (kernel ids provider-map)
  (let ((edges '()))
    (dolist (id ids)
      (let* ((definition (service-registry-find (kernel-service-registry kernel)
                                                 id))
             (owner (and definition (service-definition-owner definition))))
        (when definition
          (dolist (dependency (service-definition-dependencies definition))
            (push (list :from dependency
                        :to id
                        :from-kind :service
                        :to-kind :service
                        :kind :depends-on)
                  edges))
          (when owner
            (push (list :from owner
                        :to id
                        :from-kind :plugin
                        :to-kind :service
                        :kind :provides)
                  edges)))
        (dolist (entry (gethash id provider-map))
          (push (list :from (plugin-id (car entry))
                      :to id
                      :from-kind :plugin
                      :to-kind :service
                      :kind :declares
                      :contract-version (cdr entry))
                edges))))
    (multiple-value-bind (consumer-edges missing-required missing-optional)
        (%introspection-consumer-edges kernel)
      (values (append (nreverse edges) consumer-edges)
              missing-required
              missing-optional))))

(defun %kernel-service-graph (kernel)
  (let* ((provider-map (%service-provider-map kernel))
         (ids (%introspection-service-ids kernel))
         (services (mapcar (lambda (id)
                             (%introspection-service-entry
                              kernel id provider-map))
                           ids)))
    (multiple-value-bind (edges missing-required missing-optional)
        (%introspection-service-graph-edges kernel ids provider-map)
      (list :services services
            :edges edges
            :missing-required missing-required
            :missing-optional missing-optional))))

(defun %kernel-plugin-states (kernel)
  (mapcar
   (lambda (plugin)
     (let* ((state (plugin-state plugin))
            (waiting-reasons (%plugin-waiting-reasons kernel plugin))
            (degraded-reasons (%plugin-degraded-reasons kernel plugin))
            (blocked-p (and (eq state :resolved)
                            (not (null (%plugin-waiting-data kernel plugin))))))
       (list :id (plugin-id plugin)
             :state state
             :status state
             :blocked-p blocked-p
             :waiting-p blocked-p
             :degraded-p (not (null degraded-reasons))
             :waiting-reasons waiting-reasons
             :degraded-reasons degraded-reasons
             :service-providers
             (%plugin-service-provider-diagnostics kernel plugin)
             :dependencies (copy-list (plugin-required-dependencies plugin))
             :optional-dependencies
             (copy-list (plugin-optional-dependencies plugin))
             :provided-services
             (copy-tree (plugin-provided-services plugin))
             :service-contracts
             (copy-tree (plugin-provided-services plugin)))))
   (%kernel-plugins kernel)))

(defun %scope-contribution-metadata (scope)
  (with-lock ((%scope-lock scope))
    (if (%scope-disposed-p scope)
        '()
        (loop for key in (%scope-contribution-order scope)
              for entry = (gethash key (%scope-contributions scope))
              when entry
                collect (list :namespace (scope-entry-namespace entry)
                              :id (scope-entry-id entry)
                              :owner (scope-entry-owner entry))))))

(defun %scope-contribution-summaries (scope plugin-scope-map path)
  (let* ((name (prin1-to-string (scope-name scope)))
         (scope-path (append path (list name)))
         (summary (list :name name
                        :path scope-path
                        :plugin-id (gethash scope plugin-scope-map)
                        :disposed-p (scope-disposed-p scope)
                        :contributions (%scope-contribution-metadata scope))))
    (cons summary
          (loop for child in (scope-children scope)
                append (%scope-contribution-summaries
                        child plugin-scope-map scope-path)))))

(defun %kernel-scoped-contributions (kernel)
  (let ((plugin-scope-map (make-hash-table :test #'eq)))
    (dolist (plugin (%kernel-plugins kernel))
      (let ((scope (gethash (plugin-id plugin) (%kernel-plugin-scopes kernel))))
        (when scope
          (setf (gethash scope plugin-scope-map) (plugin-id plugin)))))
    (%scope-contribution-summaries (kernel-root-scope kernel)
                                   plugin-scope-map
                                   nil)))

(defun %introspection-fiber-summary (fiber)
  (list :id (fiber-id fiber)
        :name (fiber-name fiber)
        :status (fiber-status fiber)
        :parent-id (and (fiber-parent fiber) (fiber-id (fiber-parent fiber)))
        :context-id (and (fiber-context fiber) (context-id (fiber-context fiber)))
        :scope-id (and (fiber-scope fiber) (scope-id (fiber-scope fiber)))
        :metadata (copy-tree (fiber-metadata fiber))))

(defun %introspection-pending-event-summary (context)
  (let ((event (event-context-event context))
        (scope (event-context-scope context)))
    (list :event-id (runtime-event-id event)
          :event-type (runtime-event-type event)
          :mode (event-context-mode context)
          :scope-id (and scope (scope-id scope))
          :pending-tasks (%event-context-pending-task-count context))))

(defclass kernel-snapshot ()
  ((state :initarg :state
          :reader kernel-snapshot-state)
   (plugins :initarg :plugins
            :reader kernel-snapshot-plugins)
   (start-order :initarg :start-order
                :reader kernel-snapshot-start-order)
   (context-metadata :initarg :context-metadata
                     :reader kernel-snapshot-context-metadata)
   (plugin-states :initarg :plugin-states
                  :reader kernel-snapshot-plugin-states)
   (service-graph :initarg :service-graph
                  :reader kernel-snapshot-service-graph)
   (scoped-contributions :initarg :scoped-contributions
                         :reader kernel-snapshot-scoped-contributions)
   (active-fibers :initarg :active-fibers
                  :reader kernel-snapshot-active-fibers)
   (active-effects :initarg :active-effects
                   :reader kernel-snapshot-active-effects)
   (pending-events :initarg :pending-events
                   :reader kernel-snapshot-pending-events)
   (cleanup-failures :initarg :cleanup-failures
                     :reader kernel-snapshot-cleanup-failures)
   (supervisor-failures :initarg :supervisor-failures
                        :reader kernel-snapshot-supervisor-failures)
   (observer-errors :initarg :observer-errors
                    :reader kernel-snapshot-observer-errors)
   (supervisor :initarg :supervisor
               :reader kernel-snapshot-supervisor))
  (:documentation "Read-only snapshot of kernel, plugin, service, scope, execution, and cleanup state."))

(defun make-kernel-snapshot (kernel)
  "Return a detached KERNEL-SNAPSHOT of KERNEL.

The snapshot holds copied metadata, plugin infos, service graph, scoped
contributions, active fibers, in-flight Effects, pending async Events,
supervisor failures, cleanup failures, and observer errors."
  (check-type kernel kernel)
  (%with-kernel-operation-lock (kernel)
    (let* ((supervisor (kernel-fiber-supervisor kernel))
           (active-fibers
             (mapcar #'%introspection-fiber-summary
                     (fiber-supervisor-fibers supervisor)))
           (supervisor-failures (fiber-supervisor-failures supervisor))
           (pending-events
             (loop for context in (%event-bus-active-contexts-copy
                                   (kernel-event-bus kernel))
                   when (event-context-pending-p context)
                     collect (%introspection-pending-event-summary context))))
      (make-instance 'kernel-snapshot
                     :state (kernel-state kernel)
                     :plugins (mapcar (lambda (plugin)
                                        (make-plugin-info plugin kernel))
                                      (%kernel-plugins kernel))
                     :start-order (mapcar #'plugin-id (%kernel-start-order kernel))
                     :context-metadata
                     (let ((metadata (context-metadata (kernel-context kernel))))
                       (let ((scope (getf metadata :active-scope)))
                         (setf (getf metadata :active-scope)
                               (and scope (scope-id scope))))
                       metadata)
                     :plugin-states (%kernel-plugin-states kernel)
                     :service-graph (%kernel-service-graph kernel)
                     :scoped-contributions (%kernel-scoped-contributions kernel)
                     :active-fibers active-fibers
                     :active-effects (effect-pipeline-active-effects
                                      (kernel-effect-pipeline kernel))
                     :pending-events pending-events
                     :cleanup-failures (kernel-cleanup-failures kernel)
                     :supervisor-failures (mapcar #'copy-list supervisor-failures)
                     :observer-errors (kernel-observer-errors kernel)
                     :supervisor (list :id (fiber-supervisor-id supervisor)
                                       :active-fiber-count (length active-fibers)
                                       :failure-count (length supervisor-failures))))))

(defun describe-plugin (plugin &optional (stream *standard-output*))
  "Write a human-readable description of PLUGIN to STREAM and return PLUGIN."
  (check-type plugin plugin)
  (format stream
          "Plugin ~S~%  name: ~A~%  version: ~A~%  class: ~S~%  state: ~S~%  dependencies: ~{~S~^, ~}~%  optional dependencies: ~{~S~^, ~}~%  dependency requirements: ~S~%  required services: ~S~%  optional services: ~S~%  config: ~S~%"
          (plugin-id plugin)
          (plugin-name plugin)
          (plugin-version plugin)
          (class-name (class-of plugin))
          (plugin-state plugin)
          (plugin-required-dependencies plugin)
          (plugin-optional-dependencies plugin)
          (plugin-dependency-requirements plugin)
          (plugin-required-services plugin)
          (plugin-optional-services plugin)
          (plugin-config plugin))
  plugin)

(defun describe-kernel (kernel &optional (stream *standard-output*))
  "Write a human-readable description of KERNEL to STREAM and return KERNEL."
  (check-type kernel kernel)
  (let ((snapshot (make-kernel-snapshot kernel)))
    (format stream
            "Kernel~%  state: ~S~%  context keys: ~{~S~^, ~}~%  start order: ~{~S~^, ~}~%  active fibers: ~D~%  active effects: ~D~%  pending events: ~D~%  cleanup failures: ~D~%  supervisor failures: ~D~%  observer errors: ~D~%  plugins:~%"
            (kernel-snapshot-state snapshot)
            (kernel-snapshot-context-metadata snapshot)
            (kernel-snapshot-start-order snapshot)
            (length (kernel-snapshot-active-fibers snapshot))
            (length (kernel-snapshot-active-effects snapshot))
            (length (kernel-snapshot-pending-events snapshot))
            (length (kernel-snapshot-cleanup-failures snapshot))
            (length (kernel-snapshot-supervisor-failures snapshot))
            (length (kernel-snapshot-observer-errors snapshot)))
    (dolist (info (kernel-snapshot-plugins snapshot))
      (format stream
              "    ~S [~A] version=~A status=~S dependencies=~{~S~^, ~} optional=~{~S~^, ~}~%"
              (plugin-info-id info)
              (plugin-info-name info)
              (plugin-info-version info)
              (plugin-info-status info)
              (plugin-info-dependencies info)
              (plugin-info-optional-dependencies info))
      (when (plugin-info-waiting-reasons info)
        (format stream "      waiting reasons: ~S~%"
                (plugin-info-waiting-reasons info)))
      (when (plugin-info-degraded-reasons info)
        (format stream "      degraded reasons: ~S~%"
                (plugin-info-degraded-reasons info))))
    (let ((graph (kernel-snapshot-service-graph snapshot))
          (contributions (kernel-snapshot-scoped-contributions snapshot)))
      (format stream "  services (~D):~%" (length (getf graph :services)))
      (dolist (service (getf graph :services))
        (format stream "    ~S available=~S provider=~S reason=~S dependencies=~{~S~^, ~}~%"
                (getf service :id)
                (getf service :available-p)
                (getf service :provider-id)
                (getf service :reason)
                (getf service :dependencies)))
      (when (getf graph :missing-required)
        (format stream "  missing required services: ~S~%"
                (getf graph :missing-required)))
      (format stream "  scoped contribution scopes: ~D~%"
              (length contributions))
      (dolist (scope contributions)
        (when (getf scope :contributions)
          (format stream "    ~A: ~S~%"
                  (getf scope :name)
                  (mapcar (lambda (entry)
                            (list (getf entry :namespace)
                                  (getf entry :id)
                                  (getf entry :owner)))
                          (getf scope :contributions))))))
    kernel))
