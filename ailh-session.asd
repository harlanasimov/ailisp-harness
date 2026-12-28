(asdf:defsystem "ailh-session"
  :description "AILisp Harness sessions and session persistence bridge."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-agent-runtime" "ailh-agent-codec" "ailh-foundation" "ailh-kernel" "ailh-llm" "ailh-persistence" "ailh-platform")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/session"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "model")
   (:file "domain-store")
   (:file "composition")
   (:file "checksum")
   (:file "serialization")
   (:file "store-util")
   (:file "event-serialization")
   (:file "replay")
   (:file "migration")
   (:file "persistence")
   (:file "memory-backend")
   (:file "file-backend")
   (:file "persistence-bridge")
   (:file "projections")
   (:file "query")
   (:file "export")
   (:file "fixture")
   (:file "plugin")
   (:file "domain")
   (:file "domain-persistence-codecs")
  )
)
