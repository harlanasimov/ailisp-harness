(asdf:defsystem "ailh.tools"
  :description "AILisp Harness tools, security, and execution core."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh.foundation")
  :pathname "src"
  :serial t
  :components (
   (:module "security"
    :pathname "security"
    :serial t
    :components ((:file "package")
                 (:file "conditions")
                 (:file "model")
                 (:file "capability")))
   (:module "execution-core"
    :pathname "execution-core"
    :serial t
    :components ((:file "package")
                 (:file "conditions")
                 (:file "profile")
                 (:file "model")
                 (:file "ledger")
                 (:file "backend")
                 (:file "isolation")
                 (:file "container")
                 (:file "remote")
                 (:file "service")))
   (:module "tools"
    :pathname "tools"
    :serial t
    :components ((:file "package")
               (:file "protocol")
               (:file "conditions")
               (:file "definition")
               (:file "registry")
               (:file "permissions")
               (:file "approval")
               (:file "question")
               (:file "execution-context")
               (:file "sandbox")
               (:file "boundaries")
               (:file "executor")
               (:file "pipeline"))))
)
