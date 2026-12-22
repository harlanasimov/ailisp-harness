(asdf:defsystem "ailh.product"
  :description "AILisp Harness complete product umbrella."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh.kernel" "ailh.foundation" "ailh.llm" "ailh.execution" "ailh.tools" "ailh.agent" "ailh.session" "ailh.agent.lifecycle" "ailh.orchestration" "ailh.integrations" "ailh.control" "ailh.cli")
)
