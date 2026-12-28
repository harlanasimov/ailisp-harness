(asdf:defsystem "ailh-agent-codec"
  :description "AILisp Harness agent event and payload codecs."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-agent-runtime" "ailh-foundation" "ailh-kernel" "ailh-llm")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/agent/codec"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "payload")
   (:file "event-codecs")
  )
)
