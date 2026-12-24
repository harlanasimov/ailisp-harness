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
   (plugin-directories :initarg :plugin-directories :initform '()
                       :reader headless-profile-plugin-directories)
   (effective-plist :initarg :effective-plist :initform nil
                    :reader headless-profile-effective-plist)
   (bootstrap-host :initarg :bootstrap-host :reader headless-profile-bootstrap-host))
  (:documentation "Immutable headless runtime profile assembled from Lisp values or a safe profile file."))

(defun make-headless-profile (&key (id "default")
                                   context
                                   kernel
                                   bootstrap-host
                                   (plane nil plane-supplied-p)
                                   (session-backend nil session-backend-supplied-p)
                                   runtime
                                   runtime-config
                                   auth-token
                                   provider-id
                                   model
                                   system-prompt
                                   (max-turns 24)
                                   path
                                   composition
                                   (plugin-directories '())
                                   effective-plist)
  "Create a validated HEADLESS-PROFILE.

The profile retains a capability-free BOOTSTRAP-HOST owning its context,
kernel, plugin catalog, and plugin-tree lifecycle. When no bootstrap host is
supplied one is created around the supplied context/kernel (or fresh ones)."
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
  (unless (listp plugin-directories)
    (error 'invalid-headless-profile
           :reason "Headless profile plugin directories must be a list."))
  (when (and runtime runtime-config)
    (error 'invalid-headless-profile
           :reason "Specify either :RUNTIME or :RUNTIME-CONFIG, not both."))
  (let* ((host
           (or bootstrap-host
               (make-bootstrap-host
                :context context
                :kernel kernel
                :effective-profile effective-plist
                :profile-path path
                :composition (and composition
                                  (profile-composition-name composition))
                :plugin-directories plugin-directories)))
         (resolved-context (bootstrap-host-context host))
         (resolved-kernel (bootstrap-host-kernel host))
         (resolved-plugin-directories
           (or plugin-directories
               (bootstrap-host-plugin-directories host))))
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
           (effective-runtime
             (or runtime
                 (and (null runtime-config) (context-runtime resolved-context))
                 (compose-host-runtime resolved-context
                                       :config runtime-config
                                       :id id
                                       :scope (and resolved-kernel
                                                   (kernel-root-scope
                                                    resolved-kernel))))))
      (check-type resolved-plane control-plane)
      (check-type resolved-session-backend session-backend)
      (check-type effective-runtime runtime)
      (when (and resolved-kernel (null (control-kernel-ids resolved-plane)))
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
                     :plugin-directories (copy-list resolved-plugin-directories)
                     :effective-plist
                     (and effective-plist (copy-tree effective-plist))))))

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

