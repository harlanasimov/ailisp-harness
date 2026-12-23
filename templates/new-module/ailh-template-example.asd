(asdf:defsystem "ailh-template-example"
  :description "Minimal template module showing the required AILisp module boundaries."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-kernel")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/template-example"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "model")
               (:file "validation")
               (:file "protocol")
               (:file "runtime")
               (:file "adapters")))
