(asdf:defsystem "ailh-session"
  :description "AILisp Harness sessions, attachments, and persistence."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-kernel" "ailh-foundation" "ailh-llm" "ailh-tools" "ailh-agent")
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
   (:file "persistence")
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
   (:module "state-persistence"
    :pathname "persistence"
    :serial t
    :components ((:file "package") (:file "conditions") (:file "util") (:file "model") (:file "event-store") (:file "snapshot") (:file "delivery") (:file "idempotency") (:file "reconciliation") (:file "service") (:file "recovery")))
  )
)
