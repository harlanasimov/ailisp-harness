(asdf:defsystem "lisp-harness-services"
  :description "Application service layer: headless profile composition and a single facade over control, runtime, management, observability, and export services."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness-config" "lisp-harness-llm" "lisp-harness-providers"
               "lisp-harness-session" "lisp-harness-context" "lisp-harness-attachments"
               "lisp-harness-observability" "lisp-harness-management" "lisp-harness-runtime" "lisp-harness-orchestration"
               "lisp-harness-persistence" "lisp-harness-control")
  :pathname "src/services"
  :serial t
  :components ((:file "package")
               (:file "profile")
               (:file "attachments")
               (:file "application")))
