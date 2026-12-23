(asdf:defsystem "ailh-product-adapter"
  :description "AILisp Harness application-layer product adapter for orchestration, workflow, and skill runtime integration."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-kernel" "ailh-tools" "ailh-agent" "ailh-session" "ailh-orchestration" "ailh-skills" "ailh-workflow")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/control/product-adapter"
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
  )
)
