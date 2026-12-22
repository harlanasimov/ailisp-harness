(asdf:defsystem "ailh.control"
  :description "AILisp Harness application control and service plane."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh.agent" "ailh.session" "ailh.orchestration" "ailh.execution" "ailh.integrations")
  :pathname "src"
  :serial t
  :components (
   (:module "builtins"
    :pathname "builtins"
    :serial t
    :components ((:file "package")
               (:file "conditions")
               (:file "util")
               (:file "web-config")
               (:file "filesystem")
               (:file "image")
               (:file "process")
               (:file "advanced")
               (:file "web")
               (:file "interaction")
               (:file "catalog")))
   (:module "runtime"
    :pathname "runtime"
    :serial t
    :components ((:file "package")
               (:file "conditions")
               (:file "config")
               (:file "capabilities")
               (:file "runtime")))
   (:module "management"
    :pathname "management"
    :serial t
    :components ((:file "package")
               (:file "conditions")
               (:file "profile")
               (:file "plugins")
               (:file "health")))
   (:module "control"
    :pathname "control"
    :serial t
    :components ((:file "package")
               (:file "conditions")
               (:file "protocol")
               (:file "errors")
               (:file "plane")
               (:file "inspect")
               (:file "human-command")
               (:file "host")
               (:module "services"
                :serial t
                :components ((:file "session")
                             (:file "approval")
                             (:file "agent")
                             (:file "orchestration")
                             (:file "management")
                             (:file "diagnostics")
                             (:file "protocol")))
               (:file "event-handlers")
               (:file "transport")
               (:file "client")))
   (:module "observability"
    :pathname "observability"
    :serial t
    :components ((:file "package")
               (:file "conditions")
               (:file "otlp")
               (:file "telemetry")
               (:file "telemetry-bridge")))
   (:module "services"
    :pathname "services"
    :serial t
    :components ((:file "package")
               (:file "profile")
               (:file "attachments")
               (:file "application")))
   (:module "protocols"
    :pathname "protocols"
    :serial t
    :components ((:file "package")
               (:file "conditions")
               (:file "wire")
               (:file "json-rpc")
               (:file "adapter")
               (:file "sdk")
               (:file "acp"))))
)
