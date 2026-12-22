(asdf:defsystem "ailh-tools"
  :description "Tool calls, definitions, permissions, sandbox policy, and centralized guarded execution pipeline."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh" "ailh-ir" "ailh-telemetry"
               "ailh-security" "ailh-execution-core")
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
