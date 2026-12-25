(asdf:defsystem "ailh-orchestration-runtime-protocol"
  :description "AILisp Harness stable protocol and service interface for the :orchestration-runtime core service."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ()
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/orchestration-runtime-protocol"
  :serial t
  :components (
   (:file "package")
   (:file "protocol")
  )
)
