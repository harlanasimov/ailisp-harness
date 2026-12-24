(asdf:defsystem "ailh-integrations"
  :description "AILisp Harness external MCP and LSP integrations."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-context" "ailh-foundation" "ailh-kernel" "ailh-platform" "ailh-tools")
  :in-order-to ((test-op (test-op "ailh-tests")))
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
   (:file "mcp-client-handlers")
   (:file "mcp-client-transport")
   (:file "mcp-client-requests")
   (:file "mcp-features")
   (:file "mcp-manager")
   (:file "lsp-config")
   (:file "lsp-features")
   (:file "lsp-edit")
   (:file "lsp-manager")
   (:file "plugin")
  )
)
