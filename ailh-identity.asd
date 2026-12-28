(asdf:defsystem "ailh-identity"
  :description "AILisp Harness RFC-0023 identity, principal, authentication/credential reference, tenant, delegation, trust, and federation substrate."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-kernel" "ailh-platform" "ailh-foundation" "ailh-persistence" "ailh-security")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/identity"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "support")
   (:file "tenant")
   (:file "identity")
   (:file "credential")
   (:file "delegation")
   (:file "trust")
   (:file "federation")
   (:file "store")
   (:file "service")
   (:file "delegation-service")
   (:file "trust-service")
   (:file "security-integration")
   (:file "federation-service")
   (:file "persistence-service")
   (:file "events")
   (:file "plugin")
   (:file "persistence-codecs")
  )
)
