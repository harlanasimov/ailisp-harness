(asdf:defsystem "ailh.llm"
  :description "AILisp Harness model gateway and providers."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh.foundation")
  :pathname "src"
  :serial t
  :components (
   (:module "llm"
    :pathname "llm"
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
   (:module "providers"
    :pathname "providers"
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
               (:file "config"))))
)
