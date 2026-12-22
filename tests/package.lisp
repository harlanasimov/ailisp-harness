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
  (:documentation "FiveAM test suite package for lisp-harness.")
  (:export #:run-tests))
