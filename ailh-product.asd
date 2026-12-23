(asdf:defsystem "ailh-product"
  :description "AILisp Harness complete product umbrella."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-kernel" "ailh-foundation" "ailh-llm" "ailh-content" "ailh-security" "ailh-execution" "ailh-tools" "ailh-execution-adapters" "ailh-builtins" "ailh-agent" "ailh-persistence" "ailh-session" "ailh-agent-lifecycle" "ailh-orchestration" "ailh-skills" "ailh-workflow" "ailh-integrations" "ailh-observability" "ailh-product-adapter" "ailh-runtime" "ailh-management" "ailh-control" "ailh-services" "ailh-protocols" "ailh-cli")
  :in-order-to ((test-op (test-op "ailh-tests")))
)
