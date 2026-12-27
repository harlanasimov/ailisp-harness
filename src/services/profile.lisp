(in-package #:ailh-services)

(defparameter +cli-version+ +ailisp-harness-version+)

(defun service-read-profile-file (pathname)
  "Read a safe S-expression profile or params file through the service facade."
  (read-safe-profile-file pathname))

(defclass headless-profile ()
  ((id :initarg :id :reader headless-profile-id)
   (context :initarg :context :reader headless-profile-context)
   (kernel :initarg :kernel :initform nil :reader headless-profile-kernel)
   (plane :initarg :plane :reader headless-profile-plane)
   (session-backend :initarg :session-backend :reader headless-profile-session-backend)
   (runtime :initarg :runtime :reader headless-profile-runtime)
   (auth-token :initarg :auth-token :initform nil :reader headless-profile-auth-token)
   (provider-id :initarg :provider-id :initform nil :reader headless-profile-provider-id)
   (model :initarg :model :initform nil :reader headless-profile-model)
   (system-prompt :initarg :system-prompt :initform nil :reader headless-profile-system-prompt)
   (max-turns :initarg :max-turns :initform 24 :reader headless-profile-max-turns)
   (path :initarg :path :initform nil :reader headless-profile-path)
   (composition :initarg :composition :initform nil
                :reader headless-profile-composition)
   (composition-manager :initarg :composition-manager :initform nil
                        :reader headless-profile-composition-manager)
   (lock-manifest :initarg :lock-manifest :initform nil
                  :reader headless-profile-lock-manifest)
   (effective-plist :initarg :effective-plist :initform nil
                    :reader headless-profile-effective-plist)
   (bootstrap-host :initarg :bootstrap-host :reader headless-profile-bootstrap-host))
  (:documentation "Immutable headless profile assembled from an RFC-0005 composition on a bootstrap host."))

(defun headless-profile-composition-plan (profile)
  "Return PROFILE's active composition plan."
  (check-type profile headless-profile)
  (let ((composition (headless-profile-composition profile)))
    (and (composition-p composition) (composition-plan composition))))

(defun %compose-headless-profile
    (&key (id "default")
          context
          kernel
          bootstrap-host
          (plane nil)
          (plane-supplied-p nil)
          (session-backend nil)
          (session-backend-supplied-p nil)
          runtime
          runtime-config
          service-registry
          auth-token
          provider-id
          model
          system-prompt
          (max-turns 24)
          path
          composition
          composition-manager
          lock-manifest
          effective-plist)
  "Single host profile composition path for HEADLESS-PROFILE creation.

Resolves the bootstrap host and core host services (control plane, session
backend, and runtime), registers them through the kernel service registry, and
constructs the immutable profile. Both MAKE-HEADLESS-PROFILE and
LOAD-HEADLESS-PROFILE use this helper so host/service assembly has one path."
  (unless (and (stringp id) (plusp (length id)))
    (error 'invalid-headless-profile
           :reason "Headless profile id must be a non-empty string."))
  (when bootstrap-host (check-type bootstrap-host bootstrap-host))
  (when context (check-type context context))
  (when kernel (check-type kernel kernel))
  (when (and auth-token (not (stringp auth-token)))
    (error 'invalid-headless-profile
           :reason "Headless profile auth token must be NIL or a string."))
  (when (and provider-id (not (symbolp provider-id)))
    (error 'invalid-headless-profile
           :reason "Headless profile provider id must be NIL or a symbol."))
  (when (and model (not (and (stringp model) (plusp (length model)))))
    (error 'invalid-headless-profile
           :reason "Headless profile model must be NIL or a non-empty string."))
  (when (and system-prompt (not (stringp system-prompt)))
    (error 'invalid-headless-profile
           :reason "Headless profile system prompt must be NIL or a string."))
  (unless (and (integerp max-turns) (plusp max-turns))
    (error 'invalid-headless-profile
           :reason "Headless profile max-turns must be a positive integer."))
  (when (and composition (not (composition-p composition)))
    (error 'invalid-headless-profile
           :reason "Headless profile :COMPOSITION must be an RFC-0005 COMPOSITION or NIL."))
  (when (and runtime runtime-config)
    (error 'invalid-headless-profile
           :reason "Specify either :RUNTIME or :RUNTIME-CONFIG, not both."))
  (when (and service-registry
             (not (typep service-registry 'ailh-kernel:service-registry)))
    (error 'invalid-headless-profile
           :reason "Headless profile :SERVICE-REGISTRY must be a KERNEL SERVICE-REGISTRY or NIL."))
  (let* ((host-created-p (null bootstrap-host))
         (host
           (or bootstrap-host
               (make-bootstrap-host
                :context context
                :kernel kernel
                :composition-manager composition-manager
                :active-composition (and (composition-p composition)
                                         (eq (composition-state composition) :activated)
                                         composition)
                :composition-plan (and (composition-p composition)
                                       (composition-plan composition))
                :composition-lock-manifest lock-manifest)))
         (resolved-context (bootstrap-host-context host))
         (resolved-kernel (bootstrap-host-kernel host))
         (runtime-created-p nil)
         (effective-runtime nil))
    (handler-case
        (progn
          (when (and context (not (eq context resolved-context)))
            (error 'invalid-headless-profile
                   :reason "Headless profile context must match its bootstrap host context."))
          (when (and kernel (not (eq kernel resolved-kernel)))
            (error 'invalid-headless-profile
                   :reason "Headless profile kernel must match its bootstrap host kernel."))
          (let* ((resolved-plane
                   (if plane-supplied-p plane (compose-host-control-plane)))
                 (resolved-session-backend
                   (if session-backend-supplied-p
                       session-backend
                       (compose-host-session-backend nil)))
                 (computed-runtime
                   (or runtime
                       (and (null runtime-config)
                            (%bootstrap-host-runtime host))
                       (progn
                         (setf runtime-created-p t)
                         (compose-host-runtime
                          resolved-context
                          :config runtime-config
                          :id id
                          :scope (and resolved-kernel
                                      (kernel-root-scope resolved-kernel))
                          :service-registry
                          (or service-registry
                              (and resolved-kernel
                                   (ailh-kernel:kernel-service-registry
                                    resolved-kernel))))))))
            (setf effective-runtime computed-runtime)
            (check-type resolved-plane control-plane)
            (check-type resolved-session-backend
                        (satisfies application-session-backend-p))
            (check-type effective-runtime runtime)
            (when (and resolved-kernel
                       (null (control-kernel-ids resolved-plane)))
              (control-kernel-register resolved-plane :main resolved-kernel))
            (compose-host-profile-services host
                                           :runtime effective-runtime
                                           :session-backend resolved-session-backend
                                           :control-plane resolved-plane)
            (make-instance 'headless-profile
                           :id id
                           :context resolved-context
                           :kernel resolved-kernel
                           :bootstrap-host host
                           :plane resolved-plane
                           :session-backend resolved-session-backend
                           :runtime effective-runtime
                           :auth-token auth-token
                           :provider-id provider-id
                           :model model
                           :system-prompt system-prompt
                           :max-turns max-turns
                           :path path
                           :composition composition
                           :composition-manager composition-manager
                           :lock-manifest lock-manifest
                           :effective-plist
                           (and effective-plist (copy-tree effective-plist)))))
      (error (condition)
        (when (and runtime-created-p effective-runtime)
          (ailh-kernel:with-cleanup-errors-ignored
            (runtime-close effective-runtime)))
        (when host-created-p
          (ailh-kernel:with-cleanup-errors-ignored
            (bootstrap-shutdown host)))
        (error condition)))))

(defun make-headless-profile (&key (id "default")
                                   context
                                   kernel
                                   bootstrap-host
                                   (plane nil plane-supplied-p)
                                   (session-backend nil session-backend-supplied-p)
                                   runtime
                                   runtime-config
                                   service-registry
                                   auth-token
                                   provider-id
                                   model
                                   system-prompt
                                   (max-turns 24)
                                   path
                                   composition
                                   composition-manager
                                   lock-manifest
                                   effective-plist)
  "Create a validated HEADLESS-PROFILE.

The profile retains a capability-free BOOTSTRAP-HOST owning its context,
kernel, catalog, and active RFC-0005 composition. Host services are composed
through the shared %COMPOSE-HEADLESS-PROFILE path."
  (%compose-headless-profile
   :id id
   :context context
   :kernel kernel
   :bootstrap-host bootstrap-host
   :plane plane
   :plane-supplied-p plane-supplied-p
   :session-backend session-backend
   :session-backend-supplied-p session-backend-supplied-p
   :runtime runtime
   :runtime-config runtime-config
   :service-registry service-registry
   :auth-token auth-token
   :provider-id provider-id
   :model model
   :system-prompt system-prompt
   :max-turns max-turns
   :path path
   :composition composition
   :composition-manager composition-manager
   :lock-manifest lock-manifest
   :effective-plist effective-plist))

(defun %resolve-profile-directory (value base)
  (handler-case
      (profile-directory-value value base)
    (invalid-management-profile (condition)
      (error 'invalid-headless-profile
             :reason (management-error-reason condition)))))

(defun %default-session-directory ()
  (handler-case
      (let ((directory (user-state-directory "ailisp-harness")))
        (and directory (merge-pathnames "sessions/" directory)))
    (error () nil)))

(defun %profile-boolean (plist key default)
  (let ((value (if (config-plist-key-p plist key)
                   (getf plist key)
                   default)))
    (unless (member value '(t nil))
      (error 'invalid-headless-profile
             :reason (format nil "Profile ~S must be T or NIL." key)))
    value))

(defun %profile-key-present-p (plist key)
  (config-plist-key-p plist key))

(defparameter +profile-required-core-services+
  '(:prompt-registry :content-store :attachment-store :security-manager
    :execution-service :execution :tool-registry :tool-executor
    :model-gateway :agent-manager :context-budgets :context-compaction
    :context-spill)
  "Core services required for a profile-composed runtime.")

(defun %validate-profile-core-services (kernel)
  (let ((services (kernel-service-registry kernel)))
    (dolist (id +profile-required-core-services+)
      (unless (service-registry-find services id)
        (error 'invalid-headless-profile
               :reason
               (format nil
                       "Required core service ~S is not registered; declare its plugin tree row."
                       id))))))

(defun %composition-row-config-rows (composition)
  (let ((table (make-hash-table :test #'eq))
        (rows '()))
    (dolist (row (bootstrap-plugin-tree-active-rows
                  (composition-plugin-tree composition)))
      (let ((plugin-id (or (getf row :plugin) (getf row :id)))
            (row-id (or (getf row :id) (getf row :plugin))))
        (when plugin-id
          (setf (gethash plugin-id table) t)
          (push (list :id row-id :plugin plugin-id :config (copy-tree (getf row :config)))
                rows))))
    (nreverse rows)))

(defparameter +profile-drop-value+ (gensym "DROP-VALUE-"))

(defun %profile-safe-config-value (value &optional (depth 0))
  (cond
    ((or (null value) (eq value t) (keywordp value)
         (numberp value) (stringp value) (pathnamep value))
     (if (pathnamep value) (copy-tree value) value))
    ((> depth 16) +profile-drop-value+)
    ((consp value)
     (let ((items (mapcar (lambda (item)
                            (%profile-safe-config-value item (1+ depth)))
                          value)))
       (if (member +profile-drop-value+ items :test #'eq)
           +profile-drop-value+
           (copy-tree items))))
    (t +profile-drop-value+)))

(defun %profile-safe-row-config (config)
  (when (and (listp config) (evenp (length config)))
    (let ((result '())
          (valid-p t))
      (loop for (key value) on config by #'cddr
            do (unless (keywordp key)
                 (setf valid-p nil)
                 (return))
               (let ((safe (%profile-safe-config-value value)))
                 (unless (eq safe +profile-drop-value+)
                   (setf result (append result (list key safe))))))
      (when valid-p result))))

(defun %composition-provider-defaults (composition provider-id model)
  (dolist (row (bootstrap-plugin-tree-active-rows
                (composition-plugin-tree composition)))
    (let ((config (getf row :config)))
      (when (and (listp config)
                 (getf config :provider-id)
                 (getf config :model))
        (return-from %composition-provider-defaults
          (values (or provider-id (getf config :provider-id))
                  (or model (getf config :model)))))))
  (values provider-id model))

(defun %profile-base-directory (path)
  (cond
    ((null path) (uiop:getcwd))
    ((and (stringp path) (plusp (length path)))
     (handler-case
         (let ((true (truename (merge-pathnames path (uiop:getcwd)))))
           (if (uiop:directory-pathname-p true)
               true
               (uiop:pathname-directory-pathname true)))
       (error () (uiop:getcwd))))
    ((pathnamep path)
     (uiop:pathname-directory-pathname path))
    (t (uiop:getcwd))))

(defun %profile-explicit-plugin-selection-p (profile)
  (or (not (null (profile-plugins profile)))
      ;; A profile file that selected/disabled bundles is explicit.
      (let ((source (profile-source profile)))
        (and (stringp source)
             (probe-file source)
             (let ((raw (read-safe-profile-file (pathname source))))
               (or (config-plist-key-p raw :plugin-bundles)
                   (config-plist-key-p raw :bundles)
                   (config-plist-key-p raw :disabled-plugin-bundles)))))))

(defun %headless-profile-base-configuration (profile)
  (copy-tree (profile-configuration profile)))

(defun load-headless-profile (pathname &key (session-directory nil session-directory-p)
                                         patches composition runtime-config-overrides
                                         profile-object)
  "Load, compose, and validate a safe headless profile through RFC-0005 composition.

PATHNAME may be NIL when composing shipped defaults/composition with PATCHES.
The profile is loaded into an RFC-0005 PROFILE, resolved by the Composition
Manager into a deterministic COMPOSITION/PLAN/LOCK MANIFEST, activated on the
bootstrap host, and the runtime/session/control host services are attached
through the shared host service contract."
  (let* ((base-directory (uiop:getcwd))
         (core-catalog (default-core-plugin-catalog))
         (source-profile
           (or profile-object
               (cond
                 ((and composition (typep composition 'composition))
                  (composition-profile composition))
                 ((and composition (profile-p composition))
                  composition)
                 ((null pathname)
                  (handler-case
                      (load-profile
                       (list :id "default")
                       :base-directory base-directory
                       :composition (if (typep composition 'composition)
                                        nil composition)
                       :patches patches
                       :core-catalog core-catalog)
                    (invalid-headless-profile (condition) (error condition))
                    (error (condition)
                      (error 'invalid-headless-profile
                             :reason (format nil "Invalid profile: ~A" condition)))))
                 (t
                  (handler-case
                      (load-profile pathname
                                    :base-directory base-directory
                                    :composition composition
                                    :patches patches
                                    :core-catalog core-catalog)
                    (invalid-headless-profile (condition) (error condition))
                    (error (condition)
                      (error 'invalid-headless-profile
                             :reason (format nil "Invalid profile: ~A" condition))))))))
         (resolved-profile-path
           (or (and pathname (probe-file (merge-pathnames pathname base-directory)))
               (and (profile-source source-profile)
                    (probe-file (pathname (profile-source source-profile))))))
         (base (or (and resolved-profile-path
                        (uiop:pathname-directory-pathname
                         (truename resolved-profile-path)))
                   (%profile-base-directory pathname)))
         (manager (make-headless-composition-manager :core-catalog core-catalog))
         (catalog (composition-manager-catalog manager))
         (preliminary
           (if (and composition (typep composition 'composition))
               composition
               (handler-case
                   (resolve-composition manager source-profile
                                        :schema-domain :profile)
                 (invalid-headless-profile (condition) (error condition))
                 (error (condition)
                   (error 'invalid-headless-profile
                          :reason (format nil "Invalid profile composition: ~A" condition))))))
         (preliminary-config (composition-configuration preliminary))
         (form preliminary-config)
         (id (cond
               ((and (getf form :id) (stringp (getf form :id))
                     (plusp (length (getf form :id))))
                (getf form :id))
               ((profile-id source-profile)
                (%composition-id-text (profile-id source-profile)))
               (t "default")))
         (provider-id (getf form :provider-id))
         (model (getf form :model))
         (system-prompt (getf form :system-prompt))
         (max-turns (getf form :max-turns 24))
         (auth-token (getf form :auth-token))
         (runtime-config-object nil)
         (final-composition preliminary)
         (boot-host nil))
    (when (not (and (stringp id) (plusp (length id))))
      (setf id (princ-to-string (or (profile-id source-profile) "default"))))
    (multiple-value-setq (provider-id model)
      (%composition-provider-defaults preliminary provider-id model))
    (handler-case
        (progn
          (setf runtime-config-object
                (runtime-config-from-composition
                 form
                 :base-directory base
                 :id id
                 :source (or (and resolved-profile-path
                                  (namestring resolved-profile-path))
                             "effective profile")))
          (when runtime-config-overrides
            (handler-case
                (setf runtime-config-object
                      (apply #'runtime-config-with-permission-overrides
                             runtime-config-object
                             runtime-config-overrides))
              (invalid-runtime-config (condition)
                (error 'invalid-headless-profile
                       :reason (runtime-error-reason condition)))))
          ;; Project runtime-derived plugin config defaults into the lowest
          ;; composition layer so explicit profile/bundle rows keep precedence.
          (let* ((context (ailh-kernel:make-context))
                 (runtime-defaults
                   (compose-runtime-profile-plugin-tree
                    (composition-plugin-tree preliminary)
                    runtime-config-object
                    :context context
                    :provider-id provider-id
                    :model model
                    :catalog catalog
                    :override-runtime-keys-p (not (null runtime-config-overrides))
                    :core-catalog core-catalog))
                 (original-rows (bootstrap-plugin-tree-active-rows
                                 (composition-plugin-tree preliminary)))
                 (overrides
                   (loop for row in (bootstrap-plugin-tree-active-rows runtime-defaults)
                         for row-id = (or (getf row :id) (getf row :plugin))
                         for plugin-id = (or (getf row :plugin) (getf row :id))
                         for original = (find row-id original-rows
                                              :key (lambda (item)
                                                     (or (getf item :id)
                                                         (getf item :plugin)))
                                              :test #'eq)
                         when (and plugin-id
                                   original
                                   (or (not (eq plugin-id
                                                (or (getf original :plugin)
                                                    (getf original :id))))
                                       (not (equal (getf row :config)
                                                   (getf original :config)))))
                           collect (let ((safe-config
                                           (%profile-safe-row-config
                                            (getf row :config))))
                                     (list :id row-id
                                           :plugin plugin-id
                                           :replace t
                                           :config (or safe-config '()))))))
            (setf final-composition
                  (if (null overrides)
                      preliminary
                      (let* ((base-entries
                               (profile-plugin-references source-profile))
                             (merged-entries
                               (copy-list base-entries)))
                        (dolist (override overrides)
                          (let ((existing
                                  (find (getf override :id) merged-entries
                                        :key (lambda (entry) (getf entry :id))
                                        :test #'eq)))
                            (if existing
                                (setf merged-entries
                                      (mapcar (lambda (entry)
                                                (if (eq entry existing)
                                                    (copy-tree override)
                                                    entry))
                                              merged-entries))
                                (setf merged-entries
                                      (append merged-entries
                                              (list (copy-tree override)))))))
                        (let* ((source-configuration
                                 (profile-configuration source-profile))
                               (updated-configuration
                                 (if (config-plist-key-p source-configuration
                                                         :start-plugins)
                                     source-configuration
                                     (config-plist-set
                                      source-configuration :start-plugins
                                      (%profile-boolean
                                       form :start-plugins
                                       (if (%profile-explicit-plugin-selection-p
                                            source-profile)
                                           nil t)))))
                               (updated-profile
                                (make-profile
                                 :id (profile-id source-profile)
                                 :name (profile-name source-profile)
                                 :version (profile-version source-profile)
                                 :description (profile-description source-profile)
                                 :source (profile-source source-profile)
                                 :bundles (profile-bundle-references source-profile)
                                 :plugins merged-entries
                                 :configuration updated-configuration
                                 :runtime (profile-runtime source-profile)
                                 :plugin-defaults (profile-plugin-defaults source-profile)
                                 :governance (profile-governance source-profile)
                                 :environment-compatibility
                                 (profile-environment-compatibility source-profile)
                                 :metadata (profile-metadata source-profile)
                                 :extends (profile-extends source-profile))))
                          (resolve-composition manager updated-profile
                                               :schema-domain :profile))))))
          (let* ((final-config (composition-configuration final-composition))
                 (explicit-plugin-tree-p
                   (%profile-explicit-plugin-selection-p source-profile))
                 (start-plugins
                   (%profile-boolean form :start-plugins
                                     (if explicit-plugin-tree-p nil t)))
                 (activation-context (ailh-kernel:make-context))
                 (activation-tree
                   (compose-runtime-profile-plugin-tree
                    (composition-plugin-tree final-composition)
                    runtime-config-object
                    :context activation-context
                    :provider-id provider-id
                    :model model
                    :catalog catalog
                    :core-catalog core-catalog)))
            (setf boot-host
                  (make-bootstrap-host
                   :config final-composition
                   :catalog catalog
                   :core-catalog core-catalog
                   :composition-manager manager))
            (setf (composition-manager-host manager) boot-host)
            (handler-case
                (activate-composition manager final-composition
                                      :host boot-host
                                      :start start-plugins
                                      :plugin-tree activation-tree)
              (error (condition)
                (when boot-host
                  (ailh-kernel:with-cleanup-errors-ignored
                    (bootstrap-shutdown boot-host)))
                (error condition)))
            (when start-plugins
              (%validate-profile-core-services
               (bootstrap-host-kernel boot-host)))
            (let* ((form-session-directory-p
                     (%profile-key-present-p final-config :session-directory))
                   (session-dir
                     (cond
                       (session-directory-p session-directory)
                       (form-session-directory-p
                        (getf final-config :session-directory))
                       (t (%default-session-directory))))
                   (session-backend
                     (compose-host-session-backend
                      (and session-dir
                           (if (or session-directory-p form-session-directory-p)
                               (%resolve-profile-directory session-dir base)
                               session-dir)))))
              (make-headless-profile
               :id id
               :context (bootstrap-host-context boot-host)
               :kernel (bootstrap-host-kernel boot-host)
               :bootstrap-host boot-host
               :session-backend session-backend
               :runtime-config runtime-config-object
               :auth-token auth-token
               :provider-id provider-id
               :model model
               :system-prompt system-prompt
               :max-turns max-turns
               :path resolved-profile-path
               :composition final-composition
               :composition-manager manager
               :lock-manifest (composition-lock-manifest final-composition)
               :effective-plist final-config))))
      (invalid-headless-profile (condition)
        (when boot-host
          (ailh-kernel:with-cleanup-errors-ignored
            (bootstrap-shutdown boot-host)))
        (error condition))
      (error (condition)
        (when boot-host
          (ailh-kernel:with-cleanup-errors-ignored
            (bootstrap-shutdown boot-host)))
        (error 'invalid-headless-profile
               :reason (format nil "Could not initialize headless profile: ~A" condition))))))
