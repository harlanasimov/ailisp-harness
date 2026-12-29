(asdf:defsystem "ailh-dsl"
  :description "AILisp Harness RFC-0014 Lisp-native DSL, definition versioning, validation, expansion introspection, and activation helpers."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-platform" "ailh-kernel" "ailh-foundation" "ailh-persistence"
               "ailh-agent-runtime" "ailh-workflow" "ailh-security"
               "ailh-execution-core" "ailh-memory")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/dsl"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "support")
   (:file "validation")
   (:file "model")
   (:file "dependencies")
   (:file "snapshot")
   (:file "registry")
   (:file "adapters")
   (:file "introspection")
   (:file "macros")
  )
)
