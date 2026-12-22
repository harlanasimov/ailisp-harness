(asdf:defsystem "ailh-agent-lifecycle"
  :description "Agent definition, instance, and run lifecycle: registries, managers, middleware ordering, scheduling seams, pause/resume, checkpoints, and persistence recovery."
  :version "0.2.0"
  :depends-on ("ailh" "ailh-platform" "ailh-ir" "ailh-llm"
               "ailh-agent" "ailh-session" "ailh-persistence")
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
