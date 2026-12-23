(asdf:defsystem "ailh-session"
  :description "AILisp Harness sessions, attachments, and session persistence bridge."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-kernel" "ailh-foundation" "ailh-llm" "ailh-tools" "ailh-agent" "ailh-persistence")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/session"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "model")
   (:file "checksum")
   (:file "serialization")
   (:file "event-serialization")
   (:file "replay")
   (:file "store")
   (:file "migration")
   (:file "persistence-codecs")
   (:file "persistence")
   (:file "persistence-bridge")
   (:file "projections")
   (:file "query")
   (:file "export")
   (:file "memory-backend")
   (:file "file-backend")
   (:file "fixture")
   (:module "attachments"
    :pathname "attachments"
    :serial t
    :components ((:file "package") (:file "conditions") (:file "base64") (:file "media") (:file "store")))
  )
)
