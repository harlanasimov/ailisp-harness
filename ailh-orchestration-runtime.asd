(asdf:defsystem "ailh-orchestration-runtime"
  :description "AILisp Harness core orchestration runtime plugin and product tools."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-agent-runtime" "ailh-foundation" "ailh-kernel" "ailh-orchestration" "ailh-orchestration-runtime-protocol" "ailh-platform" "ailh-session" "ailh-skills" "ailh-tools" "ailh-workflow")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/orchestration-runtime"
  :serial t
  :components (
   (:file "package")
   (:file "support")
   (:file "runtime")
   (:file "planning-tools")
   (:file "job-task-tools")
   (:file "subagent-tools")
   (:file "workflow-tools")
   (:file "tools")
   (:file "projection")
   (:file "plugin")
  )
)
