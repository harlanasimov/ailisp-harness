(asdf:defsystem "ailh-management"
  :description "Layered profile composition, local plugin store/CLI management, bundles, health diagnostics, and reload UX."
  :version "0.2.0"
  :depends-on ("ailh" "ailh-config" "ailh-runtime"
               "ailh-providers")
  :pathname "src/management"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "profile")
               (:file "plugins")
               (:file "health")))
