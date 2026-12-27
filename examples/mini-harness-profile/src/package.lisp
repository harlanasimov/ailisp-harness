(defpackage #:mini-harness-profile
  (:use #:cl)
  (:import-from #:ailh-kernel
                #:context-resolve-service
                #:harness-error
                #:kernel-plugins
                #:make-plugin-catalog
                #:make-plugin-descriptor
                #:plugin
                #:plugin-activate
                #:plugin-id
                #:plugin-initialize
                #:plugin-provide-service
                #:plugin-health
                #:plugin-state
                #:plugin-stop
                #:discover-plugin-descriptors)
  (:import-from #:ailh-boot
                #:activate-composition
                #:bootstrap-host
                #:bootstrap-host-active-composition
                #:bootstrap-host-context
                #:bootstrap-host-kernel
                #:bootstrap-host-state
                #:bootstrap-error-reason
                #:invalid-bootstrap-profile
                #:bootstrap-protected-service-error
                #:bootstrap-protected-service-error-category
                #:bootstrap-protected-service-error-plugin-id
                #:bootstrap-protected-service-error-required-permission
                #:bootstrap-protected-service-error-service-id
                #:bootstrap-protected-service-error-trusted-p
                #:bootstrap-shutdown
                #:composition-plugin-tree
                #:make-bootstrap-host
                #:make-composition-manager
                #:make-profile
                #:profile-id
                #:resolve-composition)
  (:documentation "Profile-driven mini-harness example on AILH-BOOT composition.

Demonstrates make-profile + composition-manager resolution/activation with
core bundles, an external plugin row (:hello) and :service-binding, :disabled
and :replace rows, plus protected-service fail-closed vs. trusted governance.")
  (:export
   #:+hello-row-id+
   #:+mini-harness-profile-id+
   #:+protected-demo-id+
   #:+protected-demo-service-id+
   #:make-mini-profile
   #:make-protected-demo-plugin
   #:mini-harness-profile-error
   #:mini-harness-profile-error-reason
   #:protected-approval-service
   #:run-app
   #:run-main-profile
   #:run-protected-service-demo))
