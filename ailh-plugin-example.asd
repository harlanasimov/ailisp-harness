(asdf:defsystem "ailh-plugin-example"
  :description "Minimal example plugin demonstrating the AILisp Harness plugin protocol."
  :version "0.2.0"
  :depends-on ("ailh")
  :pathname "plugins/example"
  :serial t
  :components ((:file "package")
               (:file "example")))
