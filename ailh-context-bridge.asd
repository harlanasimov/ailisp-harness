(asdf:defsystem "ailh-context-bridge"
  :description "AILisp Harness agent-side context governance and event-log bridge."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-agent-runtime" "ailh-agent-protocol" "ailh-content" "ailh-context" "ailh-kernel" "ailh-llm")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/agent/context-bridge"
  :serial t
  :components (
   (:file "package")
   (:file "events")
   (:file "governor")
   (:file "plugin")
  )
)
