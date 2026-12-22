(asdf:defsystem "ailh.session"
  :description "AILisp Harness sessions, persistence, attachments, and agent lifecycle."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh.agent" "ailh.llm")
  :pathname "src"
  :serial t
  :components (
   (:module "session"
    :pathname "session"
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
   (:module "persistence"
    :pathname "persistence"
    :serial t
    :components ((:file "package")
               (:file "conditions")
               (:file "util")
               (:file "model")
               (:file "event-store")
               (:file "snapshot")
               (:file "delivery")
               (:file "idempotency")
               (:file "reconciliation")
               (:file "service")
               (:file "recovery")))
   (:module "attachments"
    :pathname "attachments"
    :serial t
    :components ((:file "package")
               (:file "conditions")
               (:file "base64")
               (:file "media")
               (:file "store")))
   (:module "agent-lifecycle"
    :pathname "agent-lifecycle"
    :serial t
    :components ((:file "package")
               (:file "conditions")
               (:file "middleware")
               (:file "scheduler")
               (:file "definition")
               (:file "registry")
               (:file "manager")
               (:file "run"))))
)
