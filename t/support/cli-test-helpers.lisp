(in-package #:ailh-tests)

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
         (loaded nil))
    (ensure-directories-exist raw-profile)
    (m19-write-profile
     raw-profile
     (list :id "m21-cli"
           :workspace-root (namestring workspace-root)
           :workspace-directory (namestring workspace-root)
           :session-directory nil
           :sandbox-mode (or sandbox-mode :workspace-write)
           :approval-policy (or approval-policy :ask)
           :additional-roots (mapcar #'namestring additional-roots)
           :max-turns max-turns
           :provider-id :fake
           :model "fake-model"
           :plugin-bundles '(:core-base :core-orchestration)
           :start-plugins t
           :plugins
           (list (list :id :core/builtin-tools
                       :plugin :core/builtin-tools
                       :config '(:auto-register-p t
                                 :web-config (:enabled t
                                              :search-backend :none))))))
    (unwind-protect
         (setf loaded (load-headless-profile raw-profile :session-directory nil))
      (when (probe-file raw-profile)
        (ignore-errors (delete-file raw-profile))))
    (let ((context (headless-profile-context loaded)))
      (install-provider-registry
       context
       (make-provider-registry :providers (list provider)))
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
