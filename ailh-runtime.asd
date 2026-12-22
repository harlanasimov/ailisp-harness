(asdf:defsystem "ailh-runtime"
  :description "Default runtime assembly: profile v2 configuration, tool/context governance wiring, MCP/LSP managers, and agent factory."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh" "ailh-config" "ailh-tools"
               "ailh-llm" "ailh-agent" "ailh-session"
               "ailh-context" "ailh-orchestration"
               "ailh-integrations" "ailh-providers"
               "ailh-attachments" "ailh-security"
               "ailh-execution-core"
               "ailh-execution-adapters" "ailh-builtins"
               "ailh-agent-lifecycle")
  :pathname "src/runtime"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "config")
               (:file "capabilities")
               (:file "runtime")))
