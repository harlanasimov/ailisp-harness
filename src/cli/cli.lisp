(in-package #:ailh-cli)

(defun cli-usage ()
  "Return the CLI usage text."
  (format nil "~A"
          "ailisp-harness — headless control and session CLI

Usage:
  ailisp-harness help
  ailisp-harness version
  ailisp-harness [--profile FILE] [--session-dir DIR] [--auth-token TOKEN] serve [control|socket|acp|sdk] [--port N]
  ailisp-harness [--auth-token TOKEN] remote [--remote-host HOST] [--remote-port PORT] ping|capabilities|snapshot|follow [--after N] [--limit N]|approvals [--pending-only]|questions [--pending-only]|request METHOD [--params-file FILE]
  ailisp-harness [--profile FILE] [--session-dir DIR] snapshot
  ailisp-harness [--profile FILE] [--session-dir DIR] capabilities
  ailisp-harness [--profile FILE] [--session-dir DIR] follow [--after N] [--limit N]
  ailisp-harness [--profile FILE] [--session-dir DIR] approvals [--pending-only]
  ailisp-harness [--profile FILE] [--session-dir DIR] questions [--pending-only]
  ailisp-harness [--profile FILE] [--session-dir DIR] sessions list [--metadata k=v]
  ailisp-harness [--profile FILE] [--session-dir DIR] sessions create [ID] [--metadata k=v] [--title TITLE]
  ailisp-harness [--profile FILE] [--session-dir DIR] sessions resume ID
  ailisp-harness [--profile FILE] [--session-dir DIR] sessions update ID [--title TITLE] [--metadata k=v]
  ailisp-harness [--profile FILE] [--session-dir DIR] sessions fork SOURCE-ID NEW-ID [--title TITLE] [--cut-sequence N]
  ailisp-harness [--profile FILE] [--session-dir DIR] sessions export ID [--format json|markdown] [--cut-sequence N] [--output FILE]
  ailisp-harness [--profile FILE] [--session-dir DIR] sessions replay ID
  ailisp-harness [--profile FILE] [--session-dir DIR] sessions pick
  ailisp-harness [--profile FILE] [--session-dir DIR] sessions query [--id ID] [--metadata k=v] [--limit N]
  ailisp-harness [--profile FILE] [--session-dir DIR] sessions projection ID [--with-messages] [--with-trace]
  ailisp-harness [--profile FILE] [--session-dir DIR] sessions search ID TEXT [--case-sensitive] [--limit N]
  ailisp-harness [--profile FILE] [--session-dir DIR] sessions delete ID
  ailisp-harness [--profile FILE] context [SESSION-ID] [--with-prompt] [--with-instructions]
  ailisp-harness [--profile FILE] model [PROVIDER-ID]
  ailisp-harness [--profile FILE] models [PROVIDER-ID] [--refresh|--offline] [--json]
  ailisp-harness [--profile FILE] orchestration [SESSION-ID]
  ailisp-harness [--profile FILE] skills [list|reload]
  ailisp-harness [--profile FILE] workflows list
  ailisp-harness [--profile FILE] workflows run WORKFLOW-ID [--input TEXT] [--session ID]
  ailisp-harness [--profile FILE] workflows resume WORKFLOW-ID RUN-ID --session ID
  ailisp-harness [--profile FILE] workflows status SESSION-ID [RUN-ID]
  ailisp-harness [--profile FILE] config dump
  ailisp-harness [--profile FILE] schema dump
  ailisp-harness [--profile FILE] [--patch FILE]... [--composition NAME] --dump-config
  ailisp-harness [--profile FILE] [--patch FILE]... --dump-config-schema
  ailisp-harness [--composition NAME] --dump-default-config
  ailisp-harness [--profile FILE] [--plugin-dir DIR] plugin list
  ailisp-harness [--profile FILE] [--plugin-dir DIR] plugin add PATH [--force]
  ailisp-harness [--profile FILE] [--plugin-dir DIR] plugin add --system SYSTEM --id ID --factory FACTORY
  ailisp-harness [--profile FILE] [--plugin-dir DIR] plugin remove ID
  ailisp-harness [--profile FILE] [--plugin-dir DIR] plugin why ID
  ailisp-harness [--profile FILE] [--plugin-dir DIR] plugin doctor [ID]
  ailisp-harness [--profile FILE] [--plugin-dir DIR] plugin reload ID
  ailisp-harness [--profile FILE] plugin restart ID
  ailisp-harness [--profile FILE] [--plugin-dir DIR] health [--json]
  ailisp-harness [--profile FILE] reload [all|skills|mcp|lsp]
  ailisp-harness [--profile FILE] diagnostics [report|summary]
  ailisp-harness [--profile FILE] inspect [plugin-tree|plugin-composition|composition|lock-manifest|service-providers|waiting-reasons|effective-config|health]
  ailisp-harness errors
  ailisp-harness [--profile FILE] run [--session ID|--continue] [--json] [--compact] [--attach FILE]... [--image FILE]... [--file FILE]... [--stream|--no-stream] PROMPT...|-
  ailisp-harness [--profile FILE] chat [--session ID|--pick-session|--continue] [--compact] [--attach FILE]... [--image FILE]... [--file FILE]... [--tui|--plain] [--stream|--no-stream]
  ailisp-harness [--profile FILE] export otlp SESSION-ID --endpoint URL [--signal logs|traces|metrics] [--header K=V] [--max-records N]

Options:
  --profile FILE       Load a safe S-expression headless profile.
  --discover-profile   When --profile is omitted, load the default profile
                       ($HOME/.ailisp-harness/profile.sexp, or
                       $XDG_CONFIG_HOME/ailisp-harness/profile.sexp when set)
                       if present (also enabled by
                       AILISP_HARNESS_DISCOVER_PROFILE=1).
  --patch FILE         Repeatable safe profile patch overlay applied last.
  --composition NAME   Shipped profile composition: headless, tui, serve.
  --plugin-dir DIR     Local plugin store directory for plugin commands/health.
  --force              Overwrite an existing plugin directory for `plugin add`.
  --system SYSTEM      Existing ASDF system for `plugin add --system`.
  --id ID              Plugin id for `plugin add --system`.
  --factory FACTORY    Factory function for `plugin add --system`.
  --description TEXT   Optional description for `plugin add --system`.
  --dump-config        Print the composed profile layers, effective config, runtime config, and adopted plugin tree.
  --dump-config-schema Print the profile/runtime/bundle configuration schema.
  --dump-default-config Print the shipped default profile composition dump.
  --session-dir DIR    Override durable session directory (file backend).
  --auth-token TOKEN   Local control token (or AILISP_HARNESS_CONTROL_TOKEN).
  --session ID         Session id for run/chat (default generated).
  --json               Emit versioned NDJSON run events (schema ailisp-harness.run.event v1).
  --compact            Compact the session context before the first prompt.
  --attach FILE        Repeatable bounded text file attachment (max 4 files, 64 KiB each, 128 KiB total).
  --image FILE         Repeatable bounded image attachment (PNG/JPEG/GIF/WebP).
  --file FILE          Repeatable bounded binary/file attachment.
  --metadata KEY=VALUE Repeatable session metadata filter/value.
  --limit N            Bound query/follow results.
  --after N            Event cursor for follow.
  --pending-only       Filter approvals/questions.
  --with-messages      Include normalized messages in session projection output.
  --with-trace         Include normalized trace steps in session projection output.
  --case-sensitive     Make session event search case-sensitive.
  --provider-id ID     Override profile provider id for run/chat.
  --model MODEL        Override profile model for run/chat.
  --system-prompt TEXT Override profile system prompt for run/chat.
  --max-turns N        Override profile max turns for run/chat.
  --stream             Stream assistant/tool events even on non-TTY streams.
  --no-stream          Disable streaming and print only the final message.
  --tui                Use the full-screen TUI facade for chat (requires a TTY).
  --plain              Use the line-oriented streaming REPL for chat.
  --permission-mode MODE  read-only | workspace-write | danger-full-access.
  --approval-policy POLICY  ask | never (never fails closed without asking).
  --add-dir DIR        Repeatable additional filesystem root for read/search tools.
  --pick-session       Prompt interactively to choose an existing session for chat.
  --continue           Continue the most recently active durable session for run/chat.
  --title TITLE        Title for a created/updated/forked session.
  --format FORMAT      Export format: json or markdown.
  --cut-sequence N     Export/fork cut at event sequence N (0-based count).
  --output FILE        Write exported transcript to FILE instead of stdout.
  --with-prompt        Include assembled prompt text in context output.
  --with-instructions  Include workspace instruction content in context output.
  --refresh            Query the provider remote models endpoint for `models`.
  --offline            Use the configured model catalog only for `models`.
  --input TEXT         Input text for `workflows run`.
  --run-id ID          Workflow run id for `workflows status`/resume.
  --endpoint URL       OTLP/HTTP log endpoint for export otlp (traces/metrics derive sibling v1 paths).
  --signal SIGNAL      OTLP signal for export otlp: logs (default), traces, or metrics.
  --header K=V         Repeatable OTLP HTTP header.
  --max-records N      Maximum OTLP log records per export request.
  --port N             Loopback control socket port for `serve socket` (0 selects an ephemeral port).
  --remote-host HOST   Loopback control host for `remote` (default 127.0.0.1; localhost also accepted).
  --remote-port PORT   Control socket port for `remote` (required).
  --params-file FILE   Safe S-expression params plist for `remote request METHOD`.

Exit codes: 0 ok, 1 runtime error, 2 usage, 3 not found, 4 profile/config error."))

(defun %cli-resolve-profile-and-service (context options &key require-auth)
  (let ((profile (%resolve-cli-profile context options)))
    (values profile (%make-cli-service context profile :require-auth require-auth))))

(defun %dispatch-cli-command (context positional options)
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
        (return-from %dispatch-cli-command +exit-ok+)))
    (unless positional
      (when (getf options :help)
        (%print-text output (cli-usage))
        (return-from %dispatch-cli-command +exit-ok+))
      (when (getf options :version)
        (%print-text output
                     (format nil "ailisp-harness ~A (commit ~A)"
                             +cli-version+ +cli-commit+))
        (return-from %dispatch-cli-command +exit-ok+))
      (%usage-error "No command specified. Use `help` for usage."))
    (let ((command (first positional)))
      (when (and (getf options :continue)
                 (not (member command '("run" "chat") :test #'string=)))
        (%usage-error "Option --continue is only supported for run and chat."))
      (cond
        ((or (string= command "help") (string= command "--help"))
         (%print-text output (cli-usage))
         +exit-ok+)
        ((or (string= command "version") (string= command "--version"))
         (%print-text output
                      (format nil "ailisp-harness ~A (commit ~A)"
                              +cli-version+ +cli-commit+))
         +exit-ok+)
        ((string= command "serve")
         (let ((profile (%resolve-cli-profile context options)))
           (%handle-serve context profile options positional)))
        ((string= command "remote")
         (%handle-remote context options positional))
        ((string= command "snapshot")
         (multiple-value-bind (profile service)
             (%cli-resolve-profile-and-service context options)
           (declare (ignore profile))
           (%print-data output (application-service-snapshot service)))
         +exit-ok+)
        ((string= command "capabilities")
         (multiple-value-bind (profile service)
             (%cli-resolve-profile-and-service context options)
           (declare (ignore profile))
           (%print-data output (application-service-capabilities service)))
         +exit-ok+)
        ((string= command "follow")
         (multiple-value-bind (profile service)
             (%cli-resolve-profile-and-service context options)
           (declare (ignore profile))
           (%print-data output
                        (application-service-follow
                         service
                         :after (or (getf options :after) 0)
                         :limit (or (getf options :limit) 64))))
         +exit-ok+)
        ((string= command "approvals")
         (multiple-value-bind (profile service)
             (%cli-resolve-profile-and-service context options)
           (declare (ignore profile))
           (%print-data output
                        (application-service-approvals
                         service
                         :pending-only (not (null (getf options :pending-only))))))
         +exit-ok+)
        ((string= command "questions")
         (multiple-value-bind (profile service)
             (%cli-resolve-profile-and-service context options)
           (declare (ignore profile))
           (%print-data output
                        (application-service-questions
                         service
                         :pending-only (not (null (getf options :pending-only))))))
         +exit-ok+)
        ((string= command "sessions")
         (multiple-value-bind (profile service)
             (%cli-resolve-profile-and-service context options)
           (declare (ignore profile))
           (%handle-sessions context service options positional))
         +exit-ok+)
        ((string= command "config")
         (unless (and (second positional) (string= (second positional) "dump"))
           (%usage-error "config requires the `dump` subcommand."))
         (multiple-value-bind (profile service)
             (%cli-resolve-profile-and-service context options)
           (declare (ignore profile))
           (let ((result (%cli-request service :inspect/kernel-config nil
                                       :error-exit +exit-config+)))
             (%print-data output
                          (application-service-append-runtime-config service result))))
         +exit-ok+)
        ((string= command "schema")
         (unless (and (second positional) (string= (second positional) "dump"))
           (%usage-error "schema requires the `dump` subcommand."))
         (multiple-value-bind (profile service)
             (%cli-resolve-profile-and-service context options)
           (declare (ignore profile))
           (let ((result (%cli-request service :inspect/kernel-config-schema nil
                                       :error-exit +exit-config+)))
             (%print-data output
                          (application-service-append-runtime-schema service result))))
         +exit-ok+)
        ((string= command "diagnostics")
         (multiple-value-bind (profile service)
             (%cli-resolve-profile-and-service context options)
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
                           service result :report-p report-p)))
               (if summary-p
                   (%print-text output (cli-format-diagnostics-summary full))
                   (%print-data output full)))))
         +exit-ok+)
        ((string= command "inspect")
         (multiple-value-bind (profile service)
             (%cli-resolve-profile-and-service context options)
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
             (%print-data output
                          (%cli-request service method nil
                                        :error-exit +exit-config+))))
         +exit-ok+)
        ((string= command "errors")
         (%print-data output (application-service-error-code-reference))
         +exit-ok+)
        ((string= command "context")
         (multiple-value-bind (profile service)
             (%cli-resolve-profile-and-service context options)
           (%handle-context context service profile options positional))
         +exit-ok+)
        ((string= command "model")
         (multiple-value-bind (profile service)
             (%cli-resolve-profile-and-service context options)
           (%handle-model context service profile options positional))
         +exit-ok+)
        ((string= command "models")
         (multiple-value-bind (profile service)
             (%cli-resolve-profile-and-service context options)
           (%handle-models context service profile options positional))
         +exit-ok+)
        ((string= command "orchestration")
         (multiple-value-bind (profile service)
             (%cli-resolve-profile-and-service context options)
           (declare (ignore profile))
           (%handle-orchestration context service options positional))
         +exit-ok+)
        ((string= command "skills")
         (multiple-value-bind (profile service)
             (%cli-resolve-profile-and-service context options)
           (declare (ignore profile))
           (%handle-skills context service options positional))
         +exit-ok+)
        ((string= command "workflows")
         (multiple-value-bind (profile service)
             (%cli-resolve-profile-and-service context options)
           (%handle-workflows context service profile options positional))
         +exit-ok+)
        ((string= command "plugin")
         (multiple-value-bind (profile service)
             (%cli-resolve-profile-and-service context options)
           (declare (ignore profile))
           (%handle-plugin context service positional options))
         +exit-ok+)
        ((string= command "health")
         (multiple-value-bind (profile service)
             (%cli-resolve-profile-and-service context options)
           (declare (ignore profile))
           (%handle-health context service options))
         +exit-ok+)
        ((string= command "reload")
         (multiple-value-bind (profile service)
             (%cli-resolve-profile-and-service context options)
           (declare (ignore profile))
           (%handle-reload context service options positional))
         +exit-ok+)
        ((string= command "run")
         (multiple-value-bind (profile service)
             (%cli-resolve-profile-and-service context options)
           (%handle-run context service profile options positional))
         +exit-ok+)
        ((string= command "chat")
         (multiple-value-bind (profile service)
             (%cli-resolve-profile-and-service context options)
           (%handle-chat context service profile options))
         +exit-ok+)
        ((string= command "export")
         (multiple-value-bind (profile service)
             (%cli-resolve-profile-and-service context options)
           (declare (ignore profile))
           (%handle-export context service options positional))
         +exit-ok+)
        (t (%usage-error (format nil "Unknown command ~A. Use `help` for usage." command)))))))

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
                 (%parse-cli-arguments arguments)
               (setf (cli-context-options context) options)
               (%dispatch-cli-command context positional options))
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
