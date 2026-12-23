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
   (:file "store-util")
   (:file "event-serialization")
   (:file "replay")
   (:file "migration")
   (:file "persistence")
   (:file "memory-backend")
   (:file "file-backend")
   (:file "store")
   (:file "persistence-codecs")
   (:file "persistence-bridge")
   (:file "projections")
   (:file "query")
   (:file "export")
   (:file "fixture")
   (:module "attachments"
    :pathname "attachments"
    :serial t
    :components ((:file "package") (:file "conditions") (:file "base64") (:file "media") (:file "store")))
  )
)
