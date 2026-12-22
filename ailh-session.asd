(asdf:defsystem "ailh-session"
  :description "Session snapshots, pluggable stores, S-expression persistence, inspection, and replay."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh" "ailh-event-registry" "ailh-tools" "ailh-llm" "ailh-agent")
  :pathname "src/session"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "model")
               (:file "checksum")
               (:file "serialization")
               (:file "event-serialization")
               (:file "replay")
               (:file "store")
               (:file "migration")
               (:file "persistence")
               (:file "projections")
               (:file "query")
               (:file "export")
               (:file "memory-backend")
               (:file "file-backend")
               (:file "fixture")))
