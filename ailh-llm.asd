(asdf:defsystem "ailh-llm"
  :description "AILisp Harness provider-independent model gateway."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-foundation" "ailh-kernel" "ailh-platform")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/llm"
  :serial t
  :components (
   (:file "package")
   (:file "protocol")
   (:file "conditions")
   (:file "blocks")
   (:file "model")
   (:file "stream-events")
   (:file "errors")
   (:file "provider")
   (:file "model-capability")
   (:file "routing")
   (:file "stream")
   (:file "retry")
   (:file "gateway-cost")
   (:file "gateway-context")
   (:file "gateway-middleware")
   (:file "client-support")
   (:file "gateway")
   (:file "gateway-stream")
   (:file "gateway-api")
   (:file "plugin")
   (:file "fake")
   (:file "client")
   (:file "recorded")
  )
)
