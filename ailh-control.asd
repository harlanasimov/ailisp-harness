(asdf:defsystem "ailh-control"
  :description "SLY/SLIME-friendly control plane and read-only inspection for kernels, plugins, sessions, and agent traces."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh" "ailh-event-registry"
               "ailh-tools" "ailh-llm"
               "ailh-agent" "ailh-session"
               "ailh-orchestration")
  :pathname "src/control"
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
