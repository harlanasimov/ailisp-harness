(asdf:defsystem "ailh-agent-protocol"
  :description "AILisp Harness provider-, session-, and control-independent agent runtime protocol."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-kernel")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/agent/protocol"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "state")
   (:file "context")
   (:file "events")
   (:file "event-log")
   (:file "tools")
   (:file "lifecycle")
   (:file "run")
   (:file "contracts")
  )
)
