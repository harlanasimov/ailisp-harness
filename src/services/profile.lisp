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
                    :reader headless-profile-effective-plist))
  (:documentation "Immutable headless runtime profile assembled from Lisp values or a safe profile file."))

(defun make-headless-profile (&key (id "default")
                                   (context (make-context))
                                   kernel
                                   (plane (make-control-plane))
                                   (session-backend (make-memory-session-backend))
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
  "Create a validated HEADLESS-PROFILE."
  (unless (and (stringp id) (plusp (length id)))
    (error 'invalid-headless-profile
           :reason "Headless profile id must be a non-empty string."))
  (check-type context context)
  (check-type plane control-plane)
  (check-type session-backend session-backend)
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
  (when (and kernel (null (control-kernel-ids plane)))
    (control-kernel-register plane :main kernel))
  (when (and runtime runtime-config)
    (error 'invalid-headless-profile
           :reason "Specify either :RUNTIME or :RUNTIME-CONFIG, not both."))
  (let* ((effective-runtime
           (or runtime
               (and (null runtime-config) (context-runtime context))
               (make-runtime :context context
                             :config (or runtime-config
                                         (make-runtime-config :id id))))))
    (check-type effective-runtime runtime)
    (make-instance 'headless-profile
                   :id id
                   :context context
                   :kernel kernel
                   :plane plane
                   :session-backend session-backend
                   :runtime effective-runtime
                   :auth-token auth-token
                   :provider-id provider-id
                   :model model
                   :system-prompt system-prompt
                   :max-turns max-turns
                   :path path
                   :composition composition
                   :plugin-directories (copy-list plugin-directories)
                   :effective-plist (and effective-plist (copy-tree effective-plist)))))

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
         (context (make-context))
         (kernel (make-kernel :context context :config composition-object))
         (plane (make-control-plane))
         (form-session-directory-p
           (%profile-key-present-p form :session-directory))
         (session-dir
           (cond
             (session-directory-p session-directory)
             (form-session-directory-p (getf form :session-directory))
             (t (%default-session-directory))))
         (session-backend
           (if session-dir
               (make-file-session-backend
                :directory (if (or session-directory-p form-session-directory-p)
                               (%resolve-profile-directory session-dir base)
                               session-dir))
               (make-memory-session-backend)))
         (providers (getf form :providers))
         (model-routes (getf form :model-routes))
         (provider-id (getf form :provider-id))
         (model (getf form :model))
         (system-prompt (getf form :system-prompt))
         (max-turns (getf form :max-turns 24))
         (auth-token (getf form :auth-token))
         (start-plugins (%profile-boolean form :start-plugins nil))
         (first-provider (and (listp providers) (first providers)))
         (runtime nil)
         (plugin-directories '()))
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
          (setf runtime
                (make-runtime
                 :context context
                 :config (runtime-config-from-profile-plist
                          form :base-directory base :id id
                          :source (or (and (profile-composition-path composition-object)
                                           (namestring
                                            (profile-composition-path composition-object)))
                                      "effective profile"))
                 :mcp-sampling-provider provider-id
                 :mcp-sampling-model model))
          (setf plugin-directories
                (profile-plugin-directories composition-object))
          (when plugin-directories
            (let ((catalog (make-plugin-catalog)))
              (dolist (directory plugin-directories)
                (dolist (descriptor (discover-plugin-descriptors directory))
                  (catalog-register-descriptor catalog descriptor)))
              (dolist (descriptor (catalog-descriptors catalog))
                (catalog-load-plugin catalog (plugin-descriptor-id descriptor)
                                     :kernel kernel))
              (when start-plugins
                (kernel-start kernel))))
          (make-headless-profile :id id
                                 :context context
                                 :kernel kernel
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
        (error condition))
      (error (condition)
        (when runtime (ailh-kernel:with-cleanup-errors-ignored
       (runtime-close runtime)))
        (error 'invalid-headless-profile
               :reason (format nil "Could not initialize headless profile: ~A" condition))))))
