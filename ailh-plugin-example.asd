(asdf:defsystem "ailh-plugin-example"
  :description "Minimal example plugin demonstrating the AILisp Harness plugin protocol."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh-kernel")
  :pathname "plugins/example"
  :serial t
  :components ((:file "package")
               (:file "example")))
