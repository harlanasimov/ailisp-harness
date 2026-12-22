(asdf:defsystem "ailh.agent.lifecycle"
  :description "AILisp Harness agent definition and run lifecycle."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh.kernel" "ailh.foundation" "ailh.llm" "ailh.agent" "ailh.session")
  :pathname "src/agent-lifecycle"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "middleware")
   (:file "scheduler")
   (:file "definition")
   (:file "registry")
   (:file "manager")
   (:file "run")
  )
)
