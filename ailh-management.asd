(asdf:defsystem "ailh-management"
  :description "Layered profile composition, local plugin store/CLI management, bundles, health diagnostics, and reload UX."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh" "ailh-config" "ailh-runtime"
               "ailh-providers")
  :pathname "src/management"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "profile")
               (:file "plugins")
               (:file "health")))
