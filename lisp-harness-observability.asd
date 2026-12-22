(asdf:defsystem "lisp-harness-observability"
  :description "Optional OTLP/HTTP log/event exporter over session logs plus telemetry collector bridge."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness-event-registry"
               "lisp-harness-session" "lisp-harness-json"
               "lisp-harness-telemetry" "lisp-harness-transport")
  :pathname "src/observability"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "otlp")
               (:file "telemetry")
               (:file "telemetry-bridge")))
