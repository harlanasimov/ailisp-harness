(in-package #:ailh-services)

;;; Service profile resolution and runtime ownership

(defun %symbol-from-option (value)
  (and value (intern (string-upcase value) :keyword)))

(defun resolve-service-session-backend (session-directory)
  "Resolve the session backend for a CLI/service SESSION-DIRECTORY.

Uses SESSION-DIRECTORY when supplied, otherwise the user state sessions
directory, and falls back to the memory backend when no directory is available."
  (let ((directory (or session-directory (%default-session-directory))))
    (if directory
        (make-file-session-backend
         :directory (if session-directory
                        (%resolve-profile-directory session-directory (uiop:getcwd))
                        directory))
        (make-memory-session-backend))))

(defun %runtime-overrides-present-p (options)
  (or (getf options :permission-mode)
      (getf options :approval-policy)
      (getf options :add-dir)))

(defun %service-runtime-config-for-options (config options)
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
    (handler-case
        (apply #'runtime-config-with-permission-overrides config args)
      (invalid-runtime-config (condition)
        (error 'invalid-headless-profile
               :reason (format nil "Invalid runtime permission override: ~A" condition)))
      (runtime-error (condition)
        (error 'invalid-headless-profile
               :reason (format nil "Invalid runtime permission override: ~A"
                               (runtime-error-reason condition)))))))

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
   :plugin-directories (headless-profile-plugin-directories profile)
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
         (session-dir (getf options :session-dir))
         (provider-id (%symbol-from-option (getf options :provider-id)))
         (model (getf options :model))
         (system-prompt (getf options :system-prompt))
         (max-turns (getf options :max-turns))
         (auth-token (or (getf options :auth-token)
                         (uiop:getenv "AILISP_HARNESS_CONTROL_TOKEN")))
         (runtime-overrides-p (%runtime-overrides-present-p options))
         (base
           (let ((patches (getf options :patches))
                 (composition (getf options :composition)))
             (cond
               (supplied-profile supplied-profile)
               ((or profile-path patches composition)
                (apply #'load-headless-profile profile-path
                       :patches patches
                       :composition composition
                       (when (getf options :session-dir)
                         (list :session-directory session-dir))))
               (t
                (make-headless-profile :id "cli"
                                       :session-backend
                                       (resolve-service-session-backend session-dir)
                                       :auth-token auth-token
                                       :provider-id provider-id
                                       :model model
                                       :system-prompt system-prompt
                                       :max-turns (or max-turns 24))))))
         (any-override-p
           (or provider-id model system-prompt max-turns auth-token runtime-overrides-p)))
    (if (not any-override-p)
        (if supplied-profile
            (values supplied-profile nil)
            (values base (headless-profile-runtime base)))
        (let* ((old-runtime (headless-profile-runtime base))
               (new-runtime
                 (if runtime-overrides-p
                     (make-runtime
                      :context (headless-profile-context base)
                      :config (%service-runtime-config-for-options
                               (runtime-config old-runtime) options))
                     old-runtime))
               (profile
                 (%clone-headless-profile
                  base
                  :runtime new-runtime
                  :provider-id provider-id
                  :model model
                  :system-prompt system-prompt
                  :max-turns max-turns
                  :auth-token auth-token)))
          (when (and runtime-overrides-p
                     (not (eq old-runtime new-runtime))
                     (not supplied-profile))
            (ailh-kernel:with-cleanup-errors-ignored
       (runtime-close old-runtime)))
          (if supplied-profile
              (if runtime-overrides-p
                  (values profile new-runtime)
                  (values profile nil))
              (values profile (headless-profile-runtime profile)))))))

(defun close-service-runtimes (runtimes)
  "Close each owned runtime in RUNTIMES, ignoring individual close errors."
  (dolist (runtime runtimes)
    (when runtime (ailh-kernel:with-cleanup-errors-ignored
       (runtime-close runtime)))))
