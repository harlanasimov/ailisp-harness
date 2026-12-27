(in-package #:ailh-services)

;;; Service profile resolution and runtime ownership

(defun %symbol-from-option (value)
  (and value (intern (string-upcase value) :keyword)))

(defun resolve-service-session-backend (session-directory)
  "Resolve the session backend for a CLI/service SESSION-DIRECTORY.

Uses SESSION-DIRECTORY when supplied, otherwise the user state sessions
directory, and falls back to the memory backend when no directory is available."
  (let ((directory (or session-directory (%default-session-directory))))
    (compose-host-session-backend
     (and directory
          (if session-directory
              (%resolve-profile-directory session-directory (uiop:getcwd))
              directory)))))

(defun %runtime-overrides-present-p (options)
  (or (getf options :permission-mode)
      (getf options :approval-policy)
      (getf options :add-dir)))

(defun %service-runtime-config-override-args (options)
  (let ((args '()))
    (when (getf options :permission-mode)
      (setf args (append args (list :sandbox-mode (getf options :permission-mode)))))
    (when (getf options :approval-policy)
      (setf args (append args (list :approval-policy (getf options :approval-policy)))))
    (when (getf options :add-dir)
      (setf args (append args
                         (list :add-directories
                               (mapcar (lambda (directory)
                                         (%resolve-profile-directory directory (uiop:getcwd)))
                                       (getf options :add-dir))))))
    args))

(defun %service-runtime-config-for-options (config options)
  (handler-case
      (apply #'runtime-config-with-permission-overrides
             config (%service-runtime-config-override-args options))
    (invalid-runtime-config (condition)
      (error 'invalid-headless-profile
             :reason (format nil "Invalid runtime permission override: ~A" condition)))
    (runtime-error (condition)
      (error 'invalid-headless-profile
             :reason (format nil "Invalid runtime permission override: ~A"
                             (runtime-error-reason condition))))))

(defun %clone-headless-profile (profile &key runtime provider-id model
                                                system-prompt max-turns auth-token)
  (make-headless-profile
   :id (headless-profile-id profile)
   :context (headless-profile-context profile)
   :kernel (headless-profile-kernel profile)
   :bootstrap-host (headless-profile-bootstrap-host profile)
   :plane (headless-profile-plane profile)
   :session-backend (headless-profile-session-backend profile)
   :runtime (or runtime (headless-profile-runtime profile))
   :auth-token (or auth-token (headless-profile-auth-token profile))
   :provider-id (or provider-id (headless-profile-provider-id profile))
   :model (or model (headless-profile-model profile))
   :system-prompt (or system-prompt (headless-profile-system-prompt profile))
   :max-turns (or max-turns (headless-profile-max-turns profile))
   :path (headless-profile-path profile)
   :composition (headless-profile-composition profile)
   :composition-manager (headless-profile-composition-manager profile)
   :lock-manifest (headless-profile-lock-manifest profile)
   :effective-plist (headless-profile-effective-plist profile)))

(defun %profile-discovery-enabled-p (options)
  (or (getf options :discover-profile)
      (let ((value (environment-variable "AILISP_HARNESS_DISCOVER_PROFILE")))
        (and (stringp value)
             (string= (string-trim '(#\Space #\Tab #\Return #\Newline) value)
                      "1")))))

(defun %discover-default-profile ()
  (some (lambda (path) (uiop:file-exists-p path))
        (default-profile-paths)))

(defun %resolve-service-profile-path (options supplied-profile)
  (or (getf options :profile)
      (and (null supplied-profile)
           (%profile-discovery-enabled-p options)
           (%discover-default-profile))))

(defun resolve-service-profile (options &optional supplied-profile)
  "Resolve a HEADLESS-PROFILE from CLI/service OPTIONS.

Returns (values profile owned-runtime). OWNED-RUNTIME is the runtime the caller
is responsible for closing, or NIL when SUPPLIED-PROFILE retains ownership."
  (let* ((profile-path (%resolve-service-profile-path options supplied-profile))
         (patches (getf options :patches))
         (composition-name (getf options :composition))
         (session-dir (getf options :session-dir))
         (provider-id (%symbol-from-option (getf options :provider-id)))
         (model (getf options :model))
         (system-prompt (getf options :system-prompt))
         (max-turns (getf options :max-turns))
         (auth-token (or (getf options :auth-token)
                         (uiop:getenv "AILISP_HARNESS_CONTROL_TOKEN")))
         (override-args (%service-runtime-config-override-args options))
         (runtime-overrides-p (not (null override-args)))
         (base
           (let ((patches patches)
                 (composition composition-name))
             (cond
               (supplied-profile supplied-profile)
               ((or profile-path patches composition)
                (apply #'load-headless-profile profile-path
                       :patches patches
                       :composition composition
                       (when (getf options :session-dir)
                         (list :session-directory session-dir))))
               (t
                (apply #'load-headless-profile nil
                       :composition :headless
                       (when (getf options :session-dir)
                         (list :session-directory session-dir)))))))
         (any-override-p
           (or provider-id model system-prompt max-turns auth-token
               runtime-overrides-p)))
    (cond
      ((not any-override-p)
       (if supplied-profile
           (values supplied-profile nil)
           (values base (headless-profile-runtime base))))
      (runtime-overrides-p
       (let* ((reloaded
                (apply #'load-headless-profile
                       (headless-profile-path base)
                       :profile-object
                       (let ((composition (headless-profile-composition base)))
                         (and (composition-p composition)
                              (composition-profile composition)))
                       :composition (or composition-name :headless)
                       :runtime-config-overrides override-args
                       (when (and (not supplied-profile) session-dir)
                         (list :session-directory session-dir))))
              (new-profile
                (if supplied-profile
                    (make-headless-profile
                     :id (headless-profile-id reloaded)
                     :context (headless-profile-context reloaded)
                     :kernel (headless-profile-kernel reloaded)
                     :bootstrap-host (headless-profile-bootstrap-host reloaded)
                     :plane (headless-profile-plane reloaded)
                     :session-backend (headless-profile-session-backend supplied-profile)
                     :runtime (headless-profile-runtime reloaded)
                     :auth-token (or auth-token
                                      (headless-profile-auth-token supplied-profile))
                     :provider-id (or provider-id
                                      (headless-profile-provider-id reloaded))
                     :model (or model (headless-profile-model reloaded))
                     :system-prompt (or system-prompt
                                        (headless-profile-system-prompt reloaded))
                     :max-turns (or max-turns
                                    (headless-profile-max-turns reloaded))
                     :path (headless-profile-path reloaded)
                     :composition (headless-profile-composition reloaded)
                     :composition-manager
                     (headless-profile-composition-manager reloaded)
                     :lock-manifest (headless-profile-lock-manifest reloaded)
                     :effective-plist
                     (headless-profile-effective-plist reloaded))
                    reloaded))
              (new-runtime (headless-profile-runtime new-profile)))
         (unless supplied-profile
           (ailh-kernel:with-cleanup-errors-ignored
             (runtime-close (headless-profile-runtime base)))
           (ailh-kernel:with-cleanup-errors-ignored
             (ailh-boot:bootstrap-shutdown
              (headless-profile-bootstrap-host base))))
         (values new-profile new-runtime)))
      (t
       (let ((profile
               (%clone-headless-profile
                base
                :provider-id provider-id
                :model model
                :system-prompt system-prompt
                :max-turns max-turns
                :auth-token auth-token)))
         (if supplied-profile
             (values profile nil)
             (values profile (headless-profile-runtime profile))))))))

(defun close-service-runtimes (runtimes)
  "Close each owned runtime in RUNTIMES, ignoring individual close errors."
  (dolist (runtime runtimes)
    (when runtime (ailh-kernel:with-cleanup-errors-ignored
       (runtime-close runtime)))))
