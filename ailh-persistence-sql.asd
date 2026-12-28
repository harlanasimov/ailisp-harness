(asdf:defsystem "ailh-persistence-sql"
  :description "Shared SQL persistence provider substrate implementing RFC-0015 protocols without database driver dependencies."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-kernel" "ailh-platform" "ailh-persistence")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/persistence-sql"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "backend")
   (:file "store")
   (:file "state")
   (:file "events")
   (:file "snapshots")
   (:file "delivery")
   (:file "reconciliation")
   (:file "service")))
