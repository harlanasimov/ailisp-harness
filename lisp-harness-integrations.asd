(asdf:defsystem "lisp-harness-integrations"
  :description "External integrations: MCP stdio/HTTP clients and manager plus LSP code-navigation tools over the guarded tool pipeline."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness-config" "lisp-harness-tools" "lisp-harness-context"
               "lisp-harness-providers" "lisp-harness-json"
               "lisp-harness-telemetry" "lisp-harness-transport")
  :pathname "src/integrations"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "util")
               (:file "process")
               (:file "mcp-auth")
               (:file "mcp-config")
               (:file "mcp-client")
               (:file "mcp-features")
               (:file "mcp-manager")
               (:file "lsp-config")
               (:file "lsp-features")
               (:file "lsp-edit")
               (:file "lsp-manager")))
