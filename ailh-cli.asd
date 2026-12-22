(asdf:defsystem "ailh-cli"
  :description "Headless CLI: explicit context/session state, thin command handlers, streaming renderers, and control transports over the application service layer."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh" "ailh-event-registry" "ailh-control"
               "ailh-services" "ailh-protocols" "ailh-json")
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
