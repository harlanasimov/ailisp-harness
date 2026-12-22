(asdf:defsystem "ailh-cli"
  :description "AILisp Harness headless CLI and interactive interfaces."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh-kernel" "ailh-foundation" "ailh-control")
  :pathname "src/cli"
  :serial t
  :components (
   (:file "package")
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
   (:file "cli")
  )
)
