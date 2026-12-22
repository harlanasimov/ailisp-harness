(asdf:defsystem "ailh.agent"
  :description "AILisp Harness agent runtime, lifecycle, and context."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh.foundation" "ailh.llm" "ailh.tools" "ailh.execution")
  :pathname "src"
  :serial t
  :components (
   (:module "agent"
    :pathname "agent"
    :serial t
    :components ((:file "package")
               (:file "conditions")
               (:file "event")
               (:file "log")
               (:file "conversation")
               (:file "trace")
               (:file "controls")
               (:file "hooks")
               (:file "context-controller")
               (:file "agent")
               (:file "state")
               (:file "loop-steps")
               (:file "loop")))
   (:module "context"
    :pathname "context"
    :serial t
    :components ((:file "package")
               (:file "conditions")
               (:file "util")
               (:file "prompt")
               (:file "instructions")
               (:file "token-meter")
               (:file "artifacts")
               (:file "compaction")
               (:file "governor"))))
)
