(asdf:defsystem "ailh.integrations"
  :description "AILisp Harness external integrations."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh.agent" "ailh.session" "ailh.execution")
  :pathname "src"
  :serial t
  :components (
   (:module "integrations"
    :pathname "integrations"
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
               (:file "lsp-manager"))))
)
