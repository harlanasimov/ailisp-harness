(asdf:defsystem "ailh-attachments"
  :description "Bounded local multimodal attachment storage, base64/media helpers, and content-block adapters."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh" "ailh-config" "ailh-llm")
  :pathname "src/attachments"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "base64")
               (:file "media")
               (:file "store")))
