(asdf:defsystem "ailh-transport"
  :description "Shared JSON-RPC codec, line/Content-Length framing, process runner, and curl HTTP transport primitives."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh" "ailh-json")
  :pathname "src/transport"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "json-rpc")
               (:file "process")
               (:file "http")))
