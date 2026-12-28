(asdf:defsystem "ailh-task"
  :description "AILisp Harness RFC-0010 Task domain model, lifecycle, dependency DAG, and replaceable storage contracts."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-kernel" "ailh-persistence" "ailh-platform")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/task"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "model")
   (:file "store")
   (:file "service")
   (:file "plugin")
   (:file "persistence-codecs")
  )
)
