(in-package #:ailh-cli)

;;; Thin CLI transports: serve and remote control client

(defun %remote-method-keyword (value)
  (unless (and (stringp value) (plusp (length value)))
    (%usage-error "remote request requires a METHOD name."))
  (intern (string-upcase value) :keyword))

(defun %remote-read-params (pathname)
  (unless pathname
    (return-from %remote-read-params nil))
  (handler-case
      (service-read-profile-file pathname)
    (error (condition)
      (%usage-error (format nil "Could not read --params-file ~A: ~A" pathname condition)))))

(defun %remote-print-error (context condition)
  (when (cli-context-json-mode-p context)
    (%cli-json-write (cli-context-output context)
                     (list :error (list :code (service-control-error-code condition)
                                        :message (service-control-error-reason condition)))))
  (format (cli-context-error-output context) "ailisp-harness: ~A~%" condition)
  (finish-output (cli-context-error-output context)))

(defun %handle-remote (context options positional)
  (let* ((command (second positional))
         (port (getf options :remote-port))
         (host (or (getf options :remote-host) "127.0.0.1"))
         (token (or (getf options :auth-token)
                    (uiop:getenv "AILISP_HARNESS_CONTROL_TOKEN"))))
    (unless command
      (%usage-error "remote requires a subcommand: ping, capabilities, snapshot, follow, approvals, questions, or request."))
    (unless port
      (%usage-error "remote requires --remote-port PORT."))
    (unless (and token (plusp (length token)))
      (%usage-error "remote requires --auth-token or AILISP_HARNESS_CONTROL_TOKEN."))
    (when (and (string= command "request") (null (third positional)))
      (%usage-error "remote request requires a METHOD name."))
    (when (and (not (string= command "request")) (third positional))
      (%usage-error (format nil "remote ~A does not accept extra arguments." command)))
    (let ((client (application-service-connect-control-client :host host :port port :token token)))
      (unwind-protect
           (handler-case
               (let ((result
                       (cond
                         ((string= command "ping")
                          (application-service-control-client-ping client))
                         ((string= command "capabilities")
                          (application-service-control-client-capabilities client))
                         ((string= command "snapshot")
                          (application-service-control-client-snapshot client))
                         ((string= command "follow")
                          (application-service-control-client-follow
                           client
                           :after (getf options :after)
                           :limit (getf options :limit)))
                         ((string= command "approvals")
                          (application-service-control-client-call
                           client :approval/list
                           :params (list :pending-only
                                         (not (null (getf options :pending-only))))))
                         ((string= command "questions")
                          (application-service-control-client-call
                           client :question/list
                           :params (list :pending-only
                                         (not (null (getf options :pending-only))))))
                         ((string= command "request")
                          (application-service-control-client-call
                           client (%remote-method-keyword (third positional))
                           :params (%remote-read-params (getf options :params-file))))
                         (t
                          (%usage-error
                           (format nil "Unknown remote subcommand ~A; expected ping, capabilities, snapshot, follow, approvals, questions, or request."
                                   command))))))
                 (%print-data (cli-context-output context) result)
                 +exit-ok+)
             (service-control-remote-error (condition)
               (%remote-print-error context condition)
               (let ((code (service-control-error-code condition)))
                 (cond
                   ((member code '(:not-found :unknown-approval :unknown-question :no-host)
                            :test #'eq)
                    +exit-not-found+)
                   ((member code '(:invalid-request :unsupported-version :unknown-method
                                   :invalid-cursor :resync-required)
                            :test #'eq)
                    +exit-usage+)
                   (t +exit-error+))))
             (service-control-client-transport-error (condition)
               (%remote-print-error context condition)
               +exit-error+))
        (application-service-control-client-close client)))))

(defun %handle-serve (context profile options positional)
  (when (> (length positional) 2)
    (%usage-error "serve accepts at most one transport: control, socket, acp, or sdk."))
  (let* ((mode (or (second positional) "control"))
         (service (%make-cli-service
                   context profile
                   :require-auth (member mode '("control" "sexp" "socket")
                                         :test #'string=)))
         (input (cli-context-input context))
         (output (cli-context-output context)))
    (application-service-launch-mode
     service
     (cond
       ((member mode '("control" "sexp") :test #'string=) :control)
       ((string= mode "socket") :socket)
       ((string= mode "acp") :acp)
       ((string= mode "sdk") :sdk)
       (t :serve))
     :launcher
     (lambda (host arguments)
       (declare (ignore host arguments))
       (cond
         ((member mode '("control" "sexp") :test #'string=)
          (application-service-serve-control-stream service :input input :output output))
         ((string= mode "socket")
          (let* ((port (or (getf options :port) 0))
                 (server (application-service-start-control-socket-server service :port port)))
            (unwind-protect
                 (progn
                   (format output
                           "ailisp-harness control socket listening on 127.0.0.1:~D~%"
                           (application-service-control-socket-server-port server))
                   (finish-output output)
                   (loop while (application-service-control-socket-server-running-p server)
                         do (application-service-sleep 0.2)))
              (application-service-stop-control-socket-server server))))
         ((string= mode "acp")
          (acp-serve-stream
           (make-acp-server :service service
                            :provider-id (headless-profile-provider-id profile)
                            :model (headless-profile-model profile)
                            :system-prompt (headless-profile-system-prompt profile)
                            :max-turns (headless-profile-max-turns profile))
           :input input :output output))
         ((string= mode "sdk")
          (sdk-serve-stream
           (make-sdk-server :service service)
           :input input :output output))
         (t
          (%usage-error (format nil "Unknown serve transport ~A; expected control, socket, acp, or sdk." mode)))))))
  +exit-ok+)
