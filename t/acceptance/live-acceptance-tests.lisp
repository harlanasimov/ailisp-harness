(in-package #:ailh-tests)

#+sbcl
(eval-when (:compile-toplevel :load-toplevel :execute)
  (require :sb-posix))

(in-suite :ailh-live-acceptance)

(defun la-root ()
  (asdf:system-source-directory "ailh"))

(defun la-script ()
  (namestring (merge-pathnames "scripts/check-live-acceptance.sh" (la-root))))

(defun la-call-with-env (environment thunk)
  (let ((saved
          (mapcar (lambda (entry)
                    (let ((name (string-upcase (string (first entry)))))
                      (cons name (sb-ext:posix-getenv name))))
                  environment)))
    (unwind-protect
         (progn
           (dolist (entry environment)
             (let ((name (string-upcase (string (first entry))))
                   (value (second entry)))
               (if value
                   (sb-posix:setenv name value 1)
                   (sb-posix:unsetenv name))))
           (funcall thunk))
      (dolist (entry saved)
        (if (cdr entry)
            (sb-posix:setenv (car entry) (cdr entry) 1)
            (sb-posix:unsetenv (car entry)))))))

(defun la-run-script (arguments)
  (sb-ext:with-timeout 120
    (multiple-value-bind (output error-output code)
        (uiop:run-program (cons (la-script) arguments)
                          :output :string
                          :error-output :string
                          :ignore-error-status t)
      (values code output error-output))))

(defun la-replace-all (text old new)
  (if (zerop (length old))
      text
      (with-output-to-string (output)
        (loop with start = 0
              for position = (search old text :start2 start)
              while position
              do (write-string text output :start start :end position)
                 (write-string new output)
                 (setf start (+ position (length old)))
              finally (write-string text output :start start)))))

(defun la-template-profile (template destination workspace sessions command home)
  (let ((text (pa-read-text template)))
    (setf text (la-replace-all text "/path/to/workspace" (namestring workspace)))
    (setf text (la-replace-all text "/path/to/sessions/" (namestring sessions)))
    (setf text (la-replace-all text "/path/to/your/market-mcp" command))
    (setf text (la-replace-all text "/path/to/home" home))
    (pa-write-text destination text)
    destination))

(defun la-output-value (text key)
  (let* ((prefix (concatenate 'string key "="))
         (position (search prefix text)))
    (when position
      (let* ((start (+ position (length prefix)))
             (end (position #\Newline text :start start)))
        (subseq text start (or end (length text)))))))

(test live-acceptance-script-skip-gates-and-cost-notice
  (la-call-with-env
   '(("AILISP_HARNESS_LIVE_E2E" nil)
     ("AILISP_HARNESS_LIVE_PROVIDER" nil)
     ("AILISP_HARNESS_LIVE_PROFILE" nil)
     ("AILISP_HARNESS_LIVE_DRY_RUN" nil)
     ("DEEPSEEK_API_KEY" nil)
     ("OPENAI_API_KEY" nil))
   (lambda ()
     (multiple-value-bind (code output error-output)
         (la-run-script nil)
       (declare (ignore output))
       (is (= 0 code))
       (is (search "SKIP: live acceptance disabled" error-output))
       (is (search "AILISP_HARNESS_LIVE_E2E=1" error-output)))
     (la-call-with-env
      '(("AILISP_HARNESS_LIVE_E2E" "1"))
      (lambda ()
        (multiple-value-bind (code output error-output)
            (la-run-script nil)
          (declare (ignore output))
          (is (= 0 code))
          (is (search "SKIP: AILISP_HARNESS_LIVE_PROVIDER is not set" error-output)))))
     (la-call-with-env
      '(("AILISP_HARNESS_LIVE_E2E" "1")
        ("AILISP_HARNESS_LIVE_PROVIDER" "openai"))
      (lambda ()
        (multiple-value-bind (code output error-output)
            (la-run-script nil)
          (declare (ignore output))
          (is (= 0 code))
          (is (search "SKIP: OPENAI_API_KEY is not set" error-output)))))
     (la-call-with-env
      '(("AILISP_HARNESS_LIVE_E2E" "1")
        ("AILISP_HARNESS_LIVE_PROVIDER" "openai")
        ("OPENAI_API_KEY" "sk-fake-live-key")
        ("AILISP_HARNESS_LIVE_PROFILE" nil))
      (lambda ()
        (multiple-value-bind (code output error-output)
            (la-run-script nil)
          (declare (ignore output))
          (is (= 0 code))
          (is (search "SKIP: no live profile" error-output))
          (is (search "examples/profiles/live-acceptance-openai.sexp.example" error-output)))))
     (multiple-value-bind (code output error-output)
         (la-run-script (list "--help"))
       (declare (ignore error-output))
       (is (= 0 code))
       (is (search "LIVE acceptance" output))
       (is (search "COST NOTICE" output))
       (is (search "AILISP_HARNESS_LIVE_E2E=1" output))))))

(test live-acceptance-templates-preflight-cost-warning-and-mismatch
  (pa-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (sessions (merge-pathnames "sessions/" directory))
           (home (or (sb-ext:posix-getenv "HOME") "/tmp"))
           (command (pa-sbcl-command)))
      (ensure-directories-exist workspace)
      (ensure-directories-exist sessions)
      (dolist (spec '(("live-acceptance-openai.sexp.example" "openai"
                       "OPENAI_API_KEY" "openai-compatible" "gpt-4o-mini")
                      ("live-acceptance-deepseek.sexp.example" "deepseek"
                       "DEEPSEEK_API_KEY" "deepseek" "deepseek-chat")))
        (destructuring-bind (template-name provider key-env expected-kind model) spec
          (let* ((template (merge-pathnames
                            (format nil "examples/profiles/~A" template-name)
                            (la-root)))
                 (profile (merge-pathnames
                           (format nil "profile-~A.sexp" provider)
                           directory)))
            (la-template-profile template profile workspace sessions command home)
            (la-call-with-env
             (list (list "AILISP_HARNESS_LIVE_E2E" "1")
                   (list "AILISP_HARNESS_LIVE_PROVIDER" provider)
                   (list key-env "sk-fake-live-key")
                   (list "AILISP_HARNESS_LIVE_PROFILE" (namestring profile))
                   (list "AILISP_HARNESS_LIVE_DRY_RUN" "1")
                   (list "AILISP_HARNESS_LIVE_PRICE_INPUT_PER_MILLION" "1.25")
                   (list "AILISP_HARNESS_LIVE_PRICE_OUTPUT_PER_MILLION" "3.5")
                   (list "AILISP_HARNESS_LIVE_PRICE_CURRENCY" "USD"))
             (lambda ()
               (multiple-value-bind (code output error-output)
                   (la-run-script (list "--profile" (namestring profile)))
                 (is (= 0 code) "~A dry-run failed: ~A" template-name error-output)
                 (is (search "WARNING: LIVE ACCEPTANCE" error-output))
                 (is (search "POSSIBLE API CHARGES" error-output))
                 (is (search (format nil "Provider:       ~A" expected-kind) error-output))
                 (is (search (format nil "Model:          ~A" model) error-output))
                 (is (search "Max turns:      4" error-output))
                 (is (search "Output cap:     profile :DEFAULT-MAX-TOKENS=512" error-output))
                 (is (search "Token pricing:  input=1.250000/M output=3.500000/M USD"
                             error-output))
                 (is (search "DRY_RUN: preflight passed" output))
                 (is (search (format nil "DRY_RUN_PROVIDER=~A" expected-kind) output))
                 (is (search "DRY_RUN_MCP_IDS=market-data" output))
                 (is (search "DRY_RUN_MODEL=" output))
                 (is (search "DRY_RUN_PRICE_INPUT_PER_MILLION=1.250000" output))
                 (is (search "DRY_RUN_PRICE_OUTPUT_PER_MILLION=3.500000" output))
                 (is (search "DRY_RUN_PRICE_CURRENCY=USD" output))
                 (is (search "DRY_RUN_PROMPT_CHARS=" output))))))))
      ;; Mismatched provider gate is caught before any live call.
      (let ((deepseek-profile (merge-pathnames "profile-deepseek.sexp" directory)))
        (la-call-with-env
         '(("AILISP_HARNESS_LIVE_E2E" "1")
           ("AILISP_HARNESS_LIVE_PROVIDER" "openai")
           ("OPENAI_API_KEY" "sk-fake-live-key")
           ("AILISP_HARNESS_LIVE_PROFILE" nil)
           ("AILISP_HARNESS_LIVE_DRY_RUN" "1"))
         (lambda ()
           (multiple-value-bind (code output error-output)
               (la-run-script (list "--profile" (namestring deepseek-profile)))
             (declare (ignore output))
             (is (= 1 code))
             (is (search "preflight failed" error-output))
             (is (search "provider mismatch" error-output))))))
      ;; Price configuration are validated during preflight (both set or neither).
      (let ((openai-profile (merge-pathnames "profile-openai.sexp" directory)))
        (la-call-with-env
         '(("AILISP_HARNESS_LIVE_E2E" "1")
           ("AILISP_HARNESS_LIVE_PROVIDER" "openai")
           ("OPENAI_API_KEY" "sk-fake-live-key")
           ("AILISP_HARNESS_LIVE_DRY_RUN" "1")
           ("AILISP_HARNESS_LIVE_PRICE_INPUT_PER_MILLION" "abc")
           ("AILISP_HARNESS_LIVE_PRICE_OUTPUT_PER_MILLION" "1"))
         (lambda ()
           (multiple-value-bind (code output error-output)
               (la-run-script (list "--profile" (namestring openai-profile)))
             (declare (ignore output))
             (is (= 1 code))
             (is (search "PRICE_INPUT_PER_MILLION" error-output))
             (is (search "non-negative decimal" error-output)))))
        (la-call-with-env
         '(("AILISP_HARNESS_LIVE_E2E" "1")
           ("AILISP_HARNESS_LIVE_PROVIDER" "openai")
           ("OPENAI_API_KEY" "sk-fake-live-key")
           ("AILISP_HARNESS_LIVE_DRY_RUN" "1")
           ("AILISP_HARNESS_LIVE_PRICE_INPUT_PER_MILLION" "1.5")
           ("AILISP_HARNESS_LIVE_PRICE_OUTPUT_PER_MILLION" nil))
         (lambda ()
           (multiple-value-bind (code output error-output)
               (la-run-script (list "--profile" (namestring openai-profile)))
             (declare (ignore output))
             (is (= 1 code))
             (is (search "Set both AILISP_HARNESS_LIVE_PRICE_INPUT_PER_MILLION" error-output))))))
      ;; A profile without MCP fails require-MCP preflight unless explicitly skipped.
      (let ((profile-file (merge-pathnames "profile-no-mcp.sexp" directory)))
        (pa-write-profile
         profile-file
         (pa-profile-plist
          workspace sessions
          (list :kind :openai-compatible
                :id :accept
                :base-url "http://127.0.0.1:9"
                :endpoint "/v1/chat/completions"
                :model "accept-model"
                :credential-env "OPENAI_API_KEY")))
        (la-call-with-env
         '(("AILISP_HARNESS_LIVE_E2E" "1")
           ("AILISP_HARNESS_LIVE_PROVIDER" "openai")
           ("OPENAI_API_KEY" "sk-fake-live-key")
           ("AILISP_HARNESS_LIVE_DRY_RUN" "1"))
         (lambda ()
           (multiple-value-bind (code output error-output)
               (la-run-script (list "--profile" (namestring profile-file)))
             (declare (ignore output))
             (is (= 1 code))
             (is (search ":MCP-SERVERS" error-output)))
           (multiple-value-bind (code output error-output)
               (la-run-script (list "--profile" (namestring profile-file)
                                    "--skip-mcp-check"))
             (is (= 0 code) "skip-mcp dry-run failed: ~A" error-output)
             (is (search "DRY_RUN_MCP_IDS=" output))
             (is (not (search "DRY_RUN_MCP_IDS=market-data" output)))
             (is (search "DRY_RUN: preflight passed" output)))))))))

