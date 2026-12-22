(asdf:defsystem "ailh.execution"
  :description "AILisp Harness security and execution core."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh.kernel")
  :pathname "src/execution"
  :serial t
  :components (
   (:module "security"
    :pathname "security"
    :serial t
    :components ((:file "package") (:file "conditions") (:file "model") (:file "capability")))
   (:module "execution-core"
    :pathname "execution-core"
    :serial t
    :components ((:file "package") (:file "conditions") (:file "profile") (:file "model") (:file "ledger") (:file "backend") (:file "isolation") (:file "container") (:file "remote") (:file "service")))
  )
)
