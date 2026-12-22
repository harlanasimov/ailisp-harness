(asdf:defsystem "ailh-json"
  :description "Shared JSON codec, value conversion, and JSON Schema subset validation."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh")
  :pathname "src/json"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "codec")
               (:file "conversion")))
