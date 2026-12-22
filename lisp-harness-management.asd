(asdf:defsystem "lisp-harness-management"
  :description "Layered profile composition, local plugin store/CLI management, bundles, health diagnostics, and reload UX."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness-config" "lisp-harness-runtime"
               "lisp-harness-providers")
  :pathname "src/management"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "profile")
               (:file "plugins")
               (:file "health")))
