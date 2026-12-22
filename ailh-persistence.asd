(asdf:defsystem "ailh-persistence"
  :description "Persistence protocol: state/event/checkpoint/definition stores, outbox/inbox, idempotency, reconciliation, runtime leases, and startup recovery."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh" "ailh-platform" "ailh-agent" "ailh-session")
  :pathname "src/persistence"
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
