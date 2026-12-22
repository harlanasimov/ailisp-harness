(asdf:defsystem "ailh-integrations"
  :description "External integrations: MCP stdio/HTTP clients and manager plus LSP code-navigation tools over the guarded tool pipeline."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh" "ailh-config" "ailh-tools" "ailh-context"
               "ailh-providers" "ailh-json"
               "ailh-telemetry" "ailh-transport")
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
