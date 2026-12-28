(asdf:defsystem "ailh-security"
  :description "AILisp Harness security principal, capability, policy, decision, and audit contracts."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-foundation" "ailh-kernel" "ailh-persistence" "ailh-platform")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/security"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "model")
   (:file "events")
   (:file "redaction")
   (:file "capability")
   (:file "approval")
   (:file "pipeline")
   (:file "plugin")
   (:file "persistence-codecs")
   (:file "audit-log"))
)
