(asdf:defsystem "ailh.cli"
  :description "AILisp Harness CLI and interactive interfaces."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh.control")
  :pathname "src"
  :serial t
  :components (
   (:module "cli"
    :pathname "cli"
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
               (:file "cli"))))
)
