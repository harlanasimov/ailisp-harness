(asdf:defsystem "ailh-agent"
  :description "AILisp Harness agent runtime and context governance."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-kernel" "ailh-foundation" "ailh-llm" "ailh-tools")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/agent"
  :serial t
  :components (
   (:module "protocol"
    :pathname "protocol"
    :serial t
    :components ((:file "package") (:file "conditions") (:file "state") (:file "context") (:file "events") (:file "tools") (:file "lifecycle")))
   (:file "package")
   (:file "conditions")
   (:file "event")
   (:file "event-governance")
   (:file "log")
   (:module "codec"
    :pathname "codec"
    :serial t
    :components ((:file "package") (:file "conditions") (:file "payload") (:file "event-codecs")))
   (:file "conversation")
   (:file "trace")
   (:file "controls")
   (:file "hooks")
   (:file "agent")
   (:file "state")
   (:file "loop-steps")
   (:file "loop")
   (:file "runtime-protocol")
   (:module "context"
    :pathname "context"
    :serial t
    :components ((:file "package") (:file "conditions") (:file "util") (:file "prompt") (:file "instructions") (:file "token-meter") (:file "artifacts") (:file "compaction") (:file "governor")))
  )
)
