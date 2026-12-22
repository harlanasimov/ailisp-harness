(defpackage #:lisp-harness.tests
  (:use #:cl #:fiveam #:lisp-harness.kernel #:lisp-harness.json #:lisp-harness.config #:lisp-harness.tools
        #:lisp-harness.llm #:lisp-harness.agent #:lisp-harness.session
        #:lisp-harness.context #:lisp-harness.orchestration #:lisp-harness.control
        #:lisp-harness.providers #:lisp-harness.cli
        #:lisp-harness.integrations #:lisp-harness.observability
        #:lisp-harness.runtime #:lisp-harness.builtins
        #:lisp-harness.management #:lisp-harness.protocols
        #:lisp-harness.attachments #:lisp-harness.execution)
  (:import-from #:lisp-harness.plugin.example
                #:+greeting-service-key+
                #:<example-plugin>
                #:<greeting-service>
                #:example-plugin-greeting
                #:greeting-message
                #:make-example-plugin)
  (:import-from #:lisp-harness.platform
                #:make-fake-platform
                #:make-fake-clock
                #:with-platform
                #:platform-now
                #:platform-universal-time
                #:platform-sleep
                #:make-platform-deadline
                #:deadline-expired-p
                #:deadline-remaining
                #:fake-clock-sleeps
                #:fake-clock-advance
                #:fake-clock-now
                #:call-with-platform-timeout
                #:platform-timeout
                #:make-lock
                #:with-lock
                #:make-atomic
                #:atomic-value
                #:atomic-swap
                #:atomic-compare-and-swap
                #:make-scheduler
                #:scheduler-submit
                #:scheduler-run-once
                #:scheduler-drain
                #:scheduler-wait
                #:scheduler-stop
                #:scheduler-pending-count
                #:scheduler-worker-count
                #:scheduler-stopped-p
                #:scheduler-task-completed-p
                #:scheduler-task-result
                #:scheduler-task-error
                #:spawn-thread
                #:join-thread
                #:thread-alive-p
                #:platform-threading-supported-p
                #:fake-platform-spawn-count
                #:fake-platform-timeout-function
                #:native-platform
                #:make-platform-scheduler
                #:invalid-platform-argument
                #:platform-unavailable)
  (:import-from #:lisp-harness.event-registry
                #:<event-descriptor>
                #:event-descriptor-type
                #:event-descriptor-version
                #:event-descriptor-class-name
                #:event-descriptor-encoder
                #:event-descriptor-decoder
                #:event-descriptor-upcasters
                #:event-descriptor-metadata
                #:<event-handler>
                #:event-handler-kind
                #:event-handler-type
                #:event-handler-name
                #:event-handler-priority
                #:*event-registry*
                #:current-event-registry
                #:with-event-registry
                #:register-event-type
                #:register-event-upcaster
                #:find-event-descriptor
                #:event-registry-types
                #:event-registry-descriptor-count
                #:register-event-handler
                #:event-registry-handlers
                #:find-event-handler
                #:event-registry-handler-count
                #:encode-event-payload
                #:decode-event-payload
                #:dispatch-event-handlers
                #:call-event-handler
                #:event-registry-dump
                #:invalid-event-registry-entry
                #:unknown-event-type
                #:invalid-event-version)
  (:documentation "FiveAM test suite package for lisp-harness.")
  (:export #:run-tests))
