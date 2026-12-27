(in-package #:ailh-tests)

(in-suite :ailh-architecture)

(defun %direct-system-dependencies (name)
  (mapcar (lambda (dependency)
            (cond
              ((stringp dependency) dependency)
              ((typep dependency 'asdf:system)
               (asdf:component-name dependency))
              (t (princ-to-string dependency))))
          (asdf:system-depends-on (asdf:find-system name))))

(test shared-ir-system-dependency-boundaries
  (let ((foundation-deps (%direct-system-dependencies "ailh-foundation"))
        (tools-deps (%direct-system-dependencies "ailh-tools"))
        (llm-deps (%direct-system-dependencies "ailh-llm")))
    (is (member "ailh-kernel" foundation-deps :test #'string=))
    (is (not (member "ailh-tools" foundation-deps :test #'string=)))
    (is (not (member "ailh-llm" foundation-deps :test #'string=)))
    (is (member "ailh-foundation" tools-deps :test #'string=))
    (is (member "ailh-foundation" llm-deps :test #'string=))
    (is (not (member "ailh-tools" llm-deps :test #'string=)))
    (is (not (member "ailh-llm" tools-deps :test #'string=)))))

(test compatibility-shims-are-removed
  (is (null (find-package :ailh-attachments)))
  (dolist (spec '(("TOOL-CALL" :ailh-ir :ailh-tools)
                  ("MAKE-TOOL-DEFINITION" :ailh-ir :ailh-tools)
                  ("TOOL-ERROR" :ailh-ir :ailh-tools)
                  ("ARTIFACT" :ailh-content :ailh-context)
                  ("CONTENT-STORE" :ailh-content :ailh-context)
                  ("SPILL-TOOL-OUTPUT" :ailh-content :ailh-context)
                  ("AGENT-RUN-STATE" :ailh-agent-protocol :ailh-agent)
                  ("CONTEXT-CONTROLLER" :ailh-agent-protocol :ailh-agent)
                  ("CANCELLATION-TOKEN" :ailh-platform :ailh-agent)
                  ("JSON-DECODE" :ailh-json :ailh-llm-providers)
                  ("HTTP-TRANSPORT" :ailh-transport :ailh-llm-providers)
                  ("REDACT-SECRET" :ailh-transport :ailh-llm-providers)
                  ("MAKE-ROUTING-PROVIDER" :ailh-llm :ailh-llm-providers)
                  ("MODEL-CAPABILITY" :ailh-llm :ailh-llm-providers)
                  ("JSON-RPC-MESSAGE" :ailh-transport :ailh-protocols)
                  ("JSON-RPC-CLIENT" :ailh-transport :ailh-protocols)
                  ("MAKE-JSON-RPC-REQUEST" :ailh-transport :ailh-protocols)
                  ("HEADLESS-PROFILE" :ailh-services :ailh-cli)
                  ("SERVICE-INGEST-ATTACHMENTS" :ailh-services :ailh-cli)
                  ("SESSION-REPLAYED-CONDITION" :ailh-agent :ailh-session)))
    (destructuring-bind (name canonical alias) spec
      (multiple-value-bind (canonical-symbol canonical-status)
          (find-symbol name canonical)
        (is (eq :external canonical-status)
            "canonical owner ~A must export ~A" canonical name)
        (is (symbolp canonical-symbol)))
      (multiple-value-bind (alias-symbol alias-status)
          (find-symbol name alias)
        (declare (ignore alias-symbol))
        (is (not (eq :external alias-status))
            "compatibility re-export ~A from ~A must be removed" name alias))))
  (dolist (spec '(("MAKE-CORE-PROMPT-REGISTRY-PLUGIN" :ailh-runtime)
                  ("MAKE-CORE-CONTENT-STORE-PLUGIN" :ailh-runtime)
                  ("MAKE-CORE-ATTACHMENT-STORE-PLUGIN" :ailh-runtime)
                  ("MAKE-CORE-SECURITY-MANAGER-PLUGIN" :ailh-runtime)
                  ("MAKE-CORE-EXECUTION-SERVICE-PLUGIN" :ailh-runtime)
                  ("MAKE-CORE-EXECUTION-PLUGIN" :ailh-runtime)
                  ("MAKE-CORE-TOOL-REGISTRY-PLUGIN" :ailh-runtime)
                  ("MAKE-CORE-TOOL-EXECUTOR-PLUGIN" :ailh-runtime)
                  ("MAKE-CORE-MODEL-GATEWAY-PLUGIN" :ailh-runtime)
                  ("MAKE-CORE-AGENT-MANAGER-PLUGIN" :ailh-runtime)
                  ("MAKE-BUILTINS-CORE-PLUGIN" :ailh-builtins)
                  ("MAKE-MCP-INTEGRATION-CORE-PLUGIN" :ailh-integrations)
                  ("MAKE-LSP-INTEGRATION-CORE-PLUGIN" :ailh-integrations)))
    (destructuring-bind (name package) spec
      (multiple-value-bind (symbol status) (find-symbol name package)
        (declare (ignore symbol))
        (is (null status)
            "dead compatibility factory ~A::~A must be removed" package name)))))

(test shared-config-schema-system-boundaries
  (let ((foundation-deps (%direct-system-dependencies "ailh-foundation"))
        (agent-deps (%direct-system-dependencies "ailh-agent"))
        (session-deps (%direct-system-dependencies "ailh-session"))
        (control-deps (%direct-system-dependencies "ailh-control"))
        (cli-deps (%direct-system-dependencies "ailh-cli"))
        (product-deps (%direct-system-dependencies "ailh-product")))
    (is (member "ailh-kernel" foundation-deps :test #'string=))
    (dolist (forbidden '("ailh-llm" "ailh-tools" "ailh-agent"
                         "ailh-session" "ailh-orchestration"
                         "ailh-integrations" "ailh-control" "ailh-cli"))
      (is (not (member forbidden foundation-deps :test #'string=))))
    (is (member "ailh-foundation" agent-deps :test #'string=))
    (is (member "ailh-agent" session-deps :test #'string=))
    (is (member "ailh-agent" control-deps :test #'string=))
    (is (member "ailh-session" control-deps :test #'string=))
    (is (member "ailh-services" cli-deps :test #'string=))
    (is (member "ailh-protocols" cli-deps :test #'string=))
    (dolist (forbidden '("ailh-control" "ailh-kernel" "ailh-foundation"))
      (is (not (member forbidden cli-deps :test #'string=))))
    (is (member "ailh-control" product-deps :test #'string=))
    (dolist (forbidden '("ailh-cli" "ailh-product"))
      (is (not (member forbidden control-deps :test #'string=))))))

(defun %m30-source-files ()
  (labels ((walk (directory)
             (append
              (uiop:directory-files directory "*.lisp")
              (mapcan (lambda (subdirectory)
                        (walk subdirectory))
                      (uiop:subdirectories directory)))))
    (walk (merge-pathnames "src/" (asdf:system-source-directory "ailh")))))

(defun %adapter-scanned-source-files ()
  (labels ((walk (directory)
             (append
              (uiop:directory-files directory "*.lisp")
              (uiop:directory-files directory "*.sh")
              (mapcan (lambda (subdirectory)
                        (walk subdirectory))
                      (uiop:subdirectories directory)))))
    (let ((root (asdf:system-source-directory "ailh")))
      (append (%m30-source-files)
              (walk (merge-pathnames "plugins/" root))
              (walk (merge-pathnames "scripts/" root))))))

(defun %m30-platform-literal-p (pathname)
  (let ((text (uiop:read-file-string pathname)))
    (some (lambda (needle)
            (search needle text))
          '("sb-thread" "sb-posix" "sb-ext:with-timeout"
            "get-internal-real-time" "get-universal-time" "(sleep "))))

(test m30-platform-and-event-bus-boundaries
  (let ((kernel-deps (%direct-system-dependencies "ailh-kernel"))
        (foundation-deps (%direct-system-dependencies "ailh-foundation"))
        (main-deps (%direct-system-dependencies "ailh"))
        (product-deps (%direct-system-dependencies "ailh-product"))
        (session-deps (%direct-system-dependencies "ailh-session"))
        (agent-deps (%direct-system-dependencies "ailh-agent"))
        (control-deps (%direct-system-dependencies "ailh-control"))
        (cli-deps (%direct-system-dependencies "ailh-cli")))
    (is (equal '("ailh-platform") kernel-deps))
    (is (member "ailh-kernel" foundation-deps :test #'string=))
    (is (member "ailh-product" main-deps :test #'string=))
    (is (member "ailh-kernel" product-deps :test #'string=))
    (is (member "ailh-foundation" agent-deps :test #'string=))
    (is (member "ailh-agent" session-deps :test #'string=))
    (is (member "ailh-session" control-deps :test #'string=))
    (is (not (member "ailh-control" cli-deps :test #'string=)))
    (is (not (member "ailh-kernel" cli-deps :test #'string=)))
    (dolist (dependent (list session-deps agent-deps control-deps))
      (is (member "ailh-kernel" dependent :test #'string=))))
  (let ((offenders '()))
    (dolist (pathname (%m30-source-files))
      (unless (search "/src/kernel/platform/" (namestring pathname))
        (when (%m30-platform-literal-p pathname)
          (push pathname offenders))))
    (is (null offenders))))

(defun %m29-read-file (relative)
  (uiop:read-file-string
   (merge-pathnames relative (asdf:system-source-directory "ailh"))))

(test event-catalog-contract-compatibility-shims-are-removed
  (multiple-value-bind (symbol status)
      (find-symbol "CHECK-EVENT-DISPATCH-MODE" :ailh-event-catalog)
    (declare (ignore symbol))
    (is (null status)
        "transitional CHECK-EVENT-DISPATCH-MODE symbol must stay removed"))
  (let ((package (%m29-read-file "src/foundation/event-catalog/package.lisp"))
        (registry (%m29-read-file "src/foundation/event-catalog/registry.lisp")))
    (is (not (search "check-event-dispatch-mode" package)))
    (is (not (search "check-event-dispatch-mode" registry)))
    (is (not (search "metadata-mode" registry)))
    (is (not (search "metadata-schema" registry)))
    (is (not (search "accepted for compatibility" registry)))
    (is (search "no longer supported" registry))))

(test public-api-and-cli-compatibility-aliases-are-removed
  (dolist (spec '(("RUNTIME-RELOAD-SKILLS" :ailh-runtime
                   "RUNTIME-RELOAD-SKILL-CATALOG")
                  ("TOKEN-METER-REQUEST-ESTIMATE" :ailh-context
                   "ESTIMATE-REQUEST-TOKENS")
                  ("SESSION-HANDLE-PROJECTION" :ailh-session
                   "PROJECT-SESSION-HANDLE")
                  ("SAVE-SESSION-FIXTURE" :ailh-session
                   "WRITE-SESSION-FIXTURE")
                  ("TASK-STATE" :ailh-orchestration "TASK-STATUS")))
    (destructuring-bind (removed package canonical) spec
      (multiple-value-bind (symbol status)
          (find-symbol removed package)
        (declare (ignore symbol))
        (is (null status)
            "removed compatibility alias ~A::~A must stay absent"
            package removed))
      (multiple-value-bind (symbol status)
          (find-symbol canonical package)
        (is (and symbol (eq :external status))
            "canonical API ~A::~A must remain exported"
            package canonical))))
  (let ((removed-strings '("runtime-reload-skills"
                           "token-meter-request-estimate"
                           "session-handle-projection"
                           "save-session-fixture"
                           "task-state"
                           "--session-id")))
    (dolist (pathname (%m30-source-files))
      (let ((source (uiop:read-file-string pathname)))
        (dolist (needle removed-strings)
          (is (not (search needle source))
              "removed compatibility surface ~A must not remain in ~A"
              needle (namestring pathname)))))))

(test persisted-data-compatibility-migrations-are-removed
  (dolist (symbol '("ENCODE-SESSION-SNAPSHOT"
                    "DECODE-SESSION-SNAPSHOT"
                    "REGISTER-SESSION-PERSISTENCE-CODECS"
                    "MIGRATE-SESSION-DATA"
                    "SESSION-HANDLE-LEGACY-IMPORTED-P"
                    "MIGRATE-SESSION-PLUGIN-COMPOSITION"
                    "UNSUPPORTED-SESSION-VERSION"
                    "INVALID-SESSION-MIGRATION"))
    (multiple-value-bind (found status)
        (find-symbol symbol :ailh-session)
      (declare (ignore found))
      (is (null status)
          "removed session compatibility symbol ~A must stay absent" symbol)))
  (is (not (probe-file (merge-pathnames "src/session/persistence-codecs.lisp"
                                        (asdf:system-source-directory "ailh")))))
  (let ((removed-strings '("legacy-unrecorded"
                           "legacy-p"
                           "legacy-imported"
                           "migrate-session-plugin-composition"
                           "migrate-session-data"
                           "encode-session-snapshot"
                           "decode-session-snapshot"
                           "file-legacy-path"
                           "load-legacy-snapshot"
                           "legacy-session-file")))
    (dolist (pathname (%m30-source-files))
      (let ((source (uiop:read-file-string pathname)))
        (dolist (needle removed-strings)
          (is (not (search needle source))
              "removed persisted-data compatibility ~A must not remain in ~A"
              needle (namestring pathname))))))
  (dolist (path '("src/content/contracts.lisp"
                  "src/content/content-store.lisp"
                  "src/persistence/util.lisp"))
    (let ((source (%m29-read-file path)))
      (dolist (needle '("legacy-content-digest"
                        "legacy-artifact-id"
                        "legacy-digest-file"))
        (is (not (search needle source))
            "removed digest compatibility ~A must not remain in ~A" needle path))))
  (is (null (find-symbol "TASK-LEGACY-STATUSES" :ailh-orchestration)))
  (is (not (valid-task-transition-p :pending :queued)))
  (is (not (valid-task-transition-p :in-progress :running)))
  (is (valid-task-transition-p :created :queued))
  (let ((task-source (%m29-read-file "src/orchestration/task.lisp"))
        (scheduler-source (%m29-read-file "src/orchestration/scheduler.lisp")))
    (is (not (search "task-legacy-statuses" task-source)))
    (is (not (search ":pending" task-source)))
    (is (not (search ":in-progress" task-source)))
    (is (not (search ":pending" scheduler-source)))
    (is (not (search ":in-progress" scheduler-source)))))

(test llm-profile-and-stream-compatibility-aliases-are-removed
  (dolist (kind '(:deepseek-messages :openai :openai-chat))
    (signals invalid-provider-config
      (make-provider-from-config (list :kind kind))))
  (signals invalid-stream-event
    (make-stream-finish :finish-reason :length))
  (let ((model-source (%m29-read-file "src/llm/model.lisp"))
        (config-source (%m29-read-file "src/llm/providers/config.lisp")))
    (is (not (search ":length" model-source)))
    (is (not (search ":deepseek-messages" config-source)))
    (is (not (search ":openai-chat" config-source)))))

(test llm-stream-v2-adapter-and-capability-surfaces-are-removed
  (dolist (symbol '("STREAM-V2-ADAPTER"
                    "MAKE-STREAM-V2-ADAPTER"
                    "PROVIDER-STREAM-V2"
                    "STREAM-V2-ONCE-WITH-CONTEXT"
                    "GATEWAY-STREAM-V2"
                    "MODEL-CAPABILITY-SUPPORTS-STREAMING-V2-P"))
    (multiple-value-bind (found status)
        (find-symbol symbol :ailh-llm)
      (declare (ignore found))
      (is (null status)
          "removed stream compatibility symbol ~A must stay absent" symbol)))
  (let ((removed-strings '("stream-v2-adapter"
                           "provider-stream-v2"
                           "gateway-stream-v2"
                           "stream-v2-once-with-context"
                           "supports-streaming-v2-p"
                           "streaming-v2"
                           ":stream-v2")))
    (dolist (pathname (%m30-source-files))
      (let ((source (uiop:read-file-string pathname)))
        (dolist (needle removed-strings)
          (is (not (search needle source))
              "removed stream compatibility ~A must not remain in ~A"
              needle (namestring pathname))))))
  (let ((capability (make-model-capability :model "stream-model")))
    (is (model-capability-feature-p capability :streaming))
    (signals invalid-provider-config
      (model-capability-feature-p capability :streaming-v2))))

(test generic-extension-payload-and-conversation-cache-compatibility-are-removed
  (let ((event (make-persistent-event :aggregate-type :test
                                      :aggregate-id "unregistered"
                                      :event-type :unregistered
                                      :payload '(:value 8))))
    (signals invalid-persistence-codec
      (persistent-event-data event))
    (signals invalid-persistence-codec
      (decode-persistent-event-payload :unregistered '(:value 8)))
    (signals invalid-persistence-codec
      (persistent-event-from-data
       (list :id "event-x" :aggregate-type :test :aggregate-id "unregistered"
             :event-type :unregistered :payload '(:value 8)))))
  (is (null (find-symbol "%CONVERSATION-MESSAGES" :ailh-agent)))
  (let ((event-source (%m29-read-file "src/persistence/event-store.lisp"))
        (conversation-source (%m29-read-file "src/agent/conversation.lisp")))
    (dolist (needle '("or copy it unchanged"
                      "retain the generic portable plist payload"
                      "return PAYLOAD unchanged for compatibility"
                      "generic extension events"))
      (is (not (search needle event-source))
          "removed event payload compatibility ~A must not remain" needle))
    (dolist (needle '("%conversation-messages"
                      "local newest-first message cache"
                      "for compatibility"))
      (is (not (search needle conversation-source))
          "removed conversation cache compatibility ~A must not remain" needle))
    (is (search "make-session-log" conversation-source))))

(defun %m29-file-line-count (relative)
  (with-input-from-string (stream (%m29-read-file relative))
    (loop for line = (read-line stream nil nil)
          while line count line)))

(test m29-application-service-and-cli-decomposition-boundaries
  (let ((cli-deps (%direct-system-dependencies "ailh-cli"))
        (control-deps (%direct-system-dependencies "ailh-control")))
    (is (member "ailh-services" cli-deps :test #'string=))
    (is (member "ailh-protocols" cli-deps :test #'string=))
    (is (not (member "ailh-control" cli-deps :test #'string=)))
    (dolist (required '("ailh-agent" "ailh-session"
                        "ailh-orchestration-runtime-protocol"))
      (is (member required control-deps :test #'string=)))
    (is (not (member "ailh-orchestration-runtime" control-deps :test #'string=)))
    (is (not (member "ailh-orchestration" control-deps :test #'string=)))
    (is (not (member "ailh-integrations" control-deps :test #'string=)))
    (dolist (forbidden '("ailh-cli" "ailh-product"))
      (is (not (member forbidden control-deps :test #'string=)))))
  (let ((cli-files (list "src/cli/context.lisp"
                         "src/cli/cli.lisp"
                         "src/cli/interactive.lisp"
                         "src/cli/human-commands.lisp"
                         "src/cli/reports.lisp"
                         "src/cli/render.lisp"
                         "src/cli/agent-handlers.lisp"
                         "src/cli/management-handlers.lisp"
                         "src/cli/session-handlers.lisp"
                         "src/cli/transport-handlers.lisp")))
    (dolist (file cli-files)
      (let ((source (%m29-read-file file)))
        (is (not (search "*cli-" source)) "global CLI state remains in ~A" file)
        (is (not (search "(control-host-" source))
            "CLI directly calls control host internals in ~A" file)))
    (is (not (probe-file (merge-pathnames "src/cli/profile.lisp"
                                          (asdf:system-source-directory "ailh")))))
    (is (not (probe-file (merge-pathnames "src/cli/attachments.lisp"
                                          (asdf:system-source-directory "ailh"))))))
  (dolist (path '("src/services/profile.lisp"
                  "src/services/attachments.lisp"
                  "src/services/application.lisp"
                  "src/services/application-profile.lisp"
                  "src/services/application-control.lisp"
                  "src/services/application-diagnostics.lisp"
                  "src/services/application-management.lisp"
                  "src/services/application-orchestration.lisp"
                  "src/services/application-recovery.lisp"
                  "src/control/host-session.lisp"
                  "src/control/host-approval.lisp"
                  "src/control/host-agent.lisp"
                  "src/control/host-orchestration.lisp"
                  "src/control/host-protocol.lisp"))
    (is (probe-file (merge-pathnames path
                                     (asdf:system-source-directory "ailh")))
        "missing decomposed module ~A" path))
  (is (< (%m29-file-line-count "src/control/host.lisp") 500))
  (dolist (path '("src/integrations/mcp-config.lisp"
                  "src/integrations/mcp-client.lisp"
                  "src/integrations/mcp-client-handlers.lisp"
                  "src/integrations/mcp-client-transport.lisp"
                  "src/integrations/mcp-client-requests.lisp"
                  "src/integrations/mcp-features.lisp"
                  "src/integrations/lsp-config.lisp"
                  "src/integrations/lsp-features.lisp"
                  "src/workflow/workflow-definition.lisp"
                  "src/workflow/workflow-run.lisp"
                  "src/orchestration-runtime/runtime.lisp"
                  "src/orchestration-runtime/tools.lisp"
                  "src/agent/loop-steps.lisp"
                  "src/agent/loop.lisp"))
    (is (<= (%m29-file-line-count path) 1000)
        "split module ~A remains oversized" path)))

(test m31-model-gateway-and-telemetry-boundaries
  (let ((foundation-deps (%direct-system-dependencies "ailh-foundation"))
        (llm-deps (%direct-system-dependencies "ailh-llm"))
        (agent-deps (%direct-system-dependencies "ailh-agent"))
        (tools-deps (%direct-system-dependencies "ailh-tools")))
    (is (member "ailh-kernel" foundation-deps :test #'string=))
    (is (member "ailh-foundation" llm-deps :test #'string=))
    (is (member "ailh-llm" agent-deps :test #'string=))
    (is (not (member "ailh-tools" llm-deps :test #'string=)))
    (is (not (member "ailh-agent" foundation-deps :test #'string=)))
    (is (not (member "ailh-llm" tools-deps :test #'string=))))
  (is (not (probe-file (merge-pathnames "src/llm/providers/routing.lisp"
                                        (asdf:system-source-directory "ailh")))))
  (let ((llm-symbol (find-symbol "MAKE-ROUTING-PROVIDER" :ailh-llm))
        (gateway-symbol (find-symbol "GATEWAY-COMPLETE" :ailh-llm))
        (context-symbol (find-symbol "INSTALL-MODEL-GATEWAY" :ailh-llm)))
    (is (symbolp llm-symbol))
    (is (symbolp gateway-symbol))
    (is (symbolp context-symbol))
    (multiple-value-bind (provider-symbol provider-status)
        (find-symbol "MAKE-ROUTING-PROVIDER" :ailh-llm-providers)
      (declare (ignore provider-symbol))
      (is (not (eq :external provider-status))))))

(test m32-security-and-execution-core-boundaries
  (let ((tools-deps (%direct-system-dependencies "ailh-tools"))
        (adapters-deps (%direct-system-dependencies "ailh-execution-adapters"))
        (security-deps (%direct-system-dependencies "ailh-security"))
        (execution-deps (%direct-system-dependencies "ailh-execution-core"))
        (orchestration-deps (%direct-system-dependencies "ailh-orchestration"))
        (agent-deps (%direct-system-dependencies "ailh-agent"))
        (control-deps (%direct-system-dependencies "ailh-control"))
        (kernel-deps (%direct-system-dependencies "ailh-kernel")))
    (is (equal '("ailh-platform") kernel-deps))
    (is (member "ailh-kernel" security-deps :test #'string=))
    (is (member "ailh-foundation" security-deps :test #'string=))
    (dolist (forbidden '("ailh-execution-core"
                         "ailh-tools" "ailh-agent" "ailh-orchestration"
                         "ailh-control" "ailh-cli" "ailh-product"))
      (is (not (member forbidden security-deps :test #'string=))
          "security must not depend on ~A" forbidden))
    (is (member "ailh-kernel" execution-deps :test #'string=))
    (is (member "ailh-security" execution-deps :test #'string=))
    (is (member "ailh-kernel" tools-deps :test #'string=))
    (is (member "ailh-foundation" tools-deps :test #'string=))
    (is (member "ailh-security" tools-deps :test #'string=))
    (is (member "ailh-execution-core" tools-deps :test #'string=))
    (is (not (member "ailh-execution-adapters" tools-deps :test #'string=)))
    (dolist (required '("ailh-kernel" "ailh-foundation" "ailh-security"
                        "ailh-execution-core" "ailh-tools"))
      (is (member required adapters-deps :test #'string=)
          "execution adapters must depend on ~A" required))
    (dolist (forbidden '("ailh-control" "ailh-cli" "ailh-product"))
      (is (not (member forbidden adapters-deps :test #'string=))
          "execution adapters must not depend on ~A" forbidden))
    (is (not (member "ailh-execution-adapters" control-deps :test #'string=)))
    (is (member "ailh-execution-adapters" (%direct-system-dependencies "ailh-product")
                :test #'string=))
    (is (member "ailh-security" orchestration-deps :test #'string=))
    (is (not (member "ailh-security" agent-deps :test #'string=)))
    (is (not (member "ailh-security" control-deps :test #'string=)))
    (is (not (member "ailh-execution-core" control-deps :test #'string=)))
    (is (member "ailh-tools" control-deps :test #'string=))
    (is (not (member "ailh-control" execution-deps :test #'string=)))
    (is (not (member "ailh-llm" tools-deps :test #'string=))))
  (let ((execution-source (%m29-read-file "src/execution/adapters/execution.lisp"))
        (run-code-source (%m29-read-file "src/execution/adapters/run-code.lisp"))
        (tools-boundaries (%m29-read-file "src/tools/boundaries.lisp"))
        (tools-pipeline (%m29-read-file "src/tools/pipeline.lisp"))
        (execution-service-source
          (%m29-read-file "src/execution/core/service.lisp"))
        (workflow-run-source (%m29-read-file "src/workflow/workflow-run.lisp"))
        (workflow-version-activity-source
          (%m29-read-file "src/workflow/workflow-version-activity.lisp"))
        (runtime-source (%m29-read-file "src/runtime/runtime.lisp")))
    (is (search "authorize-tool-operation" tools-boundaries))
    (is (search "make-local-process-execution-backend" tools-boundaries))
    (is (search "security-decision" tools-boundaries))
    (is (search "authorize-security-request" tools-boundaries))
    (is (not (search "evaluate-policy" tools-boundaries)))
    (is (search "authorize-security-request" tools-pipeline))
    (is (not (search "evaluate-policy" tools-pipeline)))
    (is (search "security-policy-denied" tools-pipeline))
    (is (search "authorize-security-request" execution-service-source))
    (is (not (search "evaluate-policy" execution-service-source)))
    (is (search "authorize-security-request" workflow-run-source))
    (is (search "%workflow-authorize-approval"
                workflow-version-activity-source))
    (is (search "make-function-execution-backend" execution-source))
    (is (search "authorize-tool-operation" execution-source))
    (is (search "execute-with-service" execution-source))
    (is (search "run-code-adapter-execute" run-code-source))
    (is (search "code-execution-error" run-code-source))
    (is (search "context-resolve-service" runtime-source))
    (is (not (search "install-security-manager" runtime-source)))
    (is (not (search "install-execution-service" runtime-source))))
  (dolist (symbol-name '("EVALUATE-POLICY" "EXPLAIN-POLICY-DECISION"
                         "REGISTER-POLICY" "MAKE-SECURITY-MANAGER"
                         "ISSUE-CAPABILITY" "DELEGATE-CAPABILITY"
                         "REVOKE-CAPABILITY" "VALIDATE-CAPABILITY"
                         "AUTHORIZE-SECURITY-REQUEST"
                         "MAKE-SECURITY-DECISION-PIPELINE"))
    (is (symbolp (find-symbol symbol-name :ailh-security))))
  (dolist (symbol-name '("EXECUTE-WITH-SERVICE" "MAKE-EXECUTION-BACKEND"
                         "EXECUTION-SERVICE-HEALTH" "EXECUTION-PROFILE-ALLOWS-OPERATION-P"
                         "MAKE-EXECUTION-USAGE-LEDGER" "EXECUTION-USAGE-LEDGER-RECORD"
                         "EXECUTION-SERVICE-USAGE-LEDGER"
                         "PREPARE-EXECUTION-ISOLATION"
                         "MAKE-CONTAINER-EXECUTION-BACKEND"
                         "MAKE-REMOTE-WORKER-EXECUTION-BACKEND"
                         "VALIDATE-CONTAINER-PROFILE"
                         "VALIDATE-REMOTE-EXECUTION-MESSAGE"))
    (is (symbolp (find-symbol symbol-name :ailh-execution-core))))
  (dolist (path '("src/security/package.lisp"
                  "src/security/conditions.lisp"
                  "src/security/model.lisp"
                  "src/security/capability.lisp"
                  "src/security/approval.lisp"
                  "src/security/pipeline.lisp"
                  "src/execution/core/advanced.lisp"
                  "src/execution/core/ledger.lisp"
                  "src/execution/core/isolation.lisp"
                  "src/execution/core/container.lisp"
                  "src/execution/core/remote.lisp"
                  "src/execution/core/remote-message.lisp"
                  "src/execution/core/remote-channel.lisp"
                  "src/execution/core/remote-backend.lisp"
                  "src/execution/adapters/package.lisp"
                  "src/execution/adapters/config.lisp"
                  "src/execution/adapters/adapters.lisp"
                  "src/execution/adapters/run-code.lisp"
                  "src/execution/adapters/terminal.lisp"
                  "src/execution/adapters/worktree.lisp"
                  "src/execution/adapters/execution.lisp"
                  "src/execution/adapters/advanced-protocol.lisp"))
    (is (probe-file (merge-pathnames path
                                     (asdf:system-source-directory "ailh")))))
  (is (not (probe-file
            (merge-pathnames "src/execution/security/package.lisp"
                             (asdf:system-source-directory "ailh")))))
  (is (not (probe-file
            (merge-pathnames "src/tools/execution-adapters/package.lisp"
                             (asdf:system-source-directory "ailh")))))
  (dolist (symbol-name '("RUN-CODE-ADAPTER" "MAKE-RUN-CODE-ADAPTER"
                         "RUN-CODE-ADAPTER-CONFIG"
                         "RUN-CODE-ADAPTER-EXECUTE"
                         "ADVANCED-EXECUTION-RUN-CODE-ADAPTER"))
    (is (symbolp (find-symbol symbol-name :ailh-execution-adapters))))
  (is (symbolp (find-symbol "AUTHORIZE-TOOL-OPERATION" :ailh-tools)))
  (is (symbolp (find-symbol "MAKE-LOCAL-PROCESS-EXECUTION-BACKEND" :ailh-tools)))
  (dolist (symbol-name '("RUNTIME-SECURITY-MANAGER" "RUNTIME-EXECUTION-SERVICE"))
    (is (symbolp (find-symbol symbol-name :ailh-runtime)))))

(test r304-builtins-live-under-builtins-not-control
  (let* ((root (asdf:system-source-directory "ailh"))
         (builtins-deps (%direct-system-dependencies "ailh-builtins"))
         (control-deps (%direct-system-dependencies "ailh-control"))
         (product-deps (%direct-system-dependencies "ailh-product"))
         (offenders '()))
    (dolist (required '("ailh-kernel" "ailh-foundation" "ailh-platform"
                        "ailh-content" "ailh-tools" "ailh-execution-core"))
      (is (member required builtins-deps :test #'string=)
          "builtins must depend on ~A" required))
    (dolist (forbidden '("ailh-execution-adapters" "ailh-control" "ailh-runtime"
                         "ailh-management" "ailh-services" "ailh-protocols"
                         "ailh-cli" "ailh-product"))
      (is (not (member forbidden builtins-deps :test #'string=))
          "builtins must not depend on ~A" forbidden))
    (is (not (member "ailh-builtins" control-deps :test #'string=)))
    (is (member "ailh-builtins" product-deps :test #'string=))
    (labels ((walk (directory)
               (dolist (file (uiop:directory-files directory "*.lisp"))
                 (let ((source (uiop:read-file-string file)))
                   (when (or (search "ailh-control" source)
                             (search "(in-package #:ailh-control" source)
                             (search "(in-package #:ailh-runtime" source))
                     (push file offenders))))
               (dolist (subdirectory (uiop:subdirectories directory))
                 (walk subdirectory))))
      (walk (merge-pathnames "src/builtins/" root)))
    (is (null offenders)
        "builtins source must not import control/runtime packages: ~{~A~^, ~}"
        offenders)
    (is (probe-file (merge-pathnames "src/builtins/package.lisp" root)))
    (is (not (probe-file (merge-pathnames "src/control/builtins/package.lisp"
                                          root))))
    (is (probe-file (merge-pathnames "ailh-builtins.asd" root)))
    (is (symbolp (find-symbol "REGISTER-BUILTIN-TOOLS" :ailh-builtins)))
    (is (symbolp (find-symbol "BUILTIN-TOOL-DEFINITIONS" :ailh-builtins)))
    (is (symbolp (find-symbol "BUILTIN-TOOL-IDS" :ailh-builtins)))))

(test r303-execution-adapters-live-under-execution-not-tools
  (let* ((root (asdf:system-source-directory "ailh"))
         (tools-root (merge-pathnames "src/tools/" root))
         (offenders '()))
    (labels ((walk (directory)
               (dolist (file (uiop:directory-files directory "*.lisp"))
                 (when (search "ailh-execution-adapters"
                               (uiop:read-file-string file))
                   (push file offenders)))
               (dolist (subdirectory (uiop:subdirectories directory))
                 (walk subdirectory))))
      (walk tools-root))
    (is (null offenders)
        "tools source must not depend on execution adapters: ~{~A~^, ~}"
        offenders)
    (is (not (probe-file (merge-pathnames "src/tools/execution-adapters/package.lisp"
                                          root))))
    (is (probe-file (merge-pathnames "src/execution/adapters/package.lisp"
                                     root)))
    (is (probe-file (merge-pathnames "ailh-execution-adapters.asd" root)))
    (let ((tools-deps (%direct-system-dependencies "ailh-tools"))
          (adapters-deps (%direct-system-dependencies "ailh-execution-adapters")))
      (is (not (member "ailh-execution-adapters" tools-deps :test #'string=)))
      (is (member "ailh-execution-core" tools-deps :test #'string=))
      (is (member "ailh-tools" adapters-deps :test #'string=))
      (is (member "ailh-execution-core" adapters-deps :test #'string=)))))

(test m33-persistence-recovery-and-lease-boundaries
  (let ((session-deps (%direct-system-dependencies "ailh-session"))
        (control-deps (%direct-system-dependencies "ailh-control")))
    (dolist (required '("ailh-agent" "ailh-llm" "ailh-persistence"))
      (is (member required session-deps :test #'string=)))
    (dolist (forbidden '("ailh-control" "ailh-cli" "ailh-integrations"
                         "ailh-orchestration" "ailh-product"))
      (is (not (member forbidden session-deps :test #'string=))))
    (is (member "ailh-session" control-deps :test #'string=)))
  (let ((persistence-deps (%direct-system-dependencies "ailh-persistence")))
    (dolist (required '("ailh-kernel" "ailh-platform"))
      (is (member required persistence-deps :test #'string=)))
    (dolist (forbidden '("ailh-agent" "ailh-llm" "ailh-tools"
                         "ailh-session" "ailh-control" "ailh-cli"
                         "ailh-orchestration" "ailh-integrations"
                         "ailh-product"))
      (is (not (member forbidden persistence-deps :test #'string=))
          "persistence must not depend on ~A" forbidden)))
  (dolist (path '("src/persistence/package.lisp"
                  "src/persistence/conditions.lisp"
                  "src/persistence/protocol.lisp"
                  "src/persistence/util.lisp"
                  "src/persistence/codecs.lisp"
                  "src/persistence/model.lisp"
                  "src/persistence/event-store.lisp"
                  "src/persistence/snapshot.lisp"
                  "src/persistence/delivery.lisp"
                  "src/persistence/idempotency.lisp"
                  "src/persistence/reconciliation.lisp"
                  "src/persistence/service.lisp"
                  "src/persistence/recovery.lisp"
                  "src/persistence/recovery-scan.lisp"
                  "src/persistence/recovery-handlers.lisp"))
    (let ((source (%m29-read-file path)))
      (is (not (search "ailh-control:" source))
          "persistence reaches control layer in ~A" path)
      (is (not (search "ailh-runtime:" source))
          "persistence reaches runtime layer in ~A" path)
      (is (not (search "ailh-orchestration:" source))
          "persistence reaches orchestration layer in ~A" path)
      (is (not (search "ailh-session:" source))
          "persistence reaches session layer in ~A" path)
      (is (not (search "ailh-agent:" source))
          "persistence reaches agent layer in ~A" path)
      (is (not (search "ailh-agent-lifecycle:" source))
          "persistence reaches agent lifecycle layer in ~A" path)))
  (let ((event-source (%m29-read-file "src/persistence/event-store.lisp"))
        (service-source (%m29-read-file "src/persistence/service.lisp"))
        (recovery-source (%m29-read-file "src/persistence/recovery.lisp"))
        (recovery-scan-source
          (%m29-read-file "src/persistence/recovery-scan.lisp"))
        (recovery-handlers-source
          (%m29-read-file "src/persistence/recovery-handlers.lisp"))
        (bridge-source (%m29-read-file "src/session/persistence-bridge.lisp"))
        (app-recovery-source
          (%m29-read-file "src/services/application-recovery.lisp")))
    (is (search ":persistence-event" event-source))
    (is (search "\"persistence\"" event-source))
    (is (search "encode-persistent-event-payload" event-source))
    (is (search "decode-persistent-event-payload" event-source))
    (is (search "make-extension-event" bridge-source))
    (is (search "persistence-session-event-record" bridge-source))
    (is (search "commit-state-transition" service-source))
    (is (search "make-recovery-manager" recovery-source))
    (is (search "recovery-status" recovery-source))
    (is (search "scan-incomplete-runs" recovery-scan-source))
    (is (search "scan-incomplete-tasks" recovery-scan-source))
    (is (search "scan-incomplete-workflows" recovery-scan-source))
    (is (search "scan-incomplete-approvals" recovery-scan-source))
    (is (search "select-recovery-checkpoint" recovery-scan-source))
    (is (search "recover-agent-run" recovery-handlers-source))
    (is (search "run-recovery-cycle" recovery-handlers-source))
    (is (search "reconcile-external-execution" recovery-handlers-source))
    (is (search "application-service-recovery" app-recovery-source)))
  (dolist (symbol-name '("APPEND-EVENT" "QUERY-EVENTS" "REPLAY-EVENTS"
                         "VERIFY-EVENT-CHAIN" "GET-EVENT-POSITION"
                         "CREATE-CHECKPOINT" "LATEST-CHECKPOINT"
                         "RESTORE-CHECKPOINT" "INVALIDATE-CHECKPOINT"
                         "CREATE-DEFINITION-SNAPSHOT" "VERIFY-DEFINITION-SNAPSHOT"
                         "ENQUEUE-OUTBOX" "INBOX-PROCESS-ONCE"
                         "CALL-WITH-IDEMPOTENCY" "RECONCILE-SIDE-EFFECT"
                         "ACQUIRE-RUNTIME-LEASE" "RENEW-RUNTIME-LEASE"
                         "RELEASE-RUNTIME-LEASE" "CALL-WITH-TRANSACTION"
                         "COMMIT-STATE-TRANSITION" "SCAN-INCOMPLETE-RUNS"
                         "RECOVER-AGENT-RUN" "RECOVER-TASK" "RECOVER-WORKFLOW"
                         "RECOVER-APPROVAL" "RECONCILE-EXTERNAL-EXECUTION"
                         "RUN-RECOVERY-CYCLE" "RECOVERY-STATUS"))
    (is (symbolp (find-symbol symbol-name :ailh-persistence))))
  (is (symbolp (find-symbol "APPLICATION-SERVICE-RECOVERY"
                            :ailh-services))))

(test persistence-codec-registration-boundary
  (dolist (path '("src/persistence/codecs.lisp"
                  "src/persistence/event-store.lisp"
                  "src/persistence/snapshot.lisp"))
    (let ((source (%m29-read-file path)))
      (dolist (forbidden '("ailh-agent:" "ailh-agent-lifecycle:"
                           "ailh-session:" "ailh-orchestration:"
                           "ailh-control:" "ailh-runtime:"))
        (is (not (search forbidden source))
            "persistence codec code reaches domain/application package ~A in ~A"
            forbidden path))))
  (is (not (probe-file (merge-pathnames "src/session/persistence-codecs.lisp"
                                        (asdf:system-source-directory "ailh")))))
  (let ((agent-codecs (%m29-read-file "src/agent/lifecycle/persistence-codecs.lisp"))
        (orchestration-codecs (%m29-read-file "src/orchestration/persistence-codecs.lisp"))
        (workflow-codecs (%m29-read-file "src/workflow/persistence-codecs.lisp"))
        (snapshot-source (%m29-read-file "src/persistence/snapshot.lisp")))
    (is (search "register-persistence-event-codec" agent-codecs))
    (is (search "register-persistence-snapshot-codec" agent-codecs))
    (is (search "register-persistence-event-codec" orchestration-codecs))
    (is (search "register-persistence-snapshot-codec" orchestration-codecs))
    (is (search "register-persistence-event-codec" workflow-codecs))
    (is (search "register-persistence-snapshot-codec" workflow-codecs))
    (is (search "encode-definition-snapshot-content" snapshot-source))
    (is (search "decode-definition-snapshot-content" snapshot-source)))
  (dolist (symbol-name '("PERSISTENCE-CODEC-REGISTRY"
                         "MAKE-PERSISTENCE-CODEC-REGISTRY"
                         "CURRENT-PERSISTENCE-CODEC-REGISTRY"
                         "WITH-PERSISTENCE-CODEC-REGISTRY"
                         "REGISTER-PERSISTENCE-CODEC"
                         "REGISTER-PERSISTENCE-EVENT-CODEC"
                         "REGISTER-PERSISTENCE-SNAPSHOT-CODEC"
                         "FIND-PERSISTENCE-CODEC"
                         "FIND-PERSISTENCE-EVENT-CODEC"
                         "FIND-PERSISTENCE-SNAPSHOT-CODEC"
                         "ENCODE-PERSISTENT-EVENT-PAYLOAD"
                         "DECODE-PERSISTENT-EVENT-PAYLOAD"
                         "ENCODE-DEFINITION-SNAPSHOT-CONTENT"
                         "DECODE-DEFINITION-SNAPSHOT-CONTENT"
                         "CREATE-DEFINITION-SNAPSHOT-FOR-VALUE"))
    (is (symbolp (find-symbol symbol-name :ailh-persistence))
        "persistence must export ~A" symbol-name)))

(test session-backend-adapter-consolidation-and-store-compat-removal
  (let ((root (asdf:system-source-directory "ailh"))
        (protocol (%m29-read-file "src/persistence/protocol.lisp"))
        (bridge (%m29-read-file "src/session/persistence-bridge.lisp"))
        (memory (%m29-read-file "src/session/memory-backend.lisp"))
        (file (%m29-read-file "src/session/file-backend.lisp")))
    (dolist (token '("persistence-session-adapter-p"
                     "persistence-session-adapter-kind"
                     "persistence-session-adapter-ids"
                     "persistence-session-adapter-exists-p"
                     "persistence-session-adapter-delete"))
      (is (search token protocol))
      (is (symbolp (find-symbol (string-upcase token) :ailh-persistence))))
    (is (not (search "persistence-session-snapshot" protocol)))
    (dolist (token '("persistence-session-snapshot-p" "persistence-session-snapshot-save"
                     "persistence-session-snapshot-load"))
      (multiple-value-bind (symbol status)
          (find-symbol (string-upcase token) :ailh-persistence)
        (declare (ignore symbol))
        (is (not (eq :external status)))))
    (is (search "persistence-session-backend-ids ((backend t))" protocol))
    (is (search "defmethod persistence-session-adapter-p ((backend session-backend))" bridge))
    (is (not (search "session-store" bridge)))
    (is (not (probe-file (merge-pathnames "src/session/store.lisp" root)))
        "M5 session-store compatibility facade must be removed")
    (is (search "%backend-load" memory))
    (is (search "%backend-load" file))
    (is (search "%backend-materialize-generation" memory))
    (is (search "%backend-materialize-generation" file)))
  (dolist (symbol-name '("SESSION-STORE-SAVE" "SESSION-STORE-LOAD" "SESSION-STORE-DELETE"
                         "SESSION-STORE-IDS" "SESSION-STORE-CONTAINS-P"
                         "MEMORY-SESSION-STORE" "FILE-SESSION-STORE"
                         "FILE-SESSION-STORE-DIRECTORY" "SAVE-SESSION-WITH-CONTEXT"
                         "LOAD-SESSION-WITH-CONTEXT" "PERSIST-AGENT-SESSION"
                         "PERSIST-AGENT-SESSION-WITH-CONTEXT" "SESSION-STORE-MISSING"))
    (multiple-value-bind (symbol status)
        (find-symbol symbol-name :ailh-session)
      (declare (ignore symbol))
      (is (not (eq :external status))
          "old session-store compatibility symbol ~A must be removed" symbol-name)))
  (dolist (symbol-name '("SESSION-BACKEND" "MAKE-MEMORY-SESSION-BACKEND"
                         "MAKE-FILE-SESSION-BACKEND" "SESSION-BACKEND-IDS"
                         "SESSION-BACKEND-EXISTS-P" "SESSION-BACKEND-DELETE"
                         "SESSION-BACKEND-IMPORT-SESSION" "OPEN-SESSION-HANDLE"))
    (is (eq :external (nth-value 1 (find-symbol symbol-name :ailh-session)))
        "session backend symbol ~A must be exported" symbol-name)))

(test m34-agent-lifecycle-plugin-lifecycle-and-capability-boundaries
  (let ((agent-deps (%direct-system-dependencies "ailh-agent"))
        (session-deps (%direct-system-dependencies "ailh-session"))
        (control-deps (%direct-system-dependencies "ailh-control"))
        (kernel-deps (%direct-system-dependencies "ailh-kernel")))
    (is (equal '("ailh-platform") kernel-deps))
    (is (member "ailh-foundation" agent-deps :test #'string=))
    (is (member "ailh-llm" agent-deps :test #'string=))
    (is (member "ailh-tools" agent-deps :test #'string=))
    (is (not (member "ailh-session" agent-deps :test #'string=)))
    (is (member "ailh-agent" session-deps :test #'string=))
    (is (member "ailh-agent" control-deps :test #'string=)))
  (dolist (path '("src/agent/lifecycle/package.lisp"
                  "src/agent/lifecycle/conditions.lisp"
                  "src/agent/lifecycle/middleware.lisp"
                  "src/agent/lifecycle/scheduler.lisp"
                  "src/agent/lifecycle/definition.lisp"
                  "src/agent/lifecycle/registry.lisp"
                  "src/agent/lifecycle/manager.lisp"
                  "src/agent/lifecycle/run.lisp"))
    (is (probe-file (merge-pathnames path
                                     (asdf:system-source-directory "ailh")))))
  (let ((agent-source (%m29-read-file "src/agent/lifecycle/run.lisp"))
        (manager-source (%m29-read-file "src/agent/lifecycle/manager.lisp"))
        (runtime-source (%m29-read-file "src/runtime/runtime.lisp"))
        (loader-source (%m29-read-file "src/kernel/loader.lisp"))
        (dynamic-source (%m29-read-file "src/kernel/dynamic.lisp")))
    (is (search "run-agent-middleware-chain" agent-source))
    (is (search "run-with-agent-scheduler" agent-source))
    (is (search "resume-agent-run" agent-source))
    (is (search "recover-managed-agent-run" manager-source))
    (is (search "create-checkpoint" manager-source))
    (is (search "%runtime-service-component" runtime-source))
    (is (search "validate-plugin-descriptor-compatibility" loader-source))
    (is (search "plugin-bundle-report" loader-source))
    (is (search "kernel-unload-plugin" dynamic-source))
    (is (search "kernel-replace-plugin" dynamic-source))
    (is (search "plugin-manager-unload" dynamic-source))
    (is (search "plugin-manager-activate" dynamic-source))
    (is (search "kernel-upgrade-plugin" dynamic-source))
    (is (search "kernel-health-check" dynamic-source)))
  (dolist (symbol-name '("MAKE-AGENT-DEFINITION" "MAKE-AGENT-REGISTRY"
                         "MAKE-AGENT-MANAGER" "CREATE-AGENT-RUN"
                         "RUN-AGENT-RUN" "PAUSE-AGENT-RUN" "RESUME-AGENT-RUN"
                         "CHECKPOINT-AGENT-RUN" "RECOVER-MANAGED-AGENT-RUN"
                         "MAKE-AGENT-MIDDLEWARE" "RUN-AGENT-MIDDLEWARE-CHAIN"
                         "MAKE-SYNCHRONOUS-AGENT-SCHEDULER"))
    (is (symbolp (find-symbol symbol-name :ailh-agent-lifecycle))))
  (dolist (symbol-name '("PLUGIN-RESOLVE" "PLUGIN-INITIALIZE" "PLUGIN-ACTIVATE"
                         "PLUGIN-DEACTIVATE" "PLUGIN-STOP" "PLUGIN-UNLOAD"
                         "PLUGIN-HEALTH" "PLUGIN-MIGRATE"
                         "PLUGIN-UPGRADE-INSTANCE" "KERNEL-RESOLVE-PLUGIN"
                         "KERNEL-UNLOAD-PLUGIN" "KERNEL-REPLACE-PLUGIN"
                         "KERNEL-HEALTH-CHECK" "KERNEL-UPGRADE-PLUGIN"
                         "PLUGIN-MANAGER-REGISTER" "PLUGIN-MANAGER-RESOLVE"
                         "PLUGIN-MANAGER-INITIALIZE" "PLUGIN-MANAGER-ACTIVATE"
                         "PLUGIN-MANAGER-DEACTIVATE" "PLUGIN-MANAGER-STOP"
                         "PLUGIN-MANAGER-UNLOAD" "PLUGIN-MANAGER-RESTART"
                         "PLUGIN-MANAGER-RECOVER"
                         "PLUGIN-DESCRIPTOR-COMPATIBILITY-REPORT"
                         "PLUGIN-BUNDLE-REPORT" "SERVICE-DEFINITION-CONTRACT-VERSION"))
    (is (symbolp (find-symbol symbol-name :ailh-kernel))))
  (dolist (symbol-name '("MAKE-RUNTIME-CAPABILITY-REGISTRY" "RUNTIME-CAPABILITY-REGISTER"
                         "RUNTIME-CAPABILITY-RESOLVE" "MAKE-RUNTIME-CAPABILITY-PLUGIN"
                         "RUNTIME-CAPABILITY-REGISTRY-OF"))
    (multiple-value-bind (symbol status)
        (find-symbol symbol-name :ailh-runtime)
      (declare (ignore symbol))
      (is (not (eq :external status))
          "removed runtime compatibility symbol ~A must not be exported"
          symbol-name))))

(test m35-orchestration-runtime-and-workflow-boundaries
  (let ((orchestration-deps (%direct-system-dependencies "ailh-orchestration")))
    (dolist (required '("ailh-agent" "ailh-session"))
      (is (member required orchestration-deps :test #'string=)))
    (dolist (forbidden '("ailh-control" "ailh-cli" "ailh-integrations"
                         "ailh-orchestration" "ailh-workflow" "ailh-product"))
      (is (not (member forbidden orchestration-deps :test #'string=)))))
  (let ((modules
          '("src/orchestration/budget.lisp"
            "src/orchestration/agent-registry.lisp"
            "src/orchestration/message.lisp"
            "src/orchestration/scheduler.lisp"
            "src/orchestration/handoff.lisp"
            "src/orchestration/supervisor.lisp"
            "src/orchestration/result-aggregation.lisp"
            "src/orchestration/blackboard.lisp"
            "src/orchestration/selection.lisp"
            "src/orchestration/coordination-run.lisp"
            "src/orchestration/coordination-strategy.lisp"
            "src/orchestration/coordination-strategies.lisp"
            "src/orchestration/group.lisp"
            "src/orchestration/task-result.lisp"
            "src/orchestration/task-record.lisp"
            "src/orchestration/task-store-actions.lisp"
            "src/orchestration/coordinator.lisp"
            "src/orchestration/coordinator-selection.lisp"
            "src/orchestration/coordinator-dispatch.lisp")))
    (dolist (path modules)
      (is (probe-file (merge-pathnames path
                                       (asdf:system-source-directory "ailh")))
          "missing decomposed orchestration module ~A" path)
      (is (<= (%m29-file-line-count path) 1000)
          "orchestration module ~A remains oversized" path)))
  (let ((runtime-source (%m29-read-file "src/orchestration-runtime/runtime.lisp"))
        (tools-source (%m29-read-file "src/orchestration-runtime/tools.lisp"))
        (budget-source (%m29-read-file "src/orchestration/budget.lisp"))
        (descriptor-source (%m29-read-file "src/orchestration/agent-registry.lisp"))
        (message-source (%m29-read-file "src/orchestration/message.lisp"))
        (handoff-source (%m29-read-file "src/orchestration/handoff.lisp"))
        (scheduler-source (%m29-read-file "src/orchestration/scheduler.lisp"))
        (supervisor-source (%m29-read-file "src/orchestration/supervisor.lisp"))
        (wv-definition (%m29-read-file "src/workflow/workflow-version-definition.lisp"))
        (wv-events (%m29-read-file "src/workflow/workflow-version-events.lisp"))
        (wv-activity (%m29-read-file "src/workflow/workflow-version-activity.lisp"))
        (wv-run (%m29-read-file "src/workflow/workflow-version-run.lisp"))
        (coordinator-source (%m29-read-file "src/orchestration/coordinator.lisp"))
        (coordinator-selection-source
          (%m29-read-file "src/orchestration/coordinator-selection.lisp"))
        (coordinator-dispatch-source
          (%m29-read-file "src/orchestration/coordinator-dispatch.lisp"))
        (projection-source (%m29-read-file "src/orchestration-runtime/projection.lisp")))
    (is (not (search "defun project-jobs" runtime-source)))
    (is (not (search "defun project-subagents" runtime-source)))
    (is (not (search "defun project-orchestration-state" runtime-source)))
    (is (<= (%m29-file-line-count "src/orchestration-runtime/tools.lisp") 300))
    (is (search "orchestration-register-tools" tools-source))
    (is (search "charge-budget" budget-source))
    (is (search "%with-budget-chain-locks" budget-source))
    (is (search "discover-agent-descriptors" descriptor-source))
    (is (search "message-router-publish" message-source))
    (is (search "request-handoff" handoff-source))
    (is (search "delegation-depth-exceeded" handoff-source))
    (is (search "scheduler-run-task-graph" scheduler-source))
    (is (search "scheduler-run-wave" scheduler-source))
    (is (search "supervisor-cancel" supervisor-source))
    (is (search "project-supervisors" supervisor-source))
    (is (search "restore-supervisor" supervisor-source))
    (is (search "workflow-activity-cycle" wv-definition))
    (is (search "workflow-version-pin" wv-definition))
    (is (search "workflow-version-decide" wv-events))
    (is (search "project-workflow-version-runs" wv-events))
    (is (search "call-with-platform-timeout" wv-activity))
    (is (search ":activity-retry" wv-activity))
    (is (search "compensation-finished" wv-run))
    (is (search "workflow-version-mismatch" wv-run))
    (is (search "resume-workflow-version" wv-run))
    (is (search "make-orchestration-coordinator" coordinator-source))
    (is (search "%coordinator-select-descriptor" coordinator-selection-source))
    (is (search "coordinator-dispatch-task" coordinator-dispatch-source))
    (is (search "coordinator-cancel-task" coordinator-dispatch-source))
    (is (search "project-supervisors" projection-source))
    (is (search "project-workflow-version-runs" projection-source)))
  (dolist (symbol-name '("MAKE-ORCHESTRATION-BUDGET" "CHARGE-BUDGET" "BUDGET-REMAINING"
                         "MAKE-AGENT-DESCRIPTOR-REGISTRY" "DISCOVER-AGENT-DESCRIPTORS"
                         "MAKE-MESSAGE-ROUTER" "MESSAGE-ROUTER-PUBLISH"
                         "MAKE-DELEGATION-CONTEXT" "DELEGATION-CONTEXT-CHILD"
                         "REQUEST-HANDOFF" "HANDOFF-REQUEST-TRANSITION"
                         "MAKE-ORCHESTRATION-SCHEDULER" "SCHEDULER-RUN-TASK-GRAPH"
                         "MAKE-SUPERVISOR" "SUPERVISOR-DELEGATE" "SUPERVISOR-CANCEL"
                         "PROJECT-SUPERVISORS" "RESTORE-SUPERVISOR"
                         "MAKE-ORCHESTRATION-COORDINATOR"
                         "COORDINATOR-DISPATCH-TASK" "COORDINATOR-CANCEL-TASK"))
    (is (symbolp (find-symbol symbol-name :ailh-orchestration)))))

(test r402-product-runtime-extraction-boundaries
  (dolist (path '("src/orchestration/product-runtime.lisp"
                  "src/orchestration/product-tools.lisp"
                  "src/orchestration/product-planning-tools.lisp"
                  "src/orchestration/product-subagent-tools.lisp"
                  "src/orchestration/product-workflow-tools.lisp"
                  "src/orchestration/product-job-task-tools.lisp"
                  "src/orchestration/projection.lisp"))
    (is (not (probe-file (merge-pathnames path
                                          (asdf:system-source-directory "ailh"))))
        "moved product file ~A must not remain in orchestration core" path))
  (dolist (path '("src/orchestration-runtime/package.lisp"
                  "src/orchestration-runtime/support.lisp"
                  "src/orchestration-runtime/runtime.lisp"
                  "src/orchestration-runtime/planning-tools.lisp"
                  "src/orchestration-runtime/job-task-tools.lisp"
                  "src/orchestration-runtime/subagent-tools.lisp"
                  "src/orchestration-runtime/workflow-tools.lisp"
                  "src/orchestration-runtime/tools.lisp"
                  "src/orchestration-runtime/projection.lisp"))
    (is (probe-file (merge-pathnames path
                                     (asdf:system-source-directory "ailh")))
        "missing orchestration runtime core plugin module ~A" path)
    (is (<= (%m29-file-line-count path) 1000)
        "orchestration runtime core plugin module ~A remains oversized" path))
  (dolist (pathname (directory (merge-pathnames "src/orchestration/*.lisp"
                                                 (asdf:system-source-directory "ailh"))))
    (let ((source (string-downcase (uiop:read-file-string pathname))))
      (dolist (forbidden '("product-" "orchestration-runtime" "ailh-control"
                           "ailh-runtime" "ailh-services"))
        (is (not (search forbidden source))
            "orchestration source ~A references moved product glue ~A"
            (file-namestring pathname) forbidden))))
  (dolist (name '("ORCHESTRATION-RUNTIME" "ORCHESTRATION-RUNTIME-REPORT"
                  "ORCHESTRATION-TOOL-DEFINITIONS" "PROJECT-JOBS"
                  "PROJECT-SUBAGENTS" "PROJECT-ORCHESTRATION-STATE"
                  "RUN-ORCHESTRATION-WORKFLOW" "RESUME-ORCHESTRATION-WORKFLOW"
                  "LOAD-WORKFLOW-FILE" "LOAD-WORKFLOW-REGISTRY"))
    (multiple-value-bind (symbol status) (find-symbol name :ailh-orchestration)
      (declare (ignore symbol))
      (is (not (eq status :external))
          "~A must not be exported from ailh-orchestration after R4-02" name))
    (multiple-value-bind (symbol status) (find-symbol name :ailh-orchestration-runtime)
      (declare (ignore symbol))
      (is (eq status :external)
          "~A must be exported from ailh-orchestration-runtime" name)))
  (let* ((root (asdf:system-source-directory "ailh"))
         (control-asd (uiop:read-file-string
                       (merge-pathnames "ailh-control.asd" root)))
         (runtime-package (uiop:read-file-string
                           (merge-pathnames "src/orchestration-runtime/package.lisp"
                                            root))))
    (is (search "\"ailh-orchestration-runtime-protocol\"" control-asd))
    (is (not (search "\"ailh-orchestration-runtime\"" control-asd)))
    (is (not (probe-file (merge-pathnames "ailh-product-adapter.asd" root)))
        "ailh-product-adapter compatibility facade must be removed")
    (is (not (uiop:directory-exists-p
              (merge-pathnames "src/product-adapter/" root)))
        "src/product-adapter compatibility facade directory must be removed")
    (is (search "(:import-from #:ailh-orchestration" runtime-package))
    (is (search "(:import-from #:ailh-workflow" runtime-package))
    (dolist (forbidden '("ailh-control" "ailh-runtime" "ailh-services"
                         "ailh-cli" "ailh-product"))
      (is (not (search (format nil "(:import-from #:~A" forbidden)
                               runtime-package))
          "orchestration runtime package must not import application package ~A" forbidden))))

(test r403-workflow-extraction-boundaries
  (dolist (path '("src/workflow/package.lisp"
                  "src/workflow/conditions.lisp"
                  "src/workflow/support.lisp"
                  "src/workflow/workflow-definition.lisp"
                  "src/workflow/workflow-run.lisp"
                  "src/workflow/workflow-version-definition.lisp"
                  "src/workflow/persistence-codecs.lisp"
                  "src/workflow/workflow-version-events.lisp"
                  "src/workflow/workflow-version-activity.lisp"
                  "src/workflow/workflow-version-run.lisp"))
    (is (probe-file (merge-pathnames path
                                     (asdf:system-source-directory "ailh")))
        "missing workflow module ~A" path)
    (is (<= (%m29-file-line-count path) 1000)
        "workflow module ~A remains oversized" path))
  (is (probe-file (merge-pathnames "ailh-workflow.asd"
                                   (asdf:system-source-directory "ailh"))))
  (is (null (directory (merge-pathnames "src/orchestration/workflow*.lisp"
                                        (asdf:system-source-directory "ailh"))))
      "workflow source file remains in src/orchestration")
  (let ((orchestration-deps (%direct-system-dependencies "ailh-orchestration"))
        (workflow-deps (%direct-system-dependencies "ailh-workflow"))
        (control-deps (%direct-system-dependencies "ailh-control"))
        (product-deps (%direct-system-dependencies "ailh-product")))
    (dolist (required '("ailh-kernel" "ailh-foundation" "ailh-llm"
                        "ailh-security" "ailh-agent" "ailh-session"
                        "ailh-persistence" "ailh-skills"
                        "ailh-orchestration"))
      (is (member required workflow-deps :test #'string=)
          "workflow must depend on ~A" required))
    (dolist (forbidden '("ailh-control" "ailh-runtime" "ailh-services"
                         "ailh-protocols" "ailh-management" "ailh-builtins"
                         "ailh-integrations" "ailh-execution-adapters"
                         "ailh-cli" "ailh-product"))
      (is (not (member forbidden workflow-deps :test #'string=))
          "workflow must not depend on ~A" forbidden))
    (is (not (member "ailh-workflow" orchestration-deps :test #'string=)))
    (is (not (member "ailh-workflow" control-deps :test #'string=)))
    (is (member "ailh-workflow" product-deps :test #'string=)))
  (let* ((workflow-package (%m29-read-file "src/workflow/package.lisp"))
         (orchestration-package (%m29-read-file "src/orchestration/package.lisp"))
         (orchestration-codecs (%m29-read-file "src/orchestration/persistence-codecs.lisp"))
         (workflow-codecs (%m29-read-file "src/workflow/persistence-codecs.lisp"))
         (orchestration-conditions (%m29-read-file "src/orchestration/conditions.lisp"))
         (workflow-conditions (%m29-read-file "src/workflow/conditions.lisp")))
    (labels ((imported-symbols (package-source package-name)
               (let* ((marker (format nil "(:import-from #:~A" package-name))
                      (start (search marker package-source)))
                 (when start
                   (let* ((end (search ")" package-source :start2 start))
                          (body (subseq package-source (+ start (length marker)) end))
                          (body (remove-if (lambda (character)
                                             (or (char= character #\:)
                                                 (char= character #\#)))
                                           body)))
                     (remove ""
                             (mapcar #'string-upcase
                                     (uiop:split-string
                                      body
                                      :separator '(#\Space #\Tab #\Return #\Newline)))
                             :test #'string=))))))
      (dolist (name (imported-symbols workflow-package "ailh-orchestration"))
        (multiple-value-bind (symbol status)
            (find-symbol name :ailh-orchestration)
          (declare (ignore symbol))
          (is (eq status :external)
              "workflow must not import orchestration internal symbol ~A" name))))
    (is (not (search "ailh-orchestration::" workflow-package)))
    (is (not (search "orchestration-workflow-version" orchestration-codecs)))
    (is (not (search "workflow-version" orchestration-codecs)))
    (is (search "orchestration-workflow-version" workflow-codecs))
    (is (search "register-workflow-persistence-codecs" workflow-codecs))
    (is (not (search "define-condition workflow-error" orchestration-conditions)))
    (is (search "define-condition workflow-error" workflow-conditions))
    (is (not (search "workflow-version-data" orchestration-codecs)))
    (is (not (search "workflow-error" orchestration-package))))
  (dolist (pathname (directory (merge-pathnames "src/workflow/*.lisp"
                                                 (asdf:system-source-directory "ailh"))))
    (let ((source (uiop:read-file-string pathname)))
      (is (not (search "ailh-orchestration::" source))
          "workflow source ~A uses orchestration internals" (file-namestring pathname))
      (is (not (search "src/control" source))
          "workflow source ~A references control layer" (file-namestring pathname))))
  (dolist (symbol-name '("MAKE-WORKFLOW-ACTIVITY" "MAKE-WORKFLOW-VERSION"
                         "MAKE-WORKFLOW-VERSION-REGISTRY" "WORKFLOW-VERSION-PIN"
                         "RUN-WORKFLOW-VERSION" "RESUME-WORKFLOW-VERSION"
                         "WORKFLOW-VERSION-DECIDE" "WORKFLOW-VERSION-SIGNAL"
                         "PROJECT-WORKFLOW-VERSION-RUNS"))
    (is (eq :external (nth-value 1 (find-symbol symbol-name :ailh-workflow)))
        "workflow must export ~A" symbol-name)))

(test r404-skills-extraction-boundaries
  (dolist (path '("src/skills/package.lisp"
                  "src/skills/conditions.lisp"
                  "src/skills/support.lisp"
                  "src/skills/skill.lisp"
                  "src/skills/skill-catalog.lisp"))
    (is (probe-file (merge-pathnames path
                                     (asdf:system-source-directory "ailh")))
        "missing skills module ~A" path)
    (is (<= (%m29-file-line-count path) 1000)
        "skills module ~A remains oversized" path))
  (is (probe-file (merge-pathnames "ailh-skills.asd"
                                   (asdf:system-source-directory "ailh"))))
  (is (null (directory (merge-pathnames "src/orchestration/skill*.lisp"
                                        (asdf:system-source-directory "ailh"))))
      "skill source file remains in src/orchestration")
  (let ((orchestration-deps (%direct-system-dependencies "ailh-orchestration"))
        (skills-deps (%direct-system-dependencies "ailh-skills"))
        (workflow-deps (%direct-system-dependencies "ailh-workflow"))
        (control-deps (%direct-system-dependencies "ailh-control"))
        (product-deps (%direct-system-dependencies "ailh-product")))
    (dolist (required '("ailh-kernel" "ailh-foundation" "ailh-llm"
                        "ailh-tools" "ailh-agent" "ailh-session"))
      (is (member required skills-deps :test #'string=)
          "skills must depend on ~A" required))
    (dolist (forbidden '("ailh-control" "ailh-runtime" "ailh-services"
                         "ailh-protocols" "ailh-management" "ailh-builtins"
                         "ailh-execution-adapters" "ailh-orchestration"
                         "ailh-workflow" "ailh-cli" "ailh-product"))
      (is (not (member forbidden skills-deps :test #'string=))
          "skills must not depend on ~A" forbidden))
    (is (not (member "ailh-skills" orchestration-deps :test #'string=)))
    (is (member "ailh-skills" workflow-deps :test #'string=))
    (is (not (member "ailh-skills" control-deps :test #'string=)))
    (is (member "ailh-skills" product-deps :test #'string=)))
  (let* ((skills-package (%m29-read-file "src/skills/package.lisp"))
         (orchestration-package (%m29-read-file "src/orchestration/package.lisp"))
         (orchestration-conditions (%m29-read-file "src/orchestration/conditions.lisp"))
         (skills-conditions (%m29-read-file "src/skills/conditions.lisp"))
         (workflow-package (%m29-read-file "src/workflow/package.lisp")))
    (is (not (search "(:import-from #:ailh-orchestration" skills-package)))
    (is (not (search "ailh-orchestration::" skills-package)))
    (is (not (search "define-condition skill-error" orchestration-conditions)))
    (is (search "define-condition skill-error" skills-conditions))
    (is (search "(:import-from #:ailh-skills" workflow-package))
    (dolist (name '("skill-registry" "skill-registry-missing"
                    "resolve-skill" "render-skill-prompt"))
      (is (search (format nil "#:~A" name) workflow-package)
          "workflow must import ~A from ailh-skills" name))
    (let* ((orchestration-import-start
             (search "(:import-from #:ailh-orchestration" workflow-package))
           (orchestration-import
             (and orchestration-import-start
                  (subseq workflow-package orchestration-import-start
                          (search ")" workflow-package :start2 orchestration-import-start)))))
      (is (not (null orchestration-import)))
      (is (not (search "skill" (string-downcase (or "" orchestration-import))))))
    (dolist (name '("SKILL-ERROR" "MAKE-SKILL" "MAKE-SKILL-CATALOG"
                    "SKILL-REGISTRY-MISSING" "MAKE-SKILL-LAYER"
                    "UNKNOWN-SKILL" "INVALID-SKILL-LAYER"))
      (is (not (eq :external (nth-value 1 (find-symbol name :ailh-orchestration))))
          "~A must not be exported from ailh-orchestration after R4-04" name)
      (is (eq :external (nth-value 1 (find-symbol name :ailh-skills)))
          "~A must be exported from ailh-skills" name))
    (is (not (search "skill-catalog-add-layer" orchestration-package)))
    (is (not (search "skill-error" orchestration-package)))
    (is (subtypep 'ailh-skills:skill-error 'ailh-kernel:harness-error))
    (is (not (subtypep 'ailh-skills:skill-error
                       'ailh-orchestration:orchestration-error)))
    (dolist (name '("+SKILL-REGISTRY-CONTEXT-KEY+" "SKILL-CATALOG-ADD-LAYER"
                    "SKILL-CATALOG-REMOVE-LAYER" "SKILL-CATALOG-LAYER-OF"
                    "SKILL-CATALOG-INJECTED-P"
                    "INVALIDATE-SKILL-CATALOG-VISIBILITY"))
      (is (not (eq :external (nth-value 1 (find-symbol name :ailh-skills))))
          "~A must remain internal to ailh-skills" name)))
  (dolist (pathname (directory (merge-pathnames "src/skills/*.lisp"
                                                 (asdf:system-source-directory "ailh"))))
    (let ((source (uiop:read-file-string pathname)))
      (is (not (search "ailh-orchestration::" source))
          "skills source ~A uses orchestration internals" (file-namestring pathname))
      (is (not (search "src/control" source))
          "skills source ~A references control layer" (file-namestring pathname))))
  (dolist (symbol-name '("SKILL" "MAKE-SKILL" "SKILL-CATALOG"
                         "MAKE-SKILL-CATALOG" "SELECT-SKILL" "LOAD-SKILL-FILE"
                         "SKILL-LOADER-TOOL-DEFINITION"))
    (is (eq :external (nth-value 1 (find-symbol symbol-name :ailh-skills)))
        "skills must export ~A" symbol-name)))

(test r405-orchestration-slimming-boundaries
  (let ((split-modules
          '("src/orchestration/agent-result.lisp"
            "src/orchestration/result-conflicts.lisp"
            "src/orchestration/result-aggregation.lisp"
            "src/orchestration/task.lisp"
            "src/orchestration/task-result.lisp"
            "src/orchestration/task-record.lisp"
            "src/orchestration/task-projection.lisp"
            "src/orchestration/task-store.lisp"
            "src/orchestration/task-store-actions.lisp"
            "src/orchestration/coordinator.lisp"
            "src/orchestration/coordinator-selection.lisp"
            "src/orchestration/coordinator-dispatch.lisp"
            "src/orchestration/shared-artifact.lisp"
            "src/orchestration/blackboard-projection.lisp"
            "src/orchestration/budget-feedback.lisp"
            "src/orchestration/coordination-strategy.lisp"
            "src/orchestration/coordination-strategy-selection.lisp"
            "src/orchestration/coordination-strategy-dispatch.lisp"
            "src/orchestration/coordination-strategies.lisp"
            "src/orchestration/coordination-strategies-review.lisp"
            "src/orchestration/coordination-strategies-blackboard.lisp"
            "src/orchestration/coordination-strategies-dynamic.lisp"
            "src/orchestration/group-member.lisp"
            "src/orchestration/group.lisp"
            "src/orchestration/group-registry.lisp"
            "src/orchestration/group-projection.lisp"
            "src/orchestration/subagent-provider.lisp"
            "src/orchestration/subagent-runtime.lisp"
            "src/orchestration/subagent-local-provider.lisp"
            "src/orchestration/subagent-handles.lisp")))
    (dolist (path split-modules)
      (is (probe-file (merge-pathnames path
                                       (asdf:system-source-directory "ailh")))
          "missing split orchestration module ~A" path)
      (is (<= (%m29-file-line-count path) 600)
          "orchestration module ~A exceeds its responsibility split bound" path)))
  (let ((orchestration-deps (%direct-system-dependencies "ailh-orchestration")))
    (dolist (forbidden '("ailh-workflow" "ailh-skills" "ailh-control"
                         "ailh-runtime" "ailh-services" "ailh-product"
                        ))
      (is (not (member forbidden orchestration-deps :test #'string=))
          "orchestration must not depend on ~A" forbidden)))
  (dolist (name '("HANDOFF-REQUEST-TRANSITION"
                  "COORDINATION-RUN-EXTENSION-EVENTS"))
    (multiple-value-bind (symbol status) (find-symbol name :ailh-orchestration)
      (is (symbolp symbol)
          "~A must remain an internal orchestration helper" name)
      (is (not (eq status :external))
          "~A must not be exported from ailh-orchestration after R4-05" name)))
  (let ((package-source (%m29-read-file "src/orchestration/package.lisp")))
    (is (not (search "#:handoff-request-transition" package-source))
        "handoff-request-transition must remain internal")
    (is (not (search "#:coordination-run-extension-events" package-source))
        "coordination-run-extension-events must remain internal"))
  (dolist (pathname (directory (merge-pathnames "src/orchestration/*.lisp"
                                                 (asdf:system-source-directory "ailh"))))
    (let ((source (string-downcase (uiop:read-file-string pathname))))
      (dolist (forbidden '("ailh-workflow" "ailh-skills" "ailh-control"
                           "ailh-runtime" "ailh-services"))
        (is (not (search forbidden source))
            "orchestration source ~A references out-of-scope package ~A"
            (file-namestring pathname) forbidden)))))

(defun %r501-files-under (relative)
  (labels ((walk (directory)
             (append (uiop:directory-files directory "*.lisp")
                     (mapcan (lambda (subdirectory)
                               (walk subdirectory))
                             (uiop:subdirectories directory)))))
    (let ((target (merge-pathnames relative
                                   (asdf:system-source-directory "ailh"))))
      (when (uiop:directory-exists-p target)
        (walk target)))))

(test r501-observability-extraction-and-dependency-boundaries
  (let* ((root (asdf:system-source-directory "ailh"))
         (observability-dir (merge-pathnames "src/observability/" root)))
    (is (probe-file (merge-pathnames "ailh-observability.asd" root))
        "ailh-observability must be a standalone ASDF system")
    (is (uiop:directory-exists-p observability-dir)
        "observability source must live under src/observability/")
    (is (not (uiop:directory-exists-p
              (merge-pathnames "src/control/observability/" root)))
        "src/control/observability/ must be removed after R5-01")
    (dolist (file '("package.lisp" "conditions.lisp" "support.lisp" "otlp.lisp"
                    "telemetry.lisp" "telemetry-bridge.lisp"
                    "provenance.lisp" "cost.lisp"))
      (is (probe-file (merge-pathnames file observability-dir))
          "missing observability source ~A" file)))
  (let ((dependencies (%direct-system-dependencies "ailh-observability")))
    (dolist (required '("ailh-kernel" "ailh-foundation" "ailh-session"))
      (is (member required dependencies :test #'string=)
          "ailh-observability must depend on ~A" required))
    (dolist (forbidden '("ailh-control" "ailh-runtime" "ailh-services"
                         "ailh-protocols" "ailh-management" "ailh-product"
                         "ailh-cli" "ailh-llm"
                         "ailh-tools" "ailh-agent" "ailh-orchestration"
                         "ailh-workflow" "ailh-skills"))
      (is (not (member forbidden dependencies :test #'string=))
          "ailh-observability must not depend on ~A" forbidden)))
  (let ((control-asd (uiop:read-file-string
                      (merge-pathnames "ailh-control.asd"
                                       (asdf:system-source-directory "ailh"))))
        (product-asd (uiop:read-file-string
                      (merge-pathnames "ailh-product.asd"
                                       (asdf:system-source-directory "ailh"))))
        (root-asd (uiop:read-file-string
                   (merge-pathnames "ailh.asd"
                                    (asdf:system-source-directory "ailh")))))
    (is (not (search "\"ailh-observability\"" control-asd))
        "ailh-control must not directly depend on ailh-observability")
    (is (not (search "(:module \"observability\"" control-asd))
        "ailh-control must not keep an observability module")
    (is (search "\"ailh-observability\"" product-asd)
        "ailh-product must depend on ailh-observability")
    (is (search "\"ailh-observability\"" root-asd)
        "ailh.asd must register ailh-observability for local loading"))
  (dolist (domain '("kernel" "foundation" "llm" "content" "security"
                    "execution" "tools" "builtins" "agent" "persistence"
                    "session" "agent-lifecycle" "orchestration" "skills"
                    "workflow" "integrations"))
    (dolist (pathname (%r501-files-under (format nil "src/~A/" domain)))
      (let ((source (uiop:read-file-string pathname)))
        (is (not (search "ailh-observability" source))
            "capability source ~A must not import ailh-observability"
            (namestring pathname))
        (is (not (search "make-otlp-exporter" source))
            "capability source ~A must not reference OTLP exporter implementation"
            (namestring pathname)))))
  (dolist (pathname (%r501-files-under "src/observability/"))
    (let ((source (string-downcase (uiop:read-file-string pathname))))
      (dolist (forbidden '("ailh-control" "ailh-runtime" "ailh-services"
                           "ailh-protocols" "ailh-management" "ailh-product"
                           "ailh-cli" "ailh-llm"
                           "ailh-tools" "ailh-agent" "ailh-orchestration"
                           "ailh-workflow" "ailh-skills"))
        (is (not (search forbidden source))
            "observability source ~A references out-of-scope package ~A"
            (file-namestring pathname) forbidden)))))

(defun %r502-source-references-package-p (source package)
  (let ((needle (format nil "#:~A" package))
        (qualified (format nil "~A:" package)))
    (or (search qualified source)
        (loop with start = 0
              for position = (search needle source :start2 start)
              while position do
                (let ((end (+ position (length needle))))
                  (when (or (= end (length source))
                            (member (char source end)
                                    '(#\Space #\Newline #\Tab #\Return #\( #\))))
                    (return t)))
                (setf start (1+ position))))))

(test r502-runtime-extraction-and-dependency-boundaries
  (let* ((root (asdf:system-source-directory "ailh"))
         (runtime-dir (merge-pathnames "src/runtime/" root))
         (runtime-asd (merge-pathnames "ailh-runtime.asd" root)))
    (is (probe-file runtime-asd)
        "ailh-runtime must be a standalone ASDF system")
    (is (uiop:directory-exists-p runtime-dir)
        "runtime sources must live under src/runtime/")
    (is (not (uiop:directory-exists-p
              (merge-pathnames "src/control/runtime/" root)))
        "src/control/runtime/ must be removed after R5-02")
    (dolist (file '("package.lisp" "conditions.lisp" "config-normalize.lisp"
                    "time-context.lisp" "config.lisp"
                    "runtime.lisp" "runtime-report.lisp"))
      (is (probe-file (merge-pathnames file runtime-dir))
          "missing runtime source ~A" file)))
  (let ((dependencies (%direct-system-dependencies "ailh-runtime")))
    (dolist (required '("ailh-kernel" "ailh-foundation" "ailh-orchestration-runtime-protocol"
                        "ailh-tools" "ailh-agent" "ailh-agent-protocol"
                        "ailh-session"
                        "ailh-orchestration" "ailh-skills" "ailh-workflow"
                        "ailh-integrations"))
      (is (member required dependencies :test #'string=)
          "ailh-runtime must depend on ~A" required))
    (dolist (forbidden '("ailh-control" "ailh-services" "ailh-management"
                         "ailh-protocols" "ailh-observability" "ailh-cli"
                         "ailh-product" "ailh-orchestration-runtime"))
      (is (not (member forbidden dependencies :test #'string=))
          "ailh-runtime must not depend on application/UI system ~A" forbidden)))
  (let* ((root (asdf:system-source-directory "ailh"))
         (control-asd (uiop:read-file-string
                       (merge-pathnames "ailh-control.asd" root)))
         (product-asd (uiop:read-file-string
                       (merge-pathnames "ailh-product.asd" root)))
         (root-asd (uiop:read-file-string
                    (merge-pathnames "ailh.asd" root))))
    (is (not (search "\"ailh-runtime\"" control-asd))
        "ailh-control must not directly depend on ailh-runtime")
    (is (search "\"ailh-orchestration-runtime-protocol\"" control-asd)
        "ailh-control must depend on ailh-orchestration-runtime-protocol")
    (is (not (search "\"ailh-orchestration-runtime\"" control-asd))
        "ailh-control must not depend on the orchestration runtime implementation")
    (is (not (search "(:module \"runtime\"" control-asd))
        "ailh-control must not keep a runtime module")
    (is (search "\"ailh-runtime\"" product-asd)
        "ailh-product must depend on ailh-runtime")
    (is (search "\"ailh-orchestration-runtime-protocol\"" product-asd)
        "ailh-product must depend on ailh-orchestration-runtime-protocol")
    (is (search "\"ailh-orchestration-runtime\"" product-asd)
        "ailh-product must depend on ailh-orchestration-runtime")
    (is (search "\"ailh-runtime\"" root-asd)
        "ailh.asd must register ailh-runtime for local loading")
    (is (search "\"ailh-orchestration-runtime-protocol\"" root-asd)
        "ailh.asd must register ailh-orchestration-runtime-protocol for local loading")
    (is (search "\"ailh-orchestration-runtime\"" root-asd)
        "ailh.asd must register ailh-orchestration-runtime for local loading"))
  (dolist (domain '("kernel" "foundation" "llm" "content" "security"
                    "execution" "tools" "builtins" "agent" "persistence"
                    "session" "agent-lifecycle" "orchestration" "skills"
                    "workflow" "integrations" "observability"))
    (dolist (pathname (%r501-files-under (format nil "src/~A/" domain)))
      (let ((source (uiop:read-file-string pathname)))
        (is (not (search "ailh-runtime" source))
            "capability source ~A must not import or reference ailh-runtime"
            (namestring pathname)))))
  (dolist (pathname (append (%r501-files-under "src/runtime/")
                            (%r501-files-under "src/orchestration-runtime/")))
    (let ((source (uiop:read-file-string pathname)))
      (dolist (forbidden '("ailh-control" "ailh-services" "ailh-management"
                           "ailh-protocols" "ailh-cli" "ailh-product"))
        (is (not (%r502-source-references-package-p source forbidden))
            "runtime source ~A references out-of-scope package ~A"
            (file-namestring pathname) forbidden))))
  (let* ((root (asdf:system-source-directory "ailh"))
         (architecture (uiop:read-file-string
                        (merge-pathnames "docs/architecture.md" root)))
         (guide (uiop:read-file-string
                 (merge-pathnames "docs/developer-guide.md" root))))
    (dolist (token '("src/runtime/" "ailh-runtime"))
      (is (search token architecture)
          "architecture must document runtime extraction token ~A" token))
    (dolist (token '("src/runtime/" "ailh-runtime"))
      (is (search token guide)
          "developer guide must document runtime extraction token ~A" token))))

(test r503-management-extraction-and-dependency-boundaries
  (let* ((root (asdf:system-source-directory "ailh"))
         (management-dir (merge-pathnames "src/management/" root)))
    (is (probe-file (merge-pathnames "ailh-management.asd" root))
        "ailh-management must be a standalone ASDF system")
    (is (uiop:directory-exists-p management-dir)
        "management sources must live under src/management/")
    (is (not (uiop:directory-exists-p
              (merge-pathnames "src/control/management/" root)))
        "src/control/management/ must be removed after R5-03")
    (dolist (file '("package.lisp" "conditions.lisp" "profile.lisp"
                    "plugins.lisp" "health.lisp"))
      (is (probe-file (merge-pathnames file management-dir))
          "missing management source ~A" file)))
  (let ((dependencies (%direct-system-dependencies "ailh-management")))
    (dolist (required '("ailh-kernel" "ailh-foundation" "ailh-runtime"))
      (is (member required dependencies :test #'string=)
          "ailh-management must depend on ~A" required))
    (dolist (forbidden '("ailh-control" "ailh-services" "ailh-protocols"
                         "ailh-cli" "ailh-product"
                         "ailh-llm" "ailh-content" "ailh-security"
                         "ailh-execution-core" "ailh-execution-adapters"
                         "ailh-tools" "ailh-builtins" "ailh-agent"
                         "ailh-persistence" "ailh-session" "ailh-agent-lifecycle"
                         "ailh-orchestration" "ailh-skills" "ailh-workflow"
                         "ailh-integrations" "ailh-observability"))
      (is (not (member forbidden dependencies :test #'string=))
          "ailh-management must not depend on ~A" forbidden)))
  (let* ((root (asdf:system-source-directory "ailh"))
         (control-asd (uiop:read-file-string
                       (merge-pathnames "ailh-control.asd" root)))
         (product-asd (uiop:read-file-string
                       (merge-pathnames "ailh-product.asd" root)))
         (root-asd (uiop:read-file-string
                    (merge-pathnames "ailh.asd" root))))
    (is (not (search "\"ailh-management\"" control-asd))
        "ailh-control must not directly depend on ailh-management")
    (is (not (search "(:module \"management\"" control-asd))
        "ailh-control must not keep a management module")
    (is (search "\"ailh-management\"" product-asd)
        "ailh-product must depend on ailh-management")
    (is (search "\"ailh-management\"" root-asd)
        "ailh.asd must register ailh-management for local loading"))
  (dolist (pathname (%r501-files-under "src/management/"))
    (let ((source (uiop:read-file-string pathname)))
      (dolist (forbidden '("ailh-control" "ailh-services" "ailh-protocols"
                           "ailh-cli" "ailh-product"
                           "ailh-llm" "ailh-content" "ailh-security"
                           "ailh-execution-core" "ailh-execution-adapters"
                           "ailh-tools" "ailh-builtins" "ailh-agent"
                           "ailh-persistence" "ailh-session" "ailh-agent-lifecycle"
                           "ailh-orchestration" "ailh-skills" "ailh-workflow"
                           "ailh-integrations" "ailh-observability"))
        (is (not (%r502-source-references-package-p source forbidden))
            "management source ~A references out-of-scope package ~A"
            (file-namestring pathname) forbidden))))
  (let* ((root (asdf:system-source-directory "ailh"))
         (architecture (uiop:read-file-string
                        (merge-pathnames "docs/architecture.md" root)))
         (guide (uiop:read-file-string
                 (merge-pathnames "docs/developer-guide.md" root))))
    (dolist (token '("src/management/" "ailh-management"))
      (is (search token architecture)
          "architecture must document management extraction token ~A" token))
    (dolist (token '("src/management/" "ailh-management"))
      (is (search token guide)
          "developer guide must document management extraction token ~A" token))))

(test r504-services-control-protocols-split-boundaries
  (let* ((root (asdf:system-source-directory "ailh"))
         (services-asd (merge-pathnames "ailh-services.asd" root))
         (protocols-asd (merge-pathnames "ailh-protocols.asd" root)))
    (is (probe-file services-asd)
        "ailh-services must be a standalone ASDF system")
    (is (probe-file protocols-asd)
        "ailh-protocols must be a standalone ASDF system")
    (is (uiop:directory-exists-p (merge-pathnames "src/services/" root)))
    (is (uiop:directory-exists-p (merge-pathnames "src/protocols/" root)))
    (dolist (removed '("src/control/services/" "src/control/protocols/"
                       "src/control/product-adapter/"))
      (is (not (uiop:directory-exists-p (merge-pathnames removed root)))
          "~A must be removed after R5-04" removed))
    (dolist (file '("package.lisp" "profile.lisp" "attachments.lisp"
                    "application.lisp" "application-profile.lisp"
                    "application-control.lisp" "application-diagnostics.lisp"
                    "application-management.lisp"
                    "application-orchestration.lisp"
                    "application-recovery.lisp"))
      (is (probe-file (merge-pathnames file (merge-pathnames "src/services/" root)))
          "missing services source ~A" file))
    (dolist (file '("package.lisp" "conditions.lisp" "wire.lisp"
                    "json-rpc.lisp" "adapter.lisp" "sdk.lisp" "acp.lisp"))
      (is (probe-file (merge-pathnames file (merge-pathnames "src/protocols/" root)))
          "missing protocols source ~A" file)))
  (let ((services-deps (%direct-system-dependencies "ailh-services"))
        (protocols-deps (%direct-system-dependencies "ailh-protocols"))
        (control-deps (%direct-system-dependencies "ailh-control")))
    (dolist (required '("ailh-application" "ailh-control" "ailh-runtime"
                        "ailh-management"))
      (is (member required services-deps :test #'string=)
          "ailh-services must depend on ~A" required))
    (dolist (forbidden '("ailh-protocols" "ailh-cli" "ailh-product"
                         "ailh-llm" "ailh-llm-providers" "ailh-session"
                         "ailh-context" "ailh-content" "ailh-observability"
                         "ailh-orchestration"
                         "ailh-persistence"))
      (is (not (member forbidden services-deps :test #'string=))
          "ailh-services must not depend on concrete capability ~A" forbidden))
    (dolist (required '("ailh-kernel" "ailh-foundation" "ailh-services"))
      (is (member required protocols-deps :test #'string=)
          "ailh-protocols must depend on ~A" required))
    (dolist (forbidden '("ailh-control" "ailh-runtime" "ailh-management"
                         "ailh-observability"
                         "ailh-cli" "ailh-product" "ailh-llm" "ailh-tools"
                         "ailh-agent" "ailh-session" "ailh-orchestration"
                         "ailh-persistence" "ailh-security" "ailh-execution-core"
                         "ailh-builtins" "ailh-integrations"))
      (is (not (member forbidden protocols-deps :test #'string=))
          "ailh-protocols must not depend on ~A" forbidden))
    (dolist (forbidden '("ailh-services" "ailh-protocols"))
      (is (not (member forbidden control-deps :test #'string=))
          "ailh-control must not depend on ~A" forbidden)))
  (let* ((root (asdf:system-source-directory "ailh"))
         (control-asd (uiop:read-file-string
                       (merge-pathnames "ailh-control.asd" root)))
         (cli-asd (uiop:read-file-string
                   (merge-pathnames "ailh-cli.asd" root)))
         (product-asd (uiop:read-file-string
                       (merge-pathnames "ailh-product.asd" root)))
         (root-asd (uiop:read-file-string
                    (merge-pathnames "ailh.asd" root))))
    (dolist (module '("services" "protocols"))
      (is (not (search (format nil "(:module \"~A\"" module) control-asd))
          "ailh-control must not keep the ~A module" module))
    (is (not (search "\"ailh-services\"" control-asd))
        "ailh-control must not depend on services")
    (is (not (search "\"ailh-protocols\"" control-asd))
        "ailh-control must not depend on protocols")
    (dolist (system '("ailh-services" "ailh-protocols"))
      (is (search (format nil "\"~A\"" system) cli-asd)
          "ailh-cli must depend on ~A" system)
      (is (search (format nil "\"~A\"" system) product-asd)
          "ailh-product must depend on ~A" system)
      (is (search (format nil "\"~A\"" system) root-asd)
          "ailh.asd must register ~A" system)))
  (let ((protocols-dir (%r501-files-under "src/protocols/")))
    (is (not (null protocols-dir)))
    (dolist (pathname protocols-dir)
      (let ((source (uiop:read-file-string pathname)))
        (dolist (forbidden '("ailh-control" "ailh-runtime" "ailh-management"
                             "ailh-observability"
                             "ailh-cli" "ailh-product"))
          (is (not (%r502-source-references-package-p source forbidden))
              "protocol source ~A must use public services, not ~A"
              (file-namestring pathname) forbidden)))))
  (let ((control-dir (%r501-files-under "src/control/")))
    (dolist (pathname control-dir)
      (let ((source (uiop:read-file-string pathname)))
        (dolist (forbidden '("ailh-services" "ailh-protocols"))
          (is (not (%r502-source-references-package-p source forbidden))
              "control source ~A must not reference ~A"
              (file-namestring pathname) forbidden)))))
  (let* ((root (asdf:system-source-directory "ailh"))
         (architecture (uiop:read-file-string
                        (merge-pathnames "docs/architecture.md" root)))
         (guide (uiop:read-file-string
                 (merge-pathnames "docs/developer-guide.md" root))))
    (dolist (token '("src/services/" "src/protocols/" "ailh-services"
                     "ailh-protocols"))
      (is (search token architecture)
          "architecture must document services/protocols split token ~A" token))
    (dolist (token '("src/services/" "src/protocols/" "ailh-services"
                     "ailh-protocols"))
      (is (search token guide)
          "developer guide must document services/protocols split token ~A" token))))

(test system-and-package-naming-conventions
  (let* ((canonical '("ailh" "ailh-platform" "ailh-kernel" "ailh-foundation" "ailh-llm"
                      "ailh-llm-providers" "ailh-content"
                      "ailh-security" "ailh-execution-core" "ailh-tools" "ailh-execution-adapters"
                      "ailh-builtins" "ailh-agent-protocol" "ailh-agent" "ailh-agent-codec"
                      "ailh-context" "ailh-context-bridge" "ailh-persistence"
                      "ailh-session" "ailh-agent-lifecycle" "ailh-orchestration"
                      "ailh-orchestration-runtime-protocol" "ailh-orchestration-runtime"
                      "ailh-skills" "ailh-workflow" "ailh-integrations" "ailh-observability"
                      "ailh-runtime" "ailh-management"
                      "ailh-control" "ailh-application" "ailh-services" "ailh-protocols" "ailh-cli"
                      "ailh-product" "ailh-plugin-hello" "ailh-tests"))
         (registered (mapcar #'string-downcase (asdf:registered-systems))))
    (is (not (member "ailh-product-adapter" registered :test #'string=))
        "ailh-product-adapter compatibility facade must not be registered")
    (dolist (name registered)
      (when (or (string= name "ailh")
                (uiop:string-prefix-p "ailh-" name))
        (is (not (search "/" name))
            "system ~A must not use slash notation" name)
        (is (not (search "." name))
            "system ~A must not use dot notation" name)
        (is (or (string= name "ailh")
                (uiop:string-prefix-p "ailh-" name))
            "system ~A must use ailh-<domain> kebab-case naming" name)))
    (dolist (legacy '("ailh.kernel" "ailh.foundation" "ailh.llm" "ailh.execution"
                      "ailh.tools" "ailh.agent" "ailh.session"
                      "ailh.agent.lifecycle" "ailh.orchestration"
                      "ailh.integrations" "ailh.control" "ailh.cli"
                      "ailh.product" "ailh.tests" "ailh.plugin.hello"))
      (is (null (asdf:find-system legacy nil))
          "dotted legacy ASDF system name ~A must not be registered" legacy))
    (dolist (name registered)
      (when (uiop:string-prefix-p "lisp-harness" name)
        (is nil "legacy ASDF system name ~A must not be registered" name)))
    (dolist (name canonical)
      (let ((system (asdf:find-system name nil)))
        (is (not (null system))
            "expected canonical ASDF system ~A" name)
        (when system
          (is (string-equal name (pathname-name (asdf:system-source-file system)))
              "system ~A must be defined in its own ~A.asd file" name name))))
    (dolist (legacy '("lisp-harness/platform" "lisp-harness/config"
                      "lisp-harness/event-bus" "lisp-harness/execution-core"
                      "lisp-harness/execution-adapters" "lisp-harness/agent-lifecycle"
                      "lisp-harness/providers" "lisp-harness/cli"))
      (is (null (asdf:find-system legacy nil))
          "legacy slash system name ~A must not be registered" legacy)))
  (dolist (legacy '("LISP-HARNESS" "LISP-HARNESS.KERNEL"
                    "LISP-HARNESS.EVENT.REGISTRY" "LISP-HARNESS.EXECUTION.CORE"
                    "LISP-HARNESS.EXECUTION.ADAPTERS" "LISP-HARNESS.AGENT.LIFECYCLE"
                    "LISP-HARNESS.LLM.PROVIDERS" "LISP-HARNESS.PLUGIN.HELLO"
                    "LISP-HARNESS.TESTS"
                    "AILH.KERNEL" "AILH.EVENT.REGISTRY" "AILH.EXECUTION.CORE"
                    "AILH.EXECUTION.ADAPTERS" "AILH.AGENT.LIFECYCLE"
                    "AILH.LLM.PROVIDERS" "AILH.PLUGIN.HELLO" "AILH.TESTS"))
    (is (null (find-package legacy))
        "legacy package name ~A must not exist" legacy))
  (is (null (find-package "AILH-EVENT-REGISTRY"))
      "legacy package name AILH-EVENT-REGISTRY must not exist")
  (dolist (name '("AILH-KERNEL" "AILH-EVENT-CATALOG" "AILH-EXECUTION-CORE"
                  "AILH-EXECUTION-ADAPTERS" "AILH-AGENT-LIFECYCLE"
                  "AILH-LLM-PROVIDERS" "AILH-PLUGIN-HELLO" "AILH-TESTS"))
    (is (not (null (find-package name)))
        "expected canonical kebab-case package ~A" name))
  (dolist (package (list-all-packages))
    (let ((name (package-name package)))
      (when (uiop:string-prefix-p "AILH" name)
        (is (or (string= name "AILH")
                (uiop:string-prefix-p "AILH-" name))
            "package ~A must use AILH- kebab-case naming" name)
        (is (not (search "." name))
            "package ~A must not use dot hierarchy" name)
        (is (not (search "_" name))
            "package ~A must not use underscore naming" name)))))

(test host-extensions-confined-to-platform-and-transport-adapters
  (let ((root (asdf:system-source-directory "ailh"))
        (platform-adapter "/src/kernel/platform/native-runtime.lisp")
        (socket-adapter "/src/foundation/transport/native-socket.lisp")
        (platform-needles '("sb-ext:" "sb-sys:" "sb-posix:" "sb-thread:" "sb-unix:"))
        (socket-needles '("sb-bsd-sockets:"))
        (feature-needles '("#+sbcl" "#-sbcl" "#+sb-thread" "#-sb-thread"))
        (offenders '()))
    (dolist (pathname (%adapter-scanned-source-files))
      (let* ((name (namestring pathname))
             (text (uiop:read-file-string pathname))
             (platform-allowed (search platform-adapter name))
             (socket-allowed (search socket-adapter name)))
        (unless platform-allowed
          (dolist (needle platform-needles)
            (when (search needle text)
              (push (format nil "~A contains ~A" name needle) offenders))))
        (unless socket-allowed
          (dolist (needle socket-needles)
            (when (search needle text)
              (push (format nil "~A contains ~A" name needle) offenders))))
        (unless (or platform-allowed socket-allowed)
          (dolist (needle feature-needles)
            (when (search needle text)
              (push (format nil "~A contains ~A" name needle) offenders))))))
    (is (probe-file (merge-pathnames "src/kernel/platform/native-runtime.lisp" root)))
    (is (probe-file (merge-pathnames "src/foundation/transport/native-socket.lisp" root)))
    (is (null (sort (remove-duplicates offenders :test #'string=) #'string<))
        "host extensions must be confined to adapters: ~{~A~^, ~}" offenders)))

(test r505-configuration-schema-layering-and-normalization-unification
  (let* ((root (asdf:system-source-directory "ailh"))
         (config-dir (merge-pathnames "src/foundation/config/" root))
         (layers-source (uiop:read-file-string
                         (merge-pathnames "layers.lisp" config-dir)))
         (domains-source (uiop:read-file-string
                          (merge-pathnames "domains.lisp" config-dir))))
    (is (probe-file (merge-pathnames "layers.lisp" config-dir)))
    (dolist (token '("config-layer" "resolve-config-layers"
                     "read-safe-config-sexp-file" "config-safe-value-p"))
      (is (search token layers-source)
          "foundation config layers must provide ~A" token))
    (is (search "register-default-config-domain" domains-source))
    (is (not (search "config-field-spec" domains-source))
        "foundation domains.lisp must not hardcode domain field declarations"))
  (let ((root (asdf:system-source-directory "ailh")))
    (dolist (entry '(("src/content/attachment-store.lisp" ":attachment")
                     ("src/builtins/web-config.lisp" ":web")
                     ("src/execution/adapters/config.lisp" ":terminal")
                     ("src/execution/adapters/config.lisp" ":run-code")
                     ("src/execution/adapters/config.lisp" ":worktree")
                     ("src/integrations/mcp-auth.lisp" ":mcp-authorization")
                     ("src/integrations/mcp-config.lisp" ":mcp-server")
                     ("src/integrations/lsp-config.lisp" ":lsp-server")
                     ("src/llm/model-capability.lisp" ":provider")
                     ("src/llm/model-capability.lisp" ":model-capability")
                     ("src/llm/model-capability.lisp" ":model-route")
                     ("src/runtime/config-normalize.lisp" ":runtime")
                     ("src/runtime/time-context.lisp" ":time-context")
                     ("src/management/profile.lisp" ":profile-management")
                     ("src/management/profile.lisp" ":profile-control")
                     ("src/management/profile.lisp" ":profile")))
      (let ((source (uiop:read-file-string
                     (merge-pathnames (first entry) root))))
        (is (search (format nil "register-default-config-domain ~A"
                            (second entry))
                    source)
            "~A must declare schema domain ~A" (first entry) (second entry)))))
  (let* ((root (asdf:system-source-directory "ailh"))
         (runtime-source (uiop:read-file-string
                          (merge-pathnames "src/runtime/config-normalize.lisp" root)))
         (runtime-config-source (uiop:read-file-string
                                 (merge-pathnames "src/runtime/config.lisp" root)))
         (management-source (uiop:read-file-string
                             (merge-pathnames "src/management/profile.lisp" root)))
         (boot-profile-source (uiop:read-file-string
                                (merge-pathnames "src/boot/profile.lisp" root)))
         (services-source (uiop:read-file-string
                           (merge-pathnames "src/services/profile.lisp" root))))
    (dolist (token '("config-normalize-keyword" "config-normalize-boolean"
                     "config-resolve-pathname" "config-plist-key-p"
                     "config-proper-list-p"))
      (is (search token runtime-source)
          "runtime normalization must delegate to foundation helper ~A" token))
    (dolist (removed '("(defun %runtime-plist-key-p"
                       "(defun %runtime-proper-list-p"
                       "(defun %runtime-proper-plist-p"))
      (is (not (search removed runtime-source))
          "runtime duplicate helper ~A must be removed" removed))
    (is (search "%runtime-schema-default" runtime-config-source)
        "runtime config defaults must come from schema metadata")
    (is (search "config-default-value" runtime-source)
        "runtime schema-default lookup must use foundation config metadata")
    (is (search "(defclass profile-layer (config-layer)" management-source)
        "profile layers must reuse the shared foundation config-layer type")
    (is (search "resolve-config-layers" boot-profile-source)
        "bootstrap profile composition must use the shared layered resolver")
    (is (search "read-safe-config-sexp-file" boot-profile-source)
        "bootstrap profile reading must use the shared safe config reader")
    (is (search "config-safe-value-p" boot-profile-source)
        "bootstrap profile validation must use the shared safe value predicate")
    (is (search "ailh-boot:compose-bootstrap-profile" management-source)
        "management profile composition must delegate to the bootstrap host")
    (dolist (removed '("(defun %profile-safe-p" "(defun %merge-layer-values"
                       "(defun %plist-merge"))
      (is (not (search removed management-source))
          "management duplicate helper ~A must be removed" removed))
    (is (search "(profile-directory-value" services-source)
        "services profile directories must delegate to management")
    (dolist (removed '("(defun %profile-safe-p" "(defun %read-profile-sexp"
                       "(defun %validate-profile-keys"))
      (is (not (search removed services-source))
          "services duplicate profile helper ~A must be removed" removed)))
  (dolist (name '("INVALID-CONFIGURATION-LAYER"
                  "INVALID-CONFIGURATION-SOURCE"
                  "CONFIG-LAYER" "RESOLVE-CONFIG-LAYERS"
                  "REGISTER-DEFAULT-CONFIG-DOMAIN"
                  "READ-SAFE-CONFIG-SEXP-FILE"
                  "CONFIG-SAFE-VALUE-P"))
    (multiple-value-bind (symbol status) (find-symbol name :ailh-config)
      (declare (ignore symbol))
      (is (eq status :external)
          "ailh-config must export shared configuration symbol ~A" name)))
  (dolist (name '("INVALID-MANAGEMENT-PROFILE-LAYER"
                  "INVALID-MANAGEMENT-PROFILE-KEY"
                  "INVALID-MANAGEMENT-PROFILE-SOURCE"))
    (multiple-value-bind (symbol status) (find-symbol name :ailh-management)
      (declare (ignore symbol))
      (is (eq status :external)
          "ailh-management must export error attribution reader ~A" name)))
  (dolist (name '("INVALID-RUNTIME-CONFIG-LAYER"
                  "INVALID-RUNTIME-CONFIG-KEY"
                  "INVALID-RUNTIME-CONFIG-SOURCE"))
    (multiple-value-bind (symbol status) (find-symbol name :ailh-runtime)
      (declare (ignore symbol))
      (is (eq status :external)
          "ailh-runtime must export error attribution reader ~A" name))))


(test r505-configuration-single-owner-and-kernel-minimal-protocol
  (let* ((root (asdf:system-source-directory "ailh"))
         (kernel-config-protocol
           (uiop:read-file-string
            (merge-pathnames "src/kernel/config-protocol.lisp" root)))
         (kernel-source (uiop:read-file-string
                         (merge-pathnames "src/kernel/kernel.lisp" root)))
         (management-source (uiop:read-file-string
                             (merge-pathnames "src/management/profile.lisp" root)))
         (control-source (uiop:read-file-string
                          (merge-pathnames "src/control/inspect.lisp" root))))
    (is (not (probe-file (merge-pathnames "src/kernel/layered-config.lisp" root)))
        "kernel layered-config implementation must be removed")
    (dolist (removed '("(defclass config-layer" "(defun make-config-layer"
                       "(defclass layered-config" "(defun effective-config"
                       "(defun layered-config-dump" "(defun render-effective-config"
                       "(defun render-config-schema"))
      (is (not (search removed kernel-config-protocol))
          "kernel config protocol must not implement ~A" removed)
      (is (not (search removed kernel-source))
          "kernel must not own configuration resolution: ~A" removed))
    (dolist (name '("CONFIG-LAYER" "MAKE-CONFIG-LAYER" "LAYERED-CONFIG"
                    "MAKE-LAYERED-CONFIG" "EFFECTIVE-CONFIG" "LAYERED-CONFIG-DUMP"
                    "RENDER-EFFECTIVE-CONFIG" "RENDER-CONFIG-SCHEMA"
                    "INVALID-CONFIG-LAYER" "INVALID-CONFIG-SCHEMA"
                    "UNKNOWN-CONFIG-KEY" "MISSING-CONFIG-KEY"
                    "INVALID-CONFIG-VALUE"))
      (is (null (find-symbol name :ailh-kernel))
          "old kernel layered configuration symbol ~A must be removed" name))
    (is (search "(defgeneric kernel-configuration-dump" kernel-config-protocol))
    (is (search "kernel-configuration-dump" kernel-source)
        "kernel startup must consume the minimal configuration protocol")
    (is (search "(defmethod kernel-configuration-dump ((composition profile-composition))"
                management-source)
        "management profile composition must implement the kernel config protocol")
    (is (search "(defmethod kernel-configuration-p ((composition profile-composition))"
                management-source))
    (is (search "kernel-configuration-dump" control-source)
        "control inspection must consume the minimal configuration protocol")
    (is (not (search "layered-config-dump" control-source)))
    (is (search "resolve-config-layers" (uiop:read-file-string
                                         (merge-pathnames "src/foundation/config/layers.lisp"
                                                          root))))
    (is (search "config-effective-values" (uiop:read-file-string
                                           (merge-pathnames "src/foundation/config/schema-validation.lisp"
                                                            root))))))

(test r506-cli-and-emacs-public-application-boundaries
  (let* ((root (asdf:system-source-directory "ailh"))
         (cli-deps (%direct-system-dependencies "ailh-cli"))
         (services-deps (%direct-system-dependencies "ailh-services"))
         (protocols-deps (%direct-system-dependencies "ailh-protocols"))
         (cli-dir (merge-pathnames "src/cli/" root))
         (cli-files (append (uiop:directory-files cli-dir "*.lisp")
                            (mapcan (lambda (subdirectory)
                                      (uiop:directory-files subdirectory "*.lisp"))
                                    (uiop:subdirectories cli-dir))))
         (emacs-files (uiop:directory-files (merge-pathnames "emacs/" root) "*.el"))
         (forbidden-imports '("ailh-control" "ailh-kernel" "ailh-platform"
                              "ailh-event-catalog" "ailh-json"
                              "ailh-runtime" "ailh-management"
                              "ailh-foundation" "ailh-orchestration"
                              "ailh-agent" "ailh-session"
                              "ailh-tools" "ailh-llm"))
         (forbidden-state '("*control-host*" "*control-plane*"
                            "*runtime-context*" "control-host-register-human-command"
                            "control-host-dispatch-human-command")))
    (is (subsetp cli-deps '("ailh-services" "ailh-protocols") :test #'string=)
        "CLI may depend only on public application services and protocols: ~S"
        cli-deps)
    (is (member "ailh-services" cli-deps :test #'string=))
    (is (member "ailh-protocols" cli-deps :test #'string=))
    (is (member "ailh-control" services-deps :test #'string=))
    (is (not (member "ailh-control" protocols-deps :test #'string=)))
    (is (member "ailh-protocols" cli-deps :test #'string=))
    (dolist (pathname cli-files)
      (let ((source (uiop:read-file-string pathname)))
        (dolist (package forbidden-imports)
          (is (not (search (format nil "~A:" package) source))
              "~A directly references capability package ~A"
              (file-namestring pathname) package))
        (dolist (needle forbidden-state)
          (is (not (search needle source))
              "~A references mutable runtime/control state ~A"
              (file-namestring pathname) needle))))
    (dolist (pathname emacs-files)
      (let ((source (uiop:read-file-string pathname)))
        (is (not (search "ailh-control" source))
            "~A must not reference control internals" (file-namestring pathname))))
    (is (search "ailh-protocols:protocol-control-default-call"
                (uiop:read-file-string
                 (merge-pathnames "emacs/ailisp-harness.el" root)))
        "Emacs fallback must use the public protocol client")
    (is (probe-file (merge-pathnames "src/cli/human-commands.lisp" root)))
    (is (probe-file (merge-pathnames "src/cli/reports.lisp" root)))
    (is (not (probe-file (merge-pathnames "src/cli/commands.lisp" root))))
    (is (probe-file (merge-pathnames "src/services/human-commands.lisp" root)))
    (is (probe-file (merge-pathnames "src/services/control-client.lisp" root)))
    (is (probe-file (merge-pathnames "src/protocols/events.lisp" root)))
    (is (probe-file (merge-pathnames "src/control/host-human-command.lisp" root)))
    (is (search "control-query-method-p"
                (uiop:read-file-string
                 (merge-pathnames "src/control/protocol.lisp" root))))
    (is (search "control-command-method-p"
                (uiop:read-file-string
                 (merge-pathnames "src/control/protocol.lisp" root))))
    (is (not (search "defun control-host-register-human-command"
                     (uiop:read-file-string
                      (merge-pathnames "src/control/host-orchestration.lisp" root)))))
    (is (not (search "defun application-service-human-command-"
                     (uiop:read-file-string
                      (merge-pathnames "src/services/application.lisp" root)))))
    (is (search "defun application-service-dispatch-human-command"
                (uiop:read-file-string
                 (merge-pathnames "src/services/human-commands.lisp" root))))
    (is (search "defun install-cli-human-commands"
                (uiop:read-file-string
                 (merge-pathnames "src/cli/human-commands.lisp" root))))
    (is (search "defun cli-format-model-report"
                (uiop:read-file-string
                 (merge-pathnames "src/cli/reports.lisp" root))))))


(test r601-persistence-recovery-and-mcp-client-responsibility-splits
  (let* ((root (asdf:system-source-directory "ailh"))
         (persistence-asd
           (uiop:read-file-string
            (merge-pathnames "ailh-persistence.asd" root)))
         (integrations-asd
           (uiop:read-file-string
            (merge-pathnames "ailh-integrations.asd" root)))
         (recovery-source (%m29-read-file "src/persistence/recovery.lisp"))
         (recovery-scan
           (%m29-read-file "src/persistence/recovery-scan.lisp"))
         (recovery-handlers
           (%m29-read-file "src/persistence/recovery-handlers.lisp"))
         (mcp-client-source
           (%m29-read-file "src/integrations/mcp-client.lisp"))
         (mcp-handlers
           (%m29-read-file "src/integrations/mcp-client-handlers.lisp"))
         (mcp-transport
           (%m29-read-file "src/integrations/mcp-client-transport.lisp"))
         (mcp-requests
           (%m29-read-file "src/integrations/mcp-client-requests.lisp")))
    (dolist (path '("src/persistence/recovery.lisp"
                    "src/persistence/recovery-scan.lisp"
                    "src/persistence/recovery-handlers.lisp"
                    "src/integrations/mcp-client.lisp"
                    "src/integrations/mcp-client-handlers.lisp"
                    "src/integrations/mcp-client-transport.lisp"
                    "src/integrations/mcp-client-requests.lisp"))
      (is (probe-file (merge-pathnames path root))
          "missing responsibility-split source ~A" path)
      (is (<= (%m29-file-line-count path) 1000)
          "responsibility-split source ~A is oversized" path))
    (let ((recovery-index (search "(:file \"recovery\")" persistence-asd))
          (recovery-scan-index
            (search "(:file \"recovery-scan\")" persistence-asd))
          (recovery-handlers-index
            (search "(:file \"recovery-handlers\")" persistence-asd)))
      (is (not (null recovery-index)))
      (is (> recovery-scan-index recovery-index))
      (is (> recovery-handlers-index recovery-scan-index)))
    (let ((client-index (search "(:file \"mcp-client\")" integrations-asd))
          (handlers-index
            (search "(:file \"mcp-client-handlers\")" integrations-asd))
          (transport-index
            (search "(:file \"mcp-client-transport\")" integrations-asd))
          (requests-index
            (search "(:file \"mcp-client-requests\")" integrations-asd))
          (features-index (search "(:file \"mcp-features\")" integrations-asd)))
      (is (not (null client-index)))
      (is (> handlers-index client-index))
      (is (> transport-index handlers-index))
      (is (> requests-index transport-index))
      (is (> features-index requests-index)))
    ;; Persistence recovery: policy/manager state, scanners, handlers.
    (is (search "(defclass recovery-manager" recovery-source))
    (is (search "(defun make-recovery-manager" recovery-source))
    (is (search "(defun default-recovery-policy" recovery-source))
    (is (search "(defun recovery-status" recovery-source))
    (is (not (search "(defun scan-incomplete-runs" recovery-source)))
    (is (not (search "(defun run-recovery-cycle" recovery-source)))
    (is (search "(defun scan-incomplete-runs" recovery-scan))
    (is (search "(defun validate-recovery-candidate" recovery-scan))
    (is (search "(defun select-recovery-checkpoint" recovery-scan))
    (is (not (search "(defun recover-agent-run" recovery-scan)))
    (is (search "(defun %recover-candidate" recovery-handlers))
    (is (search "(defun recover-agent-run" recovery-handlers))
    (is (search "(defmethod reconcile-external-execution" recovery-handlers))
    (is (search "(defun run-recovery-cycle" recovery-handlers))
    ;; MCP client: state/lifecycle, server-request handlers, transport, requests.
    (is (search "(defclass mcp-client" mcp-client-source))
    (is (search "(defun make-mcp-client" mcp-client-source))
    (is (search "(defun mcp-client-connect" mcp-client-source))
    (is (not (search "(defun %mcp-handle-sampling-request" mcp-client-source)))
    (is (not (search "(defun %mcp-http-post" mcp-client-source)))
    (is (search "(defun %mcp-handle-sampling-request" mcp-handlers))
    (is (search "(defun %mcp-handle-elicitation-request" mcp-handlers))
    (is (search "(defun %mcp-handle-server-request-unlocked" mcp-handlers))
    (is (not (search "(defun %mcp-stdio-request" mcp-handlers)))
    (is (search "(defun %mcp-stdio-request" mcp-transport))
    (is (search "(defun %mcp-http-post" mcp-transport))
    (is (search "(defun %mcp-http-request" mcp-transport))
    (is (not (search "(defun mcp-client-request" mcp-transport)))
    (is (search "(defun %mcp-send-notification" mcp-requests))
    (is (search "(defun mcp-client-request" mcp-requests))
    (is (search "(defun mcp-client-set-roots" mcp-requests))))

(test r602-execution-remote-and-orchestration-task-coordination-splits
  (let* ((root (asdf:system-source-directory "ailh"))
         (execution-asd
           (uiop:read-file-string
            (merge-pathnames "ailh-execution-core.asd" root)))
         (orchestration-asd
           (uiop:read-file-string
            (merge-pathnames "ailh-orchestration.asd" root)))
         (remote-source (%m29-read-file "src/execution/core/remote.lisp"))
         (remote-message
           (%m29-read-file "src/execution/core/remote-message.lisp"))
         (remote-channel
           (%m29-read-file "src/execution/core/remote-channel.lisp"))
         (remote-backend
           (%m29-read-file "src/execution/core/remote-backend.lisp"))
         (task-source (%m29-read-file "src/orchestration/task.lisp"))
         (task-result (%m29-read-file "src/orchestration/task-result.lisp"))
         (task-record (%m29-read-file "src/orchestration/task-record.lisp"))
         (task-store (%m29-read-file "src/orchestration/task-store.lisp"))
         (task-store-actions
           (%m29-read-file "src/orchestration/task-store-actions.lisp"))
         (coordinator-source (%m29-read-file "src/orchestration/coordinator.lisp"))
         (coordinator-selection
           (%m29-read-file "src/orchestration/coordinator-selection.lisp"))
         (coordinator-dispatch
           (%m29-read-file "src/orchestration/coordinator-dispatch.lisp")))
    (dolist (path '("src/execution/core/remote.lisp"
                    "src/execution/core/remote-message.lisp"
                    "src/execution/core/remote-channel.lisp"
                    "src/execution/core/remote-backend.lisp"
                    "src/orchestration/task.lisp"
                    "src/orchestration/task-result.lisp"
                    "src/orchestration/task-record.lisp"
                    "src/orchestration/task-store.lisp"
                    "src/orchestration/task-store-actions.lisp"
                    "src/orchestration/coordinator.lisp"
                    "src/orchestration/coordinator-selection.lisp"
                    "src/orchestration/coordinator-dispatch.lisp"))
      (is (probe-file (merge-pathnames path root))
          "missing responsibility-split source ~A" path)
      (is (<= (%m29-file-line-count path) 600)
          "responsibility-split source ~A exceeds its split bound" path))
    (let ((remote-index (search "(:file \"remote\")" execution-asd))
          (message-index (search "(:file \"remote-message\")" execution-asd))
          (channel-index (search "(:file \"remote-channel\")" execution-asd))
          (backend-index (search "(:file \"remote-backend\")" execution-asd))
          (service-index (search "(:file \"service\")" execution-asd)))
      (is (not (null remote-index)))
      (is (> message-index remote-index))
      (is (> channel-index message-index))
      (is (> backend-index channel-index))
      (is (> service-index backend-index)))
    (let ((task-index (search "(:file \"task\")" orchestration-asd))
          (result-index (search "(:file \"task-result\")" orchestration-asd))
          (record-index (search "(:file \"task-record\")" orchestration-asd))
          (projection-index
            (search "(:file \"task-projection\")" orchestration-asd))
          (store-index (search "(:file \"task-store\")" orchestration-asd))
          (actions-index
            (search "(:file \"task-store-actions\")" orchestration-asd))
          (planning-index (search "(:file \"planning\")" orchestration-asd)))
      (is (not (null task-index)))
      (is (> result-index task-index))
      (is (> record-index result-index))
      (is (> projection-index record-index))
      (is (> store-index projection-index))
      (is (> actions-index store-index))
      (is (> planning-index actions-index)))
    (let ((run-index (search "(:file \"coordination-run\")" orchestration-asd))
          (coordinator-index (search "(:file \"coordinator\")" orchestration-asd))
          (selection-index
            (search "(:file \"coordinator-selection\")" orchestration-asd))
          (dispatch-index
            (search "(:file \"coordinator-dispatch\")" orchestration-asd))
          (strategy-index
            (search "(:file \"coordination-strategy\")" orchestration-asd)))
      (is (not (null run-index)))
      (is (> coordinator-index run-index))
      (is (> selection-index coordinator-index))
      (is (> dispatch-index selection-index))
      (is (> strategy-index dispatch-index)))
    ;; Execution remote: workers/registry, messages/integrity, channel, backend.
    (is (search "(defclass worker-registry" remote-source))
    (is (search "(defun make-remote-worker" remote-source))
    (is (search "(defgeneric discover-workers" remote-source))
    (is (not (search "(defclass remote-execution-message" remote-source)))
    (is (search "(defclass remote-execution-message" remote-message))
    (is (search "(defun validate-remote-execution-message" remote-message))
    (is (search "(defun remote-execution-payload-digest" remote-message))
    (is (not (search "(defun %validate-remote-result-payload" remote-source)))
    (is (not (search "(defclass worker-registry" remote-message)))
    (is (search "(defclass remote-execution-channel" remote-channel))
    (is (search "(defun make-function-remote-channel" remote-channel))
    (is (search "(defmethod remote-channel-submit" remote-channel))
    (is (not (search "(defclass remote-worker-execution-backend" remote-channel)))
    (is (search "(defclass remote-worker-execution-backend" remote-backend))
    (is (search "(defun make-remote-worker-execution-backend" remote-backend))
    (is (search "(defmethod execute" remote-backend))
    (is (search "(defmethod cancel-execution" remote-backend))
    ;; Orchestration tasks: lifecycle/classes, result codec, record codec,
    ;; store, and store actions.
    (is (search "(defparameter +task-statuses+" task-source))
    (is (search "(defun valid-task-transition-p" task-source))
    (is (search "(defclass task-result" task-source))
    (is (search "(defclass task-record" task-source))
    (is (search "(defun %validate-task-metadata" task-source))
    (is (not (search "(defun make-task-result" task-source)))
    (is (not (search "(defun make-task-record" task-source)))
    (is (search "(defun make-task-result" task-result))
    (is (search "(defun task-result-to-plist" task-result))
    (is (search "(defun %normalize-task-result" task-result))
    (is (not (search "(defun make-task-record" task-result)))
    (is (search "(defun make-task-record" task-record))
    (is (search "(defun task-record-to-plist" task-record))
    (is (search "(defun task-record-from-plist" task-record))
    (is (not (search "(defun make-task-result" task-record)))
    (is (search "(defun make-task-store" task-store))
    (is (search "(defun task-store-create" task-store))
    (is (search "(defun task-store-update" task-store))
    (is (search "(defun task-store-transition" task-store))
    (is (not (search "(defun task-store-queue" task-store)))
    (is (search "(defun task-store-queue" task-store-actions))
    (is (search "(defun task-store-complete" task-store-actions))
    (is (search "(defun task-store-cancel" task-store-actions))
    (is (not (search "(defun task-store-create" task-store-actions)))
    ;; Orchestration coordinator: bindings, selection, dispatch/cancel/report.
    (is (search "(defclass orchestration-coordinator" coordinator-source))
    (is (search "(defun make-orchestration-coordinator" coordinator-source))
    (is (search "(defun coordinator-submit-task" coordinator-source))
    (is (search "(defun coordinator-sync-execution-ledger" coordinator-source))
    (is (not (search "(defun coordinator-dispatch-task" coordinator-source)))
    (is (not (search "(defun coordinator-cancel-task" coordinator-source)))
    (is (search "(defun %coordinator-select-descriptor"
                coordinator-selection))
    (is (search "(defun %coordinator-authorize-descriptor"
                coordinator-selection))
    (is (not (search "(defclass orchestration-coordinator"
                     coordinator-selection)))
    (is (search "(defun coordinator-dispatch-task" coordinator-dispatch))
    (is (search "(defun coordinator-run-task-graph" coordinator-dispatch))
    (is (search "(defun coordinator-cancel-task" coordinator-dispatch))
    (is (search "(defun coordinator-report" coordinator-dispatch))
    (is (not (search "(defclass orchestration-coordinator"
                     coordinator-dispatch)))))

(test r603-config-schema-and-application-service-splits
  (let* ((root (asdf:system-source-directory "ailh"))
         (foundation-asd
           (uiop:read-file-string
            (merge-pathnames "ailh-foundation.asd" root)))
         (services-asd
           (uiop:read-file-string
            (merge-pathnames "ailh-services.asd" root)))
         (schema-source (%m29-read-file "src/foundation/config/schema.lisp"))
         (schema-normalizers
           (%m29-read-file "src/foundation/config/schema-normalizers.lisp"))
         (schema-validation
           (%m29-read-file "src/foundation/config/schema-validation.lisp"))
         (application-source (%m29-read-file "src/services/application.lisp"))
         (application-profile
           (%m29-read-file "src/services/application-profile.lisp"))
         (application-control
           (%m29-read-file "src/services/application-control.lisp"))
         (application-diagnostics
           (%m29-read-file "src/services/application-diagnostics.lisp"))
         (application-management
           (%m29-read-file "src/services/application-management.lisp"))
         (application-orchestration
           (%m29-read-file "src/services/application-orchestration.lisp"))
         (application-recovery
           (%m29-read-file "src/services/application-recovery.lisp")))
    (dolist (path '("src/foundation/config/schema.lisp"
                    "src/foundation/config/schema-normalizers.lisp"
                    "src/foundation/config/schema-validation.lisp"
                    "src/services/host-composition.lisp"
                    "src/services/application.lisp"
                    "src/services/application-profile.lisp"
                    "src/services/application-control.lisp"
                    "src/services/application-diagnostics.lisp"
                    "src/services/application-management.lisp"
                    "src/services/application-orchestration.lisp"
                    "src/services/application-recovery.lisp"))
      (is (probe-file (merge-pathnames path root))
          "missing responsibility-split source ~A" path)
      (is (<= (%m29-file-line-count path) 600)
          "responsibility-split source ~A exceeds its split bound" path))
    (let ((schema-index
            (search "(:file \"schema\")" foundation-asd))
          (normalizers-index
            (search "(:file \"schema-normalizers\")" foundation-asd))
          (validation-index
            (search "(:file \"schema-validation\")" foundation-asd))
          (layers-index (search "(:file \"layers\")" foundation-asd))
          (domains-index (search "(:file \"domains\")" foundation-asd)))
      (is (not (null schema-index)))
      (is (> normalizers-index schema-index))
      (is (> validation-index normalizers-index))
      (is (> layers-index validation-index))
      (is (> domains-index layers-index)))
    (let ((package-index (search "(:file \"package\")" services-asd))
          (host-composition-index
            (search "(:file \"host-composition\")" services-asd))
          (profile-index (search "(:file \"profile\")" services-asd))
          (app-profile-index
            (search "(:file \"application-profile\")" services-asd))
          (attachments-index (search "(:file \"attachments\")" services-asd))
          (app-index (search "(:file \"application\")" services-asd))
          (control-index (search "(:file \"application-control\")" services-asd))
          (diagnostics-index
            (search "(:file \"application-diagnostics\")" services-asd))
          (management-index
            (search "(:file \"application-management\")" services-asd))
          (orchestration-index
            (search "(:file \"application-orchestration\")" services-asd))
          (recovery-index
            (search "(:file \"application-recovery\")" services-asd))
          (human-commands-index
            (search "(:file \"human-commands\")" services-asd)))
      (is (not (null package-index)))
      (is (> host-composition-index package-index))
      (is (> profile-index host-composition-index))
      (is (> app-profile-index profile-index))
      (is (> attachments-index app-profile-index))
      (is (> app-index attachments-index))
      (is (> control-index app-index))
      (is (> diagnostics-index control-index))
      (is (> management-index diagnostics-index))
      (is (> orchestration-index management-index))
      (is (> recovery-index orchestration-index))
      (is (> human-commands-index recovery-index)))
    ;; Foundation config schema: model/registry, normalizers, validation.
    (is (search "(defclass config-field" schema-source))
    (is (search "(defclass config-schema-registry" schema-source))
    (is (search "(defun register-config-domain" schema-source))
    (is (search "(defun config-schema-dump" schema-source))
    (is (search "(defun config-type-accepts-p" schema-source))
    (is (not (search "(defun config-normalize-keyword" schema-source)))
    (is (not (search "(defun normalize-config-plist" schema-source)))
    (is (search "(defun config-normalize-keyword" schema-normalizers))
    (is (search "(defun config-normalize-http-url" schema-normalizers))
    (is (search "(defun config-normalize-safe-relative-directory"
                schema-normalizers))
    (is (not (search "(defclass config-field" schema-normalizers)))
    (is (not (search "(defun normalize-config-plist" schema-normalizers)))
    (is (search "(defun config-current-error-context" schema-validation))
    (is (search "(defun %config-failure" schema-validation))
    (is (search "(defun normalize-config-plist" schema-validation))
    (is (search "(defun validate-config-plist" schema-validation))
    (is (search "(defun config-effective-values" schema-validation))
    (is (not (search "(defclass config-schema-registry" schema-validation)))
    ;; Application service: core model/composition, profile resolution,
    ;; control facade, diagnostics, management, orchestration helpers, recovery.
    (is (search "(defclass application-service" application-source))
    (is (search "(defun make-application-service" application-source))
    (is (search "(defun make-profile-control-host" application-source))
    (is (search "(defun ensure-application-service" application-source))
    (is (not (search "(defun resolve-service-profile" application-source)))
    (is (not (search "(defun application-service-session-summaries"
                     application-source)))
    (is (not (search "(defun application-service-plugin-list"
                     application-source)))
    (is (not (search "(defun application-service-diagnostics"
                     application-source)))
    (is (search "(defun resolve-service-profile" application-profile))
    (is (search "(defun resolve-service-session-backend"
                application-profile))
    (is (search "(defun close-service-runtimes" application-profile))
    (is (not (search "(defclass application-service" application-profile)))
    (is (search "(defun application-service-emit" application-control))
    (is (search "(defun application-service-session-summaries"
                application-control))
    (is (search "(defun application-service-start-agent-prompt"
                application-control))
    (is (search "(defun application-service-approvals"
                application-control))
    (is (search "(defun application-service-resume-workflow"
                application-control))
    (is (not (search "(defun application-service-diagnostics"
                     application-control)))
    (is (search "(defun application-service-diagnostics"
                application-diagnostics))
    (is (search "(defun application-service-runtime-effective-config"
                application-diagnostics))
    (is (search "(defun application-service-context-report"
                application-diagnostics))
    (is (search "(defun application-service-export-otlp"
                application-diagnostics))
    (is (search "(defun application-service-reload"
                application-diagnostics))
    (is (not (search "(defun application-service-plugin-list"
                     application-diagnostics)))
    (is (search "(defun application-service-plugin-list"
                application-management))
    (is (search "(defun application-service-health-report"
                application-management))
    (is (search "(defun application-service-ingest-attachments"
                application-management))
    (is (not (search "(defun application-service-diagnostics"
                     application-management)))
    (is (search "(defun application-service-plan-mode"
                application-orchestration))
    (is (search "(defun application-service-run-orchestration-job"
                application-orchestration))
    (is (search "(defun application-service-skill-text"
                application-orchestration))
    (is (not (search "(defun application-service-recovery"
                     application-orchestration)))
    (is (search "(defun application-service-recovery" application-recovery))
    (is (not (search "(defun application-service-plugin-list"
                     application-recovery)))))

(test r606-dependency-closeout-and-shared-transport-boundaries
  (let ((builtins-deps (%direct-system-dependencies "ailh-builtins"))
        (integrations-package (%m29-read-file "src/integrations/package.lisp")))
    (is (member "ailh-execution-core" builtins-deps :test #'string=))
    (is (not (member "ailh-execution-adapters" builtins-deps :test #'string=)))
    (is (search "(:import-from #:ailh-transport" integrations-package))
    (is (not (search "ailh-llm-providers" integrations-package)))
    (is (not (search "ailh-execution-adapters"
                     (%m29-read-file "src/builtins/package.lisp")))))
  (let ((port-source (%m29-read-file "src/execution/core/advanced.lisp"))
        (adapter-source (%m29-read-file "src/execution/adapters/advanced-protocol.lisp"))
        (transport-source (%m29-read-file "src/foundation/transport/http.lisp")))
    (is (search "(defgeneric advanced-terminal-open" port-source))
    (is (search "(define-condition advanced-execution-error" port-source))
    (is (search "ailh-execution-core:advanced-terminal-open" adapter-source))
    (is (search "(defun redact-secret" transport-source))
    (dolist (name '("REDACT-SECRET" "REDACT-SECRETS"))
      (multiple-value-bind (symbol status) (find-symbol name :ailh-transport)
        (declare (ignore symbol))
        (is (eq :external status)
            "ailh-transport must export shared redaction helper ~A" name)))
    (is (eq (find-symbol "REDACT-SECRET" :ailh-transport)
            (find-symbol "REDACT-SECRET" :ailh-llm-providers))))
  (let ((package-source (%m29-read-file "src/execution/core/package.lisp")))
    (is (search "#:advanced-execution-error" package-source))))

(test bootstrap-host-boundaries
  (let ((boot-deps (%direct-system-dependencies "ailh-boot"))
        (boot-package (%m29-read-file "src/boot/package.lisp")))
    (is (equal '("ailh-foundation" "ailh-kernel" "ailh-platform")
               (sort (copy-list boot-deps) #'string<))
        "ailh-boot must depend only on kernel/platform/foundation")
    (dolist (forbidden
             '("ailh-runtime" "ailh-services" "ailh-management" "ailh-control"
               "ailh-protocols" "ailh-cli" "ailh-product" "ailh-agent"
               "ailh-tools" "ailh-session" "ailh-llm"))
      (is (not (member forbidden boot-deps :test #'string=))
          "ailh-boot must stay capability-free (~A)" forbidden))
    (dolist (package '("ailh-runtime" "ailh-services" "ailh-management"
                       "ailh-control" "ailh-protocols" "ailh-cli"
                       "ailh-product" "ailh-agent" "ailh-tools" "ailh-session"
                       "ailh-llm"))
      (is (not (search (concatenate 'string "#:" package) boot-package))
          "ailh-boot package must not import ~A" package))
    (dolist (source '("src/boot/package.lisp" "src/boot/conditions.lisp"
                      "src/boot/profile.lisp" "src/boot/plugin-tree.lisp"
                      "src/boot/bootstrap.lisp"))
      (let ((text (%m29-read-file source)))
        (dolist (package '("ailh-runtime" "ailh-services" "ailh-management"
                           "ailh-control" "ailh-protocols" "ailh-cli"
                           "ailh-product" "ailh-agent" "ailh-tools"
                           "ailh-session" "ailh-llm"))
          (is (not (search (concatenate 'string package ":") text))
              "~A must not reference capability package ~A" source package)))))
  (let ((services-source (%m29-read-file "src/services/profile.lisp"))
        (cli-agent-source (%m29-read-file "src/cli/agent-handlers.lisp"))
        (cli-transport-source (%m29-read-file "src/cli/transport-handlers.lisp"))
        (management-source (%m29-read-file "src/management/profile.lisp")))
    (is (search "(make-bootstrap-host" services-source))
    (is (not (search "bootstrap-load-plugins" services-source)))
    (is (search "bootstrap-activate-plugin-tree" services-source))
    (is (search "bootstrap-shutdown" services-source))
    (is (not (search "(make-context" services-source)))
    (is (not (search "(make-kernel" services-source)))
    (is (not (search "(make-plugin-catalog" services-source)))
    (is (not (search "catalog-load-plugin" services-source)))
    (is (not (search "(kernel-start" services-source)))
    (is (search "application-service-launch-mode" cli-agent-source))
    (is (search "application-service-launch-mode" cli-transport-source))
    (is (search "ailh-boot:compose-bootstrap-profile" management-source))
    (is (search "ailh-boot:read-safe-bootstrap-profile-file"
                management-source))))

(test core-plugin-catalog-boundaries
  (let ((kernel-package (%m29-read-file "src/kernel/package.lisp"))
        (kernel-loader (%m29-read-file "src/kernel/loader.lisp"))
        (boot-package (%m29-read-file "src/boot/package.lisp"))
        (boot-catalog (%m29-read-file "src/boot/core-catalog.lisp"))
        (boot-bootstrap (%m29-read-file "src/boot/bootstrap.lisp"))
        (management-package (%m29-read-file "src/management/package.lisp"))
        (management-plugins (%m29-read-file "src/management/plugins.lisp"))
        (services-source (%m29-read-file "src/services/application-management.lisp"))
        (runtime-package (%m29-read-file "src/runtime/package.lisp")))
    (dolist (symbol '("#:+plugin-source-type-built-in+"
                      "#:+plugin-source-type-external+"
                      "#:plugin-descriptor-source-type"))
      (is (search symbol kernel-package)
          "kernel package must export descriptor source-type API ~A" symbol))
    (is (search "source-type" kernel-loader))
    (is (search "#:core-plugin-catalog" boot-package))
    (is (search "core-plugin-bundle-assembly" boot-catalog))
    (is (search "plugin-source-type-built-in" boot-catalog))
    (is (search "bootstrap-load-core-plugin-bundles" boot-bootstrap))
    (is (search "(:import-from #:ailh-boot" management-package))
    (is (search "core-plugin-catalog" management-package))
    (is (search ":builtin-catalog" management-plugins))
    (is (search "core-plugin-catalog-descriptors" services-source))
    (is (search "builtin-catalog" services-source))
    (dolist (factory '("MAKE-CORE-PROMPT-REGISTRY-PLUGIN"
                       "MAKE-CORE-CONTENT-STORE-PLUGIN"
                       "MAKE-CORE-ATTACHMENT-STORE-PLUGIN"
                       "MAKE-CORE-SECURITY-MANAGER-PLUGIN"
                       "MAKE-CORE-EXECUTION-SERVICE-PLUGIN"
                       "MAKE-CORE-EXECUTION-PLUGIN"
                       "MAKE-CORE-TOOL-REGISTRY-PLUGIN"
                       "MAKE-CORE-TOOL-EXECUTOR-PLUGIN"
                       "MAKE-CORE-MODEL-GATEWAY-PLUGIN"
                       "MAKE-CORE-AGENT-MANAGER-PLUGIN"))
      (is (not (search (string-downcase (concatenate 'string "#:" factory))
                       runtime-package))
          "dead compatibility factory ~A must be removed from runtime" factory))
    (dolist (descriptor-call '("AILH-CONTEXT:MAKE-PROMPT-REGISTRY-CORE-PLUGIN"
                               "AILH-TOOLS:MAKE-TOOL-REGISTRY-CORE-PLUGIN"
                               "AILH-TOOLS:MAKE-TOOL-EXECUTOR-CORE-PLUGIN"
                               "AILH-BUILTINS:MAKE-BUILTIN-TOOLS-CORE-PLUGIN"
                               "AILH-INTEGRATIONS:MAKE-MCP-CORE-PLUGIN"
                               "AILH-INTEGRATIONS:MAKE-LSP-CORE-PLUGIN"
                               "AILH-AGENT-LIFECYCLE:MAKE-AGENT-REGISTRY-CORE-PLUGIN"
                               "AILH-AGENT:MAKE-AGENT-LOOP-CORE-PLUGIN"
                               "AILH-AGENT-LIFECYCLE:MAKE-AGENT-MANAGER-CORE-PLUGIN"))
      (is (search descriptor-call boot-catalog)
          "built-in catalog must reference the exported factory ~A" descriptor-call))))

(test host-composition-uses-descriptor-runtime-config-metadata
  (let ((host-composition (%m29-read-file "src/services/host-composition.lisp"))
        (boot-plugin-config (%m29-read-file "src/boot/plugin-config.lisp"))
        (core-catalog (%m29-read-file "src/boot/core-catalog.lisp")))
    (is (search "compose-plugin-tree-config-defaults" host-composition))
    (is (search "runtime-plugin-config-values" host-composition))
    (is (not (search "(case plugin-id" host-composition)))
    (is (not (search "(:provider/content-memory" host-composition)))
    (is (not (search "(:provider/attachment-memory" host-composition)))
    (is (search "plugin-descriptor-metadata" boot-plugin-config))
    (is (search "plugin-descriptor-runtime-config-defaults" boot-plugin-config))
    (is (search "runtime-config-bindings" core-catalog))))

(test host-mode-composition-boundaries
  (let ((boot-package (%m29-read-file "src/boot/package.lisp"))
        (boot-conditions (%m29-read-file "src/boot/conditions.lisp"))
        (boot-bootstrap (%m29-read-file "src/boot/bootstrap.lisp"))
        (services-asd (%m29-read-file "ailh-services.asd"))
        (services-package (%m29-read-file "src/services/package.lisp"))
        (services-profile (%m29-read-file "src/services/profile.lisp"))
        (services-application (%m29-read-file "src/services/application.lisp"))
        (services-application-profile
          (%m29-read-file "src/services/application-profile.lisp"))
        (host-composition (%m29-read-file "src/services/host-composition.lisp"))
        (cli-package (%m29-read-file "src/cli/package.lisp"))
        (cli-context (%m29-read-file "src/cli/context.lisp"))
        (cli-source (%m29-read-file "src/cli/cli.lisp")))
    (dolist (symbol '("#:bootstrap-service-error"
                      "#:bootstrap-register-service"
                      "#:bootstrap-unregister-service"
                      "#:bootstrap-resolve-service"
                      "#:bootstrap-resolve-services"
                      "#:bootstrap-service-bound-p"
                      "#:bootstrap-host-service-ids"
                      "#:bootstrap-host-mode-services"
                      "#:bootstrap-mode-required-services"))
      (is (search symbol boot-package)
          "boot package must export host service API ~A" symbol))
    (is (search "bootstrap-service-error" boot-conditions))
    (is (search "(defun bootstrap-register-service" boot-bootstrap))
    (is (search "(defun bootstrap-resolve-service" boot-bootstrap))
    (is (search "(defun bootstrap-launch-mode" boot-bootstrap))
    (is (search "bootstrap-host-mode-services" boot-bootstrap))
    (is (search "dispose-scope-resources" boot-bootstrap))
    (is (search "host-composition" services-asd))
    (dolist (symbol '("#:close-service-hosts"
                      "#:application-mode-required-services"
                      "#:application-service-mode-services"
                      "#:application-service-resolve-host-service"))
      (is (search symbol services-package)
          "services package must export host composition API ~A" symbol))
    (is (search "bootstrap-register-service" host-composition))
    (is (search "bootstrap-resolve-service" host-composition))
    (is (search "(make-control-host" host-composition))
    (is (search "(defun compose-host-profile-services" host-composition))
    (is (search "compose-host-profile-services" services-profile))
    (is (search "compose-host-control-plane" services-profile))
    (is (search "compose-host-session-backend" services-profile))
    (is (search "compose-host-runtime" services-profile))
    (flet ((occurrences (needle)
             (loop with start = 0
                   for position = (search needle services-profile :start2 start)
                   while position
                   count position
                   do (setf start (1+ position)))))
      (is (search "(defun %compose-headless-profile" services-profile))
      (is (= 1 (occurrences "(compose-host-profile-services")))
      (is (= 1 (occurrences "(compose-host-runtime")))
      (is (= 1 (occurrences "(compose-host-control-plane"))))
    (dolist (direct '("(make-control-plane"
                      "(make-control-host"
                      "(make-runtime"
                      "(make-runtime-config"
                      "(make-file-session-backend"
                      "(make-memory-session-backend"))
      (is (not (search direct services-profile))
          "services/profile must not directly assemble ~A" direct)
      (is (not (search direct services-application))
          "services/application must not directly assemble ~A" direct)
      (is (not (search direct services-application-profile))
          "services/application-profile must not directly assemble ~A" direct))
    (is (search "(defun make-profile-control-host" services-application))
    (is (search "bootstrap-resolve-service" services-application))
    (is (search "application-mode-required-services" services-application))
    (is (search "bootstrap-host-mode-services" services-application))
    (is (search "(apply #'load-headless-profile nil" services-application-profile))
    (is (search ":composition :headless" services-application-profile))
    (is (search "#:close-service-hosts" cli-package))
    (is (search "#:headless-profile-bootstrap-host" cli-package))
    (is (search "cli-context-owned-hosts" cli-context))
    (is (search "headless-profile-bootstrap-host" cli-context))
    (is (search "close-service-hosts" cli-source))
    (dolist (cli-file '("src/cli/context.lisp"
                        "src/cli/cli.lisp"
                        "src/cli/agent-handlers.lisp"
                        "src/cli/transport-handlers.lisp"))
      (let ((source (%m29-read-file cli-file)))
        (dolist (direct '("(make-control-host"
                          "(make-context"
                          "(make-kernel"
                          "(make-runtime"
                          "(make-headless-profile"))
          (is (not (search direct source))
              "CLI entrypoint ~A must not directly assemble ~A"
              cli-file direct))))
    (is (search "application-service-launch-mode" (%m29-read-file
                                                   "src/cli/agent-handlers.lisp")))
    (is (search "application-service-launch-mode" (%m29-read-file
                                                   "src/cli/transport-handlers.lisp")))))

(test control-host-requires-explicit-agent-factory
  (let ((host-agent (%m29-read-file "src/control/host-agent.lisp"))
        (control-package (%m29-read-file "src/control/package.lisp")))
    (is (search "Control host requires an explicit agent factory" host-agent))
    (is (not (search "(make-agent\n" host-agent)))
    (is (not (search "(make-tool-registry" host-agent)))
    (is (not (search "(make-tool-executor" host-agent)))
    (is (not (search "#:make-tool-registry" control-package))
        "control package must not import capability tool constructors")
    (is (not (search "#:make-tool-executor" control-package))
        "control package must not import capability tool constructors")
    (is (not (search "#:make-agent\n" control-package))
        "control package must not import agent constructor")))

(test plugin-tree-profile-boundaries
  (let ((boot-asd (%m29-read-file "ailh-boot.asd"))
        (boot-package (%m29-read-file "src/boot/package.lisp"))
        (boot-tree (%m29-read-file "src/boot/plugin-tree.lisp"))
        (boot-profile (%m29-read-file "src/boot/profile.lisp"))
        (boot-bootstrap (%m29-read-file "src/boot/bootstrap.lisp"))
        (management-package (%m29-read-file "src/management/package.lisp"))
        (management-profile (%m29-read-file "src/management/profile.lisp"))
        (services-profile (%m29-read-file "src/services/profile.lisp"))
        (services-package (%m29-read-file "src/services/package.lisp")))
    (is (search "\"plugin-tree\"" boot-asd))
    (dolist (symbol '("#:+bootstrap-plugin-row-keys+"
                      "#:compose-bootstrap-plugin-tree"
                      "#:bootstrap-plugin-tree-rows"
                      "#:bootstrap-plugin-tree-find-row"
                      "#:bootstrap-plugin-tree-active-rows"
                      "#:bootstrap-plugin-tree-effective-plugin-rows"
                      "#:bootstrap-plugin-tree-issues"
                      "#:bootstrap-profile-plugin-tree"
                      "#:bootstrap-profile-plugin-tree-explicit-p"
                      "#:bootstrap-host-profile-plugin-tree"
                      "#:bootstrap-activate-plugin-tree"))
      (is (search symbol boot-package)
          "boot package must export plugin-tree API ~A" symbol))
    (is (search "config-plist-key-p" boot-package))
    (is (search "(defun compose-bootstrap-plugin-tree" boot-tree))
    (is (search "Activation order is deliberately not encoded" boot-tree))
    (is (search "(:service :contract-version :required)" boot-tree))
    (is (search "compose-bootstrap-plugin-tree" boot-profile))
    (is (search "bootstrap-plugin-tree-effective-plugin-rows" boot-profile))
    (is (search "plugin-tree-explicit-p" boot-profile))
    (is (search ":plugin-tree" boot-profile))
    (is (search "bootstrap-activate-plugin-tree" boot-bootstrap))
    (is (search "bootstrap-discover-plugins" boot-bootstrap))
    (is (search "symbol-name (getf row :plugin)" boot-bootstrap))
    (dolist (symbol '("#:profile-composition-plugin-tree"
                      "#:profile-composition-plugin-tree-explicit-p"))
      (is (search symbol management-package)
          "management package must export plugin-tree API ~A" symbol))
    (dolist (key '(":plugins" ":plugin-bundles" ":disabled-plugin-bundles"))
      (is (search key management-profile)
          "profile schema must declare plugin key ~A" key))
    (is (search ":plugin-tree" management-profile))
    (is (search "(defun profile-composition-plugin-tree" management-profile))
    (is (search "bootstrap-activate-plugin-tree" services-profile))
    (is (search "profile-composition-plugin-tree" services-profile))
    (is (search "profile-composition-plugin-tree-explicit-p" services-profile))
    (is (search "#:bootstrap-activate-plugin-tree" services-package))))


(test protected-service-boundaries
  (let ((kernel-asd (%m29-read-file "ailh-kernel.asd"))
        (kernel-package (%m29-read-file "src/kernel/package.lisp"))
        (kernel-plugin (%m29-read-file "src/kernel/plugin.lisp"))
        (kernel-manifest (%m29-read-file "src/kernel/manifest.lisp"))
        (kernel-loader (%m29-read-file "src/kernel/loader.lisp"))
        (kernel-kernel (%m29-read-file "src/kernel/kernel.lisp"))
        (kernel-protected (%m29-read-file "src/kernel/protected-services.lisp"))
        (kernel-scopes (%m29-read-file "src/kernel/scopes.lisp"))
        (kernel-helpers (%m29-read-file "src/kernel/plugin-helpers.lisp"))
        (boot-asd (%m29-read-file "ailh-boot.asd"))
        (boot-package (%m29-read-file "src/boot/package.lisp"))
        (boot-protection (%m29-read-file "src/boot/service-protection.lisp"))
        (boot-tree (%m29-read-file "src/boot/plugin-tree.lisp"))
        (boot-bootstrap (%m29-read-file "src/boot/bootstrap.lisp"))
        (boot-core-catalog (%m29-read-file "src/boot/core-catalog.lisp"))
        (management-profile (%m29-read-file "src/management/profile.lisp"))
        (management-plugins (%m29-read-file "src/management/plugins.lisp")))
    (dolist (symbol '("#:plugin-descriptor-permissions"
                      "#:kernel-register-protected-service"
                      "#:kernel-protected-service-contract"
                      "#:protected-service-violation"))
      (is (search symbol kernel-package)
          "kernel package must export protected service API ~A" symbol))
    (is (search "permissions" kernel-plugin))
    (is (search "trusted-p" kernel-plugin))
    (is (search "%normalize-plugin-keyword-list" kernel-manifest))
    (is (search "Plugin permission" kernel-manifest))
    (is (search ":permissions" kernel-loader))
    (is (search "protected-services" kernel-kernel))
    (is (search "\"protected-services\"" kernel-asd))
    (is (search "%enforce-protected-service-provision" kernel-protected))
    (is (search "%enforce-protected-service-provision" kernel-scopes))
    (is (search "%enforce-protected-service-provision" kernel-helpers))
    (is (search "\"service-protection\"" boot-asd))
    (dolist (symbol '("#:bootstrap-protected-service-error"
                      "#:+protected-service-contracts+"
                      "#:protected-service-contract"
                      "#:protected-service-p"
                      "#:plugin-permission-p"
                      "#:plugin-permission-satisfies-p"
                      "#:plugin-descriptor-protected-services"
                      "#:bootstrap-plugin-tree-trusted-plugins"
                      "#:bootstrap-host-trusted-plugin-ids"))
      (is (search symbol boot-package)
          "boot package must export protected service API ~A" symbol))
    (dolist (service '(":security-manager" ":execution-service"
                       ":approval-service" ":security-policy"
                       ":capability-service" ":audit-service"
                       ":security-pipeline" ":session-persistence"))
      (is (search service boot-protection)
          "protected service contracts must cover ~A" service))
    (is (search "trusted-plugins" boot-tree))
    (is (search "protected-service-contract" boot-tree))
    (is (search "kernel-register-protected-service" boot-bootstrap))
    (is (search "bootstrap-host-trusted-plugin-ids" boot-bootstrap))
    (is (search "permissions" boot-core-catalog))
    (is (search ":trusted-plugins" management-profile))
    (is (search ":protected-services" management-plugins))
    (is (search ":missing-protected-service-permission" management-plugins))
    (is (search ":protected-service-authorization-required" management-plugins))))

(test fail-fast-diagnostics-boundaries
  (let ((boot-asd (%m29-read-file "ailh-boot.asd"))
        (boot-package (%m29-read-file "src/boot/package.lisp"))
        (boot-conditions (%m29-read-file "src/boot/conditions.lisp"))
        (boot-host (%m29-read-file "src/boot/host.lisp"))
        (boot-diagnostics (%m29-read-file "src/boot/diagnostics.lisp"))
        (boot-bootstrap (%m29-read-file "src/boot/bootstrap.lisp"))
        (boot-core-catalog (%m29-read-file "src/boot/core-catalog.lisp"))
        (boot-plugin-tree (%m29-read-file "src/boot/plugin-tree.lisp"))
        (management-health (%m29-read-file "src/management/health.lisp"))
        (services-package (%m29-read-file "src/services/package.lisp"))
        (services-management (%m29-read-file "src/services/application-management.lisp"))
        (services-diagnostics (%m29-read-file "src/services/application-diagnostics.lisp")))
    (dolist (component '("\"host\"" "\"diagnostics\""))
      (is (search component boot-asd)
          "ailh-boot.asd must include ~A" component))
    (is (search "defclass bootstrap-host" boot-host))
    (is (search "bootstrap-host-diagnostics" boot-diagnostics))
    (is (search "bootstrap-fail-fast-error" boot-conditions))
    (dolist (symbol '("#:bootstrap-error-code"
                      "#:bootstrap-error-issues"
                      "#:bootstrap-fail-fast-error"
                      "#:bootstrap-fail-fast-error-code"
                      "#:bootstrap-fail-fast-error-issues"
                      "#:bootstrap-fail-fast-error-stage"
                      "#:bootstrap-fail-fast-error-plugin-id"
                      "#:bootstrap-fail-fast-error-service-id"
                      "#:bootstrap-fail-fast-error-bundle-id"
                      "#:bootstrap-fail-fast-error-row-id"
                      "#:bootstrap-fail-fast-error-dependency"
                      "#:bootstrap-fail-fast-error-required-contract-version"
                      "#:bootstrap-fail-fast-error-available-contract-version"
                      "#:+bootstrap-diagnostic-codes+"
                      "#:bootstrap-diagnostic-code-p"
                      "#:bootstrap-host-diagnostics"))
      (is (search symbol boot-package)
          "boot package must export fail-fast diagnostics API ~A" symbol))
    (dolist (code '(":bootstrap/missing-service"
                    ":bootstrap/disabled-required-plugin"
                    ":bootstrap/provider-incompatible"
                    ":bootstrap/bundle-error"
                    ":bootstrap/partial-startup"))
      (is (search code boot-diagnostics)
          "diagnostics module must define stable code ~A" code))
    (is (search "%bootstrap-ensure-diagnostics-ok" boot-bootstrap))
    (is (search "%bootstrap-cleanup-failed-host" boot-bootstrap))
    (is (search "%bootstrap-dispose-host-services" boot-bootstrap))
    (is (search "bootstrap-host-diagnostics" boot-bootstrap))
    (is (search ":bootstrap/bundle-error" boot-core-catalog))
    (is (search ":bootstrap/bundle-error" boot-plugin-tree))
    (is (search ":bootstrap" management-health))
    (is (search "bootstrap-diagnostics" management-health))
    (is (search "#:bootstrap-host-diagnostics" services-package))
    (is (search "%service-bootstrap-host-diagnostics" services-management))
    (is (search "bootstrap-diagnostics" services-management))
    (is (search "bootstrap-host-diagnostics" services-diagnostics))))

(test application-services-capability-adapter-split
  (let* ((root (asdf:system-source-directory "ailh"))
         (services-deps (%direct-system-dependencies "ailh-services"))
         (application-deps (%direct-system-dependencies "ailh-application"))
         (services-package (%m29-read-file "src/services/package.lisp"))
         (application-package (%m29-read-file "src/application/package.lisp"))
         (services-sources (%r501-files-under "src/services/"))
         (application-sources (%r501-files-under "src/application/"))
         (concrete-packages
           '("ailh-content" "ailh-context" "ailh-llm"
             "ailh-observability" "ailh-orchestration"
             "ailh-orchestration-runtime-protocol" "ailh-persistence"
             "ailh-session")))
    (is (member "ailh-application" services-deps :test #'string=))
    (is (not (member "ailh-application" application-deps :test #'string=)))
    (dolist (package concrete-packages)
      (is (member package application-deps :test #'string=)
          "ailh-application must own concrete capability adapter edge ~A" package)
      (is (not (member package services-deps :test #'string=))
          "ailh-services must not depend on concrete capability ~A" package)
      (is (not (search (format nil "#:~A" package) services-package))
          "ailh-services package must not import concrete capability ~A" package)
      (is (search (format nil "#:~A" package) application-package)
          "ailh-application package must import concrete capability ~A" package))
    (is (probe-file (merge-pathnames "ailh-application.asd" root)))
    (is (not (null application-sources)))
    (dolist (pathname services-sources)
      (let ((source (uiop:read-file-string pathname)))
        (dolist (package concrete-packages)
          (is (not (search (format nil "#:~A" package) source))
              "~A must not import concrete capability ~A"
              (file-namestring pathname) package)
          (is (not (search (format nil "~A:" package) source))
              "~A must not reference concrete capability ~A"
              (file-namestring pathname) package))))
    (dolist (adapter '("application-make-session-backend"
                       "application-context-session-metrics"
                       "application-export-session-otlp"
                       "application-ingest-file-attachment"
                       "application-run-orchestration-job"
                       "application-run-recovery"))
      (is (search adapter services-package)
          "ailh-services package must import adapter ~A" adapter)
      (is (some (lambda (pathname)
                  (search (format nil "(defun ~A" adapter)
                          (uiop:read-file-string pathname)))
                application-sources)
          "ailh-application must own adapter ~A" adapter))))

(test bootstrap-host-entrypoints-and-inspect-boundaries
  (let* ((root (asdf:system-source-directory "ailh"))
         (services-application (%m29-read-file "src/services/application.lisp"))
         (services-host-composition
           (%m29-read-file "src/services/host-composition.lisp"))
         (services-diagnostics
           (%m29-read-file "src/services/application-diagnostics.lisp"))
         (services-management
           (%m29-read-file "src/services/application-management.lisp"))
         (control-host (%m29-read-file "src/control/host.lisp"))
         (control-host-management (%m29-read-file "src/control/host-management.lisp"))
         (control-host-diagnostics (%m29-read-file "src/control/host-diagnostics.lisp"))
         (control-host-protocol (%m29-read-file "src/control/host-protocol.lisp"))
         (control-protocol (%m29-read-file "src/control/protocol.lisp"))
         (control-package (%m29-read-file "src/control/package.lisp"))
         (protocol-adapter (%m29-read-file "src/protocols/adapter.lisp"))
         (protocol-sdk (%m29-read-file "src/protocols/sdk.lisp"))
         (protocol-acp (%m29-read-file "src/protocols/acp.lisp"))
         (protocol-package (%m29-read-file "src/protocols/package.lisp"))
         (cli (%m29-read-file "src/cli/cli.lisp")))
    (is (search "(bootstrap-host :initarg :bootstrap-host"
                services-application))
    (is (search "%make-bootstrap-host-control-host" services-application))
    (is (search "(typep value 'bootstrap-host)" services-application))
    (is (search "%bootstrap-host-runtime" services-host-composition))
    (is (search "environment-provider" services-host-composition))
    (is (search "%host-environment-inspect-data" services-host-composition))
    (is (search "bootstrap-host-profile-plugin-tree"
                services-host-composition))
    (is (search "bootstrap-host-effective-profile"
                services-host-composition))
    (is (search "bootstrap-host-plugin-composition"
                services-host-composition))
    (is (search "environment-provider" control-host))
    (is (search "control-host-environment-provider" control-host))
    (dolist (method '(":inspect/plugin-tree" ":inspect/plugin-composition"
                      ":inspect/service-providers"
                      ":inspect/waiting-reasons" ":inspect/effective-config"
                      ":inspect/health"))
      (is (search method control-protocol)
          "control query methods must expose ~A" method)
      (is (search method control-host-protocol)
          "control dispatch must expose ~A" method))
    (dolist (function '("control-host-plugin-tree"
                        "control-host-plugin-composition"
                        "control-host-service-providers"
                        "control-host-waiting-reasons"
                        "control-host-effective-config"
                        "control-host-health"))
      (is (search function control-host-management)
          "control host must own ~A" function)
      (is (search function control-package)
          "control package must export ~A" function))
    (is (search ":plugin-tree" control-host-management))
    (is (search ":plugin-composition" control-host-management))
    (is (search ":service-providers" control-host-management))
    (is (search ":waiting-reasons" control-host-management))
    (is (search ":effective-config" control-host-management))
    (is (search ":bootstrap-health" control-host-management))
    (is (search ":plugin-tree" control-host-diagnostics))
    (is (search ":plugin-composition" control-host-diagnostics))
    (is (search ":bootstrap-health" control-host-diagnostics))
    (dolist (source (list protocol-adapter protocol-sdk protocol-acp))
      (is (search "bootstrap-host" source)
          "protocol entrypoint must accept a bootstrap host"))
    (is (search "protocol-install-bootstrap-host" protocol-adapter))
    (is (search "protocol-clear-bootstrap-host" protocol-adapter))
    (is (search "#:protocol-install-bootstrap-host" protocol-package))
    (is (search "#:protocol-clear-bootstrap-host" protocol-package))
    (is (search "(string= command \"inspect\")" cli))
    (is (search "inspect [plugin-tree" cli))
    (is (search "bootstrap-host-profile-plugin-tree" services-diagnostics))
    (is (search ":effective-config" services-diagnostics))
    (is (search "application-service-bootstrap-host" services-management))
    (is (search "plugin-tree" services-management))
    (is (probe-file (merge-pathnames "docs/architecture-decisions.md" root)))))

(test compatibility-deprecation-boundaries
  (let* ((root (asdf:system-source-directory "ailh"))
         (boot-package (%m29-read-file "src/boot/package.lisp"))
         (boot-bootstrap (%m29-read-file "src/boot/bootstrap.lisp"))
         (boot-profile (%m29-read-file "src/boot/profile.lisp"))
         (boot-diagnostics (%m29-read-file "src/boot/diagnostics.lisp"))
         (kernel-plugin (%m29-read-file "src/kernel/plugin.lisp"))
         (kernel-package (%m29-read-file "src/kernel/package.lisp"))
         (runtime-package (%m29-read-file "src/runtime/package.lisp"))
         (runtime-source (%m29-read-file "src/runtime/runtime.lisp"))
         (management-profile (%m29-read-file "src/management/profile.lisp"))
         (management-health (%m29-read-file "src/management/health.lisp"))
         (services-profile (%m29-read-file "src/services/profile.lisp"))
         (services-package (%m29-read-file "src/services/package.lisp"))
         (application-package (%m29-read-file "src/application/package.lisp"))
         (cli-reports (%m29-read-file "src/cli/reports.lisp"))
         (configuration (%m29-read-file "docs/configuration.md"))
         (example (%m29-read-file
                   "examples/profiles/profile.sexp.example")))
    (dolist (removed '("src/boot/deprecation.lisp"
                       "src/runtime/capabilities.lisp"
                       "src/application/providers.lisp"))
      (is (not (probe-file (merge-pathnames removed root)))
          "compatibility adapter file ~A must be removed" removed))
    (dolist (symbol '("#:+bootstrap-deprecation-codes+"
                      "#:bootstrap-deprecation-code-p"
                      "#:+bootstrap-deprecation-migration-window+"
                      "#:+bootstrap-deprecation-removal-conditions+"
                      "#:+bootstrap-deprecation-policy+"
                      "#:bootstrap-deprecation-policy"
                      "#:bootstrap-profile-deprecations"
                      "#:bootstrap-host-deprecations"
                      "#:+bootstrap-default-bundles+"
                      "#:bootstrap-load-plugins"
                      "#:bootstrap-host-plugin-directories"
                      "#:bootstrap-profile-plugin-directories"))
      (is (not (search symbol boot-package))
          "boot package must not export removed compatibility API ~A" symbol))
    (dolist (symbol '("#:plugin-deprecation-diagnostics"
                      "#:runtime-capability-registry-of"
                      "#:install-runtime-capability-registry"
                      "#:context-runtime-capability-registry"
                      "#:+runtime-capability-registry-context-key+"
                      "#:+runtime-agent-manager-context-key+"))
      (is (not (search symbol kernel-package))
          "kernel package must not export removed symbol ~A" symbol)
      (is (not (search symbol runtime-package))
          "runtime package must not export removed symbol ~A" symbol))
    (dolist (text (list boot-bootstrap boot-profile boot-diagnostics
                        services-profile services-package))
      (is (not (search "deprecation" text))
          "removed deprecation diagnostics must not remain in sources"))
    (is (not (search "bootstrap-load-plugins" services-profile)))
    (is (not (search "plugin-deprecation-diagnostics" kernel-plugin)))
    (is (not (search "runtime-capability" runtime-source)))
    (dolist (text (list management-profile management-health))
      (is (not (search "deprecation" text)))
      (is (not (search "warnings" text))))
    (is (not (search "application-install-profile-providers"
                     application-package)))
    (is (not (search "bootstrap-load-plugins" services-profile)))
    (is (not (search "Deprecation warnings" cli-reports)))
    (is (not (search "Deprecations and migration window" configuration)))
    (is (not (search "runtime-capability-plugin" configuration)))
    (is (not (search "Removal conditions" configuration)))
    (is (search ":plugins" example))
    (is (search ":plugin-bundles" example))
    (dolist (legacy '(":providers" ":mcp-servers" ":context"
                      ":bundles" ":plugin-directory"))
      (is (not (search legacy example))
          "plugin-tree example must not use legacy field ~A" legacy))
    (is (probe-file (merge-pathnames "examples/profiles/profile.sexp.example"
                                     root)))))


(test plugin-composition-session-surfaces
  (let ((session-asd (%m29-read-file "ailh-session.asd"))
        (session-composition (%m29-read-file "src/session/composition.lisp"))
        (session-package (%m29-read-file "src/session/package.lisp"))
        (session-persistence (%m29-read-file "src/session/persistence.lisp"))
        (session-export (%m29-read-file "src/session/export.lisp"))
        (session-replay (%m29-read-file "src/session/replay.lisp"))
        (boot-composition (%m29-read-file "src/boot/composition.lisp"))
        (boot-package (%m29-read-file "src/boot/package.lisp"))
        (services-host-composition (%m29-read-file "src/services/host-composition.lisp"))
        (services-diagnostics (%m29-read-file "src/services/application-diagnostics.lisp"))
        (control-host-session (%m29-read-file "src/control/host-session.lisp"))
        (control-host-protocol (%m29-read-file "src/control/host-protocol.lisp"))
        (control-protocol (%m29-read-file "src/control/protocol.lisp"))
        (control-package (%m29-read-file "src/control/package.lisp"))
        (control-errors (%m29-read-file "src/control/errors.lisp"))
        (cli (%m29-read-file "src/cli/cli.lisp"))
        (error-docs (%m29-read-file "docs/error-codes.md")))
    (is (search "\"composition\"" session-asd))
    (dolist (symbol '("#:+session-plugin-composition-schema-version+"
                      "#:validate-session-plugin-composition"
                      "#:session-plugin-composition-report"
                      "#:assert-session-plugin-composition-compatible"
                      "#:session-plugin-composition-incompatible"))
      (is (search symbol session-package)
          "session package must export composition API ~A" symbol))
    (is (not (search "migrate-session-plugin-composition" session-package)))
    (is (not (search "migrate-session-plugin-composition" session-composition)))
    (is (search "%session-metadata-with-composition" session-persistence))
    (is (search ":plugin-composition" session-export))
    (is (search "session-plugin-composition-report" session-replay))
    (is (search "bootstrap-host-plugin-composition" boot-composition))
    (is (search "#:bootstrap-host-plugin-composition" boot-package))
    (is (search "bootstrap-host-plugin-composition"
                services-host-composition))
    (is (search ":plugin-composition" services-host-composition))
    (is (search "bootstrap-host-plugin-composition" services-diagnostics))
    (is (search "session-metadata-with-plugin-composition"
                control-host-session))
    (is (search "assert-session-plugin-composition-compatible"
                control-host-session))
    (is (search ":plugin-composition" control-host-session))
    (is (search "control-host-plugin-composition" control-host-protocol))
    (is (search ":inspect/plugin-composition" control-protocol)
        "control query methods must expose :inspect/plugin-composition")
    (is (search ":inspect/plugin-composition" control-host-protocol))
    (is (search "#:control-host-plugin-composition" control-package))
    (is (search ":composition-incompatible" control-errors))
    (is (search "plugin-composition" cli))
    (is (search ":composition-incompatible" error-docs))
    (is (search "plugin-composition" error-docs))))
