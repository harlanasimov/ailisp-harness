(asdf:defsystem "lisp-harness-execution-adapters"
  :description "Advanced execution adapters: persistent terminal/PTY sessions, sandboxed run_code languages, browser/computer-use adapters, and workspace worktrees."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness-config" "lisp-harness-tools"
               "lisp-harness-telemetry" "lisp-harness-security"
               "lisp-harness-execution-core")
  :pathname "src/execution-adapters"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "telemetry")
               (:file "config")
               (:file "adapters")
               (:file "terminal")
               (:file "worktree")
               (:file "execution")))
