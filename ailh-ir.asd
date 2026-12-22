(asdf:defsystem "ailh-ir"
  :description "Shared provider-independent model/tool intermediate representation."
  :version "0.2.0"
  :depends-on ("ailh")
  :pathname "src/ir"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "tool-schema")))
