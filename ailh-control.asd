(asdf:defsystem "ailh-control"
  :description "AILisp Harness application control and service plane."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-kernel" "ailh-foundation" "ailh-llm" "ailh-content" "ailh-security" "ailh-execution" "ailh-tools" "ailh-execution-adapters" "ailh-agent" "ailh-persistence" "ailh-session" "ailh-agent-lifecycle" "ailh-orchestration" "ailh-integrations")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/control"
  :serial t
  :components (
   (:module "builtins"
    :pathname "builtins"
    :serial t
    :components ((:file "package") (:file "conditions") (:file "util") (:file "web-config") (:file "filesystem") (:file "image") (:file "process") (:file "advanced") (:file "web") (:file "interaction") (:file "catalog")))
   (:module "runtime"
    :pathname "runtime"
    :serial t
    :components ((:file "package") (:file "conditions") (:file "config-normalize") (:file "config") (:file "capabilities") (:file "runtime") (:file "runtime-report")))
   (:module "management"
    :pathname "management"
    :serial t
    :components ((:file "package") (:file "conditions") (:file "profile") (:file "plugins") (:file "health")))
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
    :components ((:file "session") (:file "approval") (:file "agent") (:file "orchestration") (:file "management") (:file "diagnostics") (:file "protocol")))
   (:file "event-handlers")
   (:file "transport")
   (:file "client")
   (:module "observability"
    :pathname "observability"
    :serial t
    :components ((:file "package") (:file "conditions") (:file "otlp") (:file "telemetry") (:file "telemetry-bridge")))
   (:module "services"
    :pathname "services"
    :serial t
    :components ((:file "package") (:file "profile") (:file "attachments") (:file "application")))
   (:module "protocols"
    :pathname "protocols"
    :serial t
    :components ((:file "package") (:file "conditions") (:file "wire") (:file "json-rpc") (:file "adapter") (:file "sdk") (:file "acp")))
  )
)
