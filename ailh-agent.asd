(asdf:defsystem "ailh-agent"
  :description "AILisp Harness agent runtime."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-agent-protocol" "ailh-foundation" "ailh-kernel" "ailh-llm" "ailh-platform" "ailh-tools")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/agent"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "event")
   (:file "event-governance")
   (:file "log")
   (:file "conversation")
   (:file "trace")
   (:file "controls")
   (:file "hooks")
   (:file "agent")
   (:file "managed-execution")
   (:file "state")
   (:file "loop-steps")
   (:file "loop")
   (:file "runtime-protocol")
   (:file "plugin")
  )
)
