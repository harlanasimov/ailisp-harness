(asdf:defsystem "ailh-ir"
  :description "Shared provider-independent model/tool intermediate representation."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh")
  :pathname "src/ir"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "tool-schema")))
