(defpackage #:ailh-example
  (:use #:cl)
  (:import-from #:ailh-kernel
                #:context-resolve-service
                #:harness-error
                #:+ailisp-harness-version+
                #:plugin
                #:make-config-spec
                #:plugin-activate
                #:plugin-config-spec
                #:plugin-config-value
                #:plugin-contribute
                #:plugin-health
                #:plugin-initialize
                #:plugin-provide-service
                #:plugin-stop
                #:plugin-unload)
  (:documentation "Minimal built-in core plugin module demonstrating the protocol/model/conditions/validation/runtime/adapter template boundaries.")
  (:export
   #:example-error
   #:example-error-reason
   #:invalid-example-item
   #:example-item
   #:example-item-id
   #:example-item-label
   #:example-item-tags
   #:make-example-item
   #:validate-example-item
   #:example-adapter
   #:example-adapter-id
   #:example-item-render
   #:function-example-adapter
   #:make-function-example-adapter
   #:make-default-example-adapter
   #:example-runtime
   #:make-example-runtime
   #:example-runtime-register
   #:example-runtime-find
   #:example-runtime-render
   #:+example-service-id+
   #:+example-service-contract-version+
   #:+example-plugin-version+
   #:example-core-plugin
   #:example-core-plugin-runtime
   #:make-example-core-plugin))
