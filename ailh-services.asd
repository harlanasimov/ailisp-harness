(asdf:defsystem "ailh-services"
  :description "AILisp Harness application service facade over control, runtime, management, and observability services."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-application" "ailh-boot" "ailh-control" "ailh-kernel" "ailh-management" "ailh-platform" "ailh-runtime")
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
