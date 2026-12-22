(asdf:defsystem "ailh"
  :description "A Lisp-native AI agent harness built around a minimal plugin kernel."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh-platform")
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
  :in-order-to ((test-op (test-op "ailh-tests"))))

;;; Load secondary system definitions from sibling ASDF files.
(eval-when (:load-toplevel :execute)
  (let* ((this-file (or *load-truename* #P"ailh.asd"))
         (directory (make-pathname :name nil :type nil :defaults this-file)))
    (dolist (name '("ailh-platform" "ailh-config" "ailh-event-registry" "ailh-json" "ailh-ir" "ailh-transport" "ailh-security" "ailh-execution-core" "ailh-tools" "ailh-telemetry" "ailh-llm" "ailh-execution-adapters" "ailh-attachments" "ailh-providers" "ailh-agent" "ailh-session" "ailh-persistence" "ailh-agent-lifecycle" "ailh-context" "ailh-orchestration" "ailh-control" "ailh-protocols" "ailh-services" "ailh-integrations" "ailh-builtins" "ailh-runtime" "ailh-management" "ailh-cli" "ailh-observability" "ailh-plugin-example"))
      (asdf:load-asd (merge-pathnames (concatenate 'string name ".asd") directory)))))
