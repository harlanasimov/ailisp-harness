(defpackage #:mini-app
  (:use #:cl)
  (:import-from #:ailh-kernel
                #:+ailisp-harness-version+
                #:context-resolve-service
                #:diagnostics-emit
                #:kernel-context
                #:kernel-plugins
                #:kernel-register-plugin
                #:kernel-running-p
                #:kernel-start
                #:kernel-stop
                #:make-config-spec
                #:make-kernel
                #:plugin
                #:plugin-activate
                #:plugin-config-spec
                #:plugin-config-value
                #:plugin-health
                #:plugin-id
                #:plugin-initialize
                #:plugin-provide-service
                #:plugin-state
                #:plugin-stop)
  (:documentation "Minimal standalone application built directly on AILH-KERNEL.

It does not depend on the AILisp Harness bootstrap host, profiles, core plugin
catalog, or product modules: it creates a Kernel, registers one plugin, starts
the Kernel, resolves the plugin's service, and stops the Kernel.")
  (:export
   #:+echo-service-id+
   #:echo-message
   #:echo-plugin
   #:echo-service
   #:echo-service-prefix
   #:make-echo-plugin
   #:run-app))
