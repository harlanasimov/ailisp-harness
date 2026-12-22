(asdf:defsystem "lisp-harness-agent"
  :description "Agent runtime: event-sourced conversation/trace, explicit turn/step state machine, hooks, controls, and bounded model/tool loop."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness-event-registry" "lisp-harness-tools" "lisp-harness-llm"
               "lisp-harness-telemetry" "lisp-harness-transport")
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