(defun load-headless-profile (pathname &key (session-directory nil session-directory-p)
                                         patches composition)
  "Load, compose, and validate a safe headless profile from PATHNAME.

PATHNAME may be NIL when composing shipped defaults/composition with PATCHES.
The profile supports shipped compositions, :EXTENDS chains, and :PATCHES plus
explicit PATCHES; reading disables evaluation and rejects unknown/duplicate
keys. Plugin directories from :PLUGIN-DIRECTORY/:PLUGIN-DIRECTORIES are
discovered and loaded (started when :START-PLUGINS is true). The session backend
uses SESSION-DIRECTORY or the profile's :SESSION-DIRECTORY when supplied
(explicit NIL selects memory), otherwise the user state sessions directory, and
falls back to memory when no user state directory is available."
  (let* ((composition-object
           (%compose-profile-or-error pathname patches composition))
         (form (profile-composition-effective composition-object))
         (base (profile-composition-base-directory composition-object))
         (id (or (getf form :id) "default"))
         (plugin-directories (profile-plugin-directories composition-object))
         (plugin-tree (profile-composition-plugin-tree composition-object))
         (explicit-plugin-tree-p
           (profile-composition-plugin-tree-explicit-p composition-object))
         (boot-host
           (make-bootstrap-host
            :config composition-object
            :effective-profile form
            :profile-path (profile-composition-path composition-object)
            :composition (profile-composition-name composition-object)
            :profile-plugin-tree plugin-tree
            :plugin-directories plugin-directories))
         (context (bootstrap-host-context boot-host))
         (kernel (bootstrap-host-kernel boot-host))
         (plane (compose-host-control-plane))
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
         (providers (getf form :providers))
         (model-routes (getf form :model-routes))
         (provider-id (getf form :provider-id))
         (model (getf form :model))
         (system-prompt (getf form :system-prompt))
         (max-turns (getf form :max-turns 24))
         (auth-token (getf form :auth-token))
         (start-plugins (%profile-boolean form :start-plugins nil))
         (first-provider (and (listp providers) (first providers)))
         (runtime-config-object nil)
         (runtime nil))
    (unless (or (null providers) (listp providers))
      (error 'invalid-headless-profile
             :reason "Profile :PROVIDERS must be a list of provider config plists."))
    (handler-case
        (progn
          (dolist (config providers)
            (install-provider-from-config context config))
          (install-model-routes-from-config context model-routes)
          (when first-provider
            (setf provider-id (or provider-id (getf first-provider :id))))
          (when (null model)
            (let* ((route-provider
                     (and provider-id
                          (handler-case
                              (let ((registry (context-provider-registry context)))
                                (provider-registry-find registry provider-id))
                            (provider-registry-missing () nil)))))
              (when (typep route-provider 'routing-provider)
                (setf model (routing-provider-default-model route-provider)))))
          (when (null model)
            (setf model (and first-provider (getf first-provider :model))))
          (setf runtime-config-object
                (runtime-config-from-profile-plist
                 form :base-directory base :id id
                 :source (or (and (profile-composition-path composition-object)
                                  (namestring
                                   (profile-composition-path composition-object)))
                             "effective profile")))
          (install-host-runtime-capability-bridge context)
          (let ((activation-tree
                  (compose-runtime-profile-plugin-tree
                   plugin-tree runtime-config-object
                   :context context
                   :provider-id provider-id
                   :model model
                   :explicit-p explicit-plugin-tree-p)))
            (bootstrap-adopt-plugin-tree boot-host activation-tree)
            (if explicit-plugin-tree-p
                (progn
                  (bootstrap-activate-plugin-tree
                   boot-host :plugin-tree activation-tree :start nil)
                  (when start-plugins
                    (bootstrap-start boot-host)))
                (progn
                  (when (and plugin-directories start-plugins)
                    (bootstrap-load-plugins boot-host
                                            :directories plugin-directories))
                  (bootstrap-activate-plugin-tree
                   boot-host :plugin-tree activation-tree :start t)
                  (when (and plugin-directories (not start-plugins))
                    (bootstrap-load-plugins boot-host
                                            :directories plugin-directories)))))
          (setf runtime
                (compose-host-runtime
                 context
                 :config runtime-config-object
                 :scope (and kernel (kernel-root-scope kernel))
                 :service-registry (kernel-service-registry kernel)
                 :mcp-sampling-provider provider-id
                 :mcp-sampling-model model))
          (compose-host-profile-services boot-host
                                         :runtime runtime
                                         :session-backend session-backend
                                         :control-plane plane)
          (make-headless-profile :id id
                                 :context context
                                 :kernel kernel
                                 :bootstrap-host boot-host
                                 :plane plane
                                 :session-backend session-backend
                                 :runtime runtime
                                 :auth-token auth-token
                                 :provider-id provider-id
                                 :model model
                                 :system-prompt system-prompt
                                 :max-turns max-turns
                                 :path (profile-composition-path composition-object)
                                 :composition composition-object
                                 :plugin-directories plugin-directories
                                 :effective-plist form))
      (invalid-headless-profile (condition)
        (when runtime (ailh-kernel:with-cleanup-errors-ignored
                        (runtime-close runtime)))
        (when boot-host (ailh-kernel:with-cleanup-errors-ignored
                          (bootstrap-shutdown boot-host)))
        (error condition))
      (error (condition)
        (when runtime (ailh-kernel:with-cleanup-errors-ignored
                        (runtime-close runtime)))
        (when boot-host (ailh-kernel:with-cleanup-errors-ignored
                          (bootstrap-shutdown boot-host)))
        (error 'invalid-headless-profile
               :reason (format nil "Could not initialize headless profile: ~A" condition))))))
