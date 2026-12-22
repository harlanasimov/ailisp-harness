(asdf:defsystem "lisp-harness-runtime"
  :description "Default runtime assembly: profile v2 configuration, tool/context governance wiring, MCP/LSP managers, and agent factory."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness-config" "lisp-harness-tools"
               "lisp-harness-llm" "lisp-harness-agent" "lisp-harness-session"
               "lisp-harness-context" "lisp-harness-orchestration"
               "lisp-harness-integrations" "lisp-harness-providers"
               "lisp-harness-attachments" "lisp-harness-security"
               "lisp-harness-execution-core"
               "lisp-harness-execution-adapters" "lisp-harness-builtins"
               "lisp-harness-agent-lifecycle")
  :pathname "src/runtime"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "config")
               (:file "capabilities")
               (:file "runtime")))
