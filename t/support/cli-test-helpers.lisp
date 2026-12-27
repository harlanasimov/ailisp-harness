(in-package #:ailh-tests)

(defclass m21-env-runtime-adapter (ailh-platform:native-runtime-adapter)
  ((environment :initarg :environment
                :reader m21-env-runtime-adapter-environment))
  (:documentation "Native runtime adapter that overlays test environment variables."))

(defmethod ailh-platform:runtime-adapter-getenv ((adapter m21-env-runtime-adapter)
                                                 name)
  (let ((entry (assoc name (m21-env-runtime-adapter-environment adapter)
                      :test #'string=)))
    (if entry
        (cdr entry)
        (call-next-method))))

(defclass m21-fake-provider-plugin (plugin)
  ((provider :initarg :provider :initform nil
             :accessor m21-fake-provider-plugin-provider)
   (registry :initarg :registry :initform nil
             :accessor m21-fake-provider-plugin-registry))
  (:documentation "Test-only profile plugin that registers a fake provider row."))

(defmethod plugin-config-spec ((plugin m21-fake-provider-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :provider-id :type 'symbol :default :fake)
        (make-config-spec :model :type 'string :default "fake-model")
        (make-config-spec :responses :type '(or null list) :default nil)
        (make-config-spec :stream-responses :type '(or null list) :default nil)))

(defun make-m21-fake-provider-plugin
    (&key (id :test/fake-provider) (version "1.0.0")
          (provider-id nil provider-id-supplied-p)
          (model nil model-supplied-p)
          (responses nil responses-supplied-p)
          (stream-responses nil stream-responses-supplied-p))
  (make-instance 'm21-fake-provider-plugin
                 :id id
                 :name "Test fake provider plugin"
                 :version version
                 :kernel-min-version "0.1.0"
                 :manifest-version 1
                 :required-services
                 (list (list :id :provider-registry :contract-version "1.0"))
                 :config
                 (append (when provider-id-supplied-p
                           (list :provider-id provider-id))
                         (when model-supplied-p (list :model model))
                         (when responses-supplied-p
                           (list :responses responses))
                         (when stream-responses-supplied-p
                           (list :stream-responses stream-responses)))))

(defun %m21-provider-registry (context)
  (let ((kernel (current-kernel)))
    (or (and kernel
             (handler-case
                 (service-registry-resolve
                  (kernel-service-registry kernel) :provider-registry
                  :context context)
               (error () nil)))
        (context-resolve-service context :provider-registry))))

(defmethod plugin-activate ((plugin m21-fake-provider-plugin) context)
  (let* ((provider
           (make-fake-provider
            :id (plugin-config-value plugin :provider-id)
            :responses (or (plugin-config-value plugin :responses) nil)
            :stream-responses (or (plugin-config-value plugin :stream-responses)
                                  nil)))
         (registry (%m21-provider-registry context))
         (provider-id (provider-id provider)))
    (unless (typep registry 'provider-registry)
      (error "Test fake provider plugin requires a :PROVIDER-REGISTRY service."))
    (let ((previous (provider-registry-find registry provider-id)))
      (when previous
        (provider-registry-remove registry provider-id))
      (provider-registry-register registry provider)
      (setf (m21-fake-provider-plugin-provider plugin) provider
            (m21-fake-provider-plugin-registry plugin) registry)
      (plugin-register-resource
       (lambda ()
         (when (eq (provider-registry-find registry provider-id) provider)
           (provider-registry-remove registry provider-id))
         (when previous
           (handler-case (provider-registry-register registry previous)
             (error () nil))))
       :description (format nil "unregister test provider ~S" provider-id))
      plugin)))

(defmethod plugin-stop ((plugin m21-fake-provider-plugin) context)
  (declare (ignore context))
  (setf (m21-fake-provider-plugin-provider plugin) nil
        (m21-fake-provider-plugin-registry plugin) nil)
  plugin)

(defmethod plugin-health ((plugin m21-fake-provider-plugin) context)
  (declare (ignore context))
  (let ((provider (m21-fake-provider-plugin-provider plugin))
        (registry (m21-fake-provider-plugin-registry plugin)))
    (if (and provider registry
             (eq (provider-registry-find registry (provider-id provider))
                 provider))
        :healthy
        :degraded)))

(defparameter *m21-profile-provider-plugin-p* nil
  "When true, M21-MAKE-PROFILE supplies its fake provider via a profile row.")

(defun m21-install-fake-provider-plugin (xdg-data-directory)
  (let* ((plugin-dir
           (merge-pathnames "ailisp-harness/plugins/test-fake-provider/"
                            (uiop:ensure-directory-pathname xdg-data-directory)))
         (manifest (merge-pathnames "plugin.sexp" plugin-dir)))
    (ensure-directories-exist manifest)
    (with-open-file (stream manifest
                            :direction :output
                            :if-exists :supersede
                            :if-does-not-exist :create
                            :external-format :utf-8)
      (write-string
       (format nil "(:id :test/fake-provider~% :system \"ailh-tests\"~% :factory \"AILH-TESTS:MAKE-M21-FAKE-PROVIDER-PLUGIN\"~% :description \"Test-only fake provider plugin.\"~% :version \"1.0.0\"~% :kernel-compatibility (:min-version \"0.1.0\")~% :manifest-version 2~% :dependencies (:required (:core/model-gateway) :optional nil)~% :provides (:services nil :events nil)~% :consumes (:services ((:id :provider-registry :contract-version \"1.0\")) :events nil)~% :configuration nil :capabilities nil :permissions nil)~%")
       stream))
    plugin-dir))

(defun m21-make-provider-plugin-environment (base)
  (let* ((root (merge-pathnames ".m21-xdg/"
                                (uiop:ensure-directory-pathname base)))
         (home (merge-pathnames "home/" root))
         (data (merge-pathnames "data/" root))
         (config (merge-pathnames "config/" root))
         (state (merge-pathnames "state/" root))
         (cache (merge-pathnames "cache/" root)))
    (dolist (directory (list home data config state cache))
      (ensure-directories-exist (merge-pathnames "marker" directory)))
    (values (make-instance 'm21-env-runtime-adapter
                           :environment
                           (list (cons "HOME" (namestring home))
                                 (cons "XDG_DATA_HOME" (namestring data))
                                 (cons "XDG_CONFIG_HOME" (namestring config))
                                 (cons "XDG_STATE_HOME" (namestring state))
                                 (cons "XDG_CACHE_HOME" (namestring cache))))
            data)))

(defmacro m21-with-provider-plugin-environment ((base) &body body)
  (let ((adapter (gensym "ADAPTER"))
        (data (gensym "DATA")))
    `(multiple-value-bind (,adapter ,data)
         (m21-make-provider-plugin-environment ,base)
       (m21-install-fake-provider-plugin ,data)
       (with-runtime-adapter (,adapter)
         (let ((*m21-profile-provider-plugin-p* t))
           ,@body)))))

(defmacro m21-with-temp-dir ((pathname) &body body)
  (let ((base (gensym "BASE"))
        (raw (gensym "RAW")))
    `(let* ((,base (uiop:temporary-directory))
            (,raw (merge-pathnames
                   (format nil "ailisp-harness-m21-~D-~D/"
                           (get-universal-time) (random 1000000))
                   (uiop:ensure-directory-pathname ,base))))
       (ensure-directories-exist ,raw)
       (unwind-protect
            (let ((,pathname (uiop:ensure-directory-pathname (truename ,raw))))
              ,@body)
         (when (probe-file ,raw)
           (uiop:delete-directory-tree
            (uiop:ensure-directory-pathname (truename ,raw))
            :validate t :if-does-not-exist :ignore))))))

(defun m21-cli-run (arguments &key input profile
                                    (interactive-p nil interactive-p-supplied-p)
                                    on-event)
  (let ((output (make-string-output-stream))
        (error-output (make-string-output-stream)))
    (let ((args (list arguments
                      :input (or input (make-string-input-stream ""))
                      :output output
                      :error-output error-output
                      :profile profile
                      :on-event on-event)))
      (when interactive-p-supplied-p
        (setf args (append args (list :interactive-p interactive-p))))
      (let ((code (apply #'run-cli args)))
        (values code
                (get-output-stream-string output)
                (get-output-stream-string error-output))))))

(defun m21-make-profile (provider &key workspace-root
                                     sandbox-mode approval-policy
                                     additional-roots (max-turns 6)
                                     (session-backend (make-memory-session-backend)))
  (let* ((workspace-root (or workspace-root (uiop:getcwd)))
         (raw-profile
           (merge-pathnames
            (format nil "ailisp-harness-m21-profile-~D-~D.sexp"
                    (get-universal-time) (random 1000000))
            (uiop:temporary-directory)))
         (provider-row
           (when *m21-profile-provider-plugin-p*
             (list :id :test/fake-provider-row
                   :plugin :test/fake-provider
                   :config
                   (list :provider-id (provider-id provider)
                         :model "fake-model"
                         :responses
                         (when (typep provider 'fake-provider)
                           (copy-tree
                            (ailh-llm::%fake-provider-responses provider)))
                         :stream-responses
                         (when (typep provider 'fake-provider)
                           (copy-tree
                            (ailh-llm::%fake-provider-stream-responses provider)))))))
         (loaded nil))
    (ensure-directories-exist raw-profile)
    (m19-write-profile
     raw-profile
     (list :id "m21-cli"
           :configuration
           (list :workspace-root (namestring workspace-root)
                 :workspace-directory (namestring workspace-root)
                 :session-directory nil
                 :sandbox-mode (or sandbox-mode :workspace-write)
                 :approval-policy (or approval-policy :ask)
                 :additional-roots (mapcar #'namestring additional-roots)
                 :max-turns max-turns
                 :provider-id :fake
                 :model "fake-model"
                 :start-plugins t)
           :bundles '(:core-base :core-orchestration)
           :plugins
           (append
            (list (list :id :core/builtin-tools
                        :plugin :core/builtin-tools
                        :config '(:auto-register-p t
                                  :web-config (:enabled t
                                               :search-backend :none))))
            (when provider-row (list provider-row)))))
    (unwind-protect
         (setf loaded (load-headless-profile raw-profile :session-directory nil))
      (when (probe-file raw-profile)
        (ignore-errors (delete-file raw-profile))))
    (let ((context (headless-profile-context loaded)))
      (unless provider-row
        (let* ((kernel (headless-profile-kernel loaded))
               (service-registry
                 (and kernel (ailh-kernel:kernel-service-registry kernel)))
               (registry
                 (and service-registry
                      (handler-case
                          (ailh-kernel:service-registry-resolve
                           service-registry :provider-registry
                           :context context)
                        (error () nil)))))
          (if registry
              (provider-registry-register registry provider :replace t)
              (install-provider-registry
               context
               (make-provider-registry :providers (list provider))))))
      (make-headless-profile
       :id "m21-cli"
       :context context
       :kernel (headless-profile-kernel loaded)
       :plane (headless-profile-plane loaded)
       :bootstrap-host (headless-profile-bootstrap-host loaded)
       :session-backend session-backend
       :runtime (headless-profile-runtime loaded)
       :provider-id :fake
       :model "fake-model"
       :max-turns max-turns
       :path (headless-profile-path loaded)
       :composition (headless-profile-composition loaded)
       :effective-plist (headless-profile-effective-plist loaded)))))

(defun m21-make-runtime-host (provider &key workspace-root event-limit
                                            sandbox-mode approval-policy
                                            additional-roots approval-timeout)
  (let* ((context (make-context))
         (config (make-runtime-config
                  :id "m21-host"
                  :workspace-root workspace-root
                  :workspace-directory workspace-root
                  :sandbox-mode (or sandbox-mode :workspace-write)
                  :approval-policy (or approval-policy :ask)
                  :additional-roots additional-roots)))
    (install-provider-registry
     context
     (make-provider-registry :providers (list provider)))
    (let* ((runtime (make-runtime
                     :context context
                     :config config
                     :service-registry
                     (make-test-runtime-services context config)))
           (host (make-control-host
                  :plane (make-control-plane)
                  :session-backend (make-memory-session-backend)
                  :context context
                  :agent-factory (runtime-make-agent-factory runtime)
                  :approval-timeout approval-timeout
                  :event-limit (or event-limit 1024))))
      (values host runtime context))))

(defun m21-collect-until-finished (host cursor run-id &key (timeout 5))
  (let ((events '())
        (deadline (+ (get-internal-real-time)
                     (round (* timeout internal-time-units-per-second))))
        (finished nil))
    (loop
      (handler-case
          (let ((batch (control-host-follow host :after cursor :limit 128)))
            (setf cursor (getf batch :cursor))
            (dolist (event (getf batch :events))
              (push (list :time (get-internal-real-time) :event event) events)
              (when (and (eq (getf event :type) :run.finished)
                         (equal (getf (getf event :data) :run-id) run-id))
                (setf finished event))))
        (error () nil))
      (when finished (return))
      (when (>= (get-internal-real-time) deadline)
        (error "Timed out waiting for run ~A" run-id))
      (sleep 0.01))
    (values (nreverse events) finished)))

(defun m21-event-types (timed-events)
  (mapcar (lambda (entry) (getf (getf entry :event) :type)) timed-events))

(defun m22-json-lines (text)
  (let ((lines '()))
    (with-input-from-string (stream text)
      (loop for line = (read-line stream nil nil)
            while line
            when (plusp (length (string-trim '(#\Space #\Tab #\Return) line)))
              do (push (json-decode line) lines)))
    (nreverse lines)))

(defun m22-json-field (object key)
  (json-object-get object key))

(defun m22-json-event-types (lines)
  (mapcar (lambda (line) (json-object-get line "type")) lines))

(defun m22-make-stream-provider (&rest behaviors)
  (make-fake-provider :id :fake :stream-responses behaviors))
