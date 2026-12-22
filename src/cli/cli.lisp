(in-package #:lisp-harness.cli)

(defvar *cli-options* nil)
(defvar *cli-profile-override* nil)
(defvar *cli-input* nil)
(defvar *cli-output* nil)
(defvar *cli-error-output* nil)
(defvar *cli-owned-runtimes* nil)
(defvar *cli-track-runtimes-p* nil)
(defvar *cli-interactive-p* nil)
(defvar *cli-tty-p* nil)
(defvar *cli-on-event* nil)
(defvar *cli-workspace-root* nil)
(defvar *cli-json-mode-p* nil)

(defun %track-owned-runtime (profile)
  (when (and *cli-track-runtimes-p* profile)
    (let ((runtime (headless-profile-runtime profile)))
      (when runtime
        (pushnew runtime *cli-owned-runtimes* :test #'eq))))
  profile)

(defconstant +exit-ok+ 0)
(defconstant +exit-error+ 1)
(defconstant +exit-usage+ 2)
(defconstant +exit-not-found+ 3)
(defconstant +exit-config+ 4)

(defun cli-usage ()
  "Return the CLI usage text."
  (format nil "~A"
          "lisp-harness — headless control and session CLI

Usage:
  lisp-harness help
  lisp-harness version
  lisp-harness [--profile FILE] [--session-dir DIR] [--auth-token TOKEN] serve [control|socket|acp|sdk] [--port N]
  lisp-harness [--auth-token TOKEN] remote [--remote-host HOST] [--remote-port PORT] ping|capabilities|snapshot|follow [--after N] [--limit N]|approvals [--pending-only]|questions [--pending-only]|request METHOD [--params-file FILE]
  lisp-harness [--profile FILE] [--session-dir DIR] snapshot
  lisp-harness [--profile FILE] [--session-dir DIR] capabilities
  lisp-harness [--profile FILE] [--session-dir DIR] follow [--after N] [--limit N]
  lisp-harness [--profile FILE] [--session-dir DIR] approvals [--pending-only]
  lisp-harness [--profile FILE] [--session-dir DIR] questions [--pending-only]
  lisp-harness [--profile FILE] [--session-dir DIR] sessions list [--metadata k=v]
  lisp-harness [--profile FILE] [--session-dir DIR] sessions create [ID] [--metadata k=v] [--title TITLE]
  lisp-harness [--profile FILE] [--session-dir DIR] sessions resume ID
  lisp-harness [--profile FILE] [--session-dir DIR] sessions update ID [--title TITLE] [--metadata k=v]
  lisp-harness [--profile FILE] [--session-dir DIR] sessions fork SOURCE-ID NEW-ID [--title TITLE] [--cut-sequence N]
  lisp-harness [--profile FILE] [--session-dir DIR] sessions export ID [--format json|markdown] [--cut-sequence N] [--output FILE]
  lisp-harness [--profile FILE] [--session-dir DIR] sessions replay ID
  lisp-harness [--profile FILE] [--session-dir DIR] sessions pick
  lisp-harness [--profile FILE] [--session-dir DIR] sessions query [--id ID] [--metadata k=v] [--limit N]
  lisp-harness [--profile FILE] [--session-dir DIR] sessions projection ID [--with-messages] [--with-trace]
  lisp-harness [--profile FILE] [--session-dir DIR] sessions search ID TEXT [--case-sensitive] [--limit N]
  lisp-harness [--profile FILE] [--session-dir DIR] sessions delete ID
  lisp-harness [--profile FILE] context [SESSION-ID] [--with-prompt] [--with-instructions]
  lisp-harness [--profile FILE] model [PROVIDER-ID]
  lisp-harness [--profile FILE] orchestration [SESSION-ID]
  lisp-harness [--profile FILE] skills [list|reload]
  lisp-harness [--profile FILE] workflows list
  lisp-harness [--profile FILE] workflows run WORKFLOW-ID [--input TEXT] [--session ID]
  lisp-harness [--profile FILE] workflows resume WORKFLOW-ID RUN-ID --session ID
  lisp-harness [--profile FILE] workflows status SESSION-ID [RUN-ID]
  lisp-harness [--profile FILE] config dump
  lisp-harness [--profile FILE] schema dump
  lisp-harness [--profile FILE] [--patch FILE]... [--composition NAME] --dump-config
  lisp-harness [--profile FILE] [--patch FILE]... --dump-config-schema
  lisp-harness [--composition NAME] --dump-default-config
  lisp-harness [--profile FILE] [--plugin-dir DIR] plugin list
  lisp-harness [--profile FILE] [--plugin-dir DIR] plugin add PATH [--force]
  lisp-harness [--profile FILE] [--plugin-dir DIR] plugin add --system SYSTEM --id ID --factory FACTORY
  lisp-harness [--profile FILE] [--plugin-dir DIR] plugin remove ID
  lisp-harness [--profile FILE] [--plugin-dir DIR] plugin why ID
  lisp-harness [--profile FILE] [--plugin-dir DIR] plugin doctor [ID]
  lisp-harness [--profile FILE] [--plugin-dir DIR] plugin reload ID
  lisp-harness [--profile FILE] plugin restart ID
  lisp-harness [--profile FILE] [--plugin-dir DIR] health [--json]
  lisp-harness [--profile FILE] reload [all|skills|mcp|lsp]
  lisp-harness [--profile FILE] diagnostics [report]
  lisp-harness errors
  lisp-harness [--profile FILE] run [--session ID|--session-id ID] [--json] [--compact] [--attach FILE]... [--image FILE]... [--file FILE]... [--stream|--no-stream] PROMPT...|-
  lisp-harness [--profile FILE] chat [--session ID|--session-id ID] [--pick-session] [--compact] [--attach FILE]... [--image FILE]... [--file FILE]... [--tui|--plain] [--stream|--no-stream]
  lisp-harness [--profile FILE] export otlp SESSION-ID --endpoint URL [--signal logs|traces|metrics] [--header K=V] [--max-records N]

Options:
  --profile FILE       Load a safe S-expression headless profile.
  --patch FILE         Repeatable safe profile patch overlay applied last.
  --composition NAME   Shipped profile composition: headless, tui, serve.
  --plugin-dir DIR     Local plugin store directory for plugin commands/health.
  --force              Overwrite an existing plugin directory for `plugin add`.
  --system SYSTEM      Existing ASDF system for `plugin add --system`.
  --id ID              Plugin id for `plugin add --system`.
  --factory FACTORY    Factory function for `plugin add --system`.
  --description TEXT   Optional description for `plugin add --system`.
  --dump-config        Print the composed profile layers, effective config, and runtime config.
  --dump-config-schema Print the profile/runtime/bundle configuration schema.
  --dump-default-config Print the shipped default profile composition dump.
  --session-dir DIR    Override durable session directory (file backend).
  --auth-token TOKEN   Local control token (or LISP_HARNESS_CONTROL_TOKEN).
  --session ID         Session id for run/chat (default generated).
  --session-id ID      Alias for --session.
  --json               Emit versioned NDJSON run events (schema lisp-harness.run.event v1).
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
  --title TITLE        Title for a created/updated/forked session.
  --format FORMAT      Export format: json or markdown.
  --cut-sequence N     Export/fork cut at event sequence N (0-based count).
  --output FILE        Write exported transcript to FILE instead of stdout.
  --with-prompt        Include assembled prompt text in context output.
  --with-instructions  Include workspace instruction content in context output.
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

(defun %usage-error (reason)
  (error 'invalid-cli-arguments :reason reason))

(defun %parse-nonnegative-int (value option)
  (handler-case
      (let ((parsed (parse-integer value)))
        (when (minusp parsed)
          (%usage-error (format nil "~A must be a non-negative integer, got ~S." option value)))
        parsed)
    (error ()
      (%usage-error (format nil "~A must be a non-negative integer, got ~S." option value)))))

(defun %parse-positive-int (value option)
  (let ((parsed (%parse-nonnegative-int value option)))
    (when (zerop parsed)
      (%usage-error (format nil "~A must be a positive integer, got ~S." option value)))
    parsed))

(defun %parse-metadata-option (value)
  (let ((equals (position #\= value)))
    (unless (and equals (plusp equals) (< (1+ equals) (length value)))
      (%usage-error (format nil "--metadata must be KEY=VALUE, got ~S." value)))
    (let ((key (intern (string-upcase (subseq value 0 equals)) :keyword))
          (val (subseq value (1+ equals))))
      (list key val))))

(defun %parse-header-option (value)
  (let ((equals (position #\= value)))
    (unless (and equals (plusp equals) (< (1+ equals) (length value)))
      (%usage-error (format nil "--header must be KEY=VALUE, got ~S." value)))
    (cons (subseq value 0 equals) (subseq value (1+ equals)))))

(defun %parse-permission-mode-option (value)
  (let* ((normalized (string-upcase (substitute #\- #\_ value)))
         (keyword (intern normalized :keyword)))
    (unless (member keyword '(:read-only :workspace-write :danger-full-access) :test #'eq)
      (%usage-error (format nil "Invalid --permission-mode ~S; expected read-only, workspace-write, or danger-full-access." value)))
    keyword))

(defun %parse-approval-policy-option (value)
  (let* ((normalized (string-upcase (substitute #\- #\_ value)))
         (keyword (intern normalized :keyword)))
    (unless (member keyword '(:ask :never) :test #'eq)
      (%usage-error (format nil "Invalid --approval-policy ~S; expected ask or never." value)))
    keyword))

(defun %parse-cli-arguments (arguments)
  (unless (listp arguments)
    (%usage-error "CLI arguments must be a list of strings."))
  (let ((positional '())
        (options (list :metadata nil))
        (rest arguments))
    (loop while rest
          do (let ((arg (pop rest)))
               (unless (stringp arg)
                 (%usage-error "CLI arguments must be strings."))
               (cond
                 ((string= arg "--help") (setf (getf options :help) t))
                 ((string= arg "--pending-only") (setf (getf options :pending-only) t))
                 ((string= arg "--version") (setf (getf options :version) t))
                 ((string= arg "--with-messages") (setf (getf options :with-messages) t))
                 ((string= arg "--with-trace") (setf (getf options :with-trace) t))
                 ((string= arg "--case-sensitive") (setf (getf options :case-sensitive) t))
                 ((string= arg "--stream") (setf (getf options :stream) t))
                 ((string= arg "--no-stream") (setf (getf options :no-stream) t))
                 ((string= arg "--tui") (setf (getf options :tui) t))
                 ((string= arg "--plain") (setf (getf options :plain) t))
                 ((string= arg "--json") (setf (getf options :json) t))
                 ((string= arg "--compact") (setf (getf options :compact) t))
                 ((string= arg "--pick-session") (setf (getf options :pick-session) t))
                 ((string= arg "--with-prompt") (setf (getf options :with-prompt) t))
                 ((string= arg "--with-instructions") (setf (getf options :with-instructions) t))
                 ((string= arg "--dump-config") (setf (getf options :dump-config) t))
                 ((string= arg "--dump-config-schema") (setf (getf options :dump-config-schema) t))
                 ((string= arg "--dump-default-config") (setf (getf options :dump-default-config) t))
                 ((string= arg "--force") (setf (getf options :force) t))
                 ((member arg '("--profile" "--session-dir" "--auth-token"
                                "--session" "--session-id" "--metadata" "--limit" "--after"
                                "--id" "--provider-id" "--model" "--system-prompt"
                                "--max-turns" "--request-id" "--endpoint"
                                "--header" "--max-records" "--signal" "--permission-mode"
                                "--approval-policy" "--add-dir" "--attach" "--image" "--file"
                                "--title" "--format" "--cut-sequence" "--output"
                                "--input" "--run-id" "--patch" "--composition"
                                "--plugin-dir" "--id" "--system" "--factory"
                                "--description" "--port" "--remote-host" "--remote-port"
                                "--params-file")
                          :test #'string=)
                  (unless rest
                    (%usage-error (format nil "Option ~A requires a value." arg)))
                  (let ((value (pop rest)))
                    (cond
                      ((string= arg "--metadata")
                       (setf (getf options :metadata)
                             (append (getf options :metadata)
                                     (%parse-metadata-option value))))
                      ((string= arg "--header")
                       (setf (getf options :headers)
                             (append (getf options :headers)
                                     (list (%parse-header-option value)))))
                      ((string= arg "--max-records")
                       (setf (getf options :max-records)
                             (%parse-positive-int value "--max-records")))
                      ((string= arg "--limit")
                       (setf (getf options :limit)
                             (%parse-positive-int value "--limit")))
                      ((string= arg "--after")
                       (setf (getf options :after)
                             (%parse-nonnegative-int value "--after")))
                      ((string= arg "--max-turns")
                       (setf (getf options :max-turns)
                             (%parse-positive-int value "--max-turns")))
                      ((string= arg "--permission-mode")
                       (setf (getf options :permission-mode)
                             (%parse-permission-mode-option value)))
                      ((string= arg "--approval-policy")
                       (setf (getf options :approval-policy)
                             (%parse-approval-policy-option value)))
                      ((string= arg "--add-dir")
                       (setf (getf options :add-dir)
                             (append (getf options :add-dir) (list value))))
                      ((string= arg "--attach")
                       (when (zerop (length value))
                         (%usage-error "--attach requires a non-empty file path."))
                       (setf (getf options :attach)
                             (append (getf options :attach) (list value))))
                      ((string= arg "--image")
                       (when (zerop (length value))
                         (%usage-error "--image requires a non-empty file path."))
                       (setf (getf options :image)
                             (append (getf options :image) (list value))))
                      ((string= arg "--file")
                       (when (zerop (length value))
                         (%usage-error "--file requires a non-empty file path."))
                       (setf (getf options :file)
                             (append (getf options :file) (list value))))
                      ((string= arg "--session-id")
                       (setf (getf options :session) value))
                      ((string= arg "--cut-sequence")
                       (setf (getf options :cut-sequence)
                             (%parse-nonnegative-int value "--cut-sequence")))
                      ((string= arg "--input")
                       (setf (getf options :input) value))
                      ((string= arg "--run-id")
                       (setf (getf options :run-id) value))
                      ((string= arg "--patch")
                       (when (zerop (length value))
                         (%usage-error "--patch requires a non-empty profile path."))
                       (setf (getf options :patches)
                             (append (getf options :patches) (list value))))
                      ((string= arg "--composition")
                       (when (zerop (length value))
                         (%usage-error "--composition requires a non-empty name."))
                       (setf (getf options :composition) value))
                      ((string= arg "--port")
                       (let ((port (parse-integer value :junk-allowed t)))
                         (unless (and port (<= 0 port 65535))
                           (%usage-error (format nil "--port must be an integer from 0 to 65535, got ~S."
                                                 value)))
                         (setf (getf options :port) port)))
                      ((string= arg "--remote-port")
                       (let ((port (parse-integer value :junk-allowed t)))
                         (unless (and port (<= 1 port 65535))
                           (%usage-error (format nil "--remote-port must be an integer from 1 to 65535, got ~S."
                                                 value)))
                         (setf (getf options :remote-port) port)))
                      ((string= arg "--remote-host")
                       (when (zerop (length value))
                         (%usage-error "--remote-host requires a non-empty host."))
                       (setf (getf options :remote-host) value))
                      ((string= arg "--signal")
                       (let ((signal (string-downcase value)))
                         (unless (member signal '("logs" "traces" "metrics") :test #'string=)
                           (%usage-error (format nil "--signal must be logs, traces, or metrics, got ~S."
                                                 value)))
                         (setf (getf options :signal)
                               (intern (string-upcase signal) :keyword))))
                      ((string= arg "--params-file")
                       (when (zerop (length value))
                         (%usage-error "--params-file requires a non-empty file path."))
                       (setf (getf options :params-file) value))
                      ((string= arg "--plugin-dir")
                       (when (zerop (length value))
                         (%usage-error "--plugin-dir requires a non-empty path."))
                       (setf (getf options :plugin-dir) value))
                      (t
                       (setf (getf options
                                   (intern (string-upcase (subseq arg 2)) :keyword))
                             value)))))
                 ((and (plusp (length arg)) (char= (char arg 0) #\-)
                       (not (string= arg "-")))
                  (%usage-error (format nil "Unknown CLI option ~A." arg)))
                 (t (push arg positional)))))
    (when (and (getf options :stream) (getf options :no-stream))
      (%usage-error "Options --stream and --no-stream cannot be combined."))
    (when (and (getf options :tui) (getf options :plain))
      (%usage-error "Options --tui and --plain cannot be combined."))
    (when (and (getf options :json) (getf options :tui))
      (%usage-error "Options --json and --tui cannot be combined."))
    (when (and (getf options :format)
               (not (member (string-downcase (getf options :format))
                            '("json" "markdown" "md") :test #'string=)))
      (%usage-error "Option --format must be json or markdown."))
    (when (and (getf options :pick-session) (getf options :session))
      (%usage-error "Options --pick-session and --session cannot be combined."))
    (when (> (count-if (lambda (key) (getf options key))
                       '(:dump-config :dump-config-schema :dump-default-config))
             1)
      (%usage-error "Options --dump-config, --dump-config-schema, and --dump-default-config are mutually exclusive."))
    (values (nreverse positional) options)))

(defun %symbol-from-option (value)
  (and value (intern (string-upcase value) :keyword)))

(defun %resolve-cli-session-backend (session-directory)
  (if session-directory
      (make-file-session-backend
       :directory (%resolve-profile-directory session-directory (uiop:getcwd)))
      (make-memory-session-backend)))

(defun %runtime-overrides-present-p (options)
  (or (getf options :permission-mode)
      (getf options :approval-policy)
      (getf options :add-dir)))

(defun %cli-runtime-config-for-options (config options)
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

(defun %resolve-cli-profile (options supplied-profile)
  (let* ((profile-path (getf options :profile))
         (session-dir (getf options :session-dir))
         (provider-id (%symbol-from-option (getf options :provider-id)))
         (model (getf options :model))
         (system-prompt (getf options :system-prompt))
         (max-turns (getf options :max-turns))
         (auth-token (or (getf options :auth-token)
                         (uiop:getenv "LISP_HARNESS_CONTROL_TOKEN")))
         (runtime-overrides-p (%runtime-overrides-present-p options))
         (base
           (let ((patches (getf options :patches))
                 (composition (getf options :composition)))
             (cond
               (supplied-profile supplied-profile)
               ((or profile-path patches composition)
                (load-headless-profile profile-path
                                       :session-directory session-dir
                                       :patches patches
                                       :composition composition))
               (t
                (make-headless-profile :id "cli"
                                       :session-backend (%resolve-cli-session-backend session-dir)
                                       :auth-token auth-token
                                       :provider-id provider-id
                                       :model model
                                       :system-prompt system-prompt
                                       :max-turns (or max-turns 8))))))
         (any-override-p
           (or provider-id model system-prompt max-turns auth-token runtime-overrides-p)))
    (if (not any-override-p)
        (if supplied-profile supplied-profile (%track-owned-runtime base))
        (let* ((old-runtime (headless-profile-runtime base))
               (new-runtime
                 (if runtime-overrides-p
                     (make-runtime
                      :context (headless-profile-context base)
                      :config (%cli-runtime-config-for-options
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
            (ignore-errors (runtime-close old-runtime)))
          (if supplied-profile
              (if runtime-overrides-p
                  (%track-owned-runtime profile)
                  profile)
              (%track-owned-runtime profile))))))

(defun %cli-host (profile &key require-auth)
  (let ((token (or (getf *cli-options* :auth-token)
                   (uiop:getenv "LISP_HARNESS_CONTROL_TOKEN")
                   (headless-profile-auth-token profile))))
    (when (and require-auth (or (null token) (zerop (length token))))
      (%usage-error "serve requires --auth-token or LISP_HARNESS_CONTROL_TOKEN."))
    (let ((runtime (headless-profile-runtime profile)))
      (let ((factory (and runtime (runtime-make-agent-factory runtime))))
        (if token
            (make-control-host :plane (headless-profile-plane profile)
                               :session-backend (headless-profile-session-backend profile)
                               :context (headless-profile-context profile)
                               :agent-factory factory
                               :auth-token token)
            (make-control-host :plane (headless-profile-plane profile)
                               :session-backend (headless-profile-session-backend profile)
                               :context (headless-profile-context profile)
                               :agent-factory factory))))))

(defun %print-data (stream data)
  (with-standard-io-syntax
    (let ((*print-readably* t)
          (*print-pretty* nil)
          (*print-circle* nil)
          (*package* (find-package '#:keyword)))
      (prin1 data stream)
      (terpri stream)
      (finish-output stream))))

(defun %print-text (stream text)
  (write-string text stream)
  (unless (and (plusp (length text))
               (char= (char text (1- (length text))) #\Newline))
    (terpri stream))
  (finish-output stream))

(defun %cli-protocol-result (response &key (error-exit +exit-error+))
  (unless (and (listp response) (getf response :ok))
    (let ((error (getf response :error)))
      (error 'cli-error
             :reason (format nil "~A (~A)"
                             (or (getf error :message) "Control request failed.")
                             (or (getf error :code) :failed))
             :exit-code (case (getf error :code)
                          (:not-found +exit-not-found+)
                          (:invalid-request +exit-usage+)
                          (otherwise error-exit)))))
  (getf response :result))

(defun %cli-request (host method params &key (error-exit +exit-error+))
  (%cli-protocol-result (control-host-request host method :params params)
                        :error-exit error-exit))

(defun %stream-tty-p (stream)
  (handler-case
      (and (streamp stream) (interactive-stream-p stream))
    (error () nil)))

(defun %cli-streaming-enabled-p (options)
  (cond
    ((getf options :stream) t)
    ((getf options :no-stream) nil)
    (t *cli-tty-p*)))

(defun %cli-tui-enabled-p (options)
  (and *cli-tty-p*
       (or (getf options :tui)
           (and (not (getf options :plain)) t))))

(defun %chat-prompt-read (renderer)
  (if (typep renderer '<cli-tui>)
      (cli-ui-prompt-line renderer "> ")
      (read-line *cli-input* nil :eof)))

(defun %present-command-output (renderer text)
  (let ((output (or text "")))
    (if (typep renderer '<cli-tui>)
        (when (plusp (length output))
          (cli-ui-write-line renderer output :kind :command))
        (%print-text *cli-output* output))))

(defun %make-cli-renderer (streaming-p &key tui command-names)
  (cond
    (*cli-json-mode-p*
     (make-cli-json-renderer :input *cli-input*
                             :output *cli-output*
                             :error-output *cli-error-output*
                             :on-event *cli-on-event*))
    (tui
     (make-cli-tui :input *cli-input*
                   :output *cli-output*
                   :error-output *cli-error-output*
                   :streaming-p streaming-p
                   :interactive-p *cli-interactive-p*
                   :tty-p *cli-tty-p*
                   :workspace-root *cli-workspace-root*
                   :on-event *cli-on-event*
                   :command-names command-names))
    (t
     (make-cli-event-renderer
      :input *cli-input*
      :output *cli-output*
      :error-output *cli-error-output*
      :streaming-p streaming-p
      :interactive-p *cli-interactive-p*
      :tty-p *cli-tty-p*
      :on-event *cli-on-event*))))

(defun %cli-read-stdin-all (stream &key (limit 1048576))
  (let ((output (make-string-output-stream))
        (count 0))
    (loop for character = (read-char stream nil :eof)
          until (eq character :eof)
          do (incf count)
             (when (> count limit)
               (%usage-error (format nil "Standard input prompt exceeds the ~D-character limit." limit)))
             (write-char character output))
    (let ((text (string-trim '(#\Space #\Tab #\Newline #\Return)
                             (get-output-stream-string output))))
      (when (zerop (length text))
        (%usage-error "Standard input prompt is empty."))
      text)))

(defun %cli-cursor-before (host)
  (control-host-current-cursor host))

(defun %cli-render-pending-events (host renderer after)
  (let ((batch (control-host-follow host :after after :limit 128)))
    (dolist (event (getf batch :events))
      (%process-cli-event renderer host nil event))))

(defun %cli-emit-attachment-events (host renderer attachments)
  (dolist (attachment attachments)
    (let ((event (control-host-emit
                  host :attachment.ingested
                  (append (list :run-id nil)
                          (first (cli-attachment-event-data (list attachment)))))))
      (cli-render-event renderer event))))

(defun %cli-compact-with-events (host agent-id renderer reason)
  (let ((before (%cli-cursor-before host)))
    (control-host-compact-agent host agent-id :reason reason)
    (%cli-render-pending-events host renderer before)))

(defun %run-prompt (profile host session-id prompt &key attachments content-blocks)
  (let ((provider-id (or (%symbol-from-option (getf *cli-options* :provider-id))
                         (headless-profile-provider-id profile)))
        (model (or (getf *cli-options* :model)
                   (headless-profile-model profile)))
        (system-prompt (or (getf *cli-options* :system-prompt)
                           (headless-profile-system-prompt profile)))
        (max-turns (or (getf *cli-options* :max-turns)
                       (headless-profile-max-turns profile)))
        (streaming-p (%cli-streaming-enabled-p *cli-options*)))
    (unless provider-id
      (error 'invalid-headless-profile
             :reason "Profile or --provider-id must specify a provider id for run/chat."))
    (unless (and model (stringp model) (plusp (length model)))
      (error 'invalid-headless-profile
             :reason "Profile or --model must specify a model for run/chat."))
    (let* ((agent-id "cli-agent")
           (effective-session-id
             (or session-id
                 (format nil "cli-~D-~D" (platform-universal-time)
                         (random 1000000))))
           (renderer (%make-cli-renderer streaming-p))
           (cancel-state (make-cli-cancel-state)))
      (control-host-create-agent host
                                 :id agent-id
                                 :provider-id provider-id
                                 :model model
                                 :session-id effective-session-id
                                 :title (getf *cli-options* :title)
                                 :system-prompt system-prompt
                                 :max-turns max-turns
                                 :streaming-p streaming-p)
      (when attachments
        (%cli-emit-attachment-events host renderer attachments))
      (when (getf *cli-options* :compact)
        (%cli-compact-with-events host agent-id renderer "CLI --compact option."))
      (unwind-protect
           (call-with-cli-sigint-handler
            (lambda ()
              (let ((summary
                      (run-cli-agent-prompt host agent-id prompt renderer
                                            :max-turns max-turns
                                            :cancel-state cancel-state
                                            :content-blocks content-blocks)))
                (case (getf summary :status)
                  (:completed
                   (let ((final-message (or (getf summary :final-message) "")))
                     (cli-ui-present-final renderer final-message)
                     (values final-message effective-session-id)))
                  (:cancelled
                   (error 'cli-error
                          :reason "Agent run was cancelled."
                          :exit-code +exit-error+))
                  (otherwise
                   (error 'cli-error
                          :reason (format nil "Agent run failed: ~A"
                                          (or (getf summary :condition)
                                              (getf summary :status)))
                          :exit-code +exit-error+)))))
            :enabled *cli-tty-p*)
        (cli-ui-stop renderer)
        (ignore-errors (control-host-unregister-agent host agent-id))))))

(defun %create-chat-agent (host agent-id provider-id model session-id
                          system-prompt max-turns streaming-p &key title)
  (control-host-create-agent host
                             :id agent-id
                             :provider-id provider-id
                             :model model
                             :session-id session-id
                             :title title
                             :system-prompt system-prompt
                             :max-turns max-turns
                             :streaming-p streaming-p))

(defun %replace-chat-agent (host agent-id state provider-id model session-id
                            system-prompt max-turns streaming-p)
  (ignore-errors (control-host-unregister-agent host agent-id))
  (%create-chat-agent host agent-id provider-id model session-id
                      system-prompt max-turns streaming-p)
  (setf (cli-command-state-agent-id state) agent-id
        (cli-command-state-session-id state) session-id
        (cli-command-state-provider-id state) provider-id
        (cli-command-state-model state) model)
  state)

(defun %dispatch-chat-command (host agent-id renderer state trimmed
                                provider-id system-prompt max-turns streaming-p)
  (let* ((parsed (parse-human-command trimmed))
         (name (getf parsed :name))
         (arguments (getf parsed :arguments)))
    (if (not (find-human-command (control-host-human-command-registry host) name))
        (progn
          (%present-command-output renderer
                                   (format nil "Unknown command /~A. Use /help." name))
          :continue)
        (let* ((result (control-host-dispatch-human-command
                        host name arguments
                        :agent-id agent-id
                        :context (list :session-id (cli-command-state-session-id state)
                                       :model (cli-command-state-model state)
                                       :permission-mode
                                       (cli-command-state-permission-mode state)
                                       :approval-policy
                                       (cli-command-state-approval-policy state))))
               (output (getf result :output)))
          (when (and output (plusp (length output)))
            (%present-command-output renderer output))
          (case (getf result :action)
            (:quit :quit)
            ((:resume :model)
             (let ((new-session (or (getf result :session-id)
                                    (cli-command-state-session-id state)))
                   (new-model (or (getf result :model)
                                  (cli-command-state-model state))))
               (handler-case
                   (progn
                     (%replace-chat-agent
                      host agent-id state provider-id new-model
                      new-session system-prompt max-turns streaming-p)
                     (when (typep renderer '<cli-tui>)
                       (cli-tui-set-status-field renderer :session new-session)
                       (cli-tui-set-status-field renderer :model new-model)))
                 (error (condition)
                   (cli-ui-write-line
                    renderer
                    (format nil "[error] Could not switch agent: ~A" condition)
                    :kind :error)))
               :continue))
            (otherwise :continue))))))

(defun %handle-chat-prompt (host agent-id renderer trimmed
                            max-turns cancel-state &key content-blocks)
  (when (typep renderer '<cli-tui>)
    (cli-ui-write-line renderer (format nil "> ~A" trimmed) :kind :user))
  (let ((summary (run-cli-agent-prompt host agent-id trimmed renderer
                                       :max-turns max-turns
                                       :cancel-state cancel-state
                                       :content-blocks content-blocks)))
    (case (getf summary :status)
      (:completed
       (cli-ui-present-final renderer (or (getf summary :final-message) "")))
      (:cancelled
       (cli-ui-write-line renderer
                          "[cancelled] run cancelled; session preserved."
                          :kind :cancelled))
      (otherwise
       (cli-ui-write-line
        renderer
        (format nil "[error] agent run failed: ~A"
                (or (getf summary :condition) (getf summary :status)))
        :kind :error)
       (unless *cli-interactive-p*
         (error 'cli-error
                :reason (format nil "Agent run failed: ~A"
                                (or (getf summary :condition)
                                    (getf summary :status)))
                :exit-code +exit-error+))))))

(defun %cli-pick-session (host)
  "Prompt for a session by number or id from HOST's durable summaries."
  (let ((summaries (control-host-session-summaries host :limit 50)))
    (when (null summaries)
      (error 'cli-error
             :reason "No sessions are available to pick."
             :exit-code +exit-not-found+))
    (loop for summary in summaries
          for index from 1
          do (format *cli-output* "~D) ~A~@[ — ~A~] (events=~D)~%"
                     index
                     (getf summary :id)
                     (getf summary :title)
                     (or (getf summary :event-count) 0)))
    (write-string "Select session [number or id]: " *cli-output*)
    (finish-output *cli-output*)
    (let ((line (read-line *cli-input* nil :eof)))
      (when (eq line :eof)
        (%usage-error "Session picker requires a selection."))
      (let ((trimmed (string-trim '(#\Space #\Tab #\Return) line)))
        (cond
          ((zerop (length trimmed))
           (%usage-error "Session picker selection is empty."))
          ((every #'digit-char-p trimmed)
           (let ((index (parse-integer trimmed)))
             (unless (<= 1 index (length summaries))
               (%usage-error (format nil "Session selection ~D is out of range." index)))
             (nth (1- index) summaries)))
          (t
           (or (find trimmed summaries :key (lambda (summary) (getf summary :id))
                     :test #'string=)
               (let ((found (control-host-session-summaries host :id trimmed :limit 1)))
                 (or (first found)
                     (error 'unknown-session :session-id trimmed))))))))))

(defun %handle-chat (profile)
  (let* ((host (%cli-host profile))
         (session-id (getf *cli-options* :session))
         (provider-id (or (%symbol-from-option (getf *cli-options* :provider-id))
                          (headless-profile-provider-id profile)))
         (model (or (getf *cli-options* :model)
                    (headless-profile-model profile)))
         (system-prompt (or (getf *cli-options* :system-prompt)
                            (headless-profile-system-prompt profile)))
         (max-turns (or (getf *cli-options* :max-turns)
                        (headless-profile-max-turns profile)))
         (streaming-p (%cli-streaming-enabled-p *cli-options*))
         (tui-p (%cli-tui-enabled-p *cli-options*))
         (agent-id "cli-agent")
         (effective-session-id nil)
         (cancel-state (make-cli-cancel-state))
         (picker-used-p (not (null (getf *cli-options* :pick-session))))
         (state nil)
         (renderer nil))
    (unless provider-id
      (error 'invalid-headless-profile
             :reason "Profile or --provider-id must specify a provider id for chat."))
    (unless (and model (stringp model) (plusp (length model)))
      (error 'invalid-headless-profile
             :reason "Profile or --model must specify a model for chat."))
    (when picker-used-p
      (setf session-id (getf (%cli-pick-session host) :id)))
    (setf effective-session-id
          (or session-id
              (format nil "cli-~D-~D" (platform-universal-time)
                      (random 1000000))))
    (setf state (make-cli-command-state
                 :host host :profile profile :agent-id agent-id
                 :session-id effective-session-id
                 :provider-id provider-id :model model
                 :permission-mode (getf *cli-options* :permission-mode)
                 :approval-policy (getf *cli-options* :approval-policy)
                 :attachments (getf *cli-options* :attach)
                 :images (getf *cli-options* :image)
                 :files (getf *cli-options* :file)))
    (install-cli-human-commands host state)
    (%create-chat-agent host agent-id provider-id model effective-session-id
                        system-prompt max-turns streaming-p
                        :title (getf *cli-options* :title))
    (let* ((runtime (headless-profile-runtime profile))
           (effective (and runtime (runtime-effective-config runtime))))
      (when runtime
        (setf *cli-workspace-root*
              (namestring (runtime-config-workspace-root
                           (runtime-config runtime)))))
      (setf renderer
            (%make-cli-renderer
             streaming-p
             :tui tui-p
             :command-names (human-command-names
                             (control-host-human-command-registry host))))
      (when (typep renderer '<cli-tui>)
        (cli-tui-set-status-field renderer :session effective-session-id)
        (cli-tui-set-status-field renderer :model model)
        (cli-tui-set-status-field renderer :permission-mode
                                  (or (getf *cli-options* :permission-mode)
                                      (and effective (getf effective :sandbox-mode))))
        (cli-tui-set-status-field renderer :approval-policy
                                  (or (getf *cli-options* :approval-policy)
                                      (and effective (getf effective :approval-policy))))
        (cli-tui-enter renderer))
      (when (getf *cli-options* :compact)
        (%cli-compact-with-events host agent-id renderer "CLI --compact option.")))
    (unwind-protect
         (call-with-cli-sigint-handler
          (lambda ()
            (block chat-loop
              (loop
                (let* ((line (%chat-prompt-read renderer))
                       (trimmed (and (not (eq line :eof))
                                     (string-trim '(#\Space #\Tab #\Return) line))))
                  (when (eq line :eof)
                    (return-from chat-loop nil))
                  (when (and (typep renderer '<cli-tui>) (stringp line))
                    (cli-tui-record-input renderer line))
                  (cond
                    ((zerop (length trimmed)) nil)
                    ((or (string-equal trimmed ":quit")
                         (string-equal trimmed ":exit")
                         (string-equal trimmed "quit"))
                     (return-from chat-loop nil))
                    ((parse-human-command trimmed)
                     (when (eq (%dispatch-chat-command
                                host agent-id renderer state trimmed
                                provider-id system-prompt max-turns streaming-p)
                               :quit)
                       (return-from chat-loop nil)))
                    (t
                     (handler-case
                         (let* ((runtime (headless-profile-runtime profile))
                                (config (runtime-config runtime)))
                           (multiple-value-bind (annotated attachments)
                               (cli-ingest-attachments
                                trimmed
                                (cli-command-state-attachments state)
                                config)
                             (multiple-value-bind (content-blocks media-records)
                                 (cli-ingest-media-attachments
                                  (runtime-attachment-store runtime)
                                  (cli-command-state-images state)
                                  (cli-command-state-files state)
                                  config)
                               (setf (cli-command-state-attachments state) nil
                                     (cli-command-state-images state) nil
                                     (cli-command-state-files state) nil)
                               (when (or attachments media-records)
                                 (%cli-emit-attachment-events
                                  host renderer
                                  (append attachments media-records)))
                               (%handle-chat-prompt host agent-id renderer
                                                    annotated max-turns cancel-state
                                                    :content-blocks content-blocks))))
                       (invalid-cli-arguments (condition)
                         (cli-ui-write-line
                          renderer
                          (format nil "[error] ~A" (cli-error-reason condition))
                          :kind :error)
                         (when *cli-json-mode-p*
                           (%cli-json-write *cli-output*
                                            (cli-json-error-envelope condition :code :usage)))))))))))
          :enabled *cli-tty-p*)
      (when renderer
        (cli-ui-stop renderer))
      (ignore-errors (control-host-unregister-agent host agent-id)))))

(defun %cli-option-present-p (options key)
  (loop for (candidate nil) on options by #'cddr
        thereis (eq candidate key)))

(defun %cli-parse-export-format (value)
  (let ((normalized (string-downcase (or value "json"))))
    (cond
      ((member normalized '("json") :test #'string=) :json)
      ((member normalized '("markdown" "md") :test #'string=) :markdown)
      (t (%usage-error (format nil "Unsupported export format ~S; expected json or markdown." value))))))

(defun %cli-export-text (result format)
  (if (eq format :json)
      (concatenate 'string (cli-json-encode (getf result :data)) (string #\Newline))
      (let ((markdown (or (getf result :markdown) "")))
        (if (and (plusp (length markdown))
                 (char= (char markdown (1- (length markdown))) #\Newline))
            markdown
            (concatenate 'string markdown (string #\Newline))))))

(defun %cli-write-file-text (path text)
  (let* ((target (merge-pathnames path))
         (parent (uiop:pathname-directory-pathname target)))
    (when parent
      (ensure-directories-exist parent))
    (with-open-file (stream target
                            :direction :output
                            :if-exists :supersede
                            :if-does-not-exist :create
                            :external-format :utf-8)
      (write-string text stream))
    (namestring (truename target))))

(defun %handle-sessions (profile options positional)
  (let* ((args (cdr positional))
         (subcommand (first args)))
    (unless subcommand
      (%usage-error "sessions requires a subcommand: list, create, resume, update, fork, export, replay, pick, query, projection, search, delete."))
    (let ((host (%cli-host profile)))
      (cond
        ((string= subcommand "list")
         (let ((data (control-host-session-summaries
                      host
                      :metadata (getf options :metadata)
                      :limit (getf options :limit))))
           (dolist (summary data) (%print-data *cli-output* summary))))
        ((string= subcommand "create")
         (let ((id (second args)))
           (%print-data *cli-output*
                        (control-host-session-create
                         host
                         :id id
                         :metadata (getf options :metadata)
                         :title (getf options :title)))))
        ((string= subcommand "resume")
         (let ((id (second args)))
           (unless id (%usage-error "sessions resume requires an id."))
           (%print-data *cli-output*
                        (control-host-session-resume host id))))
        ((string= subcommand "update")
         (let ((id (second args)))
           (unless id (%usage-error "sessions update requires an id."))
           (unless (or (%cli-option-present-p options :title)
                       (getf options :metadata))
             (%usage-error "sessions update requires --title or --metadata."))
           (%print-data
            *cli-output*
            (apply #'control-host-session-update host id
                   (append
                    (when (getf options :metadata)
                      (list :metadata (getf options :metadata)))
                    (when (%cli-option-present-p options :title)
                      (list :title (getf options :title))))))))
        ((string= subcommand "fork")
         (let ((source-id (second args))
               (new-id (third args)))
           (unless (and source-id new-id)
             (%usage-error "sessions fork requires SOURCE-ID and NEW-ID."))
           (%print-data
            *cli-output*
            (apply #'control-host-session-fork host source-id new-id
                   (append
                    (when (%cli-option-present-p options :cut-sequence)
                      (list :cut-sequence (getf options :cut-sequence)))
                    (when (getf options :metadata)
                      (list :metadata (getf options :metadata)))
                    (when (%cli-option-present-p options :title)
                      (list :title (getf options :title))))))))
        ((string= subcommand "export")
         (let ((id (second args)))
           (unless id (%usage-error "sessions export requires an id."))
           (let* ((format (%cli-parse-export-format (getf options :format)))
                  (result (apply #'control-host-session-export host id
                                 (append
                                  (list :format format)
                                  (when (%cli-option-present-p options :cut-sequence)
                                    (list :cut-sequence (getf options :cut-sequence))))))
                  (text (%cli-export-text result format)))
             (if (getf options :output)
                 (let ((written (%cli-write-file-text (getf options :output) text)))
                   (%print-data *cli-output*
                                (list :id id
                                      :format format
                                      :output written
                                      :bytes (length text))))
                 (progn
                   (write-string text *cli-output*)
                   (finish-output *cli-output*))))))
        ((string= subcommand "replay")
         (let ((id (second args)))
           (unless id (%usage-error "sessions replay requires an id."))
           (%print-data *cli-output* (control-host-session-replay host id))))
        ((string= subcommand "pick")
         (%print-data *cli-output* (%cli-pick-session host)))
        ((string= subcommand "query")
         (let ((data (control-host-session-query
                      host
                      :id (or (second args) (getf options :id))
                      :metadata (getf options :metadata)
                      :limit (getf options :limit))))
           (dolist (summary data) (%print-data *cli-output* summary))))
        ((string= subcommand "projection")
         (let ((id (second args)))
           (unless id (%usage-error "sessions projection requires an id."))
           (%print-data
            *cli-output*
            (control-host-session-projection
             host id
             :include-messages (not (null (getf options :with-messages)))
             :include-trace (not (null (getf options :with-trace)))))))
        ((string= subcommand "search")
         (let ((id (second args))
               (text (third args)))
           (unless (and id text)
             (%usage-error "sessions search requires an id and search text."))
           (let ((matches (control-host-session-search
                           host id text
                           :case-sensitive (not (null (getf options :case-sensitive)))
                           :limit (getf options :limit))))
             (dolist (match matches) (%print-data *cli-output* match)))))
        ((string= subcommand "delete")
         (let ((id (second args)))
           (unless id (%usage-error "sessions delete requires an id."))
           (%print-data *cli-output*
                        (control-host-session-delete host id))))
        (t (%usage-error (format nil "Unknown sessions subcommand ~A." subcommand)))))))

(defun %handle-export (profile positional)
  (unless (and (second positional)
               (string= (second positional) "otlp"))
    (%usage-error "export requires the `otlp` subcommand."))
  (let ((session-id (third positional))
        (endpoint (getf *cli-options* :endpoint))
        (headers (getf *cli-options* :headers))
        (signal (or (getf *cli-options* :signal) :logs)))
    (unless session-id
      (%usage-error "export otlp requires a session id."))
    (unless endpoint
      (%usage-error "export otlp requires --endpoint URL."))
    (let* ((backend (headless-profile-session-backend profile))
           (handle (open-session-handle backend session-id :mode :read)))
      (unwind-protect
           (let ((exporter (make-otlp-exporter
                            :endpoint endpoint
                            :headers headers
                            :max-records-per-request (or (getf *cli-options* :max-records) 100))))
             (%print-data *cli-output*
                          (ecase signal
                            (:logs (otlp-export-session-handle exporter handle))
                            (:traces (otlp-export-session-handle-traces exporter handle))
                            (:metrics (otlp-export-session-handle-metrics exporter handle)))))
        (session-handle-close handle)))))

(defun %cli-write-json-or-text (value formatter)
  (if *cli-json-mode-p*
      (%cli-json-write *cli-output* (cli-json-value value))
      (%print-text *cli-output* (funcall formatter value))))

(defun %cli-format-workflow-result (result)
  (with-output-to-string (stream)
    (format stream "Workflow ~A run ~A status=~A steps=~D~@[ condition=~A~]~%"
            (getf result :workflow-id) (getf result :run-id)
            (getf result :status) (length (getf result :steps))
            (getf result :condition-text))
    (when (getf result :session-id)
      (format stream "Session: ~A~%" (getf result :session-id)))
    (dolist (step (getf result :steps))
      (format stream "  - ~A [~A]~@[ output=~A~]~%"
              (getf step :step-id) (getf step :status)
              (let ((output (getf step :output-preview)))
                (and output (plusp (length output)) output))))
    (when (getf result :final-output-preview)
      (format stream "Final: ~A~%" (getf result :final-output-preview)))))

(defun %handle-orchestration (profile positional)
  (let* ((host (%cli-host profile))
         (session-id (or (second positional) (getf *cli-options* :session)))
         (result (control-host-orchestration host :session-id session-id)))
    (%cli-write-json-or-text result #'cli-format-orchestration-state))
  nil)

(defun %handle-skills (profile positional)
  (let* ((host (%cli-host profile))
         (subcommand (or (second positional) "list")))
    (cond
      ((string= subcommand "list")
       (%cli-write-json-or-text
        (control-host-orchestration host)
        (lambda (result)
          (cli-format-orchestration-report (getf result :runtime)))))
      ((string= subcommand "reload")
       (let ((result (control-host-reload-skills host)))
         (%cli-write-json-or-text
          result
          (lambda (value)
            (format nil "Skill catalog reloaded: ~{~A~^, ~}"
                    (or (getf (getf (getf value :runtime) :skills) :ids) '()))))))
      (t (%usage-error "skills supports list or reload."))))
  nil)

(defun %handle-workflows (profile positional)
  (let* ((host (%cli-host profile))
         (subcommand (or (second positional) "list"))
         (provider-id (or (%symbol-from-option (getf *cli-options* :provider-id))
                          (headless-profile-provider-id profile)))
         (model (or (getf *cli-options* :model)
                    (headless-profile-model profile))))
    (cond
      ((string= subcommand "list")
       (%cli-write-json-or-text
        (getf (getf (control-host-orchestration host) :runtime) :workflows)
        (lambda (workflows)
          (let ((definitions (getf workflows :definitions)))
            (if (null definitions)
                "(no workflows)"
                (with-output-to-string (stream)
                  (dolist (workflow definitions)
                    (format stream "~A (~D steps)~@[ — ~A~]~%"
                            (getf workflow :id)
                            (getf workflow :step-count)
                            (getf workflow :description)))))))))
      ((string= subcommand "run")
       (let ((workflow-id (third positional)))
         (unless workflow-id
           (%usage-error "workflows run requires WORKFLOW-ID."))
         (let ((result (control-host-run-workflow
                        host workflow-id
                        :input (or (getf *cli-options* :input) "")
                        :session-id (getf *cli-options* :session)
                        :provider-id provider-id
                        :model model
                        :run-id (getf *cli-options* :run-id))))
           (%cli-write-json-or-text result #'%cli-format-workflow-result))))
      ((string= subcommand "resume")
       (let ((workflow-id (third positional))
             (run-id (or (fourth positional) (getf *cli-options* :run-id)))
             (session-id (getf *cli-options* :session)))
         (unless (and workflow-id run-id)
           (%usage-error "workflows resume requires WORKFLOW-ID and RUN-ID."))
         (unless session-id
           (%usage-error "workflows resume requires --session ID."))
         (let ((result (control-host-resume-workflow
                        host workflow-id run-id
                        :session-id session-id
                        :provider-id provider-id
                        :model model)))
           (%cli-write-json-or-text result #'%cli-format-workflow-result))))
      ((string= subcommand "status")
       (let* ((session-id (or (third positional) (getf *cli-options* :session)))
              (run-id (or (fourth positional) (getf *cli-options* :run-id))))
         (unless session-id
           (%usage-error "workflows status requires SESSION-ID."))
         (let* ((result (control-host-orchestration host :session-id session-id))
                (runs (getf (getf result :state) :workflow-runs))
                (selected (if run-id
                              (remove-if-not
                               (lambda (run) (equal run-id (getf run :run-id)))
                               runs)
                              runs)))
           (%cli-write-json-or-text
            selected
            (lambda (items)
              (if (null items)
                  "(no workflow runs)"
                  (with-output-to-string (stream)
                    (dolist (run items)
                      (format stream "~A/~A [~A] next-step=~A steps=~D~%"
                              (getf run :workflow-id) (getf run :run-id)
                              (getf run :status) (getf run :next-step-index)
                              (length (getf run :step-results)))))))))))
      (t (%usage-error "workflows supports list, run, resume, or status."))))
  nil)

(defun %cli-plugin-store (profile options)
  (let* ((explicit (getf options :plugin-dir))
         (profile-dirs (headless-profile-plugin-directories profile))
         (primary (cond
                    (explicit (%resolve-profile-directory explicit (uiop:getcwd)))
                    (profile-dirs (first profile-dirs))
                    (t (default-plugin-directory))))
         (extras (if explicit
                     profile-dirs
                     (rest profile-dirs))))
    (make-plugin-store :directory primary :extra-directories extras)))

(defun %format-plugin-action (result)
  (cond
    ((getf result :removed-p)
     (format nil "Removed plugin ~A (~A)~%"
             (getf result :plugin-id) (or (getf result :path) "-")))
    ((getf result :restarted-p)
     (format nil "Plugin ~A restarted status=~A stopped=~A~%"
             (getf result :plugin-id) (getf result :status)
             (getf result :stopped-p)))
    ((getf result :reloaded-p)
     (format nil "Plugin ~A reloaded status=~A replaced=~A transaction=~A~%"
             (getf result :plugin-id) (getf result :status)
             (getf result :replaced-p) (or (getf result :transaction-status) "-")))
    (t (format-plugin-report result))))

(defun %handle-plugin (profile positional options)
  (let* ((subcommand (or (second positional) "list"))
         (store (%cli-plugin-store profile options))
         (kernel (headless-profile-kernel profile))
         (arg (third positional)))
    (cond
      ((string= subcommand "list")
       (let* ((descriptors (plugin-store-descriptors store))
              (plugins (mapcar (lambda (descriptor)
                                 (plugin-why store (plugin-descriptor-id descriptor)
                                             :kernel kernel))
                               descriptors)))
         (%cli-write-json-or-text
          (list :ok t
                :directory (namestring (plugin-store-directory store))
                :directories (mapcar #'namestring (plugin-store-directories store))
                :plugins plugins)
          #'format-plugin-report)))
      ((string= subcommand "add")
       (if (getf options :system)
           (let ((id (or (getf options :id) arg))
                 (system (getf options :system))
                 (factory (getf options :factory))
                 (description (getf options :description)))
             (unless (and id factory)
               (%usage-error "plugin add --system requires --id and --factory."))
             (let ((descriptor (plugin-install-system
                                store :id id :system system :factory factory
                                      :description description
                                      :force (getf options :force))))
               (%cli-write-json-or-text
                (append (list :ok t :installed-p t)
                        (plugin-why store (plugin-descriptor-id descriptor)
                                    :kernel kernel))
                #'format-plugin-report)))
           (progn
             (unless arg
               (%usage-error "plugin add requires a local plugin path or --system."))
             (let ((descriptor (plugin-install store arg :force (getf options :force))))
               (%cli-write-json-or-text
                (append (list :ok t :installed-p t)
                        (plugin-why store (plugin-descriptor-id descriptor)
                                    :kernel kernel))
                #'format-plugin-report)))))
      ((string= subcommand "remove")
       (unless arg (%usage-error "plugin remove requires PLUGIN-ID."))
       (let* ((removed (plugin-remove store arg))
              (result (list :ok t :removed-p t
                            :plugin-id arg
                            :path (namestring removed))))
         (%cli-write-json-or-text result #'%format-plugin-action)))
      ((string= subcommand "why")
       (unless arg (%usage-error "plugin why requires PLUGIN-ID."))
       (let ((result (plugin-why store arg :kernel kernel)))
         (%cli-write-json-or-text result #'format-plugin-report)))
      ((string= subcommand "doctor")
       (if arg
           (let* ((why (plugin-why store arg :kernel kernel))
                  (issues (mapcar (lambda (issue)
                                    (append (list :plugin-id (getf why :id)) issue))
                                  (getf why :issues)))
                  (report (list :ok (null issues)
                                :plugins (list why)
                                :issues issues)))
             (%cli-write-json-or-text report #'format-plugin-report))
           (let ((report (plugin-doctor store :kernel kernel)))
             (%cli-write-json-or-text report #'format-plugin-report))))
      ((string= subcommand "reload")
       (unless arg (%usage-error "plugin reload requires PLUGIN-ID."))
       (let ((result (append (list :ok t)
                             (plugin-reload store arg :kernel kernel))))
         (%cli-write-json-or-text result #'%format-plugin-action)))
      ((string= subcommand "restart")
       (unless arg (%usage-error "plugin restart requires PLUGIN-ID."))
       (unless kernel
         (%usage-error "plugin restart requires a profile with a kernel."))
       (let ((result (append (list :ok t)
                             (plugin-restart kernel arg))))
         (%cli-write-json-or-text result #'%format-plugin-action)))
      (t (%usage-error (format nil "plugin supports list, add, remove, why, doctor, reload, or restart; got ~A." subcommand)))))
  nil)

(defun %handle-health (profile options)
  (let* ((host (%cli-host profile))
         (diagnostics (control-host-diagnostics host))
         (runtime (headless-profile-runtime profile))
         (store (%cli-plugin-store profile options))
         (report (management-health-report
                  runtime
                  :kernel (headless-profile-kernel profile)
                  :control-diagnostics diagnostics
                  :plugin-store store
                  :composition (headless-profile-composition profile))))
    (%cli-write-json-or-text report #'format-health-report)))

(defun %format-reload-result (result)
  (with-output-to-string (stream)
    (format stream "Reload: ok=~A~%" (getf result :ok))
    (dolist (entry (getf result :results))
      (format stream "  ~A: reloaded=~A~@[ reason=~A~]~@[ error=~A~]~%"
              (getf entry :kind)
              (getf entry :reloaded-p)
              (getf entry :reason)
              (getf entry :error)))))

(defun %handle-reload (profile positional)
  (let* ((target (string-downcase (or (second positional) "all")))
         (runtime (headless-profile-runtime profile))
         (result
           (cond
             ((string= target "all")
              (runtime-reload-all runtime))
             ((string= target "skills")
              (runtime-reload-all runtime :skills t :mcp nil :lsp nil))
             ((string= target "mcp")
              (runtime-reload-all runtime :skills nil :mcp t :lsp nil))
             ((string= target "lsp")
              (runtime-reload-all runtime :skills nil :mcp nil :lsp t))
             (t (%usage-error "reload supports all, skills, mcp, or lsp.")))))
    (%cli-write-json-or-text result #'%format-reload-result)))

(defun %cli-dump-config-data (profile)
  (let* ((composition (or (headless-profile-composition profile)
                          (compose-profile :composition :headless)))
         (runtime (headless-profile-runtime profile)))
    (append (profile-composition-dump composition)
            (list :runtime (runtime-effective-config runtime)))))

(defun %cli-dump-schema-data (profile)
  (let ((base (profile-config-schema)))
    (if (and profile (headless-profile-kernel profile))
        (let ((host (%cli-host profile)))
          (append base
                  (list :kernel
                        (%cli-request host :inspect/kernel-config-schema nil
                                      :error-exit +exit-config+))))
        base)))

(defun %handle-run (profile positional)
  (let* ((args (cdr positional))
         (prompt-text
           (cond
             ((and args (null (cdr args)) (string= (first args) "-"))
              (%cli-read-stdin-all *cli-input*))
             (t (format nil "~{~A~^ ~}" args)))))
    (when (zerop (length prompt-text))
      (%usage-error "run requires a prompt (or - to read from standard input)."))
    (let* ((runtime (headless-profile-runtime profile))
           (config (runtime-config runtime)))
      (multiple-value-bind (prompt attachments)
          (cli-ingest-attachments prompt-text (getf *cli-options* :attach) config)
        (multiple-value-bind (content-blocks media-records)
            (cli-ingest-media-attachments
             (runtime-attachment-store runtime)
             (getf *cli-options* :image)
             (getf *cli-options* :file)
             config)
          (let* ((host (%cli-host profile))
                 (session-id (getf *cli-options* :session)))
            (%run-prompt profile host session-id prompt
                         :attachments (append attachments media-records)
                         :content-blocks content-blocks))))))
  nil)

(defun %handle-context (profile positional)
  (let* ((runtime (headless-profile-runtime profile))
         (provider-id (or (%symbol-from-option (getf *cli-options* :provider-id))
                          (headless-profile-provider-id profile)))
         (model (or (getf *cli-options* :model)
                    (headless-profile-model profile)))
         (model-report (runtime-model-report runtime
                                             :provider-id provider-id
                                             :model model))
         (prompt-report (runtime-prompt-report
                         runtime
                         :include-prompt (not (null (getf *cli-options* :with-prompt)))
                         :include-instructions (not (null (getf *cli-options* :with-instructions)))
                         :refresh t))
         (session-id (or (second positional) (getf *cli-options* :session)))
         (session-report nil))
    (when (getf *cli-options* :compact)
      (%usage-error "--compact is only supported for run and chat."))
    (when session-id
      (let ((host (%cli-host profile)))
        (let* ((summaries (control-host-session-summaries host :id session-id :limit 1))
               (summary (first summaries)))
          (unless summary
            (error 'unknown-session :session-id session-id))
          (let* ((projection (control-host-session-projection host session-id))
                 (handle (open-session-handle
                          (control-host-session-backend host) session-id :mode :read))
                 (estimated nil)
                 (pressure nil))
            (unwind-protect
                 (let* ((full (project-session-handle handle
                                                       :include-messages t
                                                       :include-trace nil))
                        (messages (getf full :messages))
                        (meter (make-token-meter-for-model
                                (runtime-budget-registry runtime)
                                (or model "default")))
                        (request (make-completion-request
                                  :model (or model "default")
                                  :messages messages)))
                   (setf estimated (estimate-request-tokens meter request)
                         pressure (context-budget-pressure
                                   (token-meter-budget meter) estimated)))
              (session-handle-close handle))
            (setf session-report
                  (list :id session-id
                        :title (getf summary :title)
                        :lineage (getf summary :lineage)
                        :metadata (getf summary :metadata)
                        :event-count (getf projection :event-count)
                        :message-count (getf projection :message-count)
                        :trace-length (getf projection :trace-length)
                        :token-usage (getf projection :token-usage)
                        :compaction-state (getf projection :compaction-state)
                        :estimated-tokens estimated
                        :pressure pressure))))))
    (if *cli-json-mode-p*
        (%cli-json-write
         *cli-output*
         (cli-json-value (list :model model-report
                               :prompt prompt-report
                               :session session-report)))
        (%print-text
         *cli-output*
         (cli-format-context-report nil
                                    :model-report model-report
                                    :prompt-report prompt-report
                                    :session-report session-report)))
    nil))

(defun %handle-model (profile positional)
  (let* ((runtime (headless-profile-runtime profile))
         (provider-id (or (%symbol-from-option (second positional))
                          (%symbol-from-option (getf *cli-options* :provider-id))
                          (headless-profile-provider-id profile)))
         (model (or (getf *cli-options* :model)
                    (headless-profile-model profile)))
         (report (runtime-model-report runtime
                                       :provider-id provider-id
                                       :model model)))
    (if *cli-json-mode-p*
        (%cli-json-write *cli-output* (cli-json-value report))
        (%print-text *cli-output* (cli-format-model-report report)))
    nil))

(defun %cli-append-runtime-config (profile data)
  (let ((runtime (and profile (headless-profile-runtime profile))))
    (if runtime
        (append (copy-list data)
                (list :runtime (runtime-effective-config runtime)))
        data)))

(defun %cli-append-runtime-schema (profile data)
  (let ((runtime (and profile (headless-profile-runtime profile))))
    (if runtime
        (append (copy-list data)
                (list :runtime-schema (runtime-config-schema)))
        data)))

(defun %cli-append-runtime-diagnostics (profile data &key report-p)
  (let ((runtime (and profile (headless-profile-runtime profile))))
    (if runtime
        (append (copy-list data)
                (list (if report-p :runtime-assembly :runtime)
                      (runtime-diagnostics runtime)))
        data)))

(defun %remote-method-keyword (value)
  (unless (and (stringp value) (plusp (length value)))
    (%usage-error "remote request requires a METHOD name."))
  (intern (string-upcase value) :keyword))

(defun %remote-read-params (pathname)
  (unless pathname
    (return-from %remote-read-params nil))
  (handler-case
      (read-safe-profile-file pathname)
    (error (condition)
      (%usage-error (format nil "Could not read --params-file ~A: ~A" pathname condition)))))

(defun %remote-print-error (condition)
  (when *cli-json-mode-p*
    (%cli-json-write *cli-output*
                     (list :error (list :code (control-protocol-error-code condition)
                                        :message (control-protocol-error-reason condition)))))
  (format *cli-error-output* "lisp-harness: ~A~%" condition)
  (finish-output *cli-error-output*))

(defun %handle-remote (options positional)
  (let* ((command (second positional))
         (port (getf options :remote-port))
         (host (or (getf options :remote-host) "127.0.0.1"))
         (token (or (getf options :auth-token)
                    (uiop:getenv "LISP_HARNESS_CONTROL_TOKEN"))))
    (unless command
      (%usage-error "remote requires a subcommand: ping, capabilities, snapshot, follow, approvals, questions, or request."))
    (unless port
      (%usage-error "remote requires --remote-port PORT."))
    (unless (and token (plusp (length token)))
      (%usage-error "remote requires --auth-token or LISP_HARNESS_CONTROL_TOKEN."))
    (when (and (string= command "request") (null (third positional)))
      (%usage-error "remote request requires a METHOD name."))
    (when (and (not (string= command "request")) (third positional))
      (%usage-error (format nil "remote ~A does not accept extra arguments." command)))
    (let ((client (connect-control-socket-client :host host :port port :token token)))
      (unwind-protect
           (handler-case
               (let ((result
                       (cond
                         ((string= command "ping")
                          (control-client-ping client))
                         ((string= command "capabilities")
                          (control-client-capabilities client))
                         ((string= command "snapshot")
                          (control-client-snapshot client))
                         ((string= command "follow")
                          (control-client-follow
                           client
                           :after (getf options :after)
                           :limit (getf options :limit)))
                         ((string= command "approvals")
                          (control-client-call
                           client :approval/list
                           :params (list :pending-only
                                         (not (null (getf options :pending-only))))))
                         ((string= command "questions")
                          (control-client-call
                           client :question/list
                           :params (list :pending-only
                                         (not (null (getf options :pending-only))))))
                         ((string= command "request")
                          (control-client-call
                           client (%remote-method-keyword (third positional))
                           :params (%remote-read-params (getf options :params-file))))
                         (t
                          (%usage-error
                           (format nil "Unknown remote subcommand ~A; expected ping, capabilities, snapshot, follow, approvals, questions, or request."
                                   command))))))
                 (%print-data *cli-output* result)
                 +exit-ok+)
             (control-remote-error (condition)
               (%remote-print-error condition)
               (let ((code (control-protocol-error-code condition)))
                 (cond
                   ((member code '(:not-found :unknown-approval :unknown-question :no-host)
                            :test #'eq)
                    +exit-not-found+)
                   ((member code '(:invalid-request :unsupported-version :unknown-method
                                   :invalid-cursor :resync-required)
                            :test #'eq)
                    +exit-usage+)
                   (t +exit-error+))))
             (control-client-transport-error (condition)
               (%remote-print-error condition)
               +exit-error+))
        (control-client-close client)))))

(defun %dispatch-cli-command (positional options)
  (let ((*cli-options* options))
    (when (or (getf options :dump-config)
              (getf options :dump-config-schema)
              (getf options :dump-default-config))
      (let ((data
              (cond
                ((getf options :dump-default-config)
                 (default-profile-config-dump
                  :composition (or (getf options :composition) :headless)))
                ((getf options :dump-config-schema)
                 (let ((profile (and (or (getf options :profile) *cli-profile-override*)
                                     (%resolve-cli-profile options *cli-profile-override*))))
                   (%cli-dump-schema-data profile)))
                (t
                 (let ((profile (%resolve-cli-profile options *cli-profile-override*)))
                   (%cli-dump-config-data profile))))))
        (%print-data *cli-output* data)
        (return-from %dispatch-cli-command +exit-ok+)))
    (unless positional
      (when (getf options :help)
        (%print-text *cli-output* (cli-usage))
        (return-from %dispatch-cli-command +exit-ok+))
      (when (getf options :version)
        (%print-text *cli-output*
                     (format nil "lisp-harness ~A (control protocol v1, release ~A)" +cli-version+ +lisp-harness-release+))
        (return-from %dispatch-cli-command +exit-ok+))
      (%usage-error "No command specified. Use `help` for usage."))
    (let ((command (first positional)))
      (cond
        ((or (string= command "help") (string= command "--help"))
         (%print-text *cli-output* (cli-usage))
         +exit-ok+)
        ((or (string= command "version") (string= command "--version"))
         (%print-text *cli-output*
                      (format nil "lisp-harness ~A (control protocol v1, release ~A)" +cli-version+ +lisp-harness-release+))
         +exit-ok+)
        ((string= command "serve")
         (when (> (length positional) 2)
           (%usage-error "serve accepts at most one transport: control, socket, acp, or sdk."))
         (let* ((mode (or (second positional) "control"))
                (profile (%resolve-cli-profile options *cli-profile-override*))
                (host (%cli-host profile
                                 :require-auth
                                 (member mode '("control" "sexp" "socket") :test #'string=))))
           (cond
             ((member mode '("control" "sexp") :test #'string=)
              (control-serve-stream host :input *cli-input* :output *cli-output*))
             ((string= mode "socket")
              (let* ((port (or (getf options :port) 0))
                     (server (start-control-socket-server host :port port)))
                (unwind-protect
                     (progn
                       (format *cli-output*
                               "lisp-harness control socket listening on 127.0.0.1:~D~%"
                               (control-socket-server-port server))
                       (finish-output *cli-output*)
                       (loop while (control-socket-server-running-p server)
                             do (platform-sleep 0.2)))
                  (stop-control-socket-server server))))
             ((string= mode "acp")
              (acp-serve-stream
               (make-acp-server :host host
                                :provider-id (headless-profile-provider-id profile)
                                :model (headless-profile-model profile)
                                :system-prompt (headless-profile-system-prompt profile)
                                :max-turns (headless-profile-max-turns profile))
               :input *cli-input* :output *cli-output*))
             ((string= mode "sdk")
              (sdk-serve-stream
               (make-sdk-server :host host)
               :input *cli-input* :output *cli-output*))
             (t
              (%usage-error (format nil "Unknown serve transport ~A; expected control, socket, acp, or sdk." mode)))))
         +exit-ok+)
        ((string= command "remote")
         (%handle-remote options positional))
        ((string= command "snapshot")
         (let* ((profile (%resolve-cli-profile options *cli-profile-override*))
                (host (%cli-host profile)))
           (%print-data *cli-output* (control-host-snapshot host)))
         +exit-ok+)
        ((string= command "capabilities")
         (let* ((profile (%resolve-cli-profile options *cli-profile-override*))
                (host (%cli-host profile)))
           (%print-data *cli-output* (control-host-capabilities host)))
         +exit-ok+)
        ((string= command "follow")
         (let* ((profile (%resolve-cli-profile options *cli-profile-override*))
                (host (%cli-host profile))
                (result (control-host-follow
                         host
                         :after (or (getf options :after) 0)
                         :limit (or (getf options :limit) 64))))
           (%print-data *cli-output* result))
         +exit-ok+)
        ((string= command "approvals")
         (let* ((profile (%resolve-cli-profile options *cli-profile-override*))
                (host (%cli-host profile)))
           (%print-data *cli-output*
                        (control-host-approvals
                         host
                         :pending-only (not (null (getf options :pending-only))))))
         +exit-ok+)
        ((string= command "questions")
         (let* ((profile (%resolve-cli-profile options *cli-profile-override*))
                (host (%cli-host profile)))
           (%print-data *cli-output*
                        (control-host-questions
                         host
                         :pending-only (not (null (getf options :pending-only))))))
         +exit-ok+)
        ((string= command "sessions")
         (let* ((profile (%resolve-cli-profile options *cli-profile-override*))
                (*cli-output* *cli-output*))
           (%handle-sessions profile options positional))
         +exit-ok+)
        ((string= command "config")
         (unless (and (second positional) (string= (second positional) "dump"))
           (%usage-error "config requires the `dump` subcommand."))
         (let* ((profile (%resolve-cli-profile options *cli-profile-override*))
                (host (%cli-host profile))
                (result (%cli-request host :inspect/kernel-config nil
                                      :error-exit +exit-config+)))
           (%print-data *cli-output*
                        (%cli-append-runtime-config profile result)))
         +exit-ok+)
        ((string= command "schema")
         (unless (and (second positional) (string= (second positional) "dump"))
           (%usage-error "schema requires the `dump` subcommand."))
         (let* ((profile (%resolve-cli-profile options *cli-profile-override*))
                (host (%cli-host profile))
                (result (%cli-request host :inspect/kernel-config-schema nil
                                      :error-exit +exit-config+)))
           (%print-data *cli-output*
                        (%cli-append-runtime-schema profile result)))
         +exit-ok+)
        ((string= command "diagnostics")
         (let* ((profile (%resolve-cli-profile options *cli-profile-override*))
                (host (%cli-host profile))
                (report-p (and (second positional)
                               (string= (second positional) "report")))
                (result (%cli-request host (if report-p
                                               :diagnostics/report
                                               :diagnostics)
                                      nil
                                      :error-exit +exit-config+)))
           (%print-data *cli-output*
                        (%cli-append-runtime-diagnostics
                         profile result :report-p report-p)))
         +exit-ok+)
        ((string= command "errors")
         (%print-data *cli-output* (control-error-code-reference))
         +exit-ok+)
        ((string= command "context")
         (let ((profile (%resolve-cli-profile options *cli-profile-override*)))
           (%handle-context profile positional))
         +exit-ok+)
        ((string= command "model")
         (let ((profile (%resolve-cli-profile options *cli-profile-override*)))
           (%handle-model profile positional))
         +exit-ok+)
        ((string= command "orchestration")
         (let ((profile (%resolve-cli-profile options *cli-profile-override*)))
           (%handle-orchestration profile positional))
         +exit-ok+)
        ((string= command "skills")
         (let ((profile (%resolve-cli-profile options *cli-profile-override*)))
           (%handle-skills profile positional))
         +exit-ok+)
        ((string= command "workflows")
         (let ((profile (%resolve-cli-profile options *cli-profile-override*)))
           (%handle-workflows profile positional))
         +exit-ok+)
        ((string= command "plugin")
         (let ((profile (%resolve-cli-profile options *cli-profile-override*)))
           (%handle-plugin profile positional options))
         +exit-ok+)
        ((string= command "health")
         (let ((profile (%resolve-cli-profile options *cli-profile-override*)))
           (%handle-health profile options))
         +exit-ok+)
        ((string= command "reload")
         (let ((profile (%resolve-cli-profile options *cli-profile-override*)))
           (%handle-reload profile positional))
         +exit-ok+)
        ((string= command "run")
         (let ((profile (%resolve-cli-profile options *cli-profile-override*)))
           (%handle-run profile positional))
         +exit-ok+)
        ((string= command "chat")
         (let ((profile (%resolve-cli-profile options *cli-profile-override*)))
           (%handle-chat profile))
         +exit-ok+)
        ((string= command "export")
         (let ((profile (%resolve-cli-profile options *cli-profile-override*)))
           (%handle-export profile positional))
         +exit-ok+)
        (t (%usage-error (format nil "Unknown command ~A. Use `help` for usage." command)))))))

(defun run-cli (arguments &key (input *standard-input*) (output *standard-output*)
                              (error-output *error-output*) profile
                              (interactive-p nil interactive-p-supplied-p)
                              on-event)
  "Run CLI ARGUMENTS and return an exit code without terminating the process."
  (let ((*cli-input* input)
        (*cli-output* output)
        (*cli-error-output* error-output)
        (*cli-profile-override* profile)
        (*cli-owned-runtimes* nil)
        (*cli-track-runtimes-p* t)
        (*cli-workspace-root* nil)
        (*cli-json-mode-p*
          (and (listp arguments)
               (member "--json" arguments :test #'string=)
               t))
        (*cli-interactive-p*
          (if interactive-p-supplied-p
              (not (null interactive-p))
              (and (%stream-tty-p input) (%stream-tty-p output))))
        (*cli-tty-p* (and (%stream-tty-p input) (%stream-tty-p output)))
        (*cli-on-event* on-event))
    (unwind-protect
         (handler-case
             (multiple-value-bind (positional options)
                 (%parse-cli-arguments arguments)
               (%dispatch-cli-command positional options))
           (invalid-cli-arguments (condition)
             (when *cli-json-mode-p*
               (%cli-json-write output (cli-json-error-envelope condition :code :usage)))
             (format error-output "lisp-harness: ~A~%" (cli-error-reason condition))
             (finish-output error-output)
             (cli-error-exit-code condition))
           (invalid-headless-profile (condition)
             (when *cli-json-mode-p*
               (%cli-json-write output (cli-json-error-envelope condition :code :config)))
             (format error-output "lisp-harness: ~A~%" (cli-error-reason condition))
             (finish-output error-output)
             (cli-error-exit-code condition))
           (cli-error (condition)
             (when *cli-json-mode-p*
               (%cli-json-write output (cli-json-error-envelope condition :code :error)))
             (format error-output "lisp-harness: ~A~%" (cli-error-reason condition))
             (finish-output error-output)
             (cli-error-exit-code condition))
           (unknown-session (condition)
             (when *cli-json-mode-p*
               (%cli-json-write output (cli-json-error-envelope condition :code :not-found)))
             (format error-output "lisp-harness: ~A~%" condition)
             (finish-output error-output)
             +exit-not-found+)
           (harness-error (condition)
             (when *cli-json-mode-p*
               (%cli-json-write output (cli-json-error-envelope condition :code :error)))
             (format error-output "lisp-harness: ~A~%" condition)
             (finish-output error-output)
             +exit-error+)
           (error (condition)
             (when *cli-json-mode-p*
               (%cli-json-write output (cli-json-error-envelope condition :code :error)))
             (format error-output "lisp-harness: unexpected error: ~A~%" condition)
             (finish-output error-output)
             +exit-error+))
      (dolist (runtime *cli-owned-runtimes*)
        (ignore-errors (runtime-close runtime))))))

(defun cli-main (&optional arguments)
  "Run the CLI with ARGUMENTS (defaulting to process command-line arguments)."
  (let ((args (or arguments (uiop:command-line-arguments))))
    (when (and args (string= (first args) "--"))
      (setf args (rest args)))
    (uiop:quit (run-cli args))))
