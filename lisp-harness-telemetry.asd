(asdf:defsystem "lisp-harness-telemetry"
  :description "Internal telemetry model: correlation context, spans, metrics, structured logs, bounded collector, and optional exporter protocol."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness-platform")
  :pathname "src/telemetry"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "context")
               (:file "records")
               (:file "collector")))
