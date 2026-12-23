(asdf:defsystem "ailh-control"
  :description "AILisp Harness control host/plane/client/transport/inspect/human-command system."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-kernel" "ailh-foundation" "ailh-llm" "ailh-content" "ailh-security" "ailh-execution" "ailh-tools" "ailh-execution-adapters" "ailh-builtins" "ailh-agent" "ailh-persistence" "ailh-session" "ailh-agent-lifecycle" "ailh-orchestration" "ailh-skills" "ailh-workflow" "ailh-integrations" "ailh-observability" "ailh-product-adapter" "ailh-runtime" "ailh-management")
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
   (:module "host-services"
    :pathname "host-services"
    :serial t
    :components ((:file "session") (:file "approval") (:file "agent") (:file "human-command") (:file "orchestration") (:file "management") (:file "diagnostics") (:file "protocol")))
   (:file "event-handlers")
   (:file "transport")
   (:file "client")
  )
)
