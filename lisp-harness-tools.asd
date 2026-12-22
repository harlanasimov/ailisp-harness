(asdf:defsystem "lisp-harness-tools"
  :description "Tool calls, definitions, permissions, sandbox policy, and centralized guarded execution pipeline."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness-ir" "lisp-harness-telemetry"
               "lisp-harness-security" "lisp-harness-execution-core")
  :pathname "src/tools"
  :serial t
  :components ((:file "package")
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
               (:file "pipeline")))
