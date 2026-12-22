(asdf:defsystem "ailh-config"
  :description "Declarative configuration schema registry, validation, normalizers, and effective-value dumps."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh")
  :pathname "src/config"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "schema")
               (:file "domains")))
