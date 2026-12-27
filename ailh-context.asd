(asdf:defsystem "ailh-context"
  :description "AILisp Harness prompt, instruction, token-budget, artifact, overflow, and compaction contracts."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-agent-protocol" "ailh-content" "ailh-foundation" "ailh-kernel" "ailh-llm" "ailh-platform")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/agent/context"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "util")
   (:file "prompt")
   (:file "instructions")
   (:file "token-meter")
   (:file "artifacts")
   (:file "overflow")
   (:file "compaction")
   (:file "snapshot")
   (:file "plugin")
  )
)
