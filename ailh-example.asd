(asdf:defsystem "ailh-example"
  :description "Minimal built-in core plugin module example following the core plugin template."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-kernel")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/example"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "model")
               (:file "validation")
               (:file "protocol")
               (:file "runtime")
               (:file "adapters")
               (:file "plugin")))
