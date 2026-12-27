(asdf:defsystem "ailh-management"
  :description "AILisp Harness plugin management plane: local plugin store, install/upgrade/remove, doctor, and plugin lifecycle management."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-foundation" "ailh-kernel" "ailh-platform" "ailh-boot")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/management"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "plugins")
  )
)
