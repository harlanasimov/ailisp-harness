(asdf:defsystem "ailh-telemetry"
  :description "Internal telemetry model: correlation context, spans, metrics, structured logs, bounded collector, and optional exporter protocol."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh" "ailh-platform")
  :pathname "src/telemetry"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "context")
               (:file "records")
               (:file "collector")))
