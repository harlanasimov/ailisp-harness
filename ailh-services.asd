(asdf:defsystem "ailh-services"
  :description "AILisp Harness application service facade over control, runtime, management, and observability services."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-kernel" "ailh-foundation" "ailh-llm" "ailh-content" "ailh-agent" "ailh-session" "ailh-orchestration" "ailh-persistence" "ailh-product-adapter" "ailh-runtime" "ailh-management" "ailh-observability" "ailh-control")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/services"
  :serial t
  :components (
   (:file "package")
   (:file "profile")
   (:file "application-profile")
   (:file "attachments")
   (:file "application")
   (:file "application-control")
   (:file "application-diagnostics")
   (:file "application-management")
   (:file "application-orchestration")
   (:file "application-recovery")
   (:file "human-commands")
   (:file "control-client")
   (:file "console")
  )
)
