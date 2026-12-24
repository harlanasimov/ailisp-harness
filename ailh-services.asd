(asdf:defsystem "ailh-services"
  :description "AILisp Harness application service facade over control, runtime, management, and observability services."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-boot" "ailh-content" "ailh-context" "ailh-control" "ailh-kernel" "ailh-llm" "ailh-llm-providers" "ailh-management" "ailh-observability" "ailh-orchestration" "ailh-persistence" "ailh-platform" "ailh-product-adapter" "ailh-runtime" "ailh-session")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/services"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "host-composition")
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
