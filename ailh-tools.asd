(asdf:defsystem "ailh-tools"
  :description "AILisp Harness guarded tool runtime and execution adapters."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh-kernel" "ailh-foundation" "ailh-execution")
  :pathname "src/tools"
  :serial t
  :components (
   (:file "package")
   (:file "protocol")
   (:file "conditions")
   (:file "definition")
   (:file "registry")
   (:file "permissions")
   (:file "approval")
   (:file "question")
   (:file "execution-context")
   (:file "sandbox")
   (:file "boundaries")
   (:file "executor")
   (:file "pipeline")
   (:module "execution-adapters"
    :pathname "execution-adapters"
    :serial t
    :components ((:file "package") (:file "conditions") (:file "telemetry") (:file "config") (:file "adapters") (:file "terminal") (:file "worktree") (:file "execution")))
  )
)
