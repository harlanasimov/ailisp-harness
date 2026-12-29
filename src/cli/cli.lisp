(in-package #:ailh-cli)

(defun cli-usage ()
  "Return the CLI usage text generated from the Clingon command tree."
  (with-output-to-string (stream)
    (print-usage (%cli-root-command) stream)))

(defun %cli-version-text ()
  (format nil "ailisp-harness ~A (commit ~A)" +cli-version+ +cli-commit+))

(defmethod print-version ((command cli-clingon-command) stream &key)
  (declare (ignore command))
  (format stream "~A~%" (%cli-version-text)))

(defun %cli-resolve-profile-and-service (context options &key require-auth)
  (let ((profile (%resolve-cli-profile context options)))
    (values profile (%make-cli-service context profile :require-auth require-auth))))

(defun %cli-with-service (context options function)
  (multiple-value-bind (profile service)
      (%cli-resolve-profile-and-service context options)
    (funcall function profile service)))

(defun %cli-dispatch-help-command (context positional options)
  (declare (ignore positional options))
  (%print-text (cli-context-output context) (cli-usage))
  +exit-ok+)

(defun %cli-dispatch-version-command (context positional options)
  (declare (ignore positional options))
  (%print-text (cli-context-output context) (%cli-version-text))
  +exit-ok+)

(defun %cli-dispatch-serve-command (context positional options)
  (let ((profile (%resolve-cli-profile context options)))
    (%handle-serve context profile options positional)))

(defun %cli-dispatch-remote-command (context positional options)
  (%handle-remote context options positional))

(defun %cli-dispatch-snapshot-command (context positional options)
  (declare (ignore positional))
  (%cli-with-service context options
    (lambda (profile service)
      (declare (ignore profile))
      (%print-data (cli-context-output context)
                   (application-service-snapshot service))))
  +exit-ok+)

(defun %cli-dispatch-capabilities-command (context positional options)
  (declare (ignore positional))
  (%cli-with-service context options
    (lambda (profile service)
      (declare (ignore profile))
      (%print-data (cli-context-output context)
                   (application-service-capabilities service))))
  +exit-ok+)

(defun %cli-dispatch-follow-command (context positional options)
  (declare (ignore positional))
  (%cli-with-service context options
    (lambda (profile service)
      (declare (ignore profile))
      (%print-data (cli-context-output context)
                   (application-service-follow
                    service
                    :after (or (getf options :after) 0)
                    :limit (or (getf options :limit) 64)))))
  +exit-ok+)

(defun %cli-dispatch-approvals-command (context positional options)
  (declare (ignore positional))
  (%cli-with-service context options
    (lambda (profile service)
      (declare (ignore profile))
      (%print-data (cli-context-output context)
                   (application-service-approvals
                    service
                    :pending-only (not (null (getf options :pending-only)))))))
  +exit-ok+)

(defun %cli-dispatch-questions-command (context positional options)
  (declare (ignore positional))
  (%cli-with-service context options
    (lambda (profile service)
      (declare (ignore profile))
      (%print-data (cli-context-output context)
                   (application-service-questions
                    service
                    :pending-only (not (null (getf options :pending-only)))))))
  +exit-ok+)

(defun %cli-dispatch-sessions-command (context positional options)
  (%cli-with-service context options
    (lambda (profile service)
      (declare (ignore profile))
      (%handle-sessions context service options positional)))
  +exit-ok+)

(defun %cli-dispatch-config-command (context positional options)
  (unless (and (second positional) (string= (second positional) "dump"))
    (%usage-error "config requires the `dump` subcommand."))
  (%cli-with-service context options
    (lambda (profile service)
      (declare (ignore profile))
      (let ((result (%cli-request service :inspect/kernel-config nil
                                  :error-exit +exit-config+)))
        (%print-data (cli-context-output context)
                     (application-service-append-runtime-config service result)))))
  +exit-ok+)

(defun %cli-dispatch-schema-command (context positional options)
  (unless (and (second positional) (string= (second positional) "dump"))
    (%usage-error "schema requires the `dump` subcommand."))
  (%cli-with-service context options
    (lambda (profile service)
      (declare (ignore profile))
      (let ((result (%cli-request service :inspect/kernel-config-schema nil
                                  :error-exit +exit-config+)))
        (%print-data (cli-context-output context)
                     (application-service-append-runtime-schema service result)))))
  +exit-ok+)

(defun %cli-dispatch-diagnostics-command (context positional options)
  (%cli-with-service context options
    (lambda (profile service)
      (declare (ignore profile))
      (let* ((subcommand (second positional))
             (report-p (and subcommand (string= subcommand "report")))
             (summary-p (and subcommand (string= subcommand "summary"))))
        (when (and subcommand (not (or report-p summary-p)))
          (%usage-error "diagnostics supports the report or summary subcommand."))
        (let* ((result (%cli-request service
                                     (if report-p :diagnostics/report :diagnostics)
                                     nil
                                     :error-exit +exit-config+))
               (full (application-service-append-runtime-diagnostics
                      service result :report-p report-p))
               (output (cli-context-output context)))
          (if summary-p
              (%print-text output (cli-format-diagnostics-summary full))
              (%print-data output full))))))
  +exit-ok+)

(defun %cli-dispatch-inspect-command (context positional options)
  (%cli-with-service context options
    (lambda (profile service)
      (declare (ignore profile))
      (let* ((target (string-downcase (or (second positional) "plugin-tree")))
             (method (cdr (assoc target
                                 '(("plugin-tree" . :inspect/plugin-tree)
                                   ("plugin-composition" . :inspect/plugin-composition)
                                   ("composition" . :inspect/composition)
                                   ("lock-manifest" . :inspect/lock-manifest)
                                   ("service-providers" . :inspect/service-providers)
                                   ("waiting-reasons" . :inspect/waiting-reasons)
                                   ("effective-config" . :inspect/effective-config)
                                   ("health" . :inspect/health))
                                 :test #'string=))))
        (unless method
          (%usage-error
           (format nil "inspect supports plugin-tree, plugin-composition, composition, lock-manifest, service-providers, waiting-reasons, effective-config, or health; got ~A."
                   target)))
        (%print-data (cli-context-output context)
                     (%cli-request service method nil
                                   :error-exit +exit-config+)))))
  +exit-ok+)

(defun %cli-dispatch-errors-command (context positional options)
  (declare (ignore positional options))
  (%print-data (cli-context-output context)
               (application-service-error-code-reference))
  +exit-ok+)

(defun %cli-dispatch-context-command (context positional options)
  (%cli-with-service context options
    (lambda (profile service)
      (%handle-context context service profile options positional)))
  +exit-ok+)

(defun %cli-dispatch-model-command (context positional options)
  (%cli-with-service context options
    (lambda (profile service)
      (%handle-model context service profile options positional)))
  +exit-ok+)

(defun %cli-dispatch-models-command (context positional options)
  (%cli-with-service context options
    (lambda (profile service)
      (%handle-models context service profile options positional)))
  +exit-ok+)

(defun %cli-dispatch-orchestration-command (context positional options)
  (%cli-with-service context options
    (lambda (profile service)
      (declare (ignore profile))
      (%handle-orchestration context service options positional)))
  +exit-ok+)

(defun %cli-dispatch-skills-command (context positional options)
  (%cli-with-service context options
    (lambda (profile service)
      (declare (ignore profile))
      (%handle-skills context service options positional)))
  +exit-ok+)

(defun %cli-dispatch-workflows-command (context positional options)
  (%cli-with-service context options
    (lambda (profile service)
      (%handle-workflows context service profile options positional)))
  +exit-ok+)

(defun %cli-dispatch-plugin-command (context positional options)
  (%cli-with-service context options
    (lambda (profile service)
      (declare (ignore profile))
      (%handle-plugin context service positional options)))
  +exit-ok+)

(defun %cli-dispatch-health-command (context positional options)
  (declare (ignore positional))
  (%cli-with-service context options
    (lambda (profile service)
      (declare (ignore profile))
      (%handle-health context service options)))
  +exit-ok+)

(defun %cli-dispatch-reload-command (context positional options)
  (%cli-with-service context options
    (lambda (profile service)
      (declare (ignore profile))
      (%handle-reload context service options positional)))
  +exit-ok+)

(defun %cli-dispatch-run-command (context positional options)
  (%cli-with-service context options
    (lambda (profile service)
      (%handle-run context service profile options positional)))
  +exit-ok+)

(defun %cli-dispatch-chat-command (context positional options)
  (declare (ignore positional))
  (%cli-with-service context options
    (lambda (profile service)
      (%handle-chat context service profile options)))
  +exit-ok+)

(defun %cli-dispatch-export-command (context positional options)
  (%cli-with-service context options
    (lambda (profile service)
      (declare (ignore profile))
      (%handle-export context service options positional)))
  +exit-ok+)

(defun %cli-command-handlers ()
  (list
   (cons "help" #'%cli-dispatch-help-command)
   (cons "version" #'%cli-dispatch-version-command)
   (cons "serve" #'%cli-dispatch-serve-command)
   (cons "remote" #'%cli-dispatch-remote-command)
   (cons "snapshot" #'%cli-dispatch-snapshot-command)
   (cons "capabilities" #'%cli-dispatch-capabilities-command)
   (cons "follow" #'%cli-dispatch-follow-command)
   (cons "approvals" #'%cli-dispatch-approvals-command)
   (cons "questions" #'%cli-dispatch-questions-command)
   (cons "sessions" #'%cli-dispatch-sessions-command)
   (cons "config" #'%cli-dispatch-config-command)
   (cons "schema" #'%cli-dispatch-schema-command)
   (cons "diagnostics" #'%cli-dispatch-diagnostics-command)
   (cons "inspect" #'%cli-dispatch-inspect-command)
   (cons "errors" #'%cli-dispatch-errors-command)
   (cons "context" #'%cli-dispatch-context-command)
   (cons "model" #'%cli-dispatch-model-command)
   (cons "models" #'%cli-dispatch-models-command)
   (cons "orchestration" #'%cli-dispatch-orchestration-command)
   (cons "skills" #'%cli-dispatch-skills-command)
   (cons "workflows" #'%cli-dispatch-workflows-command)
   (cons "plugin" #'%cli-dispatch-plugin-command)
   (cons "health" #'%cli-dispatch-health-command)
   (cons "reload" #'%cli-dispatch-reload-command)
   (cons "run" #'%cli-dispatch-run-command)
   (cons "chat" #'%cli-dispatch-chat-command)
   (cons "export" #'%cli-dispatch-export-command)))

(defun %cli-dispatch-cli-command (context positional options)
  (let ((output (cli-context-output context)))
    (when (or (getf options :dump-config)
              (getf options :dump-config-schema)
              (getf options :dump-default-config))
      (let ((data
              (cond
                ((getf options :dump-default-config)
                 (application-service-default-config-dump
                  :composition (or (getf options :composition) :headless)))
                ((getf options :dump-config-schema)
                 (let ((profile (and (or (getf options :profile)
                                         (getf options :discover-profile)
                                         (cli-context-profile-override context))
                                     (%resolve-cli-profile context options))))
                   (let ((service (and profile (%make-cli-service context profile))))
                     (application-service-dump-schema-data service))))
                (t
                 (let* ((profile (%resolve-cli-profile context options))
                        (service (%make-cli-service context profile)))
                   (application-service-dump-config-data service))))))
        (%print-data output data)
        (return-from %cli-dispatch-cli-command +exit-ok+)))
    (unless positional
      (%usage-error "No command specified. Use `help` for usage."))
    (let ((command (first positional)))
      (when (and (getf options :continue)
                 (not (member command '("run" "chat") :test #'string=)))
        (%usage-error "Option --continue is only supported for run and chat."))
      (let ((handler (cdr (assoc command (%cli-command-handlers)
                                   :test #'string=))))
        (if handler
            (funcall handler context positional options)
            (%usage-error (format nil "Unknown command ~A. Use `help` for usage."
                                  command)))))))

(defun run-cli (arguments &key (input *standard-input*) (output *standard-output*)
                              (error-output *error-output*) profile
                              (interactive-p nil interactive-p-supplied-p)
                              on-event)
  "Run CLI ARGUMENTS and return an exit code without terminating the process."
  (let* ((json-mode-p (and (listp arguments)
                           (member "--json" arguments :test #'string=)
                           t))
         (tty-p (and (%stream-tty-p input) (%stream-tty-p output)))
         (context (make-cli-context
                   :options nil
                   :profile-override profile
                   :input input
                   :output output
                   :error-output error-output
                   :track-runtimes-p t
                   :interactive-p (if interactive-p-supplied-p
                                       (not (null interactive-p))
                                       (and (%stream-tty-p input)
                                            (%stream-tty-p output)))
                   :tty-p tty-p
                   :on-event on-event
                   :json-mode-p json-mode-p)))
    (unwind-protect
         (handler-case
             (multiple-value-bind (positional options)
                 (let ((*standard-output* output))
                   (%parse-cli-arguments arguments))
               (setf (cli-context-options context) options)
               (%cli-dispatch-cli-command context positional options))
           (exit-error (condition)
             (exit-error-code condition))
           (invalid-cli-arguments (condition)
             (when json-mode-p
               (%cli-json-write output (cli-json-error-envelope condition :code :usage)))
             (format error-output "ailisp-harness: ~A~%" (cli-error-reason condition))
             (finish-output error-output)
             (cli-error-exit-code condition))
           (invalid-headless-profile (condition)
             (when json-mode-p
               (%cli-json-write output (cli-json-error-envelope condition :code :config)))
             (format error-output "ailisp-harness: ~A~%" (cli-error-reason condition))
             (finish-output error-output)
             (cli-error-exit-code condition))
           (cli-error (condition)
             (when json-mode-p
               (%cli-json-write output (cli-json-error-envelope condition :code :error)))
             (format error-output "ailisp-harness: ~A~%" (cli-error-reason condition))
             (finish-output error-output)
             (cli-error-exit-code condition))
           (error (condition)
             (case (service-error-kind condition)
               (:not-found
                (when json-mode-p
                  (%cli-json-write output (cli-json-error-envelope condition :code :not-found)))
                (format error-output "ailisp-harness: ~A~%" condition)
                (finish-output error-output)
                +exit-not-found+)
               (:error
                (when json-mode-p
                  (%cli-json-write output (cli-json-error-envelope condition :code :error)))
                (format error-output "ailisp-harness: ~A~%" condition)
                (finish-output error-output)
                +exit-error+)
               (t
                (when json-mode-p
                  (%cli-json-write output (cli-json-error-envelope condition :code :error)))
                (format error-output "ailisp-harness: unexpected error: ~A~%" condition)
                (finish-output error-output)
                +exit-error+))))
      (close-service-hosts (cli-context-owned-hosts context))
      (close-service-runtimes (cli-context-owned-runtimes context)))))

(defun cli-main (&optional arguments)
  "Run the CLI with ARGUMENTS (defaulting to process command-line arguments)."
  (let ((args (or arguments (uiop:command-line-arguments))))
    (when (and args (string= (first args) "--"))
      (setf args (rest args)))
    (uiop:quit (run-cli args))))
