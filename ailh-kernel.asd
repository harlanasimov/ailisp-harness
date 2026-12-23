(asdf:defsystem "ailh-kernel"
  :description "AILisp Harness minimal plugin kernel."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/kernel"
  :serial t
  :components (
   (:module "platform"
    :pathname "platform"
    :serial t
    :components ((:file "package") (:file "conditions") (:file "runtime-adapter") (:file "native-runtime") (:file "fake-runtime") (:file "protocol") (:file "clock") (:file "native") (:file "fake") (:file "scheduler") (:file "cancellation") (:file "platform")))
   (:file "package")
   (:file "version")
   (:file "protocol")
   (:file "conditions")
   (:file "error-policy")
   (:file "context")
   (:file "diagnostics")
   (:file "effects")
   (:file "scopes")
   (:file "events")
   (:file "config")
   (:file "config-protocol")
   (:file "services")
   (:file "typed-events")
   (:file "versions")
   (:file "plugin")
   (:file "kernel")
   (:file "kernel-events")
   (:file "dynamic")
   (:file "introspection")
   (:file "loader")
  )
)
