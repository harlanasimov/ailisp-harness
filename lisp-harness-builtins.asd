(asdf:defsystem "lisp-harness-builtins"
  :description "Built-in filesystem, shell, web, interaction, and artifact tools over the guarded tool pipeline."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness-config" "lisp-harness-tools" "lisp-harness-context"
               "lisp-harness-telemetry" "lisp-harness-providers" "lisp-harness-attachments"
               "lisp-harness-execution-adapters" "lisp-harness-json"
               "lisp-harness-transport")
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
