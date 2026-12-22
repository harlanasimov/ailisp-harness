(asdf:defsystem "lisp-harness-protocols"
  :description "External protocol adapters: ACP and SDK JSON-RPC stdio endpoints over the control host or application service facade."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness-control" "lisp-harness-services"
               "lisp-harness-json" "lisp-harness-transport")
  :pathname "src/protocols"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "wire")
               (:file "json-rpc")
               (:file "adapter")
               (:file "sdk")
               (:file "acp")))
