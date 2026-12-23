(asdf:defsystem "ailh-skills"
  :description "AILisp Harness skill definitions, catalogs, selection, and lazy loading."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-kernel" "ailh-foundation" "ailh-llm" "ailh-tools" "ailh-agent" "ailh-session")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/skills"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "support")
   (:file "skill")
   (:file "skill-catalog")
  )
)
