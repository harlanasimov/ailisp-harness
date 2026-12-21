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
  lisp-harness [--profile FILE] [--session-dir DIR] [--auth-token TOKEN] serve
  lisp-harness [--profile FILE] [--session-dir DIR] snapshot
  lisp-harness [--profile FILE] [--session-dir DIR] capabilities
  lisp-harness [--profile FILE] [--session-dir DIR] follow [--after N] [--limit N]
  lisp-harness [--profile FILE] [--session-dir DIR] approvals [--pending-only]
  lisp-harness [--profile FILE] [--session-dir DIR] questions [--pending-only]
  lisp-harness [--profile FILE] [--session-dir DIR] sessions list [--metadata k=v]
  lisp-harness [--profile FILE] [--session-dir DIR] sessions create [ID] [--metadata k=v]
  lisp-harness [--profile FILE] [--session-dir DIR] sessions resume ID
  lisp-harness [--profile FILE] [--session-dir DIR] sessions query [--id ID] [--metadata k=v] [--limit N]
  lisp-harness [--profile FILE] [--session-dir DIR] sessions projection ID [--with-messages] [--with-trace]
  lisp-harness [--profile FILE] [--session-dir DIR] sessions search ID TEXT [--case-sensitive] [--limit N]
  lisp-harness [--profile FILE] [--session-dir DIR] sessions delete ID
  lisp-harness [--profile FILE] config dump
  lisp-harness [--profile FILE] schema dump
  lisp-harness [--profile FILE] diagnostics [report]
  lisp-harness errors
  lisp-harness [--profile FILE] run [--session ID] [--stream|--no-stream] PROMPT...
  lisp-harness [--profile FILE] chat [--session ID] [--tui|--plain] [--stream|--no-stream]
  lisp-harness [--profile FILE] export otlp SESSION-ID --endpoint URL [--header K=V] [--max-records N]

Options:
  --profile FILE       Load a safe S-expression headless profile.
  --session-dir DIR    Override durable session directory (file backend).
  --auth-token TOKEN   Local control token (or LISP_HARNESS_CONTROL_TOKEN).
  --session ID         Session id for run/chat (default generated).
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
  --endpoint URL       OTLP/HTTP log endpoint for export otlp.
  --header K=V         Repeatable OTLP HTTP header.
  --max-records N      Maximum OTLP log records per export request.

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
                 ((member arg '("--profile" "--session-dir" "--auth-token"
                                "--session" "--metadata" "--limit" "--after"
                                "--id" "--provider-id" "--model" "--system-prompt"
                                "--max-turns" "--request-id" "--endpoint"
                                "--header" "--max-records" "--permission-mode"
                                "--approval-policy" "--add-dir")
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
                      (t
                       (setf (getf options
                                   (intern (string-upcase (subseq arg 2)) :keyword))
                             value)))))
                 ((and (plusp (length arg)) (char= (char arg 0) #\-))
                  (%usage-error (format nil "Unknown CLI option ~A." arg)))
                 (t (push arg positional)))))
    (when (and (getf options :stream) (getf options :no-stream))
      (%usage-error "Options --stream and --no-stream cannot be combined."))
    (when (and (getf options :tui) (getf options :plain))
      (%usage-error "Options --tui and --plain cannot be combined."))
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
   :path (headless-profile-path profile)))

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
           (cond
             (supplied-profile supplied-profile)
             (profile-path
              (load-headless-profile profile-path
                                    :session-directory session-dir))
             (t
              (make-headless-profile :id "cli"
                                     :session-backend (%resolve-cli-session-backend session-dir)
                                     :auth-token auth-token
                                     :provider-id provider-id
                                     :model model
                                     :system-prompt system-prompt
                                     :max-turns (or max-turns 8)))))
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
  (if tui
      (make-cli-tui :input *cli-input*
                    :output *cli-output*
                    :error-output *cli-error-output*
                    :streaming-p streaming-p
                    :interactive-p *cli-interactive-p*
                    :tty-p *cli-tty-p*
                    :on-event *cli-on-event*
                    :command-names command-names)
      (make-cli-event-renderer
       :input *cli-input*
       :output *cli-output*
       :error-output *cli-error-output*
       :streaming-p streaming-p
       :interactive-p *cli-interactive-p*
       :tty-p *cli-tty-p*
       :on-event *cli-on-event*)))

