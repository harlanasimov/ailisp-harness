(asdf:defsystem "ailh-providers"
  :description "Concrete DeepSeek Messages and OpenAI-compatible HTTP/SSE providers, credential-reference resolution, and provider configuration."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh" "ailh-config" "ailh-ir"
               "ailh-json" "ailh-transport"
               "ailh-llm")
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
