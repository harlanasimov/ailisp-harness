(asdf:defsystem "lisp-harness-session"
  :description "Session snapshots, pluggable stores, S-expression persistence, inspection, and replay."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness-event-registry" "lisp-harness-tools" "lisp-harness-llm" "lisp-harness-agent")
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
