(in-package #:ailh-cli)

;;; Clingon option definitions, normalization, and validation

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

(defun %parse-signal-option (value)
  (let ((signal (string-downcase value)))
    (unless (member signal '("logs" "traces" "metrics") :test #'string=)
      (%usage-error (format nil "--signal must be logs, traces, or metrics, got ~S." value)))
    (intern (string-upcase signal) :keyword)))

(defun %parse-port-option (value)
  (let ((port (parse-integer value :junk-allowed t)))
    (unless (and port (<= 0 port 65535))
      (%usage-error (format nil "--port must be an integer from 0 to 65535, got ~S." value)))
    port))

(defun %parse-remote-port-option (value)
  (let ((port (parse-integer value :junk-allowed t)))
    (unless (and port (<= 1 port 65535))
      (%usage-error (format nil "--remote-port must be an integer from 1 to 65535, got ~S." value)))
    port))

(defun %require-non-empty (value message)
  (when (zerop (length value))
    (%usage-error message))
  value)

(defun %cli-option-specifications ()
  "Return the option specifications shared by CLI definitions and normalization."
  (list
   ;; Flags
   (list :long-name "pending-only" :key :pending-only :kind :flag
         :description "Filter approvals/questions to pending items.")
   (list :long-name "with-messages" :key :with-messages :kind :flag
         :description "Include normalized messages in session projection output.")
   (list :long-name "with-trace" :key :with-trace :kind :flag
         :description "Include normalized trace steps in session projection output.")
   (list :long-name "case-sensitive" :key :case-sensitive :kind :flag
         :description "Make session event search case-sensitive.")
   (list :long-name "stream" :key :stream :kind :flag
         :description "Stream assistant/tool events even on non-TTY streams.")
   (list :long-name "no-stream" :key :no-stream :kind :flag
         :description "Disable streaming and print only the final message.")
   (list :long-name "tui" :key :tui :kind :flag
         :description "Use the full-screen TUI facade for chat.")
   (list :long-name "plain" :key :plain :kind :flag
         :description "Use the line-oriented streaming REPL for chat.")
   (list :long-name "json" :key :json :kind :flag
         :description "Emit JSON output or versioned NDJSON events.")
   (list :long-name "compact" :key :compact :kind :flag
         :description "Compact the session context before the first prompt.")
   (list :long-name "pick-session" :key :pick-session :kind :flag
         :description "Prompt interactively to choose an existing session.")
   (list :long-name "continue" :key :continue :kind :flag
         :description "Continue the most recently active durable session.")
   (list :long-name "with-prompt" :key :with-prompt :kind :flag
         :description "Include assembled prompt text in context output.")
   (list :long-name "with-instructions" :key :with-instructions :kind :flag
         :description "Include workspace instruction content in context output.")
   (list :long-name "dump-config" :key :dump-config :kind :flag
         :description "Print composed profile layers, effective config, runtime config, and plugin tree.")
   (list :long-name "dump-config-schema" :key :dump-config-schema :kind :flag
         :description "Print the configuration schema.")
   (list :long-name "dump-default-config" :key :dump-default-config :kind :flag
         :description "Print the shipped default profile composition dump.")
   (list :long-name "discover-profile" :key :discover-profile :kind :flag
         :description "Load the default profile when --profile is omitted.")
   (list :long-name "force" :key :force :kind :flag
         :description "Overwrite an existing plugin directory.")
   (list :long-name "refresh" :key :refresh :kind :flag
         :description "Query the provider remote models endpoint.")
   (list :long-name "offline" :key :offline :kind :flag
         :description "Use the configured model catalog only.")
   ;; Value options
   (list :long-name "profile" :key :profile :kind :string
         :description "Load a safe S-expression headless profile.")
   (list :long-name "session-dir" :key :session-dir :kind :string
         :description "Override durable session directory.")
   (list :long-name "auth-token" :key :auth-token :kind :string
         :description "Local control token.")
   (list :long-name "session" :key :session :kind :string
         :description "Session id for run/chat or other commands.")
   (list :long-name "id" :key :id :kind :string
         :description "Identifier option.")
   (list :long-name "provider-id" :key :provider-id :kind :string
         :description "Override profile provider id.")
   (list :long-name "model" :key :model :kind :string
         :description "Override profile model.")
   (list :long-name "system-prompt" :key :system-prompt :kind :string
         :description "Override profile system prompt.")
   (list :long-name "max-turns" :key :max-turns :kind :string
         :description "Override profile max turns.")
   (list :long-name "request-id" :key :request-id :kind :string
         :description "Request identifier.")
   (list :long-name "endpoint" :key :endpoint :kind :string
         :description "OTLP/HTTP log endpoint URL.")
   (list :long-name "title" :key :title :kind :string
         :description "Title for a created, updated, or forked session.")
   (list :long-name "format" :key :format :kind :string
         :description "Export format: json or markdown.")
   (list :long-name "cut-sequence" :key :cut-sequence :kind :string
         :description "Export/fork cut at event sequence N.")
   (list :long-name "output" :key :output :kind :string
         :description "Write exported transcript to FILE.")
   (list :long-name "input" :key :input :kind :string
         :description "Input text for workflows run.")
   (list :long-name "run-id" :key :run-id :kind :string
         :description "Workflow run id.")
   (list :long-name "composition" :key :composition :kind :string
         :description "Shipped profile composition: headless, tui, serve.")
   (list :long-name "plugin-dir" :key :plugin-dir :kind :string
         :description "Local plugin store directory.")
   (list :long-name "system" :key :system :kind :string
         :description "Existing ASDF system for plugin add.")
   (list :long-name "factory" :key :factory :kind :string
         :description "Factory function for plugin add.")
   (list :long-name "description" :key :description :kind :string
         :description "Optional description for plugin add.")
   (list :long-name "port" :key :port :kind :string
         :description "Loopback control socket port.")
   (list :long-name "remote-host" :key :remote-host :kind :string
         :description "Loopback control host.")
   (list :long-name "remote-port" :key :remote-port :kind :string
         :description "Control socket port.")
   (list :long-name "params-file" :key :params-file :kind :string
         :description "Safe S-expression params plist for remote request.")
   (list :long-name "signal" :key :signal :kind :string
         :description "OTLP signal: logs, traces, or metrics.")
   (list :long-name "permission-mode" :key :permission-mode :kind :string
         :description "Sandbox permission mode.")
   (list :long-name "approval-policy" :key :approval-policy :kind :string
         :description "Approval policy.")
   (list :long-name "limit" :key :limit :kind :string
         :description "Bound query/follow results.")
   (list :long-name "after" :key :after :kind :string
         :description "Event cursor for follow.")
   (list :long-name "max-records" :key :max-records :kind :string
         :description "Maximum OTLP log records per export request.")
   ;; Repeatable value options
   (list :long-name "metadata" :key :metadata :kind :list
         :description "Repeatable session metadata KEY=VALUE.")
   (list :long-name "header" :key :headers :kind :list
         :description "Repeatable OTLP HTTP header KEY=VALUE.")
   (list :long-name "add-dir" :key :add-dir :kind :list
         :description "Repeatable additional filesystem root.")
   (list :long-name "attach" :key :attach :kind :list
         :description "Repeatable bounded text file attachment.")
   (list :long-name "image" :key :image :kind :list
         :description "Repeatable bounded image attachment.")
   (list :long-name "file" :key :file :kind :list
         :description "Repeatable bounded binary/file attachment.")
   (list :long-name "patch" :key :patches :kind :list
         :description "Repeatable safe profile patch overlay.")))

(defun %cli-option-spec (key)
  (find key (%cli-option-specifications)
        :key (lambda (spec) (getf spec :key))
        :test #'eq))

(defun %cli-clingon-options ()
  "Create a fresh list of clingon options for one command."
  (loop for spec in (%cli-option-specifications)
        collect (let ((kind (getf spec :kind))
                      (long-name (getf spec :long-name))
                      (key (getf spec :key))
                      (description (getf spec :description))
                      (parameter (getf spec :parameter)))
                  (apply #'make-option
                         (ecase kind
                           (:flag :flag)
                           (:string :string)
                           (:list :list))
                         :long-name long-name
                         :key key
                         :description description
                         (when parameter
                           (list :parameter parameter))))))

(defun %cli-option-values (command)
  "Merge option values across COMMAND's lineage from root to leaf."
  (let ((values (make-hash-table :test #'eq)))
    (dolist (lineage-command (reverse (command-lineage command)))
      (dolist (option (command-options lineage-command))
        (let ((key (option-key option)))
          (when (and (option-is-set-p option)
                     (not (member key '(:clingon.help.flag
                                         :clingon.version.flag
                                         :clingon.bash-completions.flag)
                                  :test #'eq)))
            (let ((spec (%cli-option-spec key)))
              (when spec
                (ecase (getf spec :kind)
                  (:flag
                   (when (option-value option)
                     (setf (gethash key values) t)))
                  (:string
                   (setf (gethash key values) (option-value option)))
                  (:list
                   (setf (gethash key values)
                         (append (gethash key values)
                                 (copy-list (option-value option))))))))))))
    values))

(defun %cli-normalize-string-option (key raw)
  (case key
    (:max-turns (%parse-positive-int raw "--max-turns"))
    (:max-records (%parse-positive-int raw "--max-records"))
    (:limit (%parse-positive-int raw "--limit"))
    (:after (%parse-nonnegative-int raw "--after"))
    (:cut-sequence (%parse-nonnegative-int raw "--cut-sequence"))
    (:port (%parse-port-option raw))
    (:remote-port (%parse-remote-port-option raw))
    (:permission-mode (%parse-permission-mode-option raw))
    (:approval-policy (%parse-approval-policy-option raw))
    (:signal (%parse-signal-option raw))
    (:composition
     (%require-non-empty raw "--composition requires a non-empty name."))
    (:plugin-dir
     (%require-non-empty raw "--plugin-dir requires a non-empty path."))
    (:params-file
     (%require-non-empty raw "--params-file requires a non-empty file path."))
    (:remote-host
     (%require-non-empty raw "--remote-host requires a non-empty host."))
    (otherwise raw)))

(defun %cli-normalize-list-option (key raw)
  (case key
    (:metadata
     (loop for value in raw
           append (%parse-metadata-option value)))
    (:headers
     (mapcar #'%parse-header-option raw))
    (:attach
     (dolist (value raw)
       (%require-non-empty value "--attach requires a non-empty file path."))
     raw)
    (:image
     (dolist (value raw)
       (%require-non-empty value "--image requires a non-empty file path."))
     raw)
    (:file
     (dolist (value raw)
       (%require-non-empty value "--file requires a non-empty file path."))
     raw)
    (:patches
     (dolist (value raw)
       (%require-non-empty value "--patch requires a non-empty profile path."))
     raw)
    (otherwise raw)))

(defun %cli-validate-option-combinations (options)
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
  (when (and (getf options :continue) (getf options :session))
    (%usage-error "Options --continue and --session cannot be combined."))
  (when (and (getf options :continue) (getf options :pick-session))
    (%usage-error "Options --continue and --pick-session cannot be combined."))
  (when (> (count-if (lambda (key) (getf options key))
                     '(:dump-config :dump-config-schema :dump-default-config))
           1)
    (%usage-error "Options --dump-config, --dump-config-schema, and --dump-default-config are mutually exclusive.")))

(defun %cli-options-from-command (command)
  "Normalize parsed clingon option values into the CLI options plist."
  (let ((values (%cli-option-values command))
        (options (list :metadata nil)))
    (dolist (spec (%cli-option-specifications))
      (let* ((key (getf spec :key))
             (raw (gethash key values)))
        (when raw
          (setf (getf options key)
                (ecase (getf spec :kind)
                  (:flag t)
                  (:string (%cli-normalize-string-option key raw))
                  (:list (%cli-normalize-list-option key raw)))))))
    (%cli-validate-option-combinations options)
    options))

(defun %cli-option-present-p (options key)
  (loop for (candidate nil) on options by #'cddr
        thereis (eq candidate key)))

(defun %symbol-from-option (value)
  (and value (intern (string-upcase value) :keyword)))
