(asdf:defsystem "ailh.kernel"
  :description "AILisp Harness minimal plugin kernel."
  :version (:read-file-line "VERSION")
  :pathname "src"
  :serial t
  :components (
   (:module "platform"
    :pathname "platform"
    :serial t
    :components ((:file "package")
               (:file "conditions")
               (:file "protocol")
               (:file "clock")
               (:file "native")
               (:file "fake")
               (:file "scheduler")
               (:file "cancellation")
               (:file "platform")))
   (:module "kernel"
    :pathname "kernel"
    :serial t
    :components ((:file "package")
                             (:file "version")
                             (:file "protocol")
                             (:file "conditions")
                             (:file "context")
                             (:file "diagnostics")
                             (:file "effects")
                             (:file "scopes")
                             (:file "events")
                             (:file "config")
                             (:file "layered-config")
                             (:file "services")
                             (:file "typed-events")
                             (:file "versions")
                             (:file "plugin")
                             (:file "kernel")
                             (:file "kernel-events")
                             (:file "dynamic")
                             (:file "introspection")
                             (:file "loader"))))
)
