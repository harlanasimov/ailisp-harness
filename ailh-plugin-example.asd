(asdf:defsystem "ailh-plugin-example"
  :description "Minimal example plugin demonstrating the AI Lisp Harness plugin protocol."
  :version "0.1.0"
  :depends-on ("ailh")
  :pathname "plugins/example"
  :serial t
  :components ((:file "package")
               (:file "example")))
