(asdf:defsystem "ailh-persistence-sqlite"
  :description "SQLite persistence provider plugin implementing RFC-0015 protocols with native libsqlite3."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-kernel" "ailh-persistence" "ailh-persistence-sql")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/persistence-sqlite"
  :serial t
  :components (
   (:file "package")
   (:file "driver")
   (:file "plugin")))
