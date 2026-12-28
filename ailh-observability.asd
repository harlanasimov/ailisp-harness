(asdf:defsystem "ailh-observability"
  :description "AILisp Harness observability event bridge, OTLP exporters, provenance/cost hooks, and future evaluation/quality extension seams."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-foundation" "ailh-kernel" "ailh-platform" "ailh-session")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/observability"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "support")
   (:file "otlp")
   (:file "telemetry")
   (:file "telemetry-bridge")
   (:file "provenance")
   (:file "cost")
   (:file "model-cost")
   (:file "plugin")
  )
)
