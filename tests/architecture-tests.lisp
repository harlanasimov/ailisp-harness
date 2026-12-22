(in-package #:lisp-harness.tests)

(in-suite :lisp-harness.architecture)

(defun %direct-system-dependencies (name)
  (mapcar (lambda (dependency)
            (cond
              ((stringp dependency) dependency)
              ((typep dependency 'asdf:system)
               (asdf:component-name dependency))
              (t (princ-to-string dependency))))
          (asdf:system-depends-on (asdf:find-system name))))

(test shared-ir-system-dependency-boundaries
  (let ((ir-deps (%direct-system-dependencies "lisp-harness-ir"))
        (tools-deps (%direct-system-dependencies "lisp-harness-tools"))
        (llm-deps (%direct-system-dependencies "lisp-harness-llm"))
        (provider-deps (%direct-system-dependencies "lisp-harness-providers")))
    (is (member "lisp-harness" ir-deps :test #'string=))
    (is (not (member "lisp-harness-tools" ir-deps :test #'string=)))
    (is (not (member "lisp-harness-llm" ir-deps :test #'string=)))
    (is (member "lisp-harness-ir" tools-deps :test #'string=))
    (is (member "lisp-harness-ir" llm-deps :test #'string=))
    (is (not (member "lisp-harness-tools" llm-deps :test #'string=)))
    (is (member "lisp-harness-ir" provider-deps :test #'string=))
    (is (not (member "lisp-harness-tools" provider-deps :test #'string=)))))

(test shared-ir-symbols-remain-compatible
  (dolist (name '("<TOOL-CALL>" "MAKE-TOOL-CALL" "TOOL-CALL-ID"
                  "<TOOL-PARAMETER>" "MAKE-TOOL-PARAMETER"
                  "<TOOL-DEFINITION>" "MAKE-TOOL-DEFINITION"
                  "TOOL-ERROR" "INVALID-TOOL-CALL" "INVALID-TOOL-PARAMETER"
                  "INVALID-TOOL-DEFINITION"))
    (let ((ir-symbol (find-symbol name :lisp-harness.ir))
          (tools-symbol (find-symbol name :lisp-harness.tools)))
      (is (symbolp ir-symbol))
      (is (eq ir-symbol tools-symbol)))))

(test shared-config-schema-system-boundaries
  (let ((config-deps (%direct-system-dependencies "lisp-harness-config"))
        (runtime-deps (%direct-system-dependencies "lisp-harness-runtime"))
        (provider-deps (%direct-system-dependencies "lisp-harness-providers"))
        (builtins-deps (%direct-system-dependencies "lisp-harness-builtins"))
        (execution-deps (%direct-system-dependencies "lisp-harness-execution-adapters"))
        (integrations-deps (%direct-system-dependencies "lisp-harness-integrations"))
        (management-deps (%direct-system-dependencies "lisp-harness-management"))
        (services-deps (%direct-system-dependencies "lisp-harness-services"))
        (cli-deps (%direct-system-dependencies "lisp-harness-cli"))
        (attachment-deps (%direct-system-dependencies "lisp-harness-attachments")))
    (is (member "lisp-harness" config-deps :test #'string=))
    (dolist (forbidden '("lisp-harness-json" "lisp-harness-transport"
                         "lisp-harness-providers" "lisp-harness-runtime"
                         "lisp-harness-integrations" "lisp-harness-builtins"
                         "lisp-harness-execution-adapters" "lisp-harness-management"
                         "lisp-harness-cli"))
      (is (not (member forbidden config-deps :test #'string=))))
    (dolist (dependent (list runtime-deps provider-deps builtins-deps
                             execution-deps integrations-deps management-deps
                             services-deps attachment-deps))
      (is (member "lisp-harness-config" dependent :test #'string=)))
    (is (member "lisp-harness-services" cli-deps :test #'string=))
    (dolist (forbidden '("lisp-harness-runtime" "lisp-harness-management"
                         "lisp-harness-observability" "lisp-harness-providers"
                         "lisp-harness-attachments"))
      (is (not (member forbidden cli-deps :test #'string=))))))

(defun %m30-source-files ()
  (labels ((walk (directory)
             (append
              (uiop:directory-files directory "*.lisp")
              (mapcan (lambda (subdirectory)
                        (walk subdirectory))
                      (uiop:subdirectories directory)))))
    (walk (merge-pathnames "src/" (asdf:system-source-directory "lisp-harness")))))

(defun %m30-platform-literal-p (pathname)
  (let ((text (uiop:read-file-string pathname)))
    (some (lambda (needle)
            (search needle text))
          '("sb-thread" "sb-posix" "sb-ext:with-timeout"
            "get-internal-real-time" "get-universal-time" "(sleep "))))

(test m30-platform-and-event-registry-boundaries
  (let ((platform-deps (%direct-system-dependencies "lisp-harness-platform"))
        (event-deps (%direct-system-dependencies "lisp-harness-event-registry"))
        (main-deps (%direct-system-dependencies "lisp-harness"))
        (session-deps (%direct-system-dependencies "lisp-harness-session"))
        (agent-deps (%direct-system-dependencies "lisp-harness-agent"))
        (control-deps (%direct-system-dependencies "lisp-harness-control"))
        (observability-deps (%direct-system-dependencies "lisp-harness-observability"))
        (cli-deps (%direct-system-dependencies "lisp-harness-cli")))
    (is (null platform-deps))
    (is (member "lisp-harness" event-deps :test #'string=))
    (is (not (member "lisp-harness-platform" event-deps :test #'string=)))
    (is (member "lisp-harness-platform" main-deps :test #'string=))
    (dolist (dependent (list session-deps agent-deps control-deps
                             observability-deps cli-deps))
      (is (member "lisp-harness-event-registry" dependent :test #'string=))))
  (let ((offenders '()))
    (dolist (pathname (%m30-source-files))
      (unless (search "/src/platform/" (namestring pathname))
        (when (%m30-platform-literal-p pathname)
          (push pathname offenders))))
    (is (null offenders))))

(defun %m29-read-file (relative)
  (uiop:read-file-string
   (merge-pathnames relative (asdf:system-source-directory "lisp-harness"))))

(defun %m29-file-line-count (relative)
  (with-input-from-string (stream (%m29-read-file relative))
    (loop for line = (read-line stream nil nil)
          while line count line)))

(test m29-application-service-and-cli-decomposition-boundaries
  (let ((cli-deps (%direct-system-dependencies "lisp-harness-cli"))
        (service-deps (%direct-system-dependencies "lisp-harness-services"))
        (protocol-deps (%direct-system-dependencies "lisp-harness-protocols")))
    (is (member "lisp-harness-services" cli-deps :test #'string=))
    (is (member "lisp-harness-services" protocol-deps :test #'string=))
    (dolist (forbidden '("lisp-harness-runtime" "lisp-harness-management"
                         "lisp-harness-observability" "lisp-harness-providers"
                         "lisp-harness-attachments"))
      (is (not (member forbidden cli-deps :test #'string=))))
    (dolist (required '("lisp-harness-control" "lisp-harness-runtime"
                        "lisp-harness-management" "lisp-harness-observability"))
      (is (member required service-deps :test #'string=))))
  (let ((cli-files (list "src/cli/context.lisp"
                         "src/cli/cli.lisp"
                         "src/cli/interactive.lisp"
                         "src/cli/commands.lisp"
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
                                          (asdf:system-source-directory "lisp-harness")))))
    (is (not (probe-file (merge-pathnames "src/cli/attachments.lisp"
                                          (asdf:system-source-directory "lisp-harness"))))))
  (dolist (path '("src/services/profile.lisp"
                  "src/services/attachments.lisp"
                  "src/services/application.lisp"
                  "src/control/services/session.lisp"
                  "src/control/services/approval.lisp"
                  "src/control/services/agent.lisp"
                  "src/control/services/orchestration.lisp"
                  "src/control/services/protocol.lisp"))
    (is (probe-file (merge-pathnames path
                                     (asdf:system-source-directory "lisp-harness")))
        "missing decomposed module ~A" path))
  (is (< (%m29-file-line-count "src/control/host.lisp") 500))
  (dolist (path '("src/integrations/mcp-config.lisp"
                  "src/integrations/mcp-client.lisp"
                  "src/integrations/mcp-features.lisp"
                  "src/integrations/lsp-config.lisp"
                  "src/integrations/lsp-features.lisp"
                  "src/orchestration/workflow-definition.lisp"
                  "src/orchestration/workflow-run.lisp"
                  "src/orchestration/product-runtime.lisp"
                  "src/orchestration/product-tools.lisp"
                  "src/agent/loop-steps.lisp"
                  "src/agent/loop.lisp"))
    (is (<= (%m29-file-line-count path) 1000)
        "split module ~A remains oversized" path)))

(test m31-model-gateway-and-telemetry-boundaries
  (let ((telemetry-deps (%direct-system-dependencies "lisp-harness-telemetry"))
        (llm-deps (%direct-system-dependencies "lisp-harness-llm"))
        (network-or-provider-deps
          (mapcar (lambda (name) (%direct-system-dependencies name))
                  '("lisp-harness-tools" "lisp-harness-agent"
                    "lisp-harness-integrations" "lisp-harness-execution-adapters"
                    "lisp-harness-observability"))))
    (is (member "lisp-harness" telemetry-deps :test #'string=))
    (is (member "lisp-harness-platform" telemetry-deps :test #'string=))
    (dolist (forbidden '("lisp-harness-llm" "lisp-harness-tools"
                         "lisp-harness-agent" "lisp-harness-session"
                         "lisp-harness-providers" "lisp-harness-runtime"))
      (is (not (member forbidden telemetry-deps :test #'string=))))
    (is (member "lisp-harness-telemetry" llm-deps :test #'string=))
    (dolist (deps network-or-provider-deps)
      (is (member "lisp-harness-telemetry" deps :test #'string=)))
    (is (not (member "lisp-harness-llm" telemetry-deps :test #'string=))))
  (is (not (probe-file (merge-pathnames "src/providers/routing.lisp"
                                        (asdf:system-source-directory "lisp-harness")))))
  (let ((llm-symbol (find-symbol "MAKE-ROUTING-PROVIDER" :lisp-harness.llm))
        (provider-symbol (find-symbol "MAKE-ROUTING-PROVIDER" :lisp-harness.llm.providers))
        (gateway-symbol (find-symbol "GATEWAY-COMPLETE" :lisp-harness.llm))
        (context-symbol (find-symbol "INSTALL-MODEL-GATEWAY" :lisp-harness.llm)))
    (is (symbolp llm-symbol))
    (is (eq llm-symbol provider-symbol))
    (is (symbolp gateway-symbol))
    (is (symbolp context-symbol))))

(test m32-security-and-execution-core-boundaries
  (let ((security-deps (%direct-system-dependencies "lisp-harness-security"))
        (protocol-deps (%direct-system-dependencies "lisp-harness-execution-core"))
        (tools-deps (%direct-system-dependencies "lisp-harness-tools"))
        (execution-deps (%direct-system-dependencies "lisp-harness-execution-adapters"))
        (runtime-deps (%direct-system-dependencies "lisp-harness-runtime"))
        (main-deps (%direct-system-dependencies "lisp-harness")))
    (is (member "lisp-harness" security-deps :test #'string=))
    (is (member "lisp-harness-platform" security-deps :test #'string=))
    (dolist (forbidden '("lisp-harness-tools" "lisp-harness-execution-adapters"
                         "lisp-harness-execution-core" "lisp-harness-llm"
                         "lisp-harness-agent" "lisp-harness-runtime"
                         "lisp-harness-providers" "lisp-harness-builtins"))
      (is (not (member forbidden security-deps :test #'string=))))
    (is (member "lisp-harness" protocol-deps :test #'string=))
    (is (member "lisp-harness-platform" protocol-deps :test #'string=))
    (is (member "lisp-harness-security" protocol-deps :test #'string=))
    (dolist (forbidden '("lisp-harness-tools" "lisp-harness-execution-adapters"
                         "lisp-harness-llm" "lisp-harness-agent"
                         "lisp-harness-runtime" "lisp-harness-providers"
                         "lisp-harness-builtins"))
      (is (not (member forbidden protocol-deps :test #'string=))))
    (is (member "lisp-harness-security" tools-deps :test #'string=))
    (is (member "lisp-harness-execution-core" tools-deps :test #'string=))
    (is (member "lisp-harness-security" execution-deps :test #'string=))
    (is (member "lisp-harness-execution-core" execution-deps :test #'string=))
    (is (member "lisp-harness-security" runtime-deps :test #'string=))
    (is (member "lisp-harness-execution-core" runtime-deps :test #'string=))
    (is (member "lisp-harness-platform" main-deps :test #'string=)))
  (let ((execution-source (%m29-read-file "src/execution-adapters/execution.lisp"))
        (tools-boundaries (%m29-read-file "src/tools/boundaries.lisp"))
        (tools-pipeline (%m29-read-file "src/tools/pipeline.lisp"))
        (runtime-source (%m29-read-file "src/runtime/runtime.lisp")))
    (is (search "authorize-tool-operation" tools-boundaries))
    (is (search "make-local-process-execution-backend" tools-boundaries))
    (is (search "security-decision" tools-boundaries))
    (is (search "evaluate-policy" tools-pipeline))
    (is (search "security-policy-denied" tools-pipeline))
    (is (search "make-function-execution-backend" execution-source))
    (is (search "authorize-tool-operation" execution-source))
    (is (search "execute-with-service" execution-source))
    (is (search "install-security-manager" runtime-source))
    (is (search "install-execution-service" runtime-source)))
  (dolist (symbol-name '("EVALUATE-POLICY" "EXPLAIN-POLICY-DECISION"
                         "REGISTER-POLICY" "MAKE-SECURITY-MANAGER"
                         "ISSUE-CAPABILITY" "DELEGATE-CAPABILITY"
                         "REVOKE-CAPABILITY" "VALIDATE-CAPABILITY"))
    (is (symbolp (find-symbol symbol-name :lisp-harness.security))))
  (dolist (symbol-name '("EXECUTE-WITH-SERVICE" "MAKE-EXECUTION-BACKEND"
                         "EXECUTION-SERVICE-HEALTH" "EXECUTION-PROFILE-ALLOWS-OPERATION-P"
                         "MAKE-EXECUTION-USAGE-LEDGER" "EXECUTION-USAGE-LEDGER-RECORD"
                         "EXECUTION-SERVICE-USAGE-LEDGER"
                         "PREPARE-EXECUTION-ISOLATION"
                         "MAKE-CONTAINER-EXECUTION-BACKEND"
                         "MAKE-REMOTE-WORKER-EXECUTION-BACKEND"
                         "VALIDATE-CONTAINER-PROFILE"
                         "VALIDATE-REMOTE-EXECUTION-MESSAGE"))
    (is (symbolp (find-symbol symbol-name :lisp-harness.execution.core))))
  (dolist (path '("src/security/capability.lisp"
                  "src/execution-core/ledger.lisp"
                  "src/execution-core/isolation.lisp"
                  "src/execution-core/container.lisp"
                  "src/execution-core/remote.lisp"))
    (is (probe-file (merge-pathnames path
                                     (asdf:system-source-directory "lisp-harness")))))
  (is (symbolp (find-symbol "AUTHORIZE-TOOL-OPERATION" :lisp-harness.tools)))
  (is (symbolp (find-symbol "MAKE-LOCAL-PROCESS-EXECUTION-BACKEND" :lisp-harness.tools)))
  (dolist (symbol-name '("RUNTIME-SECURITY-MANAGER" "RUNTIME-EXECUTION-SERVICE"))
    (is (symbolp (find-symbol symbol-name :lisp-harness.runtime)))))

(test m33-persistence-recovery-and-lease-boundaries
  (let ((persistence-deps (%direct-system-dependencies "lisp-harness-persistence"))
        (services-deps (%direct-system-dependencies "lisp-harness-services"))
        (session-deps (%direct-system-dependencies "lisp-harness-session")))
    (dolist (required '("lisp-harness" "lisp-harness-platform"
                        "lisp-harness-agent" "lisp-harness-session"))
      (is (member required persistence-deps :test #'string=)))
    (dolist (forbidden '("lisp-harness-runtime" "lisp-harness-control"
                         "lisp-harness-services" "lisp-harness-orchestration"
                         "lisp-harness-providers" "lisp-harness-cli"
                         "lisp-harness-management" "lisp-harness-builtins"
                         "lisp-harness-security" "lisp-harness-execution-adapters"))
      (is (not (member forbidden persistence-deps :test #'string=))))
    (is (member "lisp-harness-persistence" services-deps :test #'string=))
    (is (not (member "lisp-harness-persistence" session-deps :test #'string=))))
  (dolist (path '("src/persistence/package.lisp"
                  "src/persistence/model.lisp"
                  "src/persistence/event-store.lisp"
                  "src/persistence/snapshot.lisp"
                  "src/persistence/delivery.lisp"
                  "src/persistence/idempotency.lisp"
                  "src/persistence/reconciliation.lisp"
                  "src/persistence/service.lisp"
                  "src/persistence/recovery.lisp"))
    (let ((source (%m29-read-file path)))
      (is (not (search "lisp-harness.control:" source))
          "persistence reaches control layer in ~A" path)
      (is (not (search "lisp-harness.runtime:" source))
          "persistence reaches runtime layer in ~A" path)
      (is (not (search "lisp-harness.orchestration:" source))
          "persistence reaches orchestration layer in ~A" path)))
  (let ((event-source (%m29-read-file "src/persistence/event-store.lisp"))
        (service-source (%m29-read-file "src/persistence/service.lisp"))
        (recovery-source (%m29-read-file "src/persistence/recovery.lisp"))
        (app-source (%m29-read-file "src/services/application.lisp")))
    (is (search ":persistence-event" event-source))
    (is (search "source \"persistence\"" event-source))
    (is (search "commit-state-transition" service-source))
    (is (search "scan-incomplete-runs" recovery-source))
    (is (search "scan-incomplete-tasks" recovery-source))
    (is (search "scan-incomplete-workflows" recovery-source))
    (is (search "scan-incomplete-approvals" recovery-source))
    (is (search "application-service-recovery" app-source)))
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
    (is (symbolp (find-symbol symbol-name :lisp-harness.persistence))))
  (is (symbolp (find-symbol "APPLICATION-SERVICE-RECOVERY"
                            :lisp-harness.services))))

(test m34-agent-lifecycle-plugin-lifecycle-and-capability-boundaries
  (let ((agent-lifecycle-deps (%direct-system-dependencies "lisp-harness-agent-lifecycle"))
        (runtime-deps (%direct-system-dependencies "lisp-harness-runtime"))
        (main-deps (%direct-system-dependencies "lisp-harness")))
    (dolist (required '("lisp-harness" "lisp-harness-platform" "lisp-harness-ir"
                        "lisp-harness-llm" "lisp-harness-agent"
                        "lisp-harness-session" "lisp-harness-persistence"))
      (is (member required agent-lifecycle-deps :test #'string=)))
    (dolist (forbidden '("lisp-harness-runtime" "lisp-harness-control"
                         "lisp-harness-services" "lisp-harness-orchestration"
                         "lisp-harness-providers" "lisp-harness-cli"
                         "lisp-harness-integrations" "lisp-harness-management"
                         "lisp-harness-builtins" "lisp-harness-execution-adapters"))
      (is (not (member forbidden agent-lifecycle-deps :test #'string=))))
    (is (member "lisp-harness-agent-lifecycle" runtime-deps :test #'string=))
    (is (member "lisp-harness-platform" main-deps :test #'string=)))
  (dolist (path '("src/agent-lifecycle/package.lisp"
                  "src/agent-lifecycle/conditions.lisp"
                  "src/agent-lifecycle/middleware.lisp"
                  "src/agent-lifecycle/scheduler.lisp"
                  "src/agent-lifecycle/definition.lisp"
                  "src/agent-lifecycle/registry.lisp"
                  "src/agent-lifecycle/manager.lisp"
                  "src/agent-lifecycle/run.lisp"
                  "src/runtime/capabilities.lisp"))
    (is (probe-file (merge-pathnames path
                                     (asdf:system-source-directory "lisp-harness")))))
  (let ((agent-source (%m29-read-file "src/agent-lifecycle/run.lisp"))
        (manager-source (%m29-read-file "src/agent-lifecycle/manager.lisp"))
        (runtime-source (%m29-read-file "src/runtime/runtime.lisp"))
        (capability-source (%m29-read-file "src/runtime/capabilities.lisp"))
        (loader-source (%m29-read-file "src/kernel/loader.lisp"))
        (dynamic-source (%m29-read-file "src/kernel/dynamic.lisp")))
    (is (search "run-agent-middleware-chain" agent-source))
    (is (search "run-with-agent-scheduler" agent-source))
    (is (search "resume-agent-run" agent-source))
    (is (search "recover-managed-agent-run" manager-source))
    (is (search "create-checkpoint" manager-source))
    (is (search "runtime-capability-resolve" runtime-source))
    (is (search "register-default-runtime-capabilities" capability-source))
    (is (search "make-runtime-capability-plugin" capability-source))
    (is (search "validate-plugin-descriptor-compatibility" loader-source))
    (is (search "plugin-bundle-report" loader-source))
    (is (search "kernel-install-plugin" dynamic-source))
    (is (search "kernel-dispose-plugin" dynamic-source))
    (is (search "kernel-upgrade-plugin" dynamic-source))
    (is (search "kernel-health-check" dynamic-source)))
  (dolist (symbol-name '("MAKE-AGENT-DEFINITION" "MAKE-AGENT-REGISTRY"
                         "MAKE-AGENT-MANAGER" "CREATE-AGENT-RUN"
                         "RUN-AGENT-RUN" "PAUSE-AGENT-RUN" "RESUME-AGENT-RUN"
                         "CHECKPOINT-AGENT-RUN" "RECOVER-MANAGED-AGENT-RUN"
                         "MAKE-AGENT-MIDDLEWARE" "RUN-AGENT-MIDDLEWARE-CHAIN"
                         "MAKE-SYNCHRONOUS-AGENT-SCHEDULER"))
    (is (symbolp (find-symbol symbol-name :lisp-harness.agent.lifecycle))))
  (dolist (symbol-name '("PLUGIN-RESOLVE" "PLUGIN-INSTALL-RESOURCES"
                         "PLUGIN-DISPOSE" "PLUGIN-HEALTH" "PLUGIN-MIGRATE"
                         "PLUGIN-UPGRADE-INSTANCE" "KERNEL-RESOLVE-PLUGIN"
                         "KERNEL-INSTALL-PLUGIN" "KERNEL-DISPOSE-PLUGIN"
                         "KERNEL-HEALTH-CHECK" "KERNEL-UPGRADE-PLUGIN"
                         "PLUGIN-DESCRIPTOR-COMPATIBILITY-REPORT"
                         "PLUGIN-BUNDLE-REPORT" "SERVICE-DEFINITION-CONTRACT-VERSION"))
    (is (symbolp (find-symbol symbol-name :lisp-harness.kernel))))
  (dolist (symbol-name '("MAKE-RUNTIME-CAPABILITY-REGISTRY" "RUNTIME-CAPABILITY-REGISTER"
                         "RUNTIME-CAPABILITY-RESOLVE" "MAKE-RUNTIME-CAPABILITY-PLUGIN"
                         "RUNTIME-AGENT-MANAGER" "RUNTIME-CAPABILITY-REGISTRY"))
    (is (symbolp (find-symbol symbol-name :lisp-harness.runtime)))))

(test m35-orchestration-runtime-and-workflow-boundaries
  (let ((orchestration-deps (%direct-system-dependencies "lisp-harness-orchestration")))
    (dolist (required '("lisp-harness" "lisp-harness-platform" "lisp-harness-security"
                        "lisp-harness-execution-core"
                        "lisp-harness-tools" "lisp-harness-llm" "lisp-harness-agent"
                        "lisp-harness-session"))
      (is (member required orchestration-deps :test #'string=)))
    (dolist (forbidden '("lisp-harness-runtime" "lisp-harness-control"
                         "lisp-harness-services" "lisp-harness-management"
                         "lisp-harness-providers" "lisp-harness-integrations"
                         "lisp-harness-cli" "lisp-harness-persistence"
                         "lisp-harness-execution-adapters"))
      (is (not (member forbidden orchestration-deps :test #'string=)))))
  (let ((modules
          '("src/orchestration/budget.lisp"
            "src/orchestration/agent-registry.lisp"
            "src/orchestration/message.lisp"
            "src/orchestration/scheduler.lisp"
            "src/orchestration/handoff.lisp"
            "src/orchestration/supervisor.lisp"
            "src/orchestration/workflow-version-definition.lisp"
            "src/orchestration/workflow-version-events.lisp"
            "src/orchestration/workflow-version-activity.lisp"
            "src/orchestration/workflow-version-run.lisp"
            "src/orchestration/result-aggregation.lisp"
            "src/orchestration/blackboard.lisp"
            "src/orchestration/selection.lisp"
            "src/orchestration/coordination-run.lisp"
            "src/orchestration/coordination-strategy.lisp"
            "src/orchestration/coordination-strategies.lisp"
            "src/orchestration/group.lisp"
            "src/orchestration/coordinator.lisp"
            "src/orchestration/projection.lisp"
            "src/orchestration/product-planning-tools.lisp"
            "src/orchestration/product-subagent-tools.lisp"
            "src/orchestration/product-workflow-tools.lisp"
            "src/orchestration/product-job-task-tools.lisp")))
    (dolist (path modules)
      (is (probe-file (merge-pathnames path
                                       (asdf:system-source-directory "lisp-harness")))
          "missing decomposed orchestration module ~A" path)
      (is (<= (%m29-file-line-count path) 1000)
          "orchestration module ~A remains oversized" path)))
  (let ((runtime-source (%m29-read-file "src/orchestration/product-runtime.lisp"))
        (tools-source (%m29-read-file "src/orchestration/product-tools.lisp"))
        (budget-source (%m29-read-file "src/orchestration/budget.lisp"))
        (descriptor-source (%m29-read-file "src/orchestration/agent-registry.lisp"))
        (message-source (%m29-read-file "src/orchestration/message.lisp"))
        (handoff-source (%m29-read-file "src/orchestration/handoff.lisp"))
        (scheduler-source (%m29-read-file "src/orchestration/scheduler.lisp"))
        (supervisor-source (%m29-read-file "src/orchestration/supervisor.lisp"))
        (wv-definition (%m29-read-file "src/orchestration/workflow-version-definition.lisp"))
        (wv-events (%m29-read-file "src/orchestration/workflow-version-events.lisp"))
        (wv-activity (%m29-read-file "src/orchestration/workflow-version-activity.lisp"))
        (wv-run (%m29-read-file "src/orchestration/workflow-version-run.lisp"))
        (coordinator-source (%m29-read-file "src/orchestration/coordinator.lisp"))
        (projection-source (%m29-read-file "src/orchestration/projection.lisp")))
    (is (not (search "defun project-jobs" runtime-source)))
    (is (not (search "defun project-subagents" runtime-source)))
    (is (not (search "defun project-orchestration-state" runtime-source)))
    (is (<= (%m29-file-line-count "src/orchestration/product-tools.lisp") 300))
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
    (is (search "coordinator-dispatch-task" coordinator-source))
    (is (search "coordinator-cancel-task" coordinator-source))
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
                         "MAKE-WORKFLOW-ACTIVITY" "MAKE-WORKFLOW-VERSION"
                         "MAKE-WORKFLOW-VERSION-REGISTRY" "WORKFLOW-VERSION-PIN"
                         "RUN-WORKFLOW-VERSION" "RESUME-WORKFLOW-VERSION"
                         "WORKFLOW-VERSION-DECIDE" "WORKFLOW-VERSION-SIGNAL"
                         "PROJECT-WORKFLOW-VERSION-RUNS"
                         "MAKE-ORCHESTRATION-COORDINATOR"
                         "COORDINATOR-DISPATCH-TASK" "COORDINATOR-CANCEL-TASK"))
    (is (symbolp (find-symbol symbol-name :lisp-harness.orchestration)))))

(test system-and-package-naming-conventions
  (let ((registered (mapcar #'string-downcase (asdf:registered-systems))))
    (dolist (name registered)
      (when (or (string= name "lisp-harness")
                (string= name "lisp-harness-tests")
                (uiop:string-prefix-p "lisp-harness" name))
        (is (not (search "/" name))
            "system ~A must not use slash notation" name)
        (is (or (string= name "lisp-harness")
                (string= name "lisp-harness-tests")
                (uiop:string-prefix-p "lisp-harness-" name))
            "system ~A must use lisp-harness-<component> naming" name)))
    (dolist (name '("lisp-harness-platform" "lisp-harness-config"
                    "lisp-harness-event-registry" "lisp-harness-json"
                    "lisp-harness-ir" "lisp-harness-transport"
                    "lisp-harness-security" "lisp-harness-execution-core"
                    "lisp-harness-tools" "lisp-harness-telemetry"
                    "lisp-harness-llm" "lisp-harness-execution-adapters"
                    "lisp-harness-attachments" "lisp-harness-providers"
                    "lisp-harness-agent" "lisp-harness-session"
                    "lisp-harness-persistence" "lisp-harness-agent-lifecycle"
                    "lisp-harness-context" "lisp-harness-orchestration"
                    "lisp-harness-control" "lisp-harness-protocols"
                    "lisp-harness-services" "lisp-harness-integrations"
                    "lisp-harness-builtins" "lisp-harness-runtime"
                    "lisp-harness-management" "lisp-harness-cli"
                    "lisp-harness-observability" "lisp-harness-plugin-example"
                    "lisp-harness-tests"))
      (is (not (null (asdf:find-system name nil)))
          "expected canonical ASDF system ~A" name))
    (dolist (legacy '("lisp-harness/platform" "lisp-harness/config"
                      "lisp-harness/event-registry" "lisp-harness/execution-core"
                      "lisp-harness/execution-adapters" "lisp-harness/agent-lifecycle"
                      "lisp-harness/providers" "lisp-harness/cli"))
      (is (null (asdf:find-system legacy nil))
          "legacy slash system name ~A must not be registered" legacy)))
  (dolist (legacy '("LISP-HARNESS.EVENT-REGISTRY"
                    "LISP-HARNESS.EXECUTION-CORE"
                    "LISP-HARNESS.EXECUTION-ADAPTERS"
                    "LISP-HARNESS.AGENT-LIFECYCLE"
                    "LISP-HARNESS.PROVIDERS"))
    (is (null (find-package legacy))
        "legacy package name ~A must not exist" legacy))
  (dolist (name '("LISP-HARNESS.EVENT.REGISTRY"
                  "LISP-HARNESS.EXECUTION.CORE"
                  "LISP-HARNESS.EXECUTION.ADAPTERS"
                  "LISP-HARNESS.AGENT.LIFECYCLE"
                  "LISP-HARNESS.LLM.PROVIDERS"
                  "LISP-HARNESS.PLUGIN.EXAMPLE"))
    (is (not (null (find-package name)))
        "expected canonical package ~A" name))
  (dolist (package (list-all-packages))
    (let ((name (package-name package)))
      (when (uiop:string-prefix-p "LISP-HARNESS." name)
        (is (not (search "-" (subseq name (length "LISP-HARNESS."))))
            "package ~A must use dot-separated hierarchy without hyphen segments"
            name)))))
