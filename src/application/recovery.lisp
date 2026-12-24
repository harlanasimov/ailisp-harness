(in-package #:ailh-application)

;;; Persistence recovery manager adapter

(defun application-run-recovery
    (session-backend &key (runtime-id "application-runtime")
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
  "Run startup recovery over SESSION-BACKEND and return the recovery report."
  (let* ((manager
           (make-recovery-manager
            :runtime-id runtime-id
            :session-backend session-backend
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