(test live-acceptance-script-local-mock-provider-and-mcp
  (pa-with-env ("AILISP_HARNESS_LIVE_KEY" "sk-live-acceptance")
    (pa-with-temp-dir (directory)
      (let* ((workspace (merge-pathnames "workspace/" directory))
             (sessions (merge-pathnames "sessions/" directory))
             (output-dir (merge-pathnames "artifacts/" directory))
             (profile-file (merge-pathnames "live-profile.sexp" directory))
             (session-id nil)
             (state (make-pa-mock-state :mode :mcp)))
        (ensure-directories-exist workspace)
        (ensure-directories-exist sessions)
        (with-mock-server (server (lambda (request stream)
                                    (pa-mock-respond state request stream)))
          (pa-write-profile
           profile-file
           (pa-profile-plist
            workspace sessions
            (pa-provider-config server :id :accept
                                       :env-name "AILISP_HARNESS_LIVE_KEY")
            :mcp-servers (list (pa-mcp-config-plist :id "mock"))))
          (la-call-with-env
           (list (list "AILISP_HARNESS_LIVE_E2E" "1")
                 (list "AILISP_HARNESS_LIVE_PROVIDER" "openai")
                 ;; Profile resolves its own credential env; the script gate
                 ;; requires OPENAI_API_KEY to be non-empty.
                 (list "OPENAI_API_KEY" "sk-live-acceptance")
                 (list "AILISP_HARNESS_LIVE_PROFILE" (namestring profile-file))
                 (list "AILISP_HARNESS_LIVE_OUTPUT_DIR" (namestring output-dir))
                 (list "AILISP_HARNESS_LIVE_DRY_RUN" nil)
                 (list "AILISP_HARNESS_LIVE_REQUIRE_MCP" "1")
                 (list "AILISP_HARNESS_LIVE_MAX_TURNS" "4")
                 (list "AILISP_HARNESS_LIVE_MODEL" nil)
                 (list "AILISP_HARNESS_LIVE_PROMPT"
                       "Live acceptance mock prompt using market data MCP."))
           (lambda ()
             (multiple-value-bind (code output error-output)
                 (la-run-script (list "--profile" (namestring profile-file)
                                      "--price-input-per-million" "2"
                                      "--price-output-per-million" "8"
                                      "--price-currency" "USD"))
               (is (= 0 code) "live mock script failed: ~A" error-output)
               (is (search "WARNING: LIVE ACCEPTANCE" error-output))
               (is (search "POSSIBLE API CHARGES" error-output))
               (is (search "Token pricing:  input=2.000000/M output=8.000000/M USD"
                           error-output))
               (is (search "Running live acceptance" error-output))
               (is (search "VERIFY_OK=1" output))
               (is (search "MCP_SUCCESS_COUNT=1" output))
               (is (search "MCP_TOOLS=MCP__MOCK__ECHO" output))
               (is (search "FINAL_RESPONSE_TOTAL_TOKENS=20" output))
               (is (search "PROMPT_TOKENS=24" output))
               (is (search "COMPLETION_TOKENS=16" output))
               (is (search "TOTAL_TOKENS=40" output))
               (is (search "RESPONSES_WITH_USAGE=2" output))
               (is (search "RESPONSES_WITHOUT_USAGE=0" output))
               (is (search "PRICE_INPUT_PER_MILLION=2.000000" output))
               (is (search "PRICE_OUTPUT_PER_MILLION=8.000000" output))
               (is (search "PRICE_CURRENCY=USD" output))
               (is (search "ESTIMATED_INPUT_COST=0.000048 USD" output))
               (is (search "ESTIMATED_OUTPUT_COST=0.000128 USD" output))
               (is (search "ESTIMATED_COST=0.000176 USD" output))
               (is (search "COST_ESTIMATE_NOTE=user-configured prices" output))
               (is (search "FINAL_MESSAGE:" output))
               (is (search "MCP analysis complete." output))
               (is (search "LIVE_ACCEPTANCE_PASSED=1" output))
               (is (search "LIVE_ACCEPTANCE_ARTIFACTS=" output))
               (let ((parsed (la-output-value output "SESSION_ID")))
                 (is (and parsed (uiop:string-prefix-p "live-accept-" parsed)))
                 (setf session-id parsed)))))
          (let* ((files (uiop:directory-files output-dir))
                 (ndjson (find-if (lambda (path)
                                    (string= "ndjson" (pathname-type path)))
                                  files))
                 (markdown (find-if (lambda (path)
                                      (string= "md" (pathname-type path)))
                                    files)))
            (is (not (null ndjson)))
            (is (not (null markdown)))
            (when ndjson
              (is (search "run.finished" (pa-read-text ndjson))))
            (when markdown
              (let ((text (pa-read-text markdown)))
                (is (search "MCP__MOCK__ECHO" text))
                (is (search "echo: AAPL" text))))
            ;; Without user-configured prices, verification reports unavailable
            ;; rather than fabricating a cost.
            (when (and session-id ndjson)
              (la-call-with-env
               '(("AILISP_HARNESS_LIVE_PRICE_INPUT_PER_MILLION" nil)
                 ("AILISP_HARNESS_LIVE_PRICE_OUTPUT_PER_MILLION" nil)
                 ("AILISP_HARNESS_LIVE_PRICE_CURRENCY" nil))
               (lambda ()
                 (multiple-value-bind (verify-output verify-error verify-code)
                     (sb-ext:with-timeout 60
                       (uiop:run-program
                        (list (pa-sbcl-command) "--noinform" "--script"
                              (namestring
                               (merge-pathnames "scripts/live-acceptance-verify.lisp"
                                                (la-root)))
                              "verify" (namestring profile-file)
                              session-id (namestring ndjson) "1")
                        :output :string
                        :error-output :string
                        :ignore-error-status t))
                   (is (= 0 verify-code)
                       "no-price verify failed: ~A" verify-error)
                   (is (search "PRICE_INPUT_PER_MILLION=unset" verify-output))
                   (is (search "PRICE_OUTPUT_PER_MILLION=unset" verify-output))
                   (is (search "ESTIMATED_COST=unavailable" verify-output))))))))))))
