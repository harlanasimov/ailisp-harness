(asdf:defsystem "mini-agent"
  :description "Minimal custom agent built directly on ailh-kernel, ailh-foundation, and ailh-llm."
  :version "0.1.0"
  :license "AGPL-3.0-only"
  :depends-on ("ailh-kernel" "ailh-foundation" "ailh-llm")
  :pathname "src"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "provider")
               (:file "tools")
               (:file "agent")
               (:file "plugin")
               (:file "main")))
