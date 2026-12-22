(asdf:defsystem "lisp-harness-control"
  :description "SLY/SLIME-friendly control plane and read-only inspection for kernels, plugins, sessions, and agent traces."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness-event-registry"
               "lisp-harness-tools" "lisp-harness-llm"
               "lisp-harness-agent" "lisp-harness-session"
               "lisp-harness-orchestration")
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
