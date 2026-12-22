(asdf:defsystem "lisp-harness-agent-lifecycle"
  :description "Agent definition, instance, and run lifecycle: registries, managers, middleware ordering, scheduling seams, pause/resume, checkpoints, and persistence recovery."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness-platform" "lisp-harness-ir" "lisp-harness-llm"
               "lisp-harness-agent" "lisp-harness-session" "lisp-harness-persistence")
  :pathname "src/agent-lifecycle"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "middleware")
               (:file "scheduler")
               (:file "definition")
               (:file "registry")
               (:file "manager")
               (:file "run")))
