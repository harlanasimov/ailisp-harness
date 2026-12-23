(asdf:defsystem "ailh-runtime"
  :description "AILisp Harness runtime composition root: profile/config normalization, assembly, capability registration, and runtime reports."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-kernel" "ailh-foundation" "ailh-llm" "ailh-content" "ailh-security" "ailh-execution" "ailh-tools" "ailh-execution-adapters" "ailh-builtins" "ailh-agent" "ailh-session" "ailh-agent-lifecycle" "ailh-orchestration" "ailh-skills" "ailh-workflow" "ailh-integrations" "ailh-product-adapter")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/runtime"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "config-normalize")
   (:file "config")
   (:file "capabilities")
   (:file "runtime")
   (:file "runtime-report")
  )
)
