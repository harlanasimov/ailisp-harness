(defpackage #:lisp-harness.kernel
  (:use #:cl)
  (:documentation "Minimal plugin kernel: kernel registry, plugin protocol, and context.")
  (:export
   ;; Kernel
   #:<kernel>
   #:make-kernel
   #:kernel-context
   #:kernel-state
   #:kernel-running-p
   #:kernel-register-plugin
   #:kernel-find-plugin
   #:kernel-plugins
   #:kernel-start
   #:kernel-stop
   ;; Plugin protocol
   #:<plugin>
   #:plugin-id
   #:plugin-name
   #:plugin-version
   #:plugin-depends-on
   #:plugin-status
   #:plugin-initialize
   #:plugin-start
   #:plugin-stop
   ;; Context
   #:<context>
   #:make-context
   #:context-set
   #:context-get
   #:context-remove
   #:context-has-p
   #:context-keys
   ;; Conditions
   #:harness-error
   #:context-error
   #:missing-context-entry
   #:missing-context-entry-key
   #:kernel-error
   #:invalid-kernel-state
   #:invalid-kernel-state-kernel
   #:invalid-kernel-state-operation
   #:invalid-kernel-state-state
   #:duplicate-plugin
   #:duplicate-plugin-id
   #:plugin-error
   #:plugin-error-plugin
   #:invalid-plugin-status
   #:invalid-plugin-status-status
   #:invalid-plugin-status-operation
   #:invalid-plugin-status-expected
   #:plugin-dependency-error
   #:plugin-dependency-error-dependency
   #:plugin-dependency-cycle
   #:plugin-dependency-cycle-plugin-ids
   #:kernel-stop-error
   #:kernel-stop-error-errors))
