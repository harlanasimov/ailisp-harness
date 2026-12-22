(asdf:defsystem "ailh-services"
  :description "Application service layer: headless profile composition and a single facade over control, runtime, management, observability, and export services."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh" "ailh-config" "ailh-llm" "ailh-providers"
               "ailh-session" "ailh-context" "ailh-attachments"
               "ailh-observability" "ailh-management" "ailh-runtime" "ailh-orchestration"
               "ailh-persistence" "ailh-control")
  :pathname "src/services"
  :serial t
  :components ((:file "package")
               (:file "profile")
               (:file "attachments")
               (:file "application")))
