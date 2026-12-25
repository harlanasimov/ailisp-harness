(asdf:defsystem "ailh-product-adapter"
  :description "AILisp Harness application-layer compatibility facade for the core orchestration runtime package."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-orchestration-runtime")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/product-adapter"
  :serial t
  :components (
   (:file "package")
  )
)
