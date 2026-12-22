(asdf:defsystem "ailh-builtins"
  :description "Built-in filesystem, shell, web, interaction, and artifact tools over the guarded tool pipeline."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh" "ailh-config" "ailh-tools" "ailh-context"
               "ailh-telemetry" "ailh-providers" "ailh-attachments"
               "ailh-execution-adapters" "ailh-json"
               "ailh-transport")
  :pathname "src/builtins"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "util")
               (:file "web-config")
               (:file "filesystem")
               (:file "image")
               (:file "process")
               (:file "advanced")
               (:file "web")
               (:file "interaction")
               (:file "catalog")))
