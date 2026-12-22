(asdf:defsystem "lisp-harness-ir"
  :description "Shared provider-independent model/tool intermediate representation."
  :version "0.1.0"
  :depends-on ("lisp-harness")
  :pathname "src/ir"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "tool-schema")))
