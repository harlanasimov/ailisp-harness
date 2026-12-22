(asdf:defsystem "lisp-harness"
  :description "A Lisp-native AI agent harness built around a minimal plugin kernel."
  :version "0.1.0"
  :depends-on ("lisp-harness-platform")
  :serial t
  :pathname "src"
  :components ((:module "kernel"
                :serial t
                :components ((:file "package")
                             (:file "version")
                             (:file "protocol")
                             (:file "conditions")
                             (:file "context")
                             (:file "diagnostics")
                             (:file "effects")
                             (:file "scopes")
                             (:file "events")
                             (:file "config")
                             (:file "layered-config")
                             (:file "services")
                             (:file "typed-events")
                             (:file "versions")
                             (:file "plugin")
                             (:file "kernel")
                             (:file "kernel-events")
                             (:file "dynamic")
                             (:file "introspection")
                             (:file "loader"))))
  :in-order-to ((test-op (test-op "lisp-harness-tests"))))

;;; Load secondary system definitions from sibling ASDF files.
(eval-when (:load-toplevel :execute)
  (let* ((this-file (or *load-truename* #P"lisp-harness.asd"))
         (directory (make-pathname :name nil :type nil :defaults this-file)))
    (dolist (name '("lisp-harness-platform" "lisp-harness-config" "lisp-harness-event-registry" "lisp-harness-json" "lisp-harness-ir" "lisp-harness-transport" "lisp-harness-security" "lisp-harness-execution-core" "lisp-harness-tools" "lisp-harness-telemetry" "lisp-harness-llm" "lisp-harness-execution-adapters" "lisp-harness-attachments" "lisp-harness-providers" "lisp-harness-agent" "lisp-harness-session" "lisp-harness-persistence" "lisp-harness-agent-lifecycle" "lisp-harness-context" "lisp-harness-orchestration" "lisp-harness-control" "lisp-harness-protocols" "lisp-harness-services" "lisp-harness-integrations" "lisp-harness-builtins" "lisp-harness-runtime" "lisp-harness-management" "lisp-harness-cli" "lisp-harness-observability" "lisp-harness-plugin-example"))
      (asdf:load-asd (merge-pathnames (concatenate 'string name ".asd") directory)))))
