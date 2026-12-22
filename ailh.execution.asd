(asdf:defsystem "ailh.execution"
  :description "AILisp Harness execution adapters."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh.foundation" "ailh.tools")
  :pathname "src"
  :serial t
  :components (
   (:module "execution-adapters"
    :pathname "execution-adapters"
    :serial t
    :components ((:file "package")
               (:file "conditions")
               (:file "telemetry")
               (:file "config")
               (:file "adapters")
               (:file "terminal")
               (:file "worktree")
               (:file "execution"))))
)
