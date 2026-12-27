(asdf:defsystem "ailh-agent-lifecycle"
  :description "AILisp Harness agent definition and run lifecycle."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-agent" "ailh-foundation" "ailh-kernel" "ailh-llm" "ailh-persistence" "ailh-platform")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/agent/lifecycle"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "middleware")
   (:file "scheduler")
   (:file "definition")
   (:file "dsl")
   (:file "persistence-codecs")
   (:file "registry")
   (:file "manager")
   (:file "run")
   (:file "plugin")
  )
)
