(asdf:defsystem "ailh-runtime"
  :description "AILisp Harness runtime composition root: profile/config normalization, assembly, capability registration, and runtime reports."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-agent" "ailh-agent-lifecycle" "ailh-builtins" "ailh-content" "ailh-context" "ailh-context-bridge" "ailh-execution-core" "ailh-execution-adapters" "ailh-foundation" "ailh-integrations" "ailh-kernel" "ailh-llm" "ailh-orchestration" "ailh-platform" "ailh-product-adapter" "ailh-security" "ailh-session" "ailh-skills" "ailh-tools" "ailh-workflow")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/runtime"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "config-normalize")
   (:file "time-context")
   (:file "config")
   (:file "capabilities")
   (:file "runtime")
   (:file "agent-preset")
   (:file "agent-scope")
   (:file "runtime-report")
  )
)
