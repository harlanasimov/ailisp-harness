(asdf:defsystem "ailh-protocols"
  :description "External protocol adapters: ACP and SDK JSON-RPC stdio endpoints over the control host or application service facade."
  :version "0.2.0"
  :depends-on ("ailh" "ailh-control" "ailh-services"
               "ailh-json" "ailh-transport")
  :pathname "src/protocols"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "wire")
               (:file "json-rpc")
               (:file "adapter")
               (:file "sdk")
               (:file "acp")))
