(in-package #:ailh-execution-core)

;;; Submit / lifecycle implementation

(defun %execution-service-resolve-profile (service request)
  (let ((profile (execution-request-profile request)))
    (cond
      (profile profile)
      ((execution-request-profile-id request)
       (or (execution-service-find-profile
            service (execution-request-profile-id request))
           (error 'execution-profile-denied
                  :profile-id (execution-request-profile-id request)
                  :operation (execution-request-operation request)
                  :reason "Requested execution profile is not registered.")))
      (t (execution-service-default-profile service)))))

(defun %execution-service-submit (service request
                                  &key security-manager security-pipeline
                                       approval-hook approval-policy
                                       approval-timeout governance-hooks
                                       audit-sink context)
  (declare (ignore context))
  (check-type service execution-service)
  (check-type request execution-request)
  (when (execution-service-closed-p service)
    (error 'execution-backend-unavailable :reason "Execution service is closed."))
  (block submit
    (let* ((request-id (execution-request-id request))
           (operation (execution-request-operation request))
           (idempotency-key (execution-request-idempotency-key request))
           (cached (and idempotency-key
                        (%execution-service-idempotency-lookup
                         service idempotency-key))))
      (when cached
        (return-from submit cached))
      (let ((token (execution-request-cancellation-token request)))
        (when (and token
                   (typep token 'ailh-platform:cancellation-token)
                   (cancellation-token-cancelled-p token))
          (return-from submit
            (%execution-service-error-result
             request (execution-request-backend-id request)
             :cancelled :execution-cancelled
             (or (cancellation-token-reason token)
                 "Execution was cancelled before submission.")))))
      (let ((deadline-seconds (%execution-request-deadline-seconds request)))
        (when (and deadline-seconds (<= deadline-seconds 0))
          (return-from submit
            (%execution-service-error-result
             request (execution-request-backend-id request)
             :timed-out :deadline-expired
             "Execution deadline expired before submission."))))
      (let* ((profile nil)
             (profile-id (execution-request-profile-id request))
             (session (make-execution-session
                       :id request-id
                       :request-id request-id
                       :backend-id (execution-request-backend-id request)
                       :profile-id profile-id
                       :profile-version (and (execution-request-profile request)
                                             (execution-profile-version
                                              (execution-request-profile request)))))
             (backend nil)
             (started-backend nil)
             (isolation-provider nil)
             (isolation-session nil)
             (isolation-plan nil)
             (limits nil)
             (effective-decision nil)
             (security-correlation-id nil)
             (security-result nil)
             (backend-request nil)
             (ledger (execution-service-usage-ledger service))
             (reservation nil)
             (ledger-committed-p nil)
             (active-registered-p nil)
             (started-time nil))
        (labels ((emit (type &key outcome reason error-code error-message extra)
                   (%execution-service-emit
                    service type
                    (%execution-event-data
                     request session profile backend
                     :isolation-session isolation-session
                     :isolation-provider isolation-provider
                     :security-correlation-id security-correlation-id
                     :outcome outcome :reason reason
                     :error-code error-code :error-message error-message
                     :extra extra)))
                 (reject (condition &key (state :rejected))
                   (when (not (execution-session-terminal-p session))
                     (handler-case
                         (if (eq (execution-session-state session) :created)
                             (progn
                               (transition-execution-state session :validating :reason "submit")
                               (when (not (eq state :failed))
                                 (transition-execution-state session state
                                                             :reason (princ-to-string condition))))
                             (when (execution-state-transition-allowed-p
                                    (execution-session-state session) state)
                               (transition-execution-state session state
                                                           :reason (princ-to-string condition))))
                       (error () nil)))
                   (emit :execution/failed
                         :outcome state
                         :reason (princ-to-string condition))
                   (error condition))
                 (cancel-requested-p ()
                   (let ((entry (%execution-service-active-entry service request-id))
                         (request-token (execution-request-cancellation-token
                                         backend-request)))
                     (or (and entry (getf entry :cancel-requested-p))
                         (and request-token
                              (typep request-token 'ailh-platform:cancellation-token)
                              (cancellation-token-cancelled-p request-token))))))
          (unwind-protect
               (progn
                 (%execution-service-session-register service session)
                 (transition-execution-state session :validating :reason "submit")
                 (emit :execution/requested :outcome :requested)
                 ;; Profile resolution and operation authorization.
                 (handler-case
                     (let ((resolved (%execution-service-resolve-profile
                                      service request)))
                       (setf profile resolved
                             (execution-session-profile-id session)
                             (and profile (execution-profile-id profile))
                             (execution-session-profile-version session)
                             (and profile (execution-profile-version profile)))
                       (unless (execution-profile-allows-operation-p
                                profile operation)
                         (error 'execution-profile-denied
                                :profile-id (and profile
                                                 (execution-profile-id profile))
                                :operation operation
                                :reason "Operation is not permitted by execution profile.")))
                   (error (condition) (reject condition)))
                 ;; Unified security authorization.
                 (handler-case
                     (multiple-value-setq (effective-decision
                                           security-correlation-id
                                           security-result)
                       (let ((existing (execution-request-security-decision request))
                             (manager (or security-manager
                                          (execution-service-security-manager service))))
                         (when (and existing
                                    (not (policy-decision-allowed-p existing)))
                           (error 'execution-security-denied
                                  :decision existing
                                  :reason (or (policy-decision-reason existing)
                                              "Security policy did not allow execution request.")))
                         (evaluate-execution-security
                          request
                          :security-manager manager
                          :security-pipeline (or security-pipeline
                                                 (execution-service-security-pipeline service))
                          :existing-decision existing
                          :approval-hook (or approval-hook
                                             (execution-service-approval-hook service))
                          :approval-policy (or approval-policy
                                               (execution-service-approval-policy service))
                          :approval-timeout (or approval-timeout
                                                (execution-service-approval-timeout service))
                          :governance-hooks (or governance-hooks
                                                (execution-service-governance-hooks service))
                          :audit-sink (or audit-sink
                                          (execution-service-audit-sink service)))))
                   (error (condition) (reject condition)))
                 (transition-execution-state session :authorized :reason "authorized")
                 (emit :execution/authorized :outcome :authorized)
                 ;; Backend selection, isolation plan, and isolation session.
                 (handler-case
                     (let* ((selected (select-execution-backend service request))
                            (started (ensure-backend-started selected))
                            (profile-request
                              (if (eq profile (execution-request-profile request))
                                  request
                                  (copy-execution-request request :profile profile)))
                            (constrained-request
                              (%execution-request-with-decision-constraints
                               profile-request effective-decision))
                            (effective-limits
                              (execution-effective-resource-limits
                               profile constrained-request))
                            (plan (prepare-execution-isolation
                                   started constrained-request effective-limits))
                            (prepared-request
                              (progn
                                (validate-execution-isolation
                                 started constrained-request plan)
                                (execution-request-with-isolation-plan
                                 constrained-request plan
                                 :profile profile
                                 :security-decision effective-decision)))
                            (isolation-profile
                              (if profile
                                  (let* ((base (execution-profile-to-isolation-profile
                                                profile))
                                         (level (or (execution-required-isolation-level
                                                     profile constrained-request)
                                                    :l0)))
                                    (if (eq level (isolation-profile-level base))
                                        base
                                        (make-isolation-profile
                                         :profile-id (isolation-profile-profile-id base)
                                         :level level
                                         :trust-level (isolation-profile-trust-level base)
                                         :tenant-id (isolation-profile-tenant-id base)
                                         :filesystem-policy
                                         (copy-tree
                                          (isolation-profile-filesystem-policy base))
                                         :process-policy
                                         (copy-tree
                                          (isolation-profile-process-policy base))
                                         :network-policy
                                         (copy-tree
                                          (isolation-profile-network-policy base))
                                         :resource-limits
                                         (copy-tree
                                          (isolation-profile-resource-limits base))
                                         :secret-policy
                                         (copy-tree
                                          (isolation-profile-secret-policy base))
                                         :audit-policy
                                         (copy-tree
                                          (isolation-profile-audit-policy base))
                                         :version (isolation-profile-version base))))
                                  (make-isolation-profile :profile-id :none
                                                          :level :l0)))
                            (provider (%execution-service-provider-for
                                       service started)))
                       (setf backend selected
                             started-backend started
                             limits effective-limits
                             isolation-plan plan
                             backend-request prepared-request
                             isolation-provider provider)
                       (setf (execution-session-backend-id session)
                             (execution-backend-id started))
                       (isolation-provider-check-profile provider isolation-profile)
                       (let ((prepared (isolation-provider-prepare
                                        provider prepared-request isolation-profile
                                        :scope nil)))
                         (unless (typep prepared 'isolation-session)
                           (error 'execution-isolation-unverified
                                  :backend-id (execution-backend-id started)
                                  :required-level (isolation-profile-level
                                                   isolation-profile)
                                  :backend-level (backend-declared-isolation-level started)
                                  :provider-id (isolation-provider-id provider)
                                  :reason "Isolation provider did not return an ISOLATION-SESSION."))
                         (setf isolation-session prepared)
                         (setf (execution-session-isolation-session-id session)
                               (isolation-session-id prepared))
                         (setf (execution-session-isolation-session-internal session)
                               prepared)
                         (isolation-provider-enforce provider prepared)
                         (unless (isolation-provider-verify provider prepared)
                           (error 'execution-isolation-unverified
                                  :backend-id (execution-backend-id started)
                                  :required-level (isolation-profile-level
                                                   isolation-profile)
                                  :backend-level (backend-declared-isolation-level started)
                                  :provider-id (isolation-provider-id provider)
                                  :reason "Isolation provider could not verify the required isolation level.")))
                       (setf backend-request
                             (execution-request-with-isolation-session
                              prepared-request isolation-session)))
                   (error (condition) (reject condition)))
                 ;; The token may have been cancelled during preparation.
                 (transition-execution-state session :queued :reason "queued")
                 (when (cancel-requested-p)
                   (transition-execution-state session :cancelled
                                               :reason "cancelled before start")
                   (let ((result
                           (%execution-service-error-result
                            request (execution-backend-id started-backend)
                            :cancelled :execution-cancelled
                            "Execution was cancelled before start.")))
                     (emit :execution/cancelled :outcome :cancelled
                           :reason "Execution was cancelled before start.")
                     (return-from submit result)))
                 (transition-execution-state session :starting :reason "starting")
                 (transition-execution-state session :running :reason "running")
                 (setf started-time (or (execution-session-started-at session)
                                        (platform-monotonic-seconds)))
                 (emit :isolation/prepared :outcome :prepared)
                 (emit :execution/started :outcome :started)
                 (setf reservation
                       (execution-usage-ledger-reserve
                        ledger (execution-backend-id started-backend)
                        :principal-id (let ((principal (execution-request-principal request)))
                                        (and principal (security-principal-id principal)))
                        :agent-id (or (execution-request-agent-id request)
                                      (getf (execution-request-metadata request) :agent-id)
                                      (let ((principal (execution-request-principal request)))
                                        (and principal (security-principal-id principal))))))
                 (setf active-registered-p t)
                 (%execution-service-register-active
                  service backend-request started-backend
                  :session session :isolation-session isolation-session)
                 (let ((token (execution-request-cancellation-token backend-request)))
                   (when (typep token 'ailh-platform:cancellation-token)
                     (cancellation-token-register-callback
                      token
                      (lambda (cancelled-token)
                        (declare (ignore cancelled-token))
                        (let ((entry (%execution-service-active-entry
                                      service request-id)))
                          (when entry
                            (with-lock ((%execution-service-lock service))
                              (let ((current (gethash request-id
                                                      (%execution-service-active-executions
                                                       service))))
                                (when current
                                  (setf (getf current :cancel-requested-p) t)
                                  (setf (gethash request-id
                                                 (%execution-service-active-executions
                                                  service))
                                        current))))
                            (handler-case
                                (execution-backend-cancel
                                 started-backend request-id
                                 :reason "Execution cancellation token cancelled.")
                              (error () nil))))))))
                 ;; Dispatch with timeout/deadline enforcement.
                 (let* ((raw-result nil)
                        (effective-timeout
                          (or (execution-request-timeout backend-request)
                              (execution-request-timeout request)))
                        (deadline-seconds
                          (%execution-request-deadline-seconds backend-request)))
                   (when (and deadline-seconds
                              (<= deadline-seconds 0))
                     (setf effective-timeout 0))
                   (handler-case
                       (cond
                         ((and effective-timeout (<= effective-timeout 0))
                          (setf raw-result
                                (%execution-service-error-result
                                 request (execution-backend-id started-backend)
                                 :timed-out :deadline-expired
                                 "Execution deadline expired before dispatch."
                                 :started-at started-time)))
                         (t
                          (setf raw-result
                                (if effective-timeout
                                    (call-with-platform-timeout
                                     effective-timeout
                                     (lambda ()
                                       (execution-backend-execute
                                        started-backend backend-request
                                        isolation-session)))
                                    (execution-backend-execute
                                     started-backend backend-request
                                     isolation-session)))))
                     (platform-timeout (condition)
                       (handler-case
                           (execution-backend-cancel
                            started-backend request-id :reason "execution timed out")
                         (error () nil))
                       (setf raw-result
                             (%execution-service-error-result
                              request (execution-backend-id started-backend)
                              :timed-out :execution-timeout
                              (format nil "Execution timed out after ~A second(s)."
                                      (platform-timeout-seconds condition))
                              :started-at started-time)))
                     (platform-cancelled (condition)
                       (handler-case
                           (execution-backend-cancel
                            started-backend request-id :reason "execution cancelled")
                         (error () nil))
                       (setf raw-result
                             (%execution-service-error-result
                              request (execution-backend-id started-backend)
                              :cancelled :execution-cancelled
                              (or (platform-cancelled-reason condition)
                                  "Execution was cancelled.")
                              :started-at started-time)))
                     (execution-cancelled (condition)
                       (setf raw-result
                             (%execution-service-error-result
                              request (execution-backend-id started-backend)
                              :cancelled :execution-cancelled
                              (or (execution-cancelled-reason condition)
                                  "Execution was cancelled.")
                              :started-at started-time)))
                     (execution-timeout (condition)
                       (setf raw-result
                             (%execution-service-error-result
                              request (execution-backend-id started-backend)
                              :timed-out :execution-timeout
                              (or (execution-timeout-reason condition)
                                  "Execution timed out.")
                              :started-at started-time)))
                     (error (condition)
                       (when (and reservation
                                  (execution-reservation-active-p reservation))
                         (handler-case
                             (progn
                               (execution-usage-ledger-commit
                                ledger reservation :usage '(:executions 1)
                                :execution-id request-id)
                               (setf ledger-committed-p t))
                           (error () nil)))
                       (%execution-service-transition-session
                        session :failed :reason (princ-to-string condition))
                       (emit :execution/failed
                             :outcome :failed
                             :reason (princ-to-string condition)
                             :error-message (princ-to-string condition))
                       (error condition)))
                   ;; A requested cancellation wins over a completed/failed raw result.
                   (when (and (cancel-requested-p)
                              (member (execution-result-status raw-result)
                                      '(:completed :failed)
                                      :test #'eq))
                     (setf raw-result
                           (copy-execution-result
                            raw-result
                            :status :cancelled
                            :error-code :execution-cancelled
                            :error-message "Execution was cancelled.")))
                   (let* ((final-status (execution-result-status raw-result))
                          (final-state
                            (%execution-service-final-state-for-status
                             final-status))
                          (event-type
                            (%execution-service-final-event-for-status
                             final-status))
                          (backend-id (execution-backend-id started-backend))
                          (metadata (execution-request-metadata request))
                          (principal (execution-request-principal request))
                          (principal-id (and principal
                                             (security-principal-id principal)))
                          (agent-id (or (execution-request-agent-id request)
                                        (getf metadata :agent-id)
                                        (getf metadata :agent)
                                        principal-id))
                          (security-audit
                            (security-audit-record-data
                             (security-decision-result-audit-record
                              security-result)))
                          (ledger-usage (execution-result-usage
                                         raw-result :include-execution t)))
                     (setf (execution-session-resource-usage session)
                           (copy-tree (execution-result-resource-usage raw-result)))
                     (when (not (execution-session-terminal-p session))
                       (if (eq final-state :indeterminate)
                           (transition-execution-state
                            session :indeterminate
                            :reason (execution-result-error-message raw-result))
                           (progn
                             (when (execution-state-transition-allowed-p
                                    (execution-session-state session) :finalizing)
                               (transition-execution-state
                                session :finalizing :reason "finalizing"))
                             (transition-execution-state
                              session final-state
                              :reason (or (execution-result-error-message raw-result)
                                          (execution-result-status raw-result))))))
                     (emit event-type
                           :outcome final-status
                           :reason (execution-result-error-message raw-result)
                           :error-code (execution-result-error-code raw-result)
                           :error-message (execution-result-error-message raw-result)
                           :extra (list :exit-code (execution-result-exit-code raw-result)))
                     (multiple-value-bind (updated-backend-usage sequence)
                         (execution-usage-ledger-commit
                          ledger reservation :usage ledger-usage
                          :execution-id (or (execution-result-execution-id
                                             raw-result)
                                            request-id))
                       (declare (ignore updated-backend-usage))
                       (setf ledger-committed-p t)
                       (execution-enforce-resource-limits
                        ledger-usage limits backend-id)
                       (let ((final-result
                               (copy-execution-result
                                raw-result
                                :metadata
                                (append
                                 (list :execution-backend-id backend-id
                                       :execution-session-id
                                       (execution-session-id session)
                                       :execution-session
                                       (execution-session-data session)
                                       :execution-isolation-session-id
                                       (and isolation-session
                                            (isolation-session-id isolation-session))
                                       :execution-isolation-session
                                       (and isolation-session
                                            (isolation-session-data isolation-session))
                                       :execution-isolation-provider-id
                                       (and isolation-provider
                                            (isolation-provider-id
                                             isolation-provider))
                                       :execution-profile-id
                                       (and profile (execution-profile-id profile))
                                       :execution-profile-version
                                       (and profile
                                            (execution-profile-version profile))
                                       :execution-agent-id agent-id
                                       :execution-usage ledger-usage
                                       :execution-usage-sequence sequence
                                       :execution-isolation-level
                                       (execution-isolation-plan-isolation-level
                                        isolation-plan)
                                       :execution-isolation
                                       (execution-isolation-plan-data isolation-plan)
                                       :security-correlation-id
                                       security-correlation-id
                                       :security-audit security-audit
                                       :idempotency-key idempotency-key)
                                 (copy-tree
                                  (execution-result-metadata raw-result))))))
                         (%execution-service-idempotency-store
                          service idempotency-key final-result)
                         (return-from submit final-result))))))
            (when active-registered-p
              (%execution-service-unregister-active service request-id))
            (when started-backend
              (handler-case
                  (execution-backend-cleanup started-backend request-id)
                (unsupported-execution-operation () nil)
                (error () nil)))
            (%execution-service-release-isolation
             isolation-provider isolation-session)
            (when (and reservation
                       (execution-reservation-active-p reservation)
                       (not ledger-committed-p))
              (handler-case
                  (execution-usage-ledger-release ledger reservation)
                (error () nil)))
            (%execution-service-bounded-sessions service)))))))

(defgeneric execution-service-submit (service request &key context)
  (:documentation "Submit REQUEST through SERVICE and return its EXECUTION-RESULT.

Runs validation, Security Manager authorization, profile resolution,
fail-closed backend selection, isolation-session creation/enforcement/
verification, quota/idempotency handling, dispatch, bounded result collection,
and cleanup. Signals structured conditions on denial/configuration failures."))

(defmethod execution-service-submit ((service execution-service) request
                                     &key context)
  (declare (ignore context))
  (%execution-service-submit service request))

(defun execution-submit-request (service request
                                 &key context scope cancellation-token deadline metadata)
  "Submit REQUEST through SERVICE, preferring the :EXECUTION/SUBMIT Effect pipeline.

When SERVICE has an attached Effect pipeline with an :EXECUTION/SUBMIT handler,
the request is submitted as a controlled Effect; otherwise the service lifecycle
runs directly. Returns the EXECUTION-RESULT."
  (check-type service execution-service)
  (check-type request execution-request)
  (let* ((pipeline (execution-service-effect-pipeline service))
         (handler (and pipeline
                       (handler-case
                           (ailh-kernel:effect-pipeline-handler
                            pipeline :execution/submit)
                         (error () nil)))))
    (if handler
        (submit-execution-effect pipeline request
                                 :context (or context
                                              (execution-request-context request))
                                 :scope scope
                                 :cancellation-token cancellation-token
                                 :deadline deadline
                                 :metadata metadata)
        (execution-service-submit service request :context context))))

(defun execution-submit (service request &key context scope cancellation-token
                                              deadline metadata)
  "Submit REQUEST through SERVICE via the Execution Service or :EXECUTION/SUBMIT Effect boundary."
  (execution-submit-request service request
                            :context context :scope scope
                            :cancellation-token cancellation-token
                            :deadline deadline :metadata metadata))

(defun execute-with-service (service request
                             &key security-manager security-pipeline
                                  approval-hook approval-policy
                                  approval-timeout governance-hooks audit-sink)
  "Route REQUEST through SERVICE, preserving legacy keyword override hooks.

Profile restrictions and unified security authorization/approval/governance are
enforced fail-closed before the backend is started or invoked. Decision
obligations are normalized into request timeout/resource constraints before
isolation planning and backend execution."
  (check-type service execution-service)
  (check-type request execution-request)
  (%execution-service-submit service request
                             :security-manager security-manager
                             :security-pipeline security-pipeline
                             :approval-hook approval-hook
                             :approval-policy approval-policy
                             :approval-timeout approval-timeout
                             :governance-hooks governance-hooks
                             :audit-sink audit-sink
                             :context (execution-request-context request)))

;;; Service-level cancellation, status, output, cleanup

(defgeneric execution-service-cancel (service execution-id &key reason context)
  (:documentation "Request cancellation of an execution managed by SERVICE."))

(defmethod execution-service-cancel ((service execution-service) execution-id
                                     &key reason context)
  (declare (ignore context))
  (check-type service execution-service)
  (let ((session (execution-service-session service execution-id))
        (entry (%execution-service-active-entry service execution-id)))
    (unless (or session entry)
      (error 'unknown-execution :execution-id execution-id
                                :reason "Unknown execution id for cancellation."))
    (if (null entry)
        nil
        (let ((backend (getf entry :backend))
              (request (getf entry :request))
              (effective-reason (or reason "Execution cancelled.")))
          (with-lock ((%execution-service-lock service))
            (let ((current (gethash execution-id
                                    (%execution-service-active-executions
                                     service))))
              (when current
                (setf (getf current :cancel-requested-p) t)
                (setf (gethash execution-id
                               (%execution-service-active-executions service))
                      current))))
          (let ((token (and request (execution-request-cancellation-token request))))
            (when (typep token 'ailh-platform:cancellation-token)
              (cancel-cancellation-token token effective-reason)))
          (execution-backend-cancel backend execution-id :reason effective-reason)))))

(defgeneric execution-service-terminate (service execution-id &key reason context)
  (:documentation "Forcefully terminate an execution managed by SERVICE."))

(defmethod execution-service-terminate ((service execution-service) execution-id
                                         &key reason context)
  (declare (ignore context))
  (check-type service execution-service)
  (let ((session (execution-service-session service execution-id))
        (entry (%execution-service-active-entry service execution-id)))
    (unless (or session entry)
      (error 'unknown-execution :execution-id execution-id
                                :reason "Unknown execution id for termination."))
    (if (null entry)
        nil
        (let ((backend (getf entry :backend))
              (request (getf entry :request))
              (effective-reason (or reason "Execution terminated.")))
          (with-lock ((%execution-service-lock service))
            (let ((current (gethash execution-id
                                    (%execution-service-active-executions
                                     service))))
              (when current
                (setf (getf current :cancel-requested-p) t
                      (getf current :terminate-requested-p) t)
                (setf (gethash execution-id
                               (%execution-service-active-executions service))
                      current))))
          (let ((token (and request (execution-request-cancellation-token request))))
            (when (typep token 'ailh-platform:cancellation-token)
              (cancel-cancellation-token token effective-reason)))
          (execution-backend-terminate backend execution-id :reason effective-reason)))))

(defgeneric execution-service-status (service execution-id &key context)
  (:documentation "Return the current execution session state, or :NOT-FOUND."))

(defmethod execution-service-status ((service execution-service) execution-id
                                     &key context)
  (declare (ignore context))
  (check-type service execution-service)
  (let ((session (execution-service-session service execution-id)))
    (if session
        (execution-session-state session)
        :not-found)))

(defgeneric execution-service-collect-output (service execution-id &key context)
  (:documentation "Collect bounded output for EXECUTION-ID from its backend."))

(defmethod execution-service-collect-output ((service execution-service)
                                             execution-id &key context)
  (declare (ignore context))
  (check-type service execution-service)
  (let* ((session (execution-service-session service execution-id))
         (entry (%execution-service-active-entry service execution-id))
         (backend (or (and entry (getf entry :backend))
                      (and session
                           (execution-session-backend-id session)
                           (execution-service-find-backend
                            service (execution-session-backend-id session))))))
    (cond
      (backend
       (handler-case
           (execution-backend-collect-output backend execution-id)
         (unsupported-execution-operation () nil)
         (error () nil)))
      ((or session entry) nil)
      (t (error 'unknown-execution :execution-id execution-id
                                   :reason "Unknown execution id for output collection.")))))

(defgeneric execution-service-cleanup (service execution-id &key context)
  (:documentation "Release backend resources for EXECUTION-ID."))

(defmethod execution-service-cleanup ((service execution-service) execution-id
                                      &key context)
  (declare (ignore context))
  (check-type service execution-service)
  (let* ((session (execution-service-session service execution-id))
         (entry (%execution-service-active-entry service execution-id))
         (backend (or (and entry (getf entry :backend))
                      (and session
                           (execution-session-backend-id session)
                           (execution-service-find-backend
                            service (execution-session-backend-id session))))))
    (cond
      (backend
       (handler-case
           (execution-backend-cleanup backend execution-id)
         (unsupported-execution-operation () nil)
         (error () nil)))
      ((or session entry) nil)
      (t (error 'unknown-execution :execution-id execution-id
                                   :reason "Unknown execution id for cleanup.")))))

;;; Close and context injection

(defun close-execution-service (service &key (dispose t))
  "Stop (and optionally dispose) all backends and mark SERVICE closed."
  (check-type service execution-service)
  (let ((backends (execution-service-backends service)))
    (dolist (backend backends)
      (handler-case
          (if dispose
              (dispose-backend backend)
              (stop-backend backend))
        (error () nil)))
    (%remove-execution-service-revocation-listener service)
    (with-lock ((%execution-service-lock service))
      (setf (execution-service-closed-p service) t))
    service))

(defun install-execution-service (context service)
  "Install SERVICE as CONTEXT's :EXECUTION-SERVICE service and return SERVICE."
  (check-type context context)
  (check-type service execution-service)
  (context-install-service context :execution-service service)
  service)

(defun context-execution-service (context)
  "Return the EXECUTION-SERVICE resolved for CONTEXT, or NIL when absent."
  (check-type context context)
  (multiple-value-bind (service found-p)
      (context-resolve-service context :execution-service)
    (and found-p service)))
