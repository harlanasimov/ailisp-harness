(defpackage #:lisp-harness.observability
  (:use #:cl)
  (:import-from #:lisp-harness.kernel
                #:harness-error
                #:+lisp-harness-version+)
  (:import-from #:lisp-harness.session
                #:<session-log>
                #:<session-handle>
                #:session-log-events
                #:session-handle-log
                #:session-handle-id
                #:encode-session-event
                #:session-event-type
                #:session-event-sequence
                #:session-event-turn
                #:session-event-step)
  (:import-from #:lisp-harness.json
                #:make-json-object
                #:make-json-array
                #:json-encode)
  (:import-from #:lisp-harness.transport
                #:<http-transport>
                #:<curl-http-transport>
                #:make-curl-http-transport
                #:http-transport-send
                #:make-http-request
                #:<http-response>
                #:http-response-status
                #:http-response-body
                #:http-transport-error)
  (:import-from #:lisp-harness.event-registry
                #:current-event-registry
                #:register-event-handler
                #:call-event-handler
                #:find-event-handler
                #:dispatch-event-handlers)
  (:import-from #:lisp-harness.telemetry
                #:<telemetry-span>
                #:telemetry-span-data
                #:<telemetry-metric>
                #:telemetry-metric-data
                #:<telemetry-log>
                #:telemetry-log-data
                #:initialize-telemetry-exporter
                #:export-telemetry-spans
                #:export-telemetry-metrics
                #:export-telemetry-logs
                #:telemetry-exporter-health
                #:dispose-telemetry-exporter)
  (:documentation "Optional OTLP/HTTP log/event exporter; session logs remain the primary durable record.")
  (:export
   #:observability-error
   #:observability-error-reason
   #:invalid-otlp-config
   #:otlp-export-error
   #:otlp-export-error-status
   #:<otlp-exporter>
   #:make-otlp-exporter
   #:otlp-exporter-endpoint
   #:otlp-exporter-service-name
   #:otlp-exporter-scope-name
   #:otlp-exporter-service-version
   #:otlp-exporter-timeout
   #:otlp-exporter-max-records-per-request
   #:otlp-exporter-transport
   #:otlp-exporter-traces-endpoint
   #:otlp-exporter-metrics-endpoint
   #:otlp-log-payload
   #:otlp-export-events
   #:otlp-export-session-log
   #:otlp-export-session-handle
   #:otlp-trace-payload
   #:otlp-metrics-payload
   #:session-telemetry-summary
   #:otlp-export-traces
   #:otlp-export-metrics
   #:otlp-export-session-traces
   #:otlp-export-session-metrics
   #:otlp-export-session-handle-traces
   #:otlp-export-session-handle-metrics
   #:<otlp-telemetry-exporter>
   #:make-otlp-telemetry-exporter
   #:otlp-telemetry-exporter-exporter
   #:otlp-telemetry-span-payload
   #:otlp-telemetry-metrics-payload
   #:otlp-telemetry-logs-payload
   #:otlp-export-collected-spans
   #:otlp-export-collected-metrics
   #:otlp-export-collected-logs))
