(asdf:defsystem "ailh-tests"
  :description "FiveAM test suite for ailh."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-product" "ailh-plugin-hello" "fiveam")
  :pathname "t"
  :serial t
  :components (
   (:file "package")
   (:file "suite")
   (:module "support"
    :pathname "support"
    :serial t
    :components ((:file "test-plugin")
                 (:file "llm-test-helpers")
                 (:file "mock-server-helpers")
                 (:file "session-test-helpers")
                 (:file "agent-test-helpers")
                 (:file "tools-test-helpers")
                 (:file "runtime-test-helpers")
                 (:file "hardening-test-helpers")
                 (:file "cli-test-helpers")
                 (:file "control-test-helpers")
                 (:file "conformance-sample-module")
                 (:file "composition-test-helpers")))
   (:module "boot"
    :pathname "boot"
    :serial t
    :components ((:file "bootstrap-tests")
                 (:file "composition-tests")))
   (:module "kernel"
    :pathname "kernel"
    :serial t
    :components ((:file "config-tests")
                 (:file "events-tests")
                 (:file "diagnostics-tests")
                 (:file "kernel-tests")
                 (:file "dynamic-tests")
                 (:file "introspection-tests")
                 (:file "loader-tests")
                 (:file "service-injection-tests")
                 (:file "platform-tests")
                 (:file "kernel-v2-tests")
                 (:file "r1-execution-model-tests")
                 (:file "scoped-context-tests")
                 (:file "contribution-scope-tests")
                 (:file "lifecycle-fault-injection-tests")
                 (:file "plugin-manager-tests")
                 (:file "service-event-r3-tests")
                 (:file "performance-caching-tests")))
   (:module "foundation"
    :pathname "foundation"
    :serial t
    :components ((:file "json-tests")
                 (:file "transport-tests")
                 (:file "config-schema-tests")
                 (:file "event-catalog-tests")
                 (:file "definition-registry-tests")))
   (:module "llm"
    :pathname "llm"
    :serial t
    :components ((:file "llm-model-tests")
                 (:file "llm-provider-tests")
                 (:file "llm-retry-tests")
                 (:file "llm-stream-tests")
                 (:file "providers-tests")
                 (:file "provider-contract-tests")
                 (:file "m31-tests")
                 (:file "m25-ecosystem-tests")
                 (:file "rfc0006-contract-tests")
                 (:file "gateway-policy-resilience-tests")
                 (:file "model-effect-tests")
                 (:file "model-event-tests")))
   (:module "content"
    :pathname "content"
    :serial t
    :components ((:file "content-tests")
                 (:file "artifact-domain-tests")))
   (:module "security"
    :pathname "security"
    :serial t
    :components ((:file "security-tests")
                 (:file "decision-pipeline-tests")
                 (:file "audit-log-tests")))
   (:module "execution"
    :pathname "execution"
    :serial t
    :components ((:file "m32-tests")
                 (:file "m32-isolation-tests")
                 (:file "m25-advanced-tests")
                 (:file "execution-adapter-tests")
                 (:file "security-execution-conformance-tests")
                 (:file "m45a-tests")))
   (:module "tools"
    :pathname "tools"
    :serial t
    :components ((:file "tools-tests")
                 (:file "tools-security-tests")
                 (:file "tools-pipeline-tests")
                 (:file "rfc0022-tests")))
   (:module "builtins"
    :pathname "builtins"
    :serial t
    :components ((:file "builtins-m20-tests")))
   (:module "agent"
    :pathname "agent"
    :serial t
    :components ((:file "context-tests")
                 (:file "context-governance-tests")
                 (:file "agent-tests")
                 (:file "agent-event-tests")
                 (:file "agent-protocol-tests")
                 (:file "model-effect-boundary-tests")
                 (:file "model-event-persistence-tests")
                 (:file "runtime-contracts-tests")
                 (:module "lifecycle"
                  :pathname "lifecycle"
                  :serial t
                  :components ((:file "m34-tests")))))
   (:module "session"
    :pathname "session"
    :serial t
    :components ((:file "session-tests")
                 (:file "session-m9-tests")
                 (:file "persistence-adapter-contract-tests")
                 (:file "m25-multimodal-tests")
                 (:file "m33-tests")
                 (:file "domain-tests")
                 (:file "persistence-conformance-tests")
                 (:file "persistence-relational-provider-tests")
                 (:file "persistence-domain-wiring-tests")))
   (:module "workspace"
    :pathname "workspace"
    :serial t
    :components ((:file "domain-tests")))
   (:module "identity"
    :pathname "identity"
    :serial t
    :components ((:file "identity-tests")
                 (:file "identity-security-persistence-tests")
                 (:file "identity-b3-security-tests")
                 (:file "identity-acceptance-tests")))
   (:module "task"
    :pathname "task"
    :serial t
    :components ((:file "domain-tests")))
   (:module "memory"
    :pathname "memory"
    :serial t
    :components ((:file "rfc0013-tests")
                 (:file "memory-core-plugin-tests")))
   (:module "dsl"
    :pathname "dsl"
    :serial t
    :components ((:file "rfc0014-tests")))
   (:module "workflow"
    :pathname "workflow"
    :serial t
    :components ((:file "rfc0021-tests")))
   (:module "orchestration"
    :pathname "orchestration"
    :serial t
    :components ((:file "orchestration-tests")
                 (:file "orchestration-m15-tests")
                 (:file "rfc0022-tests")
                 (:file "m23-tests")
                 (:file "m35-tests")
                 (:file "rfc0011-tests")))
   (:module "integrations"
    :pathname "integrations"
    :serial t
    :components ((:file "integrations-m17-tests")
                 (:file "m25-advanced-protocol-tests")))
   (:module "observability"
    :pathname "observability"
    :serial t
    :components ((:file "observability-tests")
                 (:file "model-cost-tests")))
   (:module "runtime"
    :pathname "runtime"
    :serial t
    :components ((:file "runtime-m19-tests")
                 (:file "runtime-composition-tests")))
   (:module "management"
    :pathname "management"
    :serial t
    :components ((:file "m24-tests")
                 (:file "management-extraction-tests")))
   (:module "services"
    :pathname "services"
    :serial t
    :components ((:file "m29-tests")
                 (:file "services-extraction-tests")))
   (:module "protocols"
    :pathname "protocols"
    :serial t
    :components ((:file "m25-tests")
                 (:file "protocols-extraction-tests")))
   (:module "control"
    :pathname "control"
    :serial t
    :components ((:file "control-tests")
                 (:file "control-m16-tests")
                 (:file "m18-hardening-tests")))
   (:module "cli"
    :pathname "cli"
    :serial t
    :components ((:file "cli-tests")
                 (:file "m21-cli-tests")
                 (:file "m22-tests")))
   (:module "plugins"
    :pathname "plugins"
    :serial t
    :components ((:file "hello-plugin-tests")
                 (:file "pilot-core-plugin-tests")
                 (:file "contribution-e2e-tests")
                 (:file "replacement-rollback-tests")
                 (:file "storage-core-plugin-tests")
                 (:file "security-execution-plugin-tests")
                 (:file "context-core-plugin-tests")
                 (:file "tools-integration-plugin-tests")
                 (:file "agent-core-plugin-tests")
                 (:file "orchestration-core-plugin-tests")
                 (:file "example-core-plugin-tests")
                 (:file "agent-scope-isolation-tests")
                 (:file "runtime-host-composition-tests")
                 (:file "security-review-tests")))
   (:module "acceptance"
    :pathname "acceptance"
    :serial t
    :components ((:file "product-acceptance-tests")
                 (:file "live-acceptance-tests")
                 (:file "market-mcp-health-tests")
                 (:file "equity-research-tests")))
   (:module "property"
    :pathname "property"
    :serial t
    :components ((:file "property-tests")))
   (:module "portability"
    :pathname "portability"
    :serial t
    :components ((:file "portability-tests")))
   (:module "stress"
    :pathname "stress"
    :serial t
    :components ((:file "stress-tests")))
   (:module "architecture"
    :pathname "architecture"
    :serial t
    :components ((:file "architecture-tests")
                 (:file "system-boundary-tests")
                 (:file "package-graph-tests")
                 (:file "all-plugin-boundary-tests")
                 (:file "service-contract-tests")
                 (:file "all-plugin-compliance-tests")
                 (:file "architecture-metrics-tests")
                 (:file "compliance-tests")
                 (:file "orchestration-export-budget-tests")
                 (:file "docs-consistency-tests")
                 (:file "contract-matrix-tests")
                 (:file "r0-baseline-tests")))
   (:module "conformance"
    :pathname "conformance"
    :serial t
    :components ((:file "protocol-conformance-tests")
                 (:file "orchestration-conformance-tests")
                 (:file "application-control-observability-contract-tests"))))
  :perform (test-op (operation component)
             (declare (ignore operation component))
             (uiop:symbol-call :ailh-tests :run-tests)))
