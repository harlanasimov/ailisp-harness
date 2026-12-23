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
  (let* ((manager
           (make-recovery-manager
            :runtime-id runtime-id
            :session-backend (application-service-session-backend service)
            :runtime-lease-store runtime-lease-store
            :checkpoint-store checkpoint-store
            :definition-store definition-store
            :reconciliation-service reconciliation-service
            :event-store event-store
            :state-repository state-repository
            :recovery-policy (or recovery-policy (default-recovery-policy)))))
    (when initialize
      (initialize-recovery-manager manager :now now))
    (if run-cycle
        (run-recovery-cycle manager :now now)
        (recovery-status manager))))
