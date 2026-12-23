(asdf:defsystem "ailh-workflow"
  :description "AILisp Harness durable sequential and versioned DAG workflows."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-kernel" "ailh-foundation" "ailh-llm" "ailh-security" "ailh-agent" "ailh-session" "ailh-persistence" "ailh-skills" "ailh-orchestration")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/workflow"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "support")
   (:file "workflow-definition")
   (:file "workflow-run")
   (:file "workflow-version-definition")
   (:file "persistence-codecs")
   (:file "workflow-version-events")
   (:file "workflow-version-activity")
   (:file "workflow-version-run")
  )
)
