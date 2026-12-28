(asdf:defsystem "ailh-agent-runtime"
  :description "AILisp Harness RFC-0007/0009 Agent Runtime: bounded agent loop, Agent Definition registry/DSL, Run Manager, handoff orchestration, and core agent plugins."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-agent-protocol" "ailh-foundation" "ailh-kernel" "ailh-llm" "ailh-persistence" "ailh-platform" "ailh-tools")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/agent"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "event")
   (:file "event-governance")
   (:file "log")
   (:file "conversation")
   (:file "trace")
   (:file "controls")
   (:file "hooks")
   (:file "definition")
   (:file "dsl")
   (:file "registry")
   (:file "persistence-codecs")
   (:file "agent")
   (:file "managed-execution")
   (:file "state")
   (:file "loop-steps")
   (:file "loop")
   (:file "runtime-protocol")
   (:file "plugin")
   (:file "agent-registry-plugin")
   (:file "registry-api")
   (:file "run-manager")
   (:file "handoff")
   (:file "run-manager-plugin")))
