(asdf:defsystem "ailh-management"
  :description "AILisp Harness management plane: layered profiles, bundles, plugin store/management, reload, and health."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-foundation" "ailh-kernel" "ailh-platform" "ailh-boot" "ailh-runtime")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/management"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "profile")
   (:file "plugins")
   (:file "health")
  )
)
