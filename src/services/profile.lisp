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
   (effective-plist :initarg :effective-plist :initform nil
                    :reader headless-profile-effective-plist)
   (bootstrap-host :initarg :bootstrap-host :reader headless-profile-bootstrap-host))
  (:documentation "Immutable headless runtime profile assembled from Lisp values or a safe profile file."))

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
          effective-plist)
  "Single host profile composition path for HEADLESS-PROFILE creation.

Validates profile fields, resolves the bootstrap host and core host services
(control plane, session backend, and runtime), registers them on HOST, and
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
  (when (and composition (not (typep composition 'profile-composition)))
    (error 'invalid-headless-profile
           :reason "Headless profile :COMPOSITION must be a PROFILE-COMPOSITION or NIL."))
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
                :effective-profile effective-plist
                :profile-path path
                :composition (and composition
                                  (profile-composition-name composition)))))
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
                            (context-runtime resolved-context))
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
                                   effective-plist)
  "Create a validated HEADLESS-PROFILE.

The profile retains a capability-free BOOTSTRAP-HOST owning its context,
kernel, plugin catalog, and plugin-tree lifecycle. When no bootstrap host is
supplied one is created around the supplied context/kernel (or fresh ones).
Host services are composed through the shared %COMPOSE-HEADLESS-PROFILE path."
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
   :effective-plist effective-plist))

(defun %resolve-profile-directory (value base)
  (handler-case
      (profile-directory-value value base)
    (invalid-management-profile (condition)
      (error 'invalid-headless-profile
             :reason (management-error-reason condition)))))

