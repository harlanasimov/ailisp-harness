(asdf:defsystem "ailh-execution-core"
  :description "AILisp Harness execution core."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-kernel" "ailh-platform" "ailh-security")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/execution/core"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "profile")
               (:file "model")
               (:file "ledger")
               (:file "backend")
               (:file "advanced")
               (:file "isolation")
               (:file "container")
               (:file "remote")
               (:file "remote-message")
               (:file "remote-channel")
               (:file "remote-backend")
               (:file "service")
               (:file "plugin")))
