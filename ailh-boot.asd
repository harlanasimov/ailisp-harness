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
   (:file "core-catalog")
   (:file "service-protection")
   (:file "plugin-tree")
   (:file "host")
   (:file "deprecation")
   (:file "diagnostics")
   (:file "composition")
   (:file "profile")
   (:file "bootstrap")
  )
)
