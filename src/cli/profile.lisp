(in-package #:lisp-harness.cli)

(defparameter +cli-version+ "0.1.0")

(define-condition cli-error (harness-error)
  ((reason :initarg :reason :reader cli-error-reason)
   (exit-code :initarg :exit-code :initform 1 :reader cli-error-exit-code))
  (:report (lambda (condition stream)
             (format stream "~A" (cli-error-reason condition))))
  (:documentation "Base condition for CLI/profile failures."))

(define-condition invalid-cli-arguments (cli-error)
  ()
  (:default-initargs :exit-code 2)
  (:documentation "Signaled for malformed CLI arguments."))

(define-condition invalid-headless-profile (cli-error)
  ()
  (:default-initargs :exit-code 4)
  (:documentation "Signaled for invalid headless profile files or plugin/provider setup."))

(defclass <headless-profile> ()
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
   (max-turns :initarg :max-turns :initform 8 :reader headless-profile-max-turns)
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
                                   (max-turns 8)
                                   path
                                   composition
                                   (plugin-directories '())
                                   effective-plist)
  "Create a validated <HEADLESS-PROFILE>."
  (unless (and (stringp id) (plusp (length id)))
    (error 'invalid-headless-profile
           :reason "Headless profile id must be a non-empty string."))
  (check-type context <context>)
  (check-type plane <control-plane>)
  (check-type session-backend <session-backend>)
  (when kernel (check-type kernel <kernel>))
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
  (when (and composition (not (typep composition '<profile-composition>)))
    (error 'invalid-headless-profile
           :reason "Headless profile :COMPOSITION must be a <PROFILE-COMPOSITION> or NIL."))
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
    (check-type effective-runtime <runtime>)
    (make-instance '<headless-profile>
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

(defun %profile-safe-p (value)
  (let ((seen (make-hash-table :test #'eq)))
    (labels ((walk (node depth)
               (when (> depth 32) (return-from walk nil))
               (cond
                 ((or (null node) (eq node t)) t)
                 ((keywordp node) t)
                 ((stringp node) (<= (length node) 1048576))
                 ((numberp node) (realp node))
                 ((pathnamep node) t)
                 ((consp node)
                  (let ((current node))
                    (loop
                      (cond
                        ((not (consp current))
                         (return (walk current depth)))
                        ((> depth 32) (return nil))
                        ((gethash current seen) (return nil))
                        (t
                         (setf (gethash current seen) t)
                         (unless (walk (car current) (1+ depth))
                           (return nil))
                         (setf current (cdr current)))))))
                 (t nil))))
      (walk value 0))))
(defun %read-profile-sexp (pathname)
  (handler-case
      (with-open-file (stream pathname :direction :input :external-format :utf-8)
        (with-standard-io-syntax
          (let ((*read-eval* nil)
                (*package* (find-package '#:keyword))
                (*readtable* (copy-readtable nil))
                (eof (gensym "EOF")))
            (let ((form (read stream nil eof)))
              (when (eq form eof)
                (error 'invalid-headless-profile
                       :reason "Headless profile file is empty."))
              (unless (eq (read stream nil eof) eof)
                (error 'invalid-headless-profile
                       :reason "Headless profile file contains trailing data."))
              form))))
    (invalid-headless-profile (condition) (error condition))
    (error (condition)
      (error 'invalid-headless-profile
             :reason (format nil "Could not read headless profile ~A: ~A"
                             pathname condition)))))

(defun %resolve-profile-directory (value base)
  (unless (or (stringp value) (pathnamep value))
    (error 'invalid-headless-profile
           :reason (format nil "Profile directory must be a string or pathname, got ~S." value)))
  (let* ((raw (if (pathnamep value) value (pathname value)))
         (merged (if (eq :absolute (first (pathname-directory raw)))
                     raw
                     (merge-pathnames raw base))))
    (handler-case
        (uiop:ensure-directory-pathname merged)
      (error (condition)
        (error 'invalid-headless-profile
               :reason (format nil "Invalid profile directory ~S: ~A" value condition))))))

(defun %validate-profile-keys (form)
  (unless (and (%profile-safe-p form)
               (listp form)
               (evenp (length form)))
    (error 'invalid-headless-profile
           :reason "Headless profile must be a safe property list."))
  (let ((seen '()))
    (loop for (key nil) on form by #'cddr
          do (unless (keywordp key)
               (error 'invalid-headless-profile
                      :reason (format nil "Profile key ~S must be a keyword." key)))
             (unless (member key +profile-keys+ :test #'eq)
               (error 'invalid-headless-profile
                      :reason (format nil "Unknown profile key ~S." key)))
             (when (member key seen :test #'eq)
               (error 'invalid-headless-profile
                      :reason (format nil "Duplicate profile key ~S." key)))
             (push key seen)))
  form)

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

(defun load-headless-profile (pathname &key session-directory patches composition)
  "Load, compose, and validate a safe headless profile from PATHNAME.

PATHNAME may be NIL when composing shipped defaults/composition with PATCHES.
The profile supports shipped compositions, :EXTENDS chains, and :PATCHES plus
explicit PATCHES; reading disables evaluation and rejects unknown/duplicate
keys. Plugin directories from :PLUGIN-DIRECTORY/:PLUGIN-DIRECTORIES are
discovered and loaded (started when :START-PLUGINS is true)."
  (let* ((composition-object
           (%compose-profile-or-error pathname patches composition))
         (form (profile-composition-effective composition-object))
         (base (profile-composition-base-directory composition-object))
         (id (or (getf form :id) "default"))
         (context (make-context))
         (kernel (make-kernel :context context))
         (plane (make-control-plane))
         (session-dir (or session-directory (getf form :session-directory)))
         (session-backend
           (if session-dir
               (make-file-session-backend
                :directory (%resolve-profile-directory session-dir base))
               (make-memory-session-backend)))
         (providers (getf form :providers))
         (model-routes (getf form :model-routes))
         (provider-id (getf form :provider-id))
         (model (getf form :model))
         (system-prompt (getf form :system-prompt))
         (max-turns (getf form :max-turns 8))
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
              (when (typep route-provider '<routing-provider>)
                (setf model (routing-provider-default-model route-provider)))))
          (when (null model)
            (setf model (and first-provider (getf first-provider :model))))
          (setf runtime
                (make-runtime
                 :context context
                 :config (runtime-config-from-profile-plist
                          form :base-directory base :id id)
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
        (when runtime (ignore-errors (runtime-close runtime)))
        (error condition))
      (error (condition)
        (when runtime (ignore-errors (runtime-close runtime)))
        (error 'invalid-headless-profile
               :reason (format nil "Could not initialize headless profile: ~A" condition))))))
