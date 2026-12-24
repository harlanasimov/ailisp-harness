(asdf:defsystem "ailh-plugin-hello"
  :description "Small reference plugin demonstrating the AILisp Harness plugin protocol."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-kernel")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "examples/plugins/hello"
  :serial t
  :components ((:file "package")
               (:file "hello")))
