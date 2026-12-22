(asdf:defsystem "lisp-harness-context"
  :description "Context governance: prompt assembly, workspace instructions, token budgets, compaction, and artifacts."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness-tools" "lisp-harness-llm" "lisp-harness-agent")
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
