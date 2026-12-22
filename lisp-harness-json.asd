(asdf:defsystem "lisp-harness-json"
  :description "Shared JSON codec, value conversion, and JSON Schema subset validation."
  :version "0.1.0"
  :depends-on ("lisp-harness")
  :pathname "src/json"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "codec")
               (:file "conversion")))
