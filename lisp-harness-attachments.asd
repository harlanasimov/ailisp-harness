(asdf:defsystem "lisp-harness-attachments"
  :description "Bounded local multimodal attachment storage, base64/media helpers, and content-block adapters."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness-config" "lisp-harness-llm")
  :pathname "src/attachments"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "base64")
               (:file "media")
               (:file "store")))
