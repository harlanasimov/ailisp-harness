(asdf:defsystem "ailh-kernel"
  :description "AILisp Harness minimal plugin kernel."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-platform")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/kernel"
  :serial t
  :components (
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
   (:file "service-injection")
   (:file "plugin")
   (:file "kernel")
   (:file "transactions")
   (:file "kernel-events")
   (:file "dynamic")
   (:file "introspection")
   (:file "loader")
  )
)
