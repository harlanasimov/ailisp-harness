(asdf:defsystem "ailh-recovery"
  :description "AILisp Harness execution recovery semantics: scanning, candidate classification, checkpoint selection/restoration, reconciliation decisions, and recovery event codecs."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-platform" "ailh-persistence")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/recovery"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "checkpoint")
   (:file "reconciliation")
   (:file "recovery")
   (:file "recovery-scan")
   (:file "recovery-handlers")
   (:file "codecs")))
