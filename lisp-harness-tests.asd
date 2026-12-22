(asdf:defsystem "lisp-harness-tests"
  :description "FiveAM test suite for lisp-harness."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness/platform" "lisp-harness/event-registry" "lisp-harness/config" "lisp-harness/json" "lisp-harness/transport"
               "lisp-harness/ir" "lisp-harness/tools" "lisp-harness/llm"
               "lisp-harness/agent" "lisp-harness/session"
               "lisp-harness/context"
               "lisp-harness/orchestration" "lisp-harness/control"
               "lisp-harness/cli"
               "lisp-harness/plugin-example" "lisp-harness/providers"
               "lisp-harness/integrations" "lisp-harness/observability"
               "lisp-harness/runtime" "lisp-harness/builtins"
               "lisp-harness/management" "lisp-harness/protocols" "lisp-harness/services" "lisp-harness/attachments" "lisp-harness/execution" "fiveam")
  :pathname "tests"
  :serial t
  :components ((:file "package")
               (:file "suite")
               (:file "test-plugin")
               (:file "config-tests")
               (:file "events-tests")
               (:file "diagnostics-tests")
               (:file "context-tests")
               (:file "kernel-tests")
               (:file "dynamic-tests")
               (:file "introspection-tests")
               (:file "loader-tests")
               (:file "llm-test-helpers")
               (:file "llm-model-tests")
               (:file "llm-provider-tests")
               (:file "llm-retry-tests")
               (:file "tools-tests")
               (:file "agent-tests")
               (:file "agent-event-tests")
               (:file "tools-security-tests")
               (:file "tools-pipeline-tests")
               (:file "session-tests")
               (:file "session-m9-tests")
               (:file "llm-stream-tests")
               (:file "context-governance-tests")
               (:file "orchestration-tests")
               (:file "orchestration-m15-tests")
               (:file "providers-tests")
               (:file "control-tests")
               (:file "control-m16-tests")
               (:file "cli-tests")
               (:file "example-plugin-tests")
               (:file "integrations-m17-tests")
               (:file "m18-hardening-tests")
               (:file "runtime-m19-tests")
               (:file "builtins-m20-tests")
               (:file "m21-cli-tests")
               (:file "m22-tests")
               (:file "m23-tests")
               (:file "m24-tests")
               (:file "m25-tests")
               (:file "m25-multimodal-tests")
               (:file "m25-advanced-tests")
               (:file "m25-advanced-protocol-tests")
               (:file "m25-ecosystem-tests")
               (:file "product-acceptance-tests")
               (:file "live-acceptance-tests")
               (:file "market-mcp-health-tests")
               (:file "docs-consistency-tests")
               (:file "architecture-tests")
               (:file "json-tests")
               (:file "transport-tests")
               (:file "config-schema-tests")
               (:file "platform-tests")
               (:file "event-registry-tests")
               (:file "m29-tests")
               (:file "kernel-v2-tests"))
  :perform (test-op (operation component)
             (declare (ignore operation component))
             (uiop:symbol-call :lisp-harness.tests :run-tests)))
