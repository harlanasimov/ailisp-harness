(defpackage #:ailh.plugin.example
  (:use #:cl)
  (:import-from #:ailh.kernel
                #:<plugin>
                #:+ailisp-harness-version+
                #:context-remove
                #:context-set
                #:make-config-spec
                #:plugin-config-spec
                #:plugin-config-value
                #:plugin-start
                #:plugin-stop)
  (:documentation "Example plugin for ailh.")
  (:export
   #:+greeting-service-key+
   #:<example-plugin>
   #:<greeting-service>
   #:make-example-plugin
   #:example-plugin-greeting
   #:greeting-message))
