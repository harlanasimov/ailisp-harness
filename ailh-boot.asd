(asdf:defsystem "ailh-boot"
  :description "AILisp Harness capability-free bootstrap host: profile composition, kernel/context/catalog creation, plugin-tree boot/shutdown, and host-mode launch."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-platform" "ailh-kernel" "ailh-foundation")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/boot"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "core-bundles")
   (:file "core-catalog")
   (:file "service-protection")
   (:file "service-contract-catalog-core")
   (:file "service-contract-catalog-runtime")
   (:file "service-contract-catalog-platform")
   (:file "service-contract-catalog")
   (:file "event-contracts")
   (:file "plugin-tree")
   (:file "plugin-config")
   (:file "bundle")
   (:file "host")
   (:file "diagnostics")
   (:file "redaction")
   (:file "contract-diagnostics")
   (:file "composition")
   (:file "bootstrap")
   (:file "composition-model")
   (:file "composition-governance")
   (:file "composition-resolver")
   (:file "composition-operations")
  )
)
