(defpackage #:ailh-template-example
  (:use #:cl)
  (:import-from #:ailh-kernel
                #:harness-error)
  (:documentation "Minimal example module demonstrating protocol/model/conditions/validation/runtime/adapter boundaries.")
  (:export
   #:template-error
   #:template-error-reason
   #:invalid-template-item
   #:template-item
   #:template-item-id
   #:template-item-name
   #:template-item-status
   #:template-item-metadata
   #:make-template-item
   #:validate-template-item
   #:template-adapter
   #:template-adapter-id
   #:template-item-execute
   #:function-template-adapter
   #:make-function-template-adapter
   #:template-runtime
   #:make-template-runtime
   #:template-runtime-register
   #:template-runtime-find
   #:template-runtime-execute))
