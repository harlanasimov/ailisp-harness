(asdf:defsystem "ailh-skills"
  :description "AILisp Harness skill definitions, catalogs, selection, and lazy loading."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-agent-runtime" "ailh-foundation" "ailh-kernel" "ailh-llm" "ailh-session" "ailh-tools")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/skills"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "support")
   (:file "skill")
   (:file "skill-catalog")
   (:file "plugin")
  )
)
