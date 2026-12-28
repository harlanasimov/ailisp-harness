(asdf:defsystem "ailh-persistence-postgres"
  :description "PostgreSQL persistence provider plugin implementing RFC-0015 protocols with native libpq."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-kernel" "ailh-persistence" "ailh-persistence-sql")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/persistence-postgres"
  :serial t
  :components (
   (:file "package")
   (:file "driver")
   (:file "plugin")))
