(asdf:defsystem "ailh-orchestration"
  :description "AILisp Harness orchestration, coordination, tasks, and subagents."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-kernel" "ailh-foundation" "ailh-security" "ailh-execution" "ailh-tools" "ailh-llm" "ailh-agent" "ailh-session" "ailh-persistence")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/orchestration"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "util")
   (:file "budget")
   (:file "agent-registry")
   (:file "message")
   (:file "task")
   (:file "planning")
   (:file "scheduler")
   (:file "handoff")
   (:file "supervisor")
   (:file "persistence-codecs")
   (:file "result-aggregation")
   (:file "blackboard")
   (:file "selection")
   (:file "coordination-run")
   (:file "coordinator")
   (:file "coordination-strategy")
   (:file "coordination-strategies")
   (:file "group")
   (:file "subagent")
   (:file "subagent-runtime")
  )
)
