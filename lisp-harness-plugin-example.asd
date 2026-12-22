(asdf:defsystem "lisp-harness-plugin-example"
  :description "Minimal example plugin demonstrating the lisp-harness plugin protocol."
  :version "0.1.0"
  :depends-on ("lisp-harness")
  :pathname "plugins/example"
  :serial t
  :components ((:file "package")
               (:file "example")))
