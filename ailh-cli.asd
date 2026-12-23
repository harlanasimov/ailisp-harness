(asdf:defsystem "ailh-cli"
  :description "AILisp Harness headless CLI and interactive interfaces."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-services" "ailh-protocols")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/cli"
  :serial t
  :components (
   (:file "package")
   (:file "context")
   (:file "parser")
   (:file "json")
   (:file "interactive")
   (:file "render")
   (:file "reports")
   (:file "human-commands")
   (:file "session-handlers")
   (:file "agent-handlers")
   (:file "management-handlers")
   (:file "transport-handlers")
   (:file "cli")
  )
)
