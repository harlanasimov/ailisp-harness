;;; Preflight and verification helper for scripts/check-live-acceptance.sh.
;;; Loads no provider network transport and never resolves/prints secrets.

(require :asdf)
(let* ((script (or *load-truename* *compile-file-truename*))
       (scripts-dir (uiop:pathname-directory-pathname script))
       (root (uiop:pathname-parent-directory-pathname scripts-dir)))
  (let ((*standard-output* *error-output*))
    (asdf:load-asd (merge-pathnames "ailh.asd" root))
    (asdf:load-system "ailh-control")
    (asdf:load-system "ailh-management")
    (asdf:load-system "ailh-integrations")
    (asdf:load-system "ailh-llm-providers")))

(defpackage #:ailh-live-acceptance
  (:use #:cl)
  (:import-from #:ailh-management
                #:compose-profile
                #:profile-composition-effective
                #:profile-composition-base-directory
                #:profile-composition-plugin-tree)
  (:import-from #:ailh-runtime
                #:runtime-config-from-profile-plist
                #:runtime-config-mcp-servers
                #:runtime-config-workspace-root)
  (:import-from #:ailh-integrations
                #:mcp-server-config-id)
  (:import-from #:ailh-llm-providers
                #:make-provider-from-config
                #:provider-config-summary
                #:provider-credential-available-p)
  (:import-from #:ailh-json
                #:json-decode
                #:json-object-p
                #:json-object-get)
  (:import-from #:ailh-session
                #:make-file-session-backend
                #:open-session-handle
                #:session-handle-close
                #:session-handle-log
                #:session-log-events
                #:session-handle-export-markdown
                #:project-session-handle)
  (:import-from #:ailh-agent
                #:tool-call-event
                #:tool-call-event-tool-call
                #:tool-result-event
                #:tool-result-event-tool-name
                #:tool-result-event-status)
  (:import-from #:ailh-ir
                #:tool-call-name))

(in-package #:ailh-live-acceptance)

(defun %resolve-profile-directory (value base)
  (let* ((raw (if (pathnamep value) value (pathname value)))
         (merged (if (eq :absolute (first (pathname-directory raw)))
                     raw
                     (merge-pathnames raw base))))
    (uiop:ensure-directory-pathname merged)))

(defun %require-profile-session-directory (effective base)
  (let ((value (getf effective :session-directory)))
    (unless (or (stringp value) (pathnamep value))
      (error "Live acceptance profile must set :SESSION-DIRECTORY for durable verification."))
    (%resolve-profile-directory value base)))

(defun %plist-string (plist key)
  (let ((value (getf plist key)))
    (and (stringp value) (plusp (length value)) value)))

(defun %getenv-nonempty (name)
  (let ((value (uiop:getenv name)))
    (and (stringp value)
         (let ((trimmed (string-trim '(#\Space #\Tab #\Return #\Newline) value)))
           (and (plusp (length trimmed)) trimmed)))))

(defun %parse-price (value name)
  (let ((trimmed (string-trim '(#\Space #\Tab #\Return #\Newline) value)))
    (unless (and (plusp (length trimmed))
                 (every (lambda (character)
                          (or (digit-char-p character)
                              (char= character #\.)))
                        trimmed)
                 (<= (count #\. trimmed) 1)
                 (some #'digit-char-p trimmed))
      (error "~A must be a non-negative decimal number, got ~S." name value))
    (let* ((dot (position #\. trimmed))
           (integer-part (if dot (subseq trimmed 0 dot) trimmed))
           (fraction-part (if dot (subseq trimmed (1+ dot)) "")))
      (float (+ (if (zerop (length integer-part))
                    0
                    (parse-integer integer-part))
                (/ (if (zerop (length fraction-part))
                       0
                       (parse-integer fraction-part))
                   (expt 10 (length fraction-part))))
             1.0d0))))

(defun %price-config ()
  (let ((input-text (%getenv-nonempty "AILISP_HARNESS_LIVE_PRICE_INPUT_PER_MILLION"))
        (output-text (%getenv-nonempty "AILISP_HARNESS_LIVE_PRICE_OUTPUT_PER_MILLION"))
        (currency (%getenv-nonempty "AILISP_HARNESS_LIVE_PRICE_CURRENCY")))
    (when (and (null input-text) (null output-text))
      (return-from %price-config
        (values nil nil (or currency "USD"))))
    (unless (and input-text output-text)
      (error "Set both AILISP_HARNESS_LIVE_PRICE_INPUT_PER_MILLION and AILISP_HARNESS_LIVE_PRICE_OUTPUT_PER_MILLION for a cost estimate (or unset both)."))
    (let ((input-price (%parse-price input-text "AILISP_HARNESS_LIVE_PRICE_INPUT_PER_MILLION"))
          (output-price (%parse-price output-text "AILISP_HARNESS_LIVE_PRICE_OUTPUT_PER_MILLION"))
          (label (or currency "USD")))
      (unless (and (plusp (length label))
                   (<= (length label) 32)
                   (every #'graphic-char-p label)
                   (not (find #\Space label)))
        (error "AILISP_HARNESS_LIVE_PRICE_CURRENCY must be a short non-empty label such as USD."))
      (values input-price output-price label))))

(defun %format-price (value)
  (if value
      (format nil "~,6F" value)
      "unset"))

(defun %report-cost-estimate (token-usage)
  (let ((prompt-tokens (or (getf token-usage :prompt-tokens) 0))
        (completion-tokens (or (getf token-usage :completion-tokens) 0))
        (total-tokens (or (getf token-usage :total-tokens) 0))
        (with-usage (or (getf token-usage :responses-with-usage) 0))
        (without-usage (or (getf token-usage :responses-without-usage) 0)))
    (format t "PROMPT_TOKENS=~D~%" prompt-tokens)
    (format t "COMPLETION_TOKENS=~D~%" completion-tokens)
    (format t "TOTAL_TOKENS=~D~%" total-tokens)
    (format t "RESPONSES_WITH_USAGE=~D~%" with-usage)
    (format t "RESPONSES_WITHOUT_USAGE=~D~%" without-usage)
    (multiple-value-bind (input-price output-price currency)
        (%price-config)
      (format t "PRICE_INPUT_PER_MILLION=~A~%" (%format-price input-price))
      (format t "PRICE_OUTPUT_PER_MILLION=~A~%" (%format-price output-price))
      (format t "PRICE_CURRENCY=~A~%" currency)
      (if (and input-price output-price)
          (let* ((input-cost (* prompt-tokens (/ input-price 1000000.0d0)))
                 (output-cost (* completion-tokens (/ output-price 1000000.0d0)))
                 (total-cost (+ input-cost output-cost)))
            (format t "ESTIMATED_INPUT_COST=~,6F ~A~%" input-cost currency)
            (format t "ESTIMATED_OUTPUT_COST=~,6F ~A~%" output-cost currency)
            (format t "ESTIMATED_COST=~,6F ~A~%" total-cost currency)
            (format t "COST_ESTIMATE_NOTE=user-configured prices; not a provider invoice~%")
            (when (plusp without-usage)
              (format t "COST_ESTIMATE_WARNING=~D response(s) had no token usage; estimate may be incomplete.~%"
                      without-usage)))
          (progn
            (format t "ESTIMATED_COST=unavailable~%")
            (format t "COST_ESTIMATE_NOTE=set AILISP_HARNESS_LIVE_PRICE_INPUT_PER_MILLION and AILISP_HARNESS_LIVE_PRICE_OUTPUT_PER_MILLION to estimate; check provider pricing~%"))))))

(defun %provider-kind-matches-p (expected kind)
  (cond
    ((string= expected "deepseek") (eq kind :deepseek))
    ((string= expected "openai") (eq kind :openai-compatible))
    (t nil)))

(defun %parse-required-provider (value)
  (let ((normalized (string-downcase (or value ""))))
    (unless (member normalized '("deepseek" "openai") :test #'string=)
      (error "Expected provider must be deepseek or openai, got ~S." value))
    normalized))

(defun %parse-flag (value name)
  (cond
    ((string= value "1") t)
    ((string= value "0") nil)
    (t (error "~A must be 0 or 1, got ~S." name value))))

(defun %active-plugin-row (composition plugin-id)
  (let* ((tree (profile-composition-plugin-tree composition))
         (row (find-if
               (lambda (candidate)
                 (and (eq plugin-id (getf candidate :plugin))
                      (getf candidate :active-p)))
               (getf tree :rows))))
    row))

(defun %remove-plist-keys (plist keys)
  (loop for (key value) on plist by #'cddr
        unless (member key keys :test #'eq)
          append (list key value)))

(defun %plugin-row-provider-configs (composition)
  (let* ((tree (profile-composition-plugin-tree composition))
         (rows (getf tree :rows))
         (configs '()))
    (dolist (row rows (nreverse configs))
      (let* ((plugin (getf row :plugin))
             (kind (cond
                     ((eq plugin :provider/deepseek) :deepseek)
                     ((eq plugin :provider/openai-compatible) :openai-compatible)
                     (t nil))))
        (when (and kind (getf row :active-p))
          (let* ((config (getf row :config))
                 (provider-id
                   (or (getf config :provider-id)
                       (if (eq kind :deepseek) :deepseek :openai-compatible)))
                 (rest (%remove-plist-keys config '(:provider-id :kind :id))))
            (push (append (list :kind kind :id provider-id) rest)
                  configs)))))))

(defun %plugin-row-mcp-servers (composition)
  (let ((row (%active-plugin-row composition :core/mcp)))
    (when row
      (getf (getf row :config) :servers))))

(defun inspect-profile (profile-path expected-provider require-mcp-value)
  (let* ((expected (%parse-required-provider expected-provider))
         (require-mcp (%parse-flag require-mcp-value "require-mcp"))
         (composition (compose-profile :profile-path profile-path))
         (effective (profile-composition-effective composition))
         (base (profile-composition-base-directory composition))
         (id (or (getf effective :id) "default"))
         (row-mcp-servers (%plugin-row-mcp-servers composition))
         (runtime-effective
           (if (and row-mcp-servers (null (getf effective :mcp-servers)))
               (append (copy-list effective)
                       (list :mcp-servers (copy-tree row-mcp-servers)))
               effective))
         (runtime-config (runtime-config-from-profile-plist
                          runtime-effective :base-directory base :id id))
         (providers (or (getf effective :providers)
                        (%plugin-row-provider-configs composition)))
         (provider-id (or (getf effective :provider-id)
                          (and providers (getf (first providers) :id))))
         (provider-config (or (and provider-id
                                   (find provider-id providers
                                         :key (lambda (config) (getf config :id))
                                         :test #'eq))
                              (first providers)))
         (mcp-servers (runtime-config-mcp-servers runtime-config))
         (mcp-ids (mapcar #'mcp-server-config-id mcp-servers))
         (session-directory (%require-profile-session-directory effective base))
         (workspace-root (runtime-config-workspace-root runtime-config))
         provider summary kind model max-turns default-max-tokens)
    (%price-config)
    (unless providers
      (error "Live acceptance profile must configure at least one provider (:providers or an active :provider/* :plugins row)."))
    (when (and provider-id
               (not (find provider-id providers
                          :key (lambda (config) (getf config :id))
                          :test #'eq)))
      (error "Live acceptance profile :PROVIDER-ID ~S is not a concrete provider in :PROVIDERS or an active :provider/* :plugins row; model routes are not supported by this live template."
             provider-id))
    (unless provider-config
      (error "Live acceptance profile provider configuration could not be resolved."))
    (when require-mcp
      (unless mcp-servers
        (error "Live acceptance profile must configure :MCP-SERVERS or an active :core/mcp plugin row :servers for a market-data MCP, or set AILISP_HARNESS_LIVE_REQUIRE_MCP=0 for a provider-only smoke test.")))
    (setf provider (make-provider-from-config provider-config)
          summary (provider-config-summary provider)
          kind (getf summary :kind)
          model (or (getf effective :model) (getf summary :model))
          max-turns (or (getf effective :max-turns) 8)
          default-max-tokens (getf provider-config :default-max-tokens))
    (unless (and kind (%provider-kind-matches-p expected kind))
      (error "Live acceptance provider mismatch: AILISP_HARNESS_LIVE_PROVIDER=~A expects ~A provider, but profile uses ~S. Use the matching template or edit the profile." expected (if (string= expected "openai") "OpenAI-compatible" "DeepSeek") kind))
    (unless (and (stringp model) (plusp (length model)))
      (error "Live acceptance profile must resolve a provider model."))
    (unless (provider-credential-available-p provider)
      (error "Provider credential is not available. Check the profile :CREDENTIAL-ENV and exported environment variable."))
    (when (and default-max-tokens
               (not (and (integerp default-max-tokens) (plusp default-max-tokens))))
      (error "Provider :DEFAULT-MAX-TOKENS must be a positive integer."))
    (format t "PROFILE_ID=~A~%" id)
    (format t "PROVIDER_KIND=~(~A~)~%" kind)
    (format t "PROVIDER_ID=~A~%" (or provider-id (getf summary :provider-id)))
    (format t "MODEL=~A~%" model)
    (format t "MAX_TURNS=~D~%" max-turns)
    (format t "DEFAULT_MAX_TOKENS=~A~%"
            (if default-max-tokens default-max-tokens "unset"))
    (format t "MCP_COUNT=~D~%" (length mcp-servers))
    (format t "MCP_IDS=~{~A~^,~}~%" mcp-ids)
    (format t "SESSION_DIRECTORY=~A~%" (namestring session-directory))
    (format t "WORKSPACE_ROOT=~A~%" (namestring workspace-root))
    (multiple-value-bind (input-price output-price currency)
        (%price-config)
      (format t "PRICE_INPUT_PER_MILLION=~A~%" (%format-price input-price))
      (format t "PRICE_OUTPUT_PER_MILLION=~A~%" (%format-price output-price))
      (format t "PRICE_CURRENCY=~A~%" currency))
    (format t "CREDENTIAL_AVAILABLE=true~%")))

(defun %read-ndjson (path)
  (with-open-file (stream path :direction :input :external-format :utf-8)
    (let ((lines '()))
      (loop for line = (read-line stream nil nil)
            while line
            for trimmed = (string-trim '(#\Space #\Tab #\Return) line)
            unless (zerop (length trimmed))
              do (push (handler-case
                            (json-decode trimmed)
                          (error (condition)
                            (error "Invalid NDJSON event line: ~A" condition)))
                       lines))
      (nreverse lines))))

(defun %json-string (object key)
  (and (json-object-p object)
       (let ((value (json-object-get object key)))
         (and (stringp value) value))))

(defun %ndjson-final-summary (events)
  (dolist (line events)
    (unless (and (json-object-p line)
                 (string= "ailisp-harness.run.event"
                          (or (%json-string line "schema") ""))
                 (= 1 (or (json-object-get line "version") -1)))
      (error "Unexpected NDJSON event envelope."))
    (when (string= "cli.error" (or (%json-string line "type") ""))
      (error "Live run emitted a CLI error event: ~A"
             (or (and (json-object-p (json-object-get line "data"))
                      (%json-string (json-object-get line "data") "message"))
                 "unknown error"))))
  (let ((finished
          (find-if (lambda (line)
                     (string= "run.finished" (or (%json-string line "type") "")))
                   events)))
    (unless finished
      (error "Live run did not emit a run.finished event."))
    (let* ((data (json-object-get finished "data"))
           (message (and (json-object-p data)
                         (json-object-get data "final_message")))
           (usage (and (json-object-p data)
                       (json-object-get data "usage")))
           (total-tokens (and (json-object-p usage)
                              (json-object-get usage "total_tokens"))))
      (unless (and (stringp message) (plusp (length message)))
        (error "Live run finished without a non-empty final assistant message."))
      (unless (and (integerp total-tokens) (>= total-tokens 0))
        (format *error-output*
                "WARNING: run.finished did not report total token usage.~%")
        (setf total-tokens "unknown"))
      (values message total-tokens))))

(defun %mcp-tool-name-p (name)
  (and name
       (let ((text (if (symbolp name) (symbol-name name) (princ-to-string name))))
         (uiop:string-prefix-p "MCP__" text))))

(defun %tool-name-string (name)
  (if (symbolp name) (symbol-name name) (princ-to-string name)))

(defun verify-session (profile-path session-id events-path require-mcp-value
                       &optional markdown-output)
  (let* ((require-mcp (%parse-flag require-mcp-value "require-mcp"))
         (events (%read-ndjson events-path))
         (composition (compose-profile :profile-path profile-path))
         (effective (profile-composition-effective composition))
         (base (profile-composition-base-directory composition))
         (session-directory (%require-profile-session-directory effective base))
         (backend (make-file-session-backend :directory session-directory))
         (handle nil))
    (multiple-value-bind (final-message total-tokens)
        (%ndjson-final-summary events)
      (unwind-protect
           (progn
             (setf handle (open-session-handle backend session-id :mode :read))
             (let* ((session-events (session-log-events (session-handle-log handle)))
                    (mcp-calls '())
                    (mcp-successes '())
                    (mcp-failures '()))
               (dolist (event session-events)
                 (cond
                   ((typep event 'tool-call-event)
                    (let* ((call (tool-call-event-tool-call event))
                           (name (tool-call-name call)))
                      (when (%mcp-tool-name-p name)
                        (push (%tool-name-string name) mcp-calls))))
                   ((typep event 'tool-result-event)
                    (let ((name (tool-result-event-tool-name event))
                          (status (tool-result-event-status event)))
                      (when (%mcp-tool-name-p name)
                        (if (eq status :ok)
                            (push (%tool-name-string name) mcp-successes)
                            (push (list (%tool-name-string name) status)
                                  mcp-failures)))))))
               (when (and require-mcp (null mcp-successes))
                 (error "No successful MCP tool call was recorded for session ~A (calls=~S, failures=~S). Configure :MCP-SERVERS with a working market-data MCP, keep its read-only tool in :ALLOW-TOOLS, and ensure the prompt uses it; or set AILISP_HARNESS_LIVE_REQUIRE_MCP=0 for a provider-only smoke test."
                        session-id (nreverse mcp-calls) (nreverse mcp-failures)))
               (when markdown-output
                 (with-open-file (stream markdown-output
                                         :direction :output
                                         :if-exists :supersede
                                         :if-does-not-exist :create
                                         :external-format :utf-8)
                   (write-string (session-handle-export-markdown handle) stream)))
               (let* ((projection (project-session-handle
                                   handle :include-messages nil :include-trace nil))
                      (token-usage (getf projection :token-usage)))
                 (format t "VERIFY_OK=1~%")
                 (format t "SESSION_ID=~A~%" session-id)
                 (format t "EVENT_COUNT=~D~%" (length session-events))
                 (format t "MCP_CALL_COUNT=~D~%" (length mcp-calls))
                 (format t "MCP_SUCCESS_COUNT=~D~%" (length mcp-successes))
                 (format t "MCP_TOOLS=~{~A~^,~}~%" (nreverse mcp-successes))
                 (format t "MCP_FAILURE_COUNT=~D~%" (length mcp-failures))
                 (format t "FINAL_RESPONSE_TOTAL_TOKENS=~A~%" total-tokens)
                 (%report-cost-estimate token-usage)
                 (when markdown-output
                   (format t "MARKDOWN_EXPORT=~A~%" markdown-output))
                 (format t "FINAL_MESSAGE:~%~A~%" final-message))))
        (when handle
          (session-handle-close handle))))))

(defun main (arguments)
  (let ((mode (first arguments)))
    (cond
      ((string= mode "inspect")
       (unless (= (length arguments) 4)
         (error "Usage: inspect PROFILE EXPECTED_PROVIDER REQUIRE_MCP"))
       (inspect-profile (second arguments) (third arguments) (fourth arguments)))
      ((string= mode "verify")
       (unless (or (= (length arguments) 5)
                   (= (length arguments) 6))
         (error "Usage: verify PROFILE SESSION_ID EVENTS_FILE REQUIRE_MCP [MARKDOWN_OUT]"))
       (verify-session (second arguments)
                       (third arguments)
                       (fourth arguments)
                       (fifth arguments)
                       (sixth arguments)))
      (t
       (error "Usage: live-acceptance-verify.lisp inspect|verify ...")))))

(let ((arguments (uiop:command-line-arguments)))
  (handler-case
      (progn
        (main arguments)
        (finish-output)
        (uiop:quit 0))
    (error (condition)
      (format *error-output* "ERROR: ~A~%" condition)
      (finish-output *error-output*)
      (uiop:quit 1))))
