(asdf:defsystem "ailh-agent"
  :description "Agent runtime: event-sourced conversation/trace, explicit turn/step state machine, hooks, controls, and bounded model/tool loop."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh" "ailh-event-registry" "ailh-tools" "ailh-llm"
               "ailh-telemetry" "ailh-transport")
  :pathname "src/agent"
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
