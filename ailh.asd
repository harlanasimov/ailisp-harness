(asdf:defsystem "ailh"
  :description "AILisp Harness product entry point."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-product")
  :in-order-to ((test-op (test-op "ailh-tests"))))

(eval-when (:load-toplevel :execute)
  (let* ((this-file (or *load-truename* #P"ailh.asd"))
         (directory (make-pathname :name nil :type nil :defaults this-file)))
    (dolist (name '("ailh-platform" "ailh-kernel" "ailh-foundation" "ailh-boot" "ailh-example" "ailh-llm" "ailh-llm-providers"
                    "ailh-content" "ailh-security" "ailh-identity" "ailh-execution-core" "ailh-tools" "ailh-execution-adapters" "ailh-builtins"
                    "ailh-agent-protocol" "ailh-agent-codec" "ailh-context" "ailh-context-bridge"
                    "ailh-persistence" "ailh-persistence-sql" "ailh-persistence-sqlite" "ailh-persistence-postgres" "ailh-recovery" "ailh-session" "ailh-workspace" "ailh-task" "ailh-memory" "ailh-agent-runtime" "ailh-orchestration" "ailh-orchestration-runtime-protocol" "ailh-orchestration-runtime" "ailh-skills" "ailh-workflow"
                    "ailh-integrations" "ailh-observability" "ailh-dsl" "ailh-management"
                    "ailh-control" "ailh-application" "ailh-services" "ailh-protocols" "ailh-cli"
                    "ailh-product" "ailh-plugin-hello" "ailh-tests"))
      (let ((asd (merge-pathnames (concatenate 'string name ".asd") directory)))
        (when (probe-file asd)
          (asdf:load-asd asd))))))
