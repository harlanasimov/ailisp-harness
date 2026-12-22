(asdf:defsystem "ailh-observability"
  :description "Optional OTLP/HTTP log/event exporter over session logs plus telemetry collector bridge."
  :version "0.1.0"
  :depends-on ("ailh" "ailh-event-registry"
               "ailh-session" "ailh-json"
               "ailh-telemetry" "ailh-transport")
  :pathname "src/observability"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "otlp")
               (:file "telemetry")
               (:file "telemetry-bridge")))
