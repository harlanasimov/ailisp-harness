(asdf:defsystem "ailh-workspace"
  :description "AILisp Harness RFC-0010 Workspace domain model, ownership, lifecycle, and resource reference contracts."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-kernel" "ailh-persistence" "ailh-platform")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/workspace"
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
