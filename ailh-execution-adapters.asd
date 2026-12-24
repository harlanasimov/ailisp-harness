(asdf:defsystem "ailh-execution-adapters"
  :description "AILisp Harness terminal, browser, worktree, and run-code execution adapters."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-execution-core" "ailh-foundation" "ailh-kernel" "ailh-platform" "ailh-security" "ailh-tools")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/execution/adapters"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "telemetry")
   (:file "config")
   (:file "adapters")
   (:file "run-code")
   (:file "terminal")
   (:file "worktree")
   (:file "execution")
   (:file "advanced-protocol")
   (:file "plugin")
  )
)