(defun %run-prompt (profile host session-id prompt)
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
                 (format nil "cli-~D-~D" (get-universal-time)
                         (random 1000000))))
           (renderer (%make-cli-renderer streaming-p))
           (cancel-state (make-cli-cancel-state)))
      (control-host-create-agent host
                                 :id agent-id
                                 :provider-id provider-id
                                 :model model
                                 :session-id effective-session-id
                                 :system-prompt system-prompt
                                 :max-turns max-turns
                                 :streaming-p streaming-p)
      (unwind-protect
           (call-with-cli-sigint-handler
            (lambda ()
              (let ((summary
                      (run-cli-agent-prompt host agent-id prompt renderer
                                            :max-turns max-turns
                                            :cancel-state cancel-state)))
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
                          system-prompt max-turns streaming-p)
  (control-host-create-agent host
                             :id agent-id
                             :provider-id provider-id
                             :model model
                             :session-id session-id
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
                            max-turns cancel-state)
  (when (typep renderer '<cli-tui>)
    (cli-ui-write-line renderer (format nil "> ~A" trimmed) :kind :user))
  (let ((summary (run-cli-agent-prompt host agent-id trimmed renderer
                                       :max-turns max-turns
                                       :cancel-state cancel-state)))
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
         (effective-session-id (or session-id
                                   (format nil "cli-~D-~D" (get-universal-time)
                                           (random 1000000))))
         (cancel-state (make-cli-cancel-state))
         (state nil)
         (renderer nil))
    (unless provider-id
      (error 'invalid-headless-profile
             :reason "Profile or --provider-id must specify a provider id for chat."))
    (unless (and model (stringp model) (plusp (length model)))
      (error 'invalid-headless-profile
             :reason "Profile or --model must specify a model for chat."))
    (setf state (make-cli-command-state
                 :host host :profile profile :agent-id agent-id
                 :session-id effective-session-id
                 :provider-id provider-id :model model
                 :permission-mode (getf *cli-options* :permission-mode)
                 :approval-policy (getf *cli-options* :approval-policy)))
    (install-cli-human-commands host state)
    (%create-chat-agent host agent-id provider-id model effective-session-id
                        system-prompt max-turns streaming-p)
    (let* ((runtime (headless-profile-runtime profile))
           (effective (and runtime (runtime-effective-config runtime))))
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
        (cli-tui-enter renderer)))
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
                     (%handle-chat-prompt host agent-id renderer
                                          trimmed max-turns cancel-state)))))))
          :enabled *cli-tty-p*)
      (when renderer
        (cli-ui-stop renderer))
      (ignore-errors (control-host-unregister-agent host agent-id)))))

(defun %handle-sessions (profile options positional)
  (let* ((args (cdr positional))
         (subcommand (first args)))
    (unless subcommand
      (%usage-error "sessions requires a subcommand: list, create, resume, query, delete."))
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
                         :metadata (getf options :metadata)))))
        ((string= subcommand "resume")
         (let ((id (second args)))
           (unless id (%usage-error "sessions resume requires an id."))
           (%print-data *cli-output*
                        (control-host-session-resume host id))))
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
        (headers (getf *cli-options* :headers)))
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
                          (otlp-export-session-handle exporter handle)))
        (session-handle-close handle)))))

(defun %handle-run (profile positional)
  (let ((prompt (format nil "~{~A~^ ~}" (cdr positional))))
    (when (zerop (length prompt))
      (%usage-error "run requires a prompt."))
    (let* ((host (%cli-host profile))
           (session-id (getf *cli-options* :session)))
      (%run-prompt profile host session-id prompt)
      nil)))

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

(defun %dispatch-cli-command (positional options)
  (let ((*cli-options* options))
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
         (let* ((profile (%resolve-cli-profile options *cli-profile-override*))
                (host (%cli-host profile :require-auth t)))
           (control-serve-stream host :input *cli-input* :output *cli-output*))
         +exit-ok+)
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
             (format error-output "lisp-harness: ~A~%" (cli-error-reason condition))
             (finish-output error-output)
             (cli-error-exit-code condition))
           (invalid-headless-profile (condition)
             (format error-output "lisp-harness: ~A~%" (cli-error-reason condition))
             (finish-output error-output)
             (cli-error-exit-code condition))
           (cli-error (condition)
             (format error-output "lisp-harness: ~A~%" (cli-error-reason condition))
             (finish-output error-output)
             (cli-error-exit-code condition))
           (unknown-session (condition)
             (format error-output "lisp-harness: ~A~%" condition)
             (finish-output error-output)
             +exit-not-found+)
           (harness-error (condition)
             (format error-output "lisp-harness: ~A~%" condition)
             (finish-output error-output)
             +exit-error+)
           (error (condition)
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
