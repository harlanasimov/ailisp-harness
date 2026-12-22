(asdf:defsystem "lisp-harness-persistence"
  :description "Persistence protocol: state/event/checkpoint/definition stores, outbox/inbox, idempotency, reconciliation, runtime leases, and startup recovery."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness-platform" "lisp-harness-agent" "lisp-harness-session")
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
