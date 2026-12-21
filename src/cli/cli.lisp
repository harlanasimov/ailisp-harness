(in-package #:lisp-harness.cli)

(defvar *cli-options* nil)
(defvar *cli-profile-override* nil)
(defvar *cli-input* nil)
(defvar *cli-output* nil)
(defvar *cli-error-output* nil)
(defvar *cli-owned-runtimes* nil)
(defvar *cli-track-runtimes-p* nil)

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
  lisp-harness [--profile FILE] run [--session ID] PROMPT...
  lisp-harness [--profile FILE] chat [--session ID]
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
                 ((member arg '("--profile" "--session-dir" "--auth-token"
                                "--session" "--metadata" "--limit" "--after"
                                "--id" "--provider-id" "--model" "--system-prompt"
                                "--max-turns" "--request-id" "--endpoint"
                                "--header" "--max-records")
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
                      (t
                       (setf (getf options
                                   (intern (string-upcase (subseq arg 2)) :keyword))
                             value)))))
                 ((and (plusp (length arg)) (char= (char arg 0) #\-))
                  (%usage-error (format nil "Unknown CLI option ~A." arg)))
                 (t (push arg positional)))))
    (values (nreverse positional) options)))

(defun %symbol-from-option (value)
  (and value (intern (string-upcase value) :keyword)))

(defun %resolve-cli-session-backend (session-directory)
  (if session-directory
      (make-file-session-backend
       :directory (%resolve-profile-directory session-directory (uiop:getcwd)))
      (make-memory-session-backend)))

(defun %resolve-cli-profile (options supplied-profile)
  (let* ((profile-path (getf options :profile))
         (session-dir (getf options :session-dir))
         (provider-id (%symbol-from-option (getf options :provider-id)))
         (model (getf options :model))
         (system-prompt (getf options :system-prompt))
         (max-turns (getf options :max-turns))
         (auth-token (or (getf options :auth-token)
                         (uiop:getenv "LISP_HARNESS_CONTROL_TOKEN"))))
    (cond
      (supplied-profile supplied-profile)
      (profile-path
       (let ((profile (load-headless-profile profile-path
                                             :session-directory session-dir)))
         (%track-owned-runtime
          (if (or provider-id model system-prompt max-turns auth-token)
              (make-headless-profile
               :id (headless-profile-id profile)
               :context (headless-profile-context profile)
               :kernel (headless-profile-kernel profile)
               :plane (headless-profile-plane profile)
               :session-backend (headless-profile-session-backend profile)
               :runtime (headless-profile-runtime profile)
               :auth-token (or auth-token (headless-profile-auth-token profile))
               :provider-id (or provider-id (headless-profile-provider-id profile))
               :model (or model (headless-profile-model profile))
               :system-prompt (or system-prompt (headless-profile-system-prompt profile))
               :max-turns (or max-turns (headless-profile-max-turns profile))
               :path (headless-profile-path profile))
              profile))))
      (t
       (%track-owned-runtime
        (make-headless-profile :id "cli"
                               :session-backend (%resolve-cli-session-backend session-dir)
                               :auth-token auth-token
                               :provider-id provider-id
                               :model model
                               :system-prompt system-prompt
                               :max-turns (or max-turns 8)))))))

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

(defun %run-prompt (profile host session-id prompt)
  (let ((provider-id (or (%symbol-from-option (getf *cli-options* :provider-id))
                         (headless-profile-provider-id profile)))
        (model (or (getf *cli-options* :model)
                   (headless-profile-model profile)))
        (system-prompt (or (getf *cli-options* :system-prompt)
                           (headless-profile-system-prompt profile)))
        (max-turns (or (getf *cli-options* :max-turns)
                       (headless-profile-max-turns profile))))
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
                         (random 1000000)))))
      (control-host-create-agent host
                                 :id agent-id
                                 :provider-id provider-id
                                 :model model
                                 :session-id effective-session-id
                                 :system-prompt system-prompt
                                 :max-turns max-turns)
      (unwind-protect
           (let ((summary (control-host-prompt host agent-id prompt :wait t)))
             (case (getf summary :status)
               (:completed
                (values (or (getf summary :final-message) "") effective-session-id))
               (:cancelled
                (error 'cli-error
                       :reason "Agent run was cancelled."
                       :exit-code +exit-error+))
               (otherwise
                (error 'cli-error
                       :reason (format nil "Agent run failed: ~A"
                                       (or (getf summary :condition)
                                           (getf summary :status)))
                       :exit-code +exit-error+))))
        (ignore-errors (control-host-unregister-agent host agent-id))))))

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
      (multiple-value-bind (final-message ignored-session-id)
          (%run-prompt profile host session-id prompt)
        (declare (ignore ignored-session-id))
        (%print-text *cli-output* final-message)))))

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
         (agent-id "cli-agent")
         (effective-session-id
           (or session-id
               (format nil "cli-~D-~D" (get-universal-time)
                       (random 1000000)))))
    (unless provider-id
      (error 'invalid-headless-profile
             :reason "Profile or --provider-id must specify a provider id for chat."))
    (unless (and model (stringp model) (plusp (length model)))
      (error 'invalid-headless-profile
             :reason "Profile or --model must specify a model for chat."))
    (control-host-create-agent host
                               :id agent-id
                               :provider-id provider-id
                               :model model
                               :session-id effective-session-id
                               :system-prompt system-prompt
                               :max-turns max-turns)
    (unwind-protect
         (loop
           (let ((line (read-line *cli-input* nil :eof)))
             (when (eq line :eof)
               (return))
             (let ((trimmed (string-trim '(#\Space #\Tab #\Return) line)))
               (cond
                 ((zerop (length trimmed)) nil)
                 ((or (string-equal trimmed ":quit")
                      (string-equal trimmed ":exit")
                      (string-equal trimmed "quit"))
                  (return))
                 (t
                  (let ((summary (control-host-prompt host agent-id trimmed :wait t)))
                    (if (eq (getf summary :status) :completed)
                        (%print-text *cli-output*
                                     (or (getf summary :final-message) ""))
                        (error 'cli-error
                               :reason (format nil "Agent run failed: ~A"
                                               (or (getf summary :condition)
                                                   (getf summary :status)))
                               :exit-code +exit-error+))))))))
      (ignore-errors (control-host-unregister-agent host agent-id)))))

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
                              (error-output *error-output*) profile)
  "Run CLI ARGUMENTS and return an exit code without terminating the process."
  (let ((*cli-input* input)
        (*cli-output* output)
        (*cli-error-output* error-output)
        (*cli-profile-override* profile)
        (*cli-owned-runtimes* nil)
        (*cli-track-runtimes-p* t))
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
