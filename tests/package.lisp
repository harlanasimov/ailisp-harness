(defpackage #:lisp-harness.tests
  (:use #:cl #:fiveam)
  (:import-from #:lisp-harness.kernel
                #:<context>
                #:<kernel>
                #:<plugin>
                #:context-get
                #:context-has-p
                #:context-keys
                #:context-remove
                #:context-set
                #:duplicate-plugin
                #:invalid-kernel-state
                #:invalid-plugin-status
                #:kernel-context
                #:kernel-find-plugin
                #:kernel-plugins
                #:kernel-register-plugin
                #:kernel-running-p
                #:kernel-start
                #:kernel-state
                #:kernel-stop
                #:kernel-stop-error
                #:kernel-stop-error-errors
                #:make-context
                #:make-kernel
                #:missing-context-entry
                #:missing-context-entry-key
                #:plugin-dependency-cycle
                #:plugin-dependency-cycle-plugin-ids
                #:plugin-dependency-error
                #:plugin-dependency-error-dependency
                #:plugin-depends-on
                #:plugin-id
                #:plugin-initialize
                #:plugin-name
                #:plugin-start
                #:plugin-status
                #:plugin-stop
                #:plugin-version)
  (:import-from #:lisp-harness.plugin.example
                #:+greeting-service-key+
                #:<example-plugin>
                #:<greeting-service>
                #:example-plugin-greeting
                #:greeting-message
                #:make-example-plugin)
  (:documentation "FiveAM test suite package for lisp-harness.")
  (:export #:run-tests))
