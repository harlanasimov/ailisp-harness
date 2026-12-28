(asdf:defsystem "ailh-llm-providers"
  :description "AILisp Harness concrete LLM provider adapters and credential resolution."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-foundation" "ailh-kernel" "ailh-llm" "ailh-platform")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/llm/providers"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "credentials")
   (:file "transport")
   (:file "provider-base")
   (:file "adapter-util")
   (:file "sse-stream")
   (:file "anthropic-messages")
   (:file "anthropic")
   (:file "deepseek")
   (:file "openai-compatible")
   (:file "gemini")
   (:file "config")
   (:file "plugin")
  )
)
