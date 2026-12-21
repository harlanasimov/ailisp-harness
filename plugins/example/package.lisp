(defpackage #:lisp-harness.plugin.example
  (:use #:cl)
  (:import-from #:lisp-harness.kernel
                #:<plugin>
                #:context-remove
                #:context-set
                #:make-config-spec
                #:plugin-config-spec
                #:plugin-config-value
                #:plugin-start
                #:plugin-stop)
  (:documentation "Example plugin for lisp-harness.")
  (:export
   #:+greeting-service-key+
   #:<example-plugin>
   #:<greeting-service>
   #:make-example-plugin
   #:example-plugin-greeting
   #:greeting-message))
