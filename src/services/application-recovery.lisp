(in-package #:ailh-services)

;;; Application service startup recovery facade

(defun application-service-recovery (service &key
                                                (runtime-id "application-runtime")
                                                recovery-policy
                                                runtime-lease-store
                                                checkpoint-store
                                                definition-store
                                                reconciliation-service
                                                event-store
                                                state-repository
                                                (initialize t)
                                                (run-cycle t)
                                                now)
  "Run startup recovery over SERVICE's session backend and return the recovery report.

Optional stores and policy can be injected; when omitted the recovery manager
uses its default in-memory stores and conservative default policy."
  (application-run-recovery
   (application-service-session-backend service)
   :runtime-id runtime-id
   :recovery-policy recovery-policy
   :runtime-lease-store runtime-lease-store
   :checkpoint-store checkpoint-store
   :definition-store definition-store
   :reconciliation-service reconciliation-service
   :event-store event-store
   :state-repository state-repository
   :initialize initialize
   :run-cycle run-cycle
   :now now))
