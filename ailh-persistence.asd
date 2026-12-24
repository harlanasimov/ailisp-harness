(asdf:defsystem "ailh-persistence"
  :description "AILisp Harness persistence protocols, stores, recovery, and adapters."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-kernel" "ailh-platform")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/persistence"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "protocol")
   (:file "util")
   (:file "codecs")
   (:file "model")
   (:file "event-store")
   (:file "snapshot")
   (:file "delivery")
   (:file "idempotency")
   (:file "reconciliation")
   (:file "service")
   (:file "plugin")
   (:file "recovery")
   (:file "recovery-scan")
   (:file "recovery-handlers")))
