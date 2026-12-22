(asdf:defsystem "lisp-harness-transport"
  :description "Shared JSON-RPC codec, line/Content-Length framing, process runner, and curl HTTP transport primitives."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness-json")
  :pathname "src/transport"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "json-rpc")
               (:file "process")
               (:file "http")))
