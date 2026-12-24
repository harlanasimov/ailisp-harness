(defpackage #:ailh-plugin-hello
  (:use #:cl)
  (:import-from #:ailh-kernel
                #:context-has-p
                #:context-remove
                #:context-set
                #:event-context-event
                #:make-config-spec
                #:plugin
                #:plugin-config-spec
                #:plugin-config-value
                #:plugin-contribute
                #:plugin-dispose
                #:plugin-health
                #:plugin-initialize
                #:plugin-listen-event
                #:plugin-provide-service
                #:plugin-register-effect
                #:plugin-start
                #:plugin-stop
                #:runtime-event-data)
  (:documentation "Small reference plugin for AILisp Harness.

The HELLO plugin demonstrates the kernel plugin protocol: declarative
configuration, lifecycle hooks, context publication, reversible effects,
service registration, scoped contributions, typed event handling, health, and
disposal. It depends only on ailh-kernel and adds no core capability.")
  (:export
   #:+greet-event-type+
   #:+greeting-service-contract-version+
   #:+greeting-service-id+
   #:+greeting-service-key+
   #:format-greeting
   #:greeting-message
   #:greeting-service
   #:hello-plugin
   #:hello-plugin-greeting
   #:hello-plugin-service
   #:make-hello-plugin))
