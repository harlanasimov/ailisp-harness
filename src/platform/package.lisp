(defpackage #:lisp-harness.platform
  (:use #:cl)
  (:documentation "Injectable platform runtime primitives: clocks, deadlines, sleepers, locks, atomics, cancellation tokens, workers/schedulers, and bounded OS operations.")
  (:export
   ;; Conditions
   #:platform-error
   #:platform-error-reason
   #:platform-timeout
   #:platform-timeout-seconds
   #:platform-cancelled
   #:platform-unavailable
   #:invalid-platform-argument
   ;; Platform and clock protocol
   #:<platform>
   #:<clock>
   #:<native-platform>
   #:<native-clock>
   #:<fake-platform>
   #:<fake-clock>
   #:make-native-platform
   #:make-fake-platform
   #:make-native-clock
   #:make-fake-clock
   #:native-platform
   #:current-platform
   #:*current-platform*
   #:with-platform
   #:call-with-platform
   #:platform-clock
   #:clock-now
   #:clock-wall-time
   #:clock-sleep
   #:fake-clock-advance
   #:fake-clock-sleeps
   #:fake-clock-now
   #:platform-now
   #:platform-monotonic-seconds
   #:platform-universal-time
   #:platform-sleep
   #:platform-threading-supported-p
   #:fake-platform-spawn-count
   #:fake-platform-timeout-function
   ;; Deadlines and timeouts
   #:<deadline>
   #:make-deadline
   #:make-platform-deadline
   #:deadline-clock
   #:deadline-expires-at
   #:deadline-expired-p
   #:deadline-remaining
   #:call-with-platform-timeout
   ;; Locks
   #:<platform-lock>
   #:make-lock
   #:call-with-platform-lock
   #:with-platform-lock
   #:with-lock
   ;; Atomics
   #:<platform-atomic>
   #:make-atomic
   #:atomic-value
   #:atomic-swap
   #:atomic-compare-and-swap
   ;; Cancellation tokens
   #:<cancellation-token>
   #:make-cancellation-token
   #:cancellation-token-cancelled-p
   #:cancellation-token-reason
   #:cancel-cancellation-token
   ;; Threads, workers, and schedulers
   #:<platform-thread>
   #:spawn-thread
   #:join-thread
   #:thread-alive-p
   #:<platform-scheduler>
   #:<scheduler-task>
   #:make-platform-scheduler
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
   ;; Process and filesystem operations
   #:platform-process-kill
   #:platform-process-alive-p
   #:platform-sync-file
   #:platform-sync-stream
   #:platform-sync-directory
   #:platform-make-private-directory
   #:platform-set-private-file-mode
   #:platform-remove-directory
   #:platform-file-kind))
