(asdf:defsystem "ailh-protocols"
  :description "AILisp Harness protocol adapters: control wire conversion, JSON-RPC 2.0, SDK, and ACP stdio translations over the public application service facade."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-foundation" "ailh-kernel" "ailh-platform" "ailh-services")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/protocols"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "wire")
   (:file "events")
   (:file "json-rpc")
   (:file "adapter")
   (:file "sdk")
   (:file "acp")
  )
)
