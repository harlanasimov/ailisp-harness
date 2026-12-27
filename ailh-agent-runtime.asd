(asdf:defsystem "ailh-agent-runtime"
  :description "AILisp Harness RFC-0007/0009 Agent Runtime: Run Manager, handoff orchestration, and Agent Definition registry API."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-agent" "ailh-agent-protocol" "ailh-agent-lifecycle" "ailh-kernel" "ailh-persistence" "ailh-platform")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/agent/runtime"
  :serial t
  :components (
   (:file "package")
   (:file "registry-api")
   (:file "run-manager")
   (:file "handoff")
   (:file "plugin")
  )
)
