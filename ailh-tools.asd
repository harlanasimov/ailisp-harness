(asdf:defsystem "ailh-tools"
  :description "AILisp Harness guarded tool runtime."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-execution-core" "ailh-foundation" "ailh-kernel" "ailh-platform" "ailh-security")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/tools"
  :serial t
  :components (
   (:file "package")
   (:file "protocol")
   (:file "conditions")
   (:file "definition")
   (:file "registry")
   (:file "provider")
   (:file "discovery")
   (:file "dsl")
   (:file "permissions")
   (:file "approval")
   (:file "question")
   (:file "provider-plugin")
   (:file "execution-context")
   (:file "sandbox")
   (:file "boundaries")
   (:file "executor")
   (:file "pipeline")
   (:file "effect-integration")
   (:file "plugin")
  )
)
