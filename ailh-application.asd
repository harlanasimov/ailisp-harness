(asdf:defsystem "ailh-application"
  :description "AILisp Harness application service implementation adapters to capability and provider APIs."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-content" "ailh-context" "ailh-llm" "ailh-llm-providers" "ailh-observability" "ailh-orchestration" "ailh-persistence" "ailh-product-adapter" "ailh-session")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/application"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "providers")
   (:file "sessions")
   (:file "attachments")
   (:file "orchestration")
   (:file "recovery")
  )
)
