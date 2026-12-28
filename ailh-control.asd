(asdf:defsystem "ailh-control"
  :description "AILisp Harness control host/plane/client/transport/inspect/human-command system."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-agent-runtime" "ailh-agent-protocol" "ailh-foundation" "ailh-kernel" "ailh-llm" "ailh-platform" "ailh-orchestration-runtime-protocol" "ailh-session" "ailh-tools")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/control"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "protocol")
   (:file "errors")
   (:file "plane")
   (:file "inspect")
   (:file "human-command")
   (:file "host")
   (:file "host-session")
   (:file "host-approval")
   (:file "host-agent")
   (:file "host-human-command")
   (:file "host-orchestration")
   (:file "host-management")
   (:file "host-diagnostics")
   (:file "host-protocol")
   (:file "event-handlers")
   (:file "transport")
   (:file "client")
  )
)
