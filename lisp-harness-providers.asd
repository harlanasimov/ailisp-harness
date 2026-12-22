(asdf:defsystem "lisp-harness-providers"
  :description "Concrete DeepSeek Messages and OpenAI-compatible HTTP/SSE providers, credential-reference resolution, and provider configuration."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness-config" "lisp-harness-ir"
               "lisp-harness-json" "lisp-harness-transport"
               "lisp-harness-llm")
  :pathname "src/providers"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "credentials")
               (:file "transport")
               (:file "provider-base")
               (:file "adapter-util")
               (:file "sse-stream")
               (:file "deepseek")
               (:file "openai-compatible")
               (:file "config")))
