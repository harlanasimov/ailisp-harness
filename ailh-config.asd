(asdf:defsystem "ailh-config"
  :description "Declarative configuration schema registry, validation, normalizers, and effective-value dumps."
  :version "0.1.0"
  :depends-on ("ailh")
  :pathname "src/config"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "schema")
               (:file "domains")))
