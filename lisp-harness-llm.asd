(asdf:defsystem "lisp-harness-llm"
  :description "LLM provider abstraction: messages, completion/streaming protocols, provider registry, model capability/routing policy, gateway middleware/accounting, retries, timeouts, error mapping, and deterministic fake/recorded providers."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness-config" "lisp-harness-ir" "lisp-harness-telemetry")
  :pathname "src/llm"
  :serial t
  :components ((:file "package")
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
               (:file "fake")
               (:file "client")
               (:file "recorded")))
