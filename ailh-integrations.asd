(asdf:defsystem "ailh-integrations"
  :description "AILisp Harness external MCP and LSP integrations."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh-kernel" "ailh-foundation" "ailh-tools" "ailh-agent" "ailh-llm")
  :pathname "src/integrations"
  :serial t
  :components (
   (:file "package")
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
   (:file "lsp-manager")
  )
)
