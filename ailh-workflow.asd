(asdf:defsystem "ailh-workflow"
  :description "AILisp Harness durable sequential and versioned DAG workflows."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-agent-runtime" "ailh-foundation" "ailh-kernel" "ailh-llm" "ailh-orchestration" "ailh-persistence" "ailh-platform" "ailh-security" "ailh-session" "ailh-skills" "ailh-task")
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
   (:file "plugin")
  )
)
