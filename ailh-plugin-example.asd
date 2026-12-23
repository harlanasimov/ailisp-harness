(asdf:defsystem "ailh-plugin-example"
  :description "Minimal example plugin demonstrating the AILisp Harness plugin protocol."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-kernel")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "examples/plugins/example"
  :serial t
  :components ((:file "package")
               (:file "example")))
