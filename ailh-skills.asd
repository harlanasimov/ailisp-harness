(asdf:defsystem "ailh-skills"
  :description "AILisp Harness skill definitions, catalogs, selection, and lazy loading."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-agent-runtime" "ailh-content" "ailh-foundation" "ailh-kernel" "ailh-llm" "ailh-persistence" "ailh-platform" "ailh-security" "ailh-session" "ailh-tools")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/skills"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "digest")
   (:file "version")
   (:file "support")
   (:file "skill")
   (:file "skill-loader")
   (:file "skill-catalog")
   (:file "skill-discovery")
   (:file "capability")
   (:file "skill-package")
   (:file "marketplace")
   (:file "package-manager")
   (:file "skill-dsl")
   (:file "events")
   (:file "persistence-codecs")
   (:file "plugin")
  )
)