(defun %profile-boolean (form key default)
  (let ((value (getf form key default)))
    (unless (member value '(t nil))
      (error 'invalid-headless-profile
             :reason (format nil "Profile ~S must be T or NIL." key)))
    value))

(defun %compose-profile-or-error (pathname patches composition)
  (handler-case
      (compose-profile :profile-path pathname
                       :patches patches
                       :composition composition
                       :base-directory (uiop:getcwd))
    (invalid-management-profile (condition)
      (error 'invalid-headless-profile
             :reason (management-error-reason condition)))))

(defun %default-session-directory ()
  (handler-case
      (let ((directory (user-state-directory "ailisp-harness")))
        (and directory (merge-pathnames "sessions/" directory)))
    (error () nil)))

(defun %profile-key-present-p (plist key)
  (loop for tail on plist by #'cddr
        thereis (eq (car tail) key)))

(defun %profile-runtime-config-plist (form)
  (let ((result '()))
    (loop for (key value) on form by #'cddr
          when (member key +runtime-profile-keys+ :test #'eq)
            do (setf result (append result (list key value))))
    result))

(defun %profile-provider-defaults (plugin-tree provider-id model)
  (dolist (row (bootstrap-plugin-tree-active-rows plugin-tree))
    (let ((config (getf row :config)))
      (when (and (listp config)
                 (getf config :provider-id)
                 (getf config :model))
        (setf provider-id (or provider-id (getf config :provider-id))
              model (or model (getf config :model)))
        (return-from %profile-provider-defaults
          (values provider-id model)))))
  (values provider-id model))

(defparameter +profile-required-core-services+
  '(:prompt-registry :content-store :attachment-store :security-manager
    :execution-service :execution :tool-registry :tool-executor
    :model-gateway :agent-manager :context-budgets :context-compaction
    :context-spill)
  "Core services required for a profile-composed runtime.")

(defun %validate-profile-core-services (kernel)
  (let ((services (kernel-service-registry kernel)))
    (dolist (id +profile-required-core-services+)
      (unless (ailh-kernel:service-registry-find services id)
        (error 'invalid-headless-profile
               :reason
               (format nil
                       "Required core service ~S is not registered; declare its plugin tree row."
                       id))))))

(defun load-headless-profile (pathname &key (session-directory nil session-directory-p)
                                         patches composition runtime-config-overrides)
  "Load, compose, and validate a safe headless profile from PATHNAME.

PATHNAME may be NIL when composing shipped defaults/composition with PATCHES.
The profile supports shipped compositions, :EXTENDS chains, and :PATCHES plus
explicit PATCHES; reading disables evaluation and rejects unknown/duplicate
keys. Required capabilities are selected through :PLUGIN-BUNDLES and :PLUGINS
plugin rows. The session backend uses SESSION-DIRECTORY or the profile's
:SESSION-DIRECTORY when supplied (explicit NIL selects memory), otherwise the
user state sessions directory, and falls back to memory when no user state
directory is available."
  (let* ((composition-object
           (if (typep composition 'profile-composition)
               composition
               (%compose-profile-or-error pathname patches composition)))
         (form (profile-composition-effective composition-object))
         (base (profile-composition-base-directory composition-object))
         (id (or (getf form :id) "default"))
         (plugin-tree (profile-composition-plugin-tree composition-object))
         (explicit-plugin-tree-p
           (profile-composition-plugin-tree-explicit-p composition-object))
         (boot-host
           (make-bootstrap-host
            :config composition-object
            :effective-profile form
            :profile-path (profile-composition-path composition-object)
            :composition (profile-composition-name composition-object)
            :profile-plugin-tree plugin-tree))
         (context (bootstrap-host-context boot-host))
         (kernel (bootstrap-host-kernel boot-host))
         (form-session-directory-p
           (%profile-key-present-p form :session-directory))
         (session-dir
           (cond
             (session-directory-p session-directory)
             (form-session-directory-p (getf form :session-directory))
             (t (%default-session-directory))))
         (session-backend
           (compose-host-session-backend
            (and session-dir
                 (if (or session-directory-p form-session-directory-p)
                     (%resolve-profile-directory session-dir base)
                     session-dir))))
         (provider-id (getf form :provider-id))
         (model (getf form :model))
         (system-prompt (getf form :system-prompt))
         (max-turns (getf form :max-turns 24))
         (auth-token (getf form :auth-token))
         (start-plugins (%profile-boolean form :start-plugins nil))
         (runtime-config-object nil))
    (when explicit-plugin-tree-p
      (bootstrap-discover-plugins
       boot-host
       :directories (default-plugin-directories)))
    (handler-case
        (progn
          (multiple-value-setq (provider-id model)
            (%profile-provider-defaults plugin-tree provider-id model))
          (setf runtime-config-object
                (runtime-config-from-profile-plist
                 (%profile-runtime-config-plist form)
                 :base-directory base :id id
                 :source (or (and (profile-composition-path composition-object)
                                  (namestring
                                   (profile-composition-path composition-object)))
                             "effective profile")))
          (when runtime-config-overrides
            (handler-case
                (setf runtime-config-object
                      (apply #'runtime-config-with-permission-overrides
                             runtime-config-object
                             runtime-config-overrides))
              (invalid-runtime-config (condition)
                (error 'invalid-headless-profile
                       :reason (ailh-runtime:runtime-error-reason condition)))))
          (let ((activation-tree
                  (compose-runtime-profile-plugin-tree
                   plugin-tree runtime-config-object
                   :context context
                   :provider-id provider-id
                   :model model
                   :catalog (bootstrap-host-catalog boot-host)
                   :core-catalog (bootstrap-host-core-catalog boot-host))))
            (bootstrap-adopt-plugin-tree boot-host activation-tree)
            (if (or (not explicit-plugin-tree-p) start-plugins)
                (bootstrap-activate-plugin-tree
                 boot-host :plugin-tree activation-tree :start t)
                (bootstrap-activate-plugin-tree
                 boot-host :plugin-tree activation-tree :start nil)))
          (when (or (not explicit-plugin-tree-p) start-plugins)
            (%validate-profile-core-services kernel))
          (make-headless-profile :id id
                                 :context context
                                 :kernel kernel
                                 :bootstrap-host boot-host
                                 :session-backend session-backend
                                 :runtime-config runtime-config-object
                                 :auth-token auth-token
                                 :provider-id provider-id
                                 :model model
                                 :system-prompt system-prompt
                                 :max-turns max-turns
                                 :path (profile-composition-path composition-object)
                                 :composition composition-object
                                 :effective-plist form))
      (invalid-headless-profile (condition)
        (when boot-host (ailh-kernel:with-cleanup-errors-ignored
                          (bootstrap-shutdown boot-host)))
        (error condition))
      (error (condition)
        (when boot-host (ailh-kernel:with-cleanup-errors-ignored
                          (bootstrap-shutdown boot-host)))
        (error 'invalid-headless-profile
               :reason (format nil "Could not initialize headless profile: ~A" condition))))))
