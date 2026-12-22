(asdf:defsystem "ailh-context"
  :description "Context governance: prompt assembly, workspace instructions, token budgets, compaction, and artifacts."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh" "ailh-tools" "ailh-llm" "ailh-agent")
  :pathname "src/context"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "util")
               (:file "prompt")
               (:file "instructions")
               (:file "token-meter")
               (:file "artifacts")
               (:file "compaction")
               (:file "governor")))
