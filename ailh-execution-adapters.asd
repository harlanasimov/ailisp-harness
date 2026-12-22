(asdf:defsystem "ailh-execution-adapters"
  :description "Advanced execution adapters: persistent terminal/PTY sessions, sandboxed run_code languages, browser/computer-use adapters, and workspace worktrees."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh" "ailh-config" "ailh-tools"
               "ailh-telemetry" "ailh-security"
               "ailh-execution-core")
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
