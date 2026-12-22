(asdf:defsystem "lisp-harness-cli"
  :description "Headless CLI: explicit context/session state, thin command handlers, streaming renderers, and control transports over the application service layer."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness-event-registry" "lisp-harness-control"
               "lisp-harness-services" "lisp-harness-protocols" "lisp-harness-json")
  :pathname "src/cli"
  :serial t
  :components ((:file "package")
               (:file "context")
               (:file "parser")
               (:file "json")
               (:file "interactive")
               (:file "commands")
               (:file "render")
               (:file "session-handlers")
               (:file "agent-handlers")
               (:file "management-handlers")
               (:file "transport-handlers")
               (:file "cli")))
