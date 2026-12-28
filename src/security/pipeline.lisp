(in-package #:ailh-security)

(defclass security-audit-record ()
  ((correlation-id :initarg :correlation-id
                   :reader security-audit-record-correlation-id)
   (timestamp :initarg :timestamp
              :reader security-audit-record-timestamp)
   (request-data :initarg :request-data
                 :reader security-audit-record-request-data)
   (authorization-data :initarg :authorization-data
                       :reader security-audit-record-authorization-data)
   (decision-data :initarg :decision-data
                  :reader security-audit-record-decision-data)
   (governance-results :initarg :governance-results
                       :initform nil
                       :reader security-audit-record-governance-results)
   (approval :initarg :approval
             :initform nil
             :reader security-audit-record-approval)
   (constraints :initarg :constraints
                :initform nil
                :reader security-audit-record-constraints)
   (outcome :initarg :outcome
            :reader security-audit-record-outcome)
   (reason :initarg :reason
           :initform nil
           :reader security-audit-record-reason))
  (:documentation "Single correlated audit fact produced by the security decision pipeline."))

(defun security-audit-record-data (record)
  "Return a safe property-list representation of RECORD."
  (check-type record security-audit-record)
  (let* ((approval (copy-tree (security-audit-record-approval record)))
         (status
           (cond
             ((not (getf approval :required-p)) :not-required)
             ((getf approval :approved-p) :approved)
             ((not (getf approval :resolved-p)) :pending)
             ((getf approval :timed-out-p) :timed-out)
             (t :denied))))
    (%security-redact-value
     (list :correlation-id (security-audit-record-correlation-id record)
           :timestamp (security-audit-record-timestamp record)
           :request (copy-tree (security-audit-record-request-data record))
           :authorization
           (copy-tree (security-audit-record-authorization-data record))
           :decision (copy-tree (security-audit-record-decision-data record))
           :governance-results
           (copy-tree (security-audit-record-governance-results record))
           :approval (append approval (list :status status))
           :constraints (copy-tree (security-audit-record-constraints record))
           :outcome (security-audit-record-outcome record)
           :reason (security-audit-record-reason record)))))

(defun security-audit-record-trace-data (record)
  "Return the security trace plist derived from RECORD.

Includes RFC-0023 audit trace fields from the request/decision/metadata surface
without exposing secrets; absent optional fields are NIL."
  (check-type record security-audit-record)
  (let* ((data (security-audit-record-data record))
         (request (getf data :request))
         (principal (getf request :principal))
         (attributes (and (listp principal) (getf principal :attributes)))
         (metadata (getf request :metadata))
         (decision (getf data :decision))
         (matched (getf decision :matched-rules))
         (reason (getf decision :reason))
         (tenant-policy-version (getf metadata :tenant-policy-version)))
    (list :event-id (format nil "security-audit-~A"
                            (or (getf data :correlation-id) "unknown"))
          :timestamp (getf data :timestamp)
          :tenant-id (or (getf metadata :tenant-id)
                         (and (listp attributes) (getf attributes :tenant-id)))
          :actor-principal-id (and (listp principal) (getf principal :id))
          :subject-principal-id
          (or (getf metadata :subject-principal-id)
              (getf metadata :identity-id)
              (and (listp principal) (getf principal :id)))
          :resource-id (getf request :resource)
          :action (getf request :action)
          :decision (getf decision :decision)
          :reason-codes (remove-duplicates
                         (append (if (listp matched) (copy-list matched) nil)
                                 (when reason (list reason)))
                         :test #'equal)
          :policy-versions (or (getf metadata :policy-versions)
                               (when tenant-policy-version
                                 (list (list :tenant-policy tenant-policy-version))))
          :capability-id (getf metadata :capability-id)
          :delegation-id (getf metadata :delegation-id)
          :correlation-id (getf data :correlation-id)
          :causation-id (or (getf metadata :causation-id)
                            (getf metadata :parent-run-id)
                            (getf metadata :handoff-id))
          :trace-id (or (getf metadata :trace-id)
                        (getf metadata :identity-trace-id)
                        (getf data :correlation-id))
          :revocation-epoch (or (getf metadata :revocation-epoch)
                                (getf metadata :identity-revocation-epoch))
          :source-runtime-id (or (getf metadata :source-runtime-id)
                                 (getf metadata :runtime-id))
          :outcome (getf data :outcome))))

(defclass security-decision-result ()
  ((request :initarg :request
            :reader security-decision-result-request)
   (initial-decision :initarg :initial-decision
                     :reader security-decision-result-initial-decision)
   (decision :initarg :decision
             :reader security-decision-result-decision)
   (governance-results :initarg :governance-results
                       :initform nil
                       :reader security-decision-result-governance-results)
   (approval-required-p :initarg :approval-required-p
                        :initform nil
                        :reader security-decision-result-approval-required-p)
   (approval-resolved-p :initarg :approval-resolved-p
                        :initform nil
                        :reader security-decision-result-approval-resolved-p)
   (approval-approved-p :initarg :approval-approved-p
                        :initform nil
                        :reader security-decision-result-approval-approved-p)
   (approval-reason :initarg :approval-reason
                    :initform nil
                    :reader security-decision-result-approval-reason)
   (approval-requested-p :initarg :approval-requested-p
                         :initform nil
                         :reader security-decision-result-approval-requested-p)
   (approval-timed-out-p :initarg :approval-timed-out-p
                         :initform nil
                         :reader security-decision-result-approval-timed-out-p)
   (correlation-id :initarg :correlation-id
                   :reader security-decision-result-correlation-id)
   (audit-record :initarg :audit-record
                 :reader security-decision-result-audit-record)
   (constraints :initarg :constraints
                :initform nil
                :reader security-decision-result-constraints))
  (:documentation "Final result of AUTHORIZE-SECURITY-REQUEST across authorization, governance, approval, and constraints."))

(defun security-decision-result-allowed-p (result)
  "Return true when RESULT's final decision permits execution to proceed."
  (check-type result security-decision-result)
  (policy-decision-allowed-p (security-decision-result-decision result)))

(defun security-decision-result-denied-p (result)
  "Return true when RESULT's final decision is an explicit denial."
  (check-type result security-decision-result)
  (policy-decision-denied-p (security-decision-result-decision result)))

(defun security-decision-result-constraint (result key &optional default)
  "Return constraint KEY from RESULT's merged decision obligations, or DEFAULT."
  (check-type result security-decision-result)
  (getf (security-decision-result-constraints result) key default))

(defun security-decision-result-data (result)
  "Return a safe property-list representation of RESULT."
  (check-type result security-decision-result)
  (list :request (security-request-data (security-decision-result-request result))
        :initial-decision
        (policy-decision-data (security-decision-result-initial-decision result))
        :decision (policy-decision-data (security-decision-result-decision result))
        :governance-results
        (copy-tree (security-decision-result-governance-results result))
        :approval-required-p
        (and (security-decision-result-approval-required-p result) t)
        :approval-resolved-p
        (and (security-decision-result-approval-resolved-p result) t)
        :approval-approved-p
        (and (security-decision-result-approval-approved-p result) t)
        :approval-reason (security-decision-result-approval-reason result)
        :approval-requested-p
        (and (security-decision-result-approval-requested-p result) t)
        :approval-timed-out-p
        (and (security-decision-result-approval-timed-out-p result) t)
        :correlation-id (security-decision-result-correlation-id result)
        :constraints (copy-tree (security-decision-result-constraints result))
        :audit (security-audit-record-data
                (security-decision-result-audit-record result))))

(defun security-decision-result-trace-data (result)
  "Return a safe authorization-decision trace plist for RESULT."
  (check-type result security-decision-result)
  (let ((audit (security-decision-result-audit-record result)))
    (list :correlation-id (security-decision-result-correlation-id result)
          :trace-id (getf (security-audit-record-trace-data audit) :trace-id)
          :decision (policy-decision-data
                     (security-decision-result-decision result))
          :allowed-p (and (security-decision-result-allowed-p result) t)
          :denied-p (and (security-decision-result-denied-p result) t)
          :approval-required-p
          (and (security-decision-result-approval-required-p result) t)
          :approval-approved-p
          (and (security-decision-result-approval-approved-p result) t)
          :constraints (copy-tree (security-decision-result-constraints result))
          :audit (security-audit-record-trace-data audit))))

(defclass security-decision-pipeline ()
  ((security-manager :initarg :security-manager
                     :reader security-decision-pipeline-security-manager)
   (approval-hook :initarg :approval-hook
                  :initform nil
                  :reader security-decision-pipeline-approval-hook)
   (approval-policy :initarg :approval-policy
                    :initform :ask
                    :reader security-decision-pipeline-approval-policy)
   (approval-timeout :initarg :approval-timeout
                     :initform nil
                     :reader security-decision-pipeline-approval-timeout)
   (governance-hooks :initarg :governance-hooks
                     :initform nil
                     :reader security-decision-pipeline-governance-hooks)
   (audit-sink :initarg :audit-sink
               :initform nil
               :reader security-decision-pipeline-audit-sink)
   (event-bus :initarg :event-bus
                   :initform nil
                   :accessor %security-decision-pipeline-event-bus))
  (:documentation "Single entry configuration for authorization, approval, governance hooks, and execution constraints.

Ordering: optional capability validation and optional identity/tenant/trust
inputs prepared by callers -> SECURITY-MANAGER policy authorization -> ordered
SECURITY-GOVERNANCE-HOOK evaluation -> SECURITY-APPROVAL-HOOK resolution ->
merged obligations and correlated audit. RFC-0023 layers attach before/within
request, capability, and policy inputs; RFC-0024 layers attach through
governance/approval hooks and audit sinks. Authorization and governance remain
separate decisions, and execution adapters receive only the final result."))

(defun %validate-security-pipeline-options
    (security-manager approval-hook approval-policy approval-timeout
     governance-hooks audit-sink event-bus)
  (cond
    ((null security-manager)
     (error 'security-manager-missing))
    ((not (typep security-manager 'security-manager))
     (error 'invalid-security-pipeline
            :reason (format nil "Security manager must be a SECURITY-MANAGER, got ~S."
                            security-manager))))
  (unless (member approval-policy '(:ask :never :defer) :test #'eq)
    (error 'invalid-security-pipeline
           :reason (format nil "Approval policy must be :ASK, :NEVER, or :DEFER, got ~S."
                           approval-policy)))
  (unless (or (null approval-timeout)
              (and (realp approval-timeout) (plusp approval-timeout)))
    (error 'invalid-security-pipeline
           :reason (format nil "Approval timeout must be NIL or a positive real, got ~S."
                           approval-timeout)))
  (when (and event-bus (not (typep event-bus 'event-bus)))
    (error 'invalid-security-pipeline
           :reason (format nil "Security pipeline event bus must be NIL or an EVENT-BUS, got ~S."
                           event-bus)))
  (let ((callable-sink (and audit-sink (%security-hook-callable audit-sink))))
    (when (and audit-sink (null callable-sink))
      (error 'invalid-security-pipeline
             :reason (format nil "Audit sink must be NIL, a function, or an fbound symbol, got ~S."
                             audit-sink)))
    (values (normalize-security-approval-hook approval-hook)
            approval-policy
            approval-timeout
            (normalize-security-governance-hooks (or governance-hooks '()))
            callable-sink
            event-bus)))

(defun make-security-decision-pipeline (&key security-manager approval-hook
                                            (approval-policy :ask)
                                            approval-timeout governance-hooks
                                            audit-sink event-bus)
  "Create a validated SECURITY-DECISION-PIPELINE with explicit SECURITY-MANAGER.

Signals SECURITY-MANAGER-MISSING when SECURITY-MANAGER is omitted.
APPROVAL-POLICY is :ASK (invoke APPROVAL-HOOK), :NEVER (deny without asking),
or :DEFER (return an unresolved approval decision for durable waiters such as
workflow approval activities). APPROVAL-TIMEOUT bounds approval hook invocation
when non-NIL.

This is the low-level standalone embedding constructor; runtime consumers build
pipelines through SECURITY-DECISION-PIPELINE-FOR-CONTEXT or a
SECURITY-PIPELINE-SERVICE so event bus, audit sink, and governance/approval
defaults are injected centrally."
  (multiple-value-bind (normalized-hook normalized-policy normalized-timeout
                        normalized-governance callable-sink normalized-bus)
      (%validate-security-pipeline-options
       security-manager approval-hook approval-policy approval-timeout
       governance-hooks audit-sink event-bus)
    (make-instance 'security-decision-pipeline
                   :security-manager security-manager
                   :approval-hook normalized-hook
                   :approval-policy normalized-policy
                   :approval-timeout normalized-timeout
                   :governance-hooks normalized-governance
                   :audit-sink callable-sink
                   :event-bus normalized-bus)))

(defclass security-pipeline-service ()
  ((security-manager :initarg :security-manager
                     :reader security-pipeline-service-security-manager)
   (event-bus :initarg :event-bus
              :initform nil
              :accessor %security-pipeline-service-event-bus)
   (audit-sink :initarg :audit-sink
               :initform nil
               :reader security-pipeline-service-audit-sink)
   (approval-hook :initarg :approval-hook
                  :initform nil
                  :reader security-pipeline-service-approval-hook)
   (approval-policy :initarg :approval-policy
                    :initform :ask
                    :reader security-pipeline-service-approval-policy)
   (approval-timeout :initarg :approval-timeout
                     :initform nil
                     :reader security-pipeline-service-approval-timeout)
   (governance-hooks :initarg :governance-hooks
                     :initform nil
                     :reader security-pipeline-service-governance-hooks))
  (:documentation "Reusable provider of security decision pipeline configuration.

Owns the injected security manager, event bus, audit sink, and default
governance/approval settings. Consumers build per-request pipelines through
SECURITY-PIPELINE-SERVICE-MAKE-PIPELINE or
SECURITY-DECISION-PIPELINE-FOR-CONTEXT instead of assembling dependencies."))

(defun make-security-pipeline-service
    (&key security-manager event-bus audit-sink approval-hook
          (approval-policy :ask) approval-timeout governance-hooks)
  "Create a validated SECURITY-PIPELINE-SERVICE with injected defaults."
  (multiple-value-bind (normalized-hook normalized-policy normalized-timeout
                        normalized-governance callable-sink normalized-bus)
      (%validate-security-pipeline-options
       security-manager approval-hook approval-policy approval-timeout
       governance-hooks audit-sink event-bus)
    (make-instance 'security-pipeline-service
                   :security-manager security-manager
                   :event-bus normalized-bus
                   :audit-sink callable-sink
                   :approval-hook normalized-hook
                   :approval-policy normalized-policy
                   :approval-timeout normalized-timeout
                   :governance-hooks normalized-governance)))

(defun security-pipeline-service-event-bus (service)
  "Return SERVICE's injected event bus, if any."
  (check-type service security-pipeline-service)
  (%security-pipeline-service-event-bus service))

(defun security-pipeline-service-make-pipeline
    (service &key
               (approval-hook nil approval-hook-supplied-p)
               (approval-policy nil approval-policy-supplied-p)
               (approval-timeout nil approval-timeout-supplied-p)
               (governance-hooks nil governance-hooks-supplied-p)
               (audit-sink nil audit-sink-supplied-p))
  "Build a SECURITY-DECISION-PIPELINE from SERVICE with request overrides.

The security manager and event bus always come from SERVICE; audit sink,
approval settings, and governance hooks default to SERVICE values. Request
governance hooks are appended to SERVICE governance hooks."
  (check-type service security-pipeline-service)
  (make-security-decision-pipeline
   :security-manager (security-pipeline-service-security-manager service)
   :event-bus (security-pipeline-service-event-bus service)
   :approval-hook (if approval-hook-supplied-p
                       approval-hook
                       (security-pipeline-service-approval-hook service))
   :approval-policy (if approval-policy-supplied-p
                         approval-policy
                         (security-pipeline-service-approval-policy service))
   :approval-timeout (if approval-timeout-supplied-p
                          approval-timeout
                          (security-pipeline-service-approval-timeout service))
   :governance-hooks
   (append (copy-list (security-pipeline-service-governance-hooks service))
           (if governance-hooks-supplied-p
               (copy-list governance-hooks)
               '()))
   :audit-sink (if audit-sink-supplied-p
                   audit-sink
                   (security-pipeline-service-audit-sink service))))

(defun security-pipeline-service-for-manager (manager)
  "Return MANAGER's attached SECURITY-PIPELINE-SERVICE, creating a standalone one if absent."
  (check-type manager security-manager)
  (let ((service (%security-manager-pipeline-service manager)))
    (cond
      (service
       (when (and (null (security-pipeline-service-event-bus service))
                  (%security-manager-event-bus manager))
         (setf (%security-pipeline-service-event-bus service)
               (%security-manager-event-bus manager)))
       service)
      (t
       (setf (%security-manager-pipeline-service manager)
             (make-security-pipeline-service
              :security-manager manager
              :event-bus (%security-manager-event-bus manager)))))))

(defun %context-security-pipeline-service (context)
  (when context
    (check-type context context)
    (multiple-value-bind (service found-p)
        (context-resolve-service context :security-pipeline)
      (when found-p
        (unless (typep service 'security-pipeline-service)
          (error 'invalid-security-pipeline
                 :reason (format nil "Context :SECURITY-PIPELINE service must be a SECURITY-PIPELINE-SERVICE, got ~S."
                                 service)))
        service))))

(defun security-pipeline-service-for-context (context &key security-manager)
  "Return the SECURITY-PIPELINE-SERVICE for CONTEXT or SECURITY-MANAGER.

When CONTEXT publishes :SECURITY-PIPELINE and it matches SECURITY-MANAGER (or
no explicit manager is supplied), the published service is used. Otherwise a
manager-owned service is resolved. Signals SECURITY-MANAGER-MISSING when neither
service nor manager is available."
  (let ((service (%context-security-pipeline-service context)))
    (cond
      ((and service
            (or (null security-manager)
                (eq security-manager
                    (security-pipeline-service-security-manager service))))
       service)
      ((or security-manager context)
       (security-pipeline-service-for-manager
        (or security-manager
            (context-security-manager context))))
      (t
       (error 'security-manager-missing)))))

(defun security-decision-pipeline-for-context
    (context &key security-manager security-pipeline
                  (approval-hook nil approval-hook-supplied-p)
                  (approval-policy nil approval-policy-supplied-p)
                  (approval-timeout nil approval-timeout-supplied-p)
                  (governance-hooks nil governance-hooks-supplied-p)
                  (audit-sink nil audit-sink-supplied-p))
  "Build a SECURITY-DECISION-PIPELINE from the context/manager security pipeline service.

Runtime entry points call this instead of constructing pipelines directly so
the service injects the security manager, event bus, audit sink, and configured
governance/approval defaults. Explicit keyword overrides are supplied only for
request-specific behavior."
  (let ((service (or security-pipeline
                     (security-pipeline-service-for-context
                      context :security-manager security-manager))))
    (unless (typep service 'security-pipeline-service)
      (error 'invalid-security-pipeline
             :reason (format nil "Security pipeline override must be a SECURITY-PIPELINE-SERVICE, got ~S."
                             service)))
    (apply #'security-pipeline-service-make-pipeline service
           (append
            (when approval-hook-supplied-p
              (list :approval-hook approval-hook))
            (when approval-policy-supplied-p
              (list :approval-policy approval-policy))
            (when approval-timeout-supplied-p
              (list :approval-timeout approval-timeout))
            (when governance-hooks-supplied-p
              (list :governance-hooks governance-hooks))
            (when audit-sink-supplied-p
              (list :audit-sink audit-sink))))))

(defun %security-decision-non-empty-string-p (value)
  (and (stringp value) (plusp (length value))))

(defun %normalize-security-correlation-id (value)
  (cond
    ((null value) nil)
    ((%security-decision-non-empty-string-p value) value)
    ((and (symbolp value) value) (symbol-name value))
    (t
     (error 'invalid-security-pipeline
            :reason (format nil "Correlation id must be NIL, a non-nil symbol, or a non-empty string, got ~S."
                            value)))))

(defun %security-safe-correlation-value (value)
  (cond
    ((or (null value)
         (symbolp value)
         (numberp value)
         (characterp value)
         (stringp value))
     value)
    ((consp value)
     (cons (%security-safe-correlation-value (car value))
           (%security-safe-correlation-value (cdr value))))
    ((vectorp value)
     (map 'list #'%security-safe-correlation-value value))
    (t
     (list :object (type-of value)))))

(defun %security-correlation-digest (value)
  (let ((*print-readably* nil)
        (*print-pretty* nil)
        (*print-circle* nil)
        (*print-length* nil)
        (*print-level* nil))
    (format nil "~16,'0X"
            (let ((hash #xcbf29ce484222325)
                  (prime #x100000001b3)
                  (mask #xffffffffffffffff))
              (loop for character across
                    (prin1-to-string (%security-safe-correlation-value value))
                    do (setf hash
                             (logand mask (logxor hash (char-code character)))
                             hash
                             (logand mask (* hash prime))))
              hash))))

(defun %derive-security-correlation-id (request provided)
  (or (%normalize-security-correlation-id provided)
      (let ((metadata (security-request-metadata request)))
        (or (%normalize-security-correlation-id
             (getf metadata :correlation-id))
            (format nil "sec-~A"
                    (%security-correlation-digest
                     (list (security-request-data request)
                           (getf metadata :session-id)
                           (getf metadata :task-id)
                           (getf metadata :agent-id)
                           (getf metadata :run-id)
                           (getf metadata :tool-call-id))))))))

(defun %coerce-governance-decision (value hook-id)
  (cond
    ((null value) nil)
    ((eq value t)
     (make-policy-decision
      :decision :allow
      :reason "Allowed by governance hook."
      :matched-rules (list hook-id)))
    ((typep value 'policy-decision) value)
    ((and (listp value)
          (handler-case (progn (length value) t)
            (type-error () nil)))
     (%coerce-policy-decision value hook-id))
    (t
     (error 'invalid-policy-decision
            :reason (format nil "Governance hook ~S returned ~S, expected NIL, T, a POLICY-DECISION, or a decision plist."
                            hook-id value)))))

(defun %governance-result-entry (hook-id decision)
  (if decision
      (list :hook-id hook-id
            :decision (policy-decision-decision decision)
            :reason (policy-decision-reason decision)
            :matched-rules (copy-list (policy-decision-matched-rules decision))
            :obligations (copy-tree (policy-decision-obligations decision))
            :audit-level (policy-decision-audit-level decision))
      (list :hook-id hook-id
            :decision :allow
            :reason nil
            :matched-rules nil
            :obligations nil
            :audit-level :none)))

(defun %promote-decision-to-require-approval (decision)
  (make-policy-decision
   :decision :require-approval
   :reason (or (policy-decision-reason decision)
               "Request requires independent approval.")
   :matched-rules (copy-list (policy-decision-matched-rules decision))
   :obligations (policy-decision-obligations decision)
   :approval-required-p t
   :audit-level (policy-decision-audit-level decision)))

(defun %approved-policy-decision (decision)
  (make-policy-decision
   :decision (if (policy-decision-obligations decision)
                 :allow-with-constraints
                 :allow)
   :reason (policy-decision-reason decision)
   :matched-rules (copy-list (policy-decision-matched-rules decision))
   :obligations (policy-decision-obligations decision)
   :approval-required-p t
   :audit-level (policy-decision-audit-level decision)))

(defun %approval-denied-policy-decision (decision reason)
  (make-policy-decision
   :decision :deny
   :reason reason
   :matched-rules (copy-list (policy-decision-matched-rules decision))
   :obligations (policy-decision-obligations decision)
   :approval-required-p t
   :audit-level (policy-decision-audit-level decision)))

(defun %invoke-security-approval-hook (hook approval-request timeout)
  (let ((timed-out-p nil))
    (multiple-value-bind (approved reason)
        (handler-case
            (if timeout
                (call-with-platform-timeout
                 timeout
                 (lambda ()
                   (request-security-approval hook approval-request)))
                (request-security-approval hook approval-request))
          (platform-timeout ()
            (setf timed-out-p t)
            (values nil "Approval request timed out."))
          (error (condition)
            (values nil (format nil "Approval hook failed: ~A" condition))))
      (values (and approved t)
              (cond
                ((stringp reason) reason)
                ((null reason)
                 (if approved nil "Approval hook denied the request."))
                (t (princ-to-string reason)))
              timed-out-p))))

(defun %normalize-approval-chain-result (value)
  (unless (and (listp value)
               (handler-case (progn (length value) t)
                 (type-error () nil))
               (%proper-plist-p value))
    (error 'invalid-security-pipeline
           :reason (format nil "Approval event chain returned ~S, expected a plist (:approved-p ... :reason ... :timed-out-p ...)."
                           value)))
  (let ((approved-p (getf value :approved-p))
        (reason (getf value :reason))
        (timed-out-p (getf value :timed-out-p)))
    (unless (member approved-p '(t nil) :test #'eq)
      (error 'invalid-security-pipeline
             :reason "Approval event chain :APPROVED-P must be T or NIL."))
    (unless (or (null reason) (stringp reason))
      (error 'invalid-security-pipeline
             :reason "Approval event chain :REASON must be NIL or a string."))
    (unless (member timed-out-p '(t nil) :test #'eq)
      (error 'invalid-security-pipeline
             :reason "Approval event chain :TIMED-OUT-P must be T or NIL."))
    (values (and approved-p t) reason (and timed-out-p t))))

(defun %resolve-security-approval (pipeline hook request timeout correlation-id)
  (let ((registry (%security-decision-pipeline-event-bus pipeline)))
    (if (null registry)
        (%invoke-security-approval-hook hook request timeout)
        (handler-case
            (let* ((event (make-runtime-event
                           +security-approval-event-type+
                           :data (list :correlation-id correlation-id
                                       :request request
                                       :metadata
                                       (security-approval-request-metadata request)
                                       :decision
                                       (security-approval-request-decision request))))
                   (context
                     (dispatch-event
                      registry event
                      :mode :cascade
                      :value request
                      :continuation
                      (lambda ()
                        (multiple-value-bind (approved reason timed-out-p)
                            (%invoke-security-approval-hook hook request timeout)
                          (list :approved-p approved
                                :reason reason
                                :timed-out-p timed-out-p))))))
              (%normalize-approval-chain-result
               (event-context-value context)))
          (error (condition)
            (values nil
                    (format nil "Approval event chain failed: ~A" condition)
                    nil))))))

(defun %make-decision-audit-record (request correlation-id initial final
                                    governance-results approval constraints
                                    outcome reason)
  (make-instance 'security-audit-record
                 :correlation-id correlation-id
                 :timestamp (platform-universal-time)
                 :request-data
                 (%security-safe-correlation-value
                  (security-request-data request))
                 :authorization-data (policy-decision-data initial)
                 :decision-data (policy-decision-data final)
                 :governance-results (copy-tree governance-results)
                 :approval (copy-tree approval)
                 :constraints (copy-tree constraints)
                 :outcome outcome
                 :reason reason))

(defun %make-decision-result (pipeline request initial final governance-results
                                       approval-required-p approval-resolved-p
                                       approval-approved-p approval-reason
                                       approval-requested-p approval-timed-out-p
                                       correlation-id outcome approval)
  (let* ((constraints (copy-tree (policy-decision-obligations final)))
         (reason (policy-decision-reason final))
         (audit-record
           (%make-decision-audit-record
            request correlation-id initial final governance-results
            approval constraints outcome reason))
         (sink (security-decision-pipeline-audit-sink pipeline)))
    (when sink
      (funcall sink audit-record))
    (make-instance 'security-decision-result
                   :request request
                   :initial-decision initial
                   :decision final
                   :governance-results (copy-tree governance-results)
                   :approval-required-p (and approval-required-p t)
                   :approval-resolved-p (and approval-resolved-p t)
                   :approval-approved-p (and approval-approved-p t)
                   :approval-reason approval-reason
                   :approval-requested-p (and approval-requested-p t)
                   :approval-timed-out-p (and approval-timed-out-p t)
                   :correlation-id correlation-id
                   :audit-record audit-record
                   :constraints constraints)))

(defun %decision-outcome (final approval-required-p approval-resolved-p)
  (cond
    ((policy-decision-allowed-p final) :allowed)
    ((and approval-required-p (not approval-resolved-p)) :pending-approval)
    (t :denied)))

(defun %validate-resolved-approval (value)
  (when value
    (unless (and (listp value)
                 (handler-case (progn (length value) t)
                   (type-error () nil))
                 (%proper-plist-p value))
      (error 'invalid-security-pipeline
             :reason (format nil "Resolved approval must be NIL or a proper plist, got ~S."
                             value)))
    (unless (member (getf value :approved-p) '(t nil) :test #'eq)
      (error 'invalid-security-pipeline
             :reason "Resolved approval :APPROVED-P must be T or NIL."))
    (unless (or (null (getf value :reason))
                (stringp (getf value :reason)))
      (error 'invalid-security-pipeline
             :reason "Resolved approval :REASON must be NIL or a string.")))
  value)

(defgeneric authorize-security-request (pipeline request
                                         &key capability-token capability-context
                                              existing-decision resolved-approval
                                              force-approval-p correlation-id
                                              after-authorization)
  (:documentation "Authorize REQUEST through PIPELINE as the single security entry.

Performs optional capability validation, policy authorization, governance hooks,
approval resolution, constraint collection, and correlated audit emission. The
returned SECURITY-DECISION-RESULT always carries a final POLICY-DECISION and
SECURITY-AUDIT-RECORD. FORCE-APPROVAL-P promotes an otherwise allowed decision
to :REQUIRE-APPROVAL (for example workflow approval gates). Capability
validation errors retain their structured conditions; approval hook
errors/timeouts and governance failures fail closed.

RFC-0023 identity/tenant/trust providers and RFC-0024 governance/oversight
systems must attach through request/capability inputs, policy callbacks,
governance hooks, approval hooks, or audit sinks around this entry; they must
not bypass it or add policy evaluation inside execution adapters or backends."))

(defmethod authorize-security-request ((pipeline security-decision-pipeline)
                                       (request security-request)
                                       &key capability-token capability-context
                                         existing-decision resolved-approval
                                         force-approval-p correlation-id
                                         after-authorization)
  (check-type request security-request)
  (when (and existing-decision
             (not (typep existing-decision 'policy-decision)))
    (error 'invalid-security-pipeline
           :reason (format nil "Existing decision must be NIL or a POLICY-DECISION, got ~S."
                           existing-decision)))
  (%validate-resolved-approval resolved-approval)
  (let* ((manager (security-decision-pipeline-security-manager pipeline))
         (effective-correlation-id
           (%derive-security-correlation-id request correlation-id)))
    (when capability-token
      (validate-capability manager capability-token
                           (security-request-principal request)
                           (security-request-resource request)
                           (security-request-action request)
                           :context capability-context
                           :require-registered t))
    (let* ((evaluated (evaluate-policy manager request))
           (initial (if existing-decision
                        (combine-policy-decisions
                         (list existing-decision evaluated))
                        evaluated))
           (current initial)
           (governance-results '()))
      (if (policy-decision-denied-p initial)
          (%make-decision-result
           pipeline request initial current nil
           (policy-decision-approval-required-p initial)
           nil nil nil nil nil effective-correlation-id
           :denied
           (list :required-p (and (policy-decision-approval-required-p initial) t)
                 :requested-p nil
                 :resolved-p nil
                 :approved-p nil
                 :reason nil
                 :timed-out-p nil))
          (progn
            (when after-authorization
              (funcall after-authorization
                       (list :pipeline pipeline
                             :request request
                             :decision current
                             :context (security-request-context request)
                             :metadata (security-request-metadata request)
                             :correlation-id effective-correlation-id)))
            (handler-case
                (dolist (hook (security-decision-pipeline-governance-hooks pipeline))
                  (let* ((hook-id (security-governance-hook-id hook))
                         (value (apply-security-governance-hook
                                 hook request current
                                 :context (security-request-context request)
                                 :metadata (security-request-metadata request)
                                 :correlation-id effective-correlation-id))
                         (decision (%coerce-governance-decision value hook-id)))
                    (push (%governance-result-entry hook-id decision)
                          governance-results)
                    (when decision
                      (setf current
                            (combine-policy-decisions
                             (list current decision))))
                    (when (policy-decision-denied-p current)
                      (return))))
              (error (condition)
                (let ((audit-record
                        (%make-decision-audit-record
                         request effective-correlation-id initial current
                         (nreverse governance-results)
                         (list :required-p nil :requested-p nil
                               :resolved-p nil :approved-p nil
                               :reason (princ-to-string condition)
                               :timed-out-p nil)
                         (policy-decision-obligations current)
                         :error
                         (princ-to-string condition)))
                      (sink (security-decision-pipeline-audit-sink pipeline)))
                  (when sink
                    (funcall sink audit-record))
                  (error condition))))
            (setf governance-results (nreverse governance-results))
            (let* ((approval-required-p
                     (and (not (policy-decision-denied-p current))
                          (or (and force-approval-p t)
                              (policy-decision-approval-required-p current)))))
              (when (and force-approval-p
                         (not (policy-decision-denied-p current))
                         (not (policy-decision-approval-required-p current)))
                (setf current (%promote-decision-to-require-approval current)))
              (cond
                ((policy-decision-denied-p current)
                 (%make-decision-result
                  pipeline request initial current governance-results
                  approval-required-p nil nil nil nil nil
                  effective-correlation-id :denied
                  (list :required-p approval-required-p
                        :requested-p nil
                        :resolved-p nil
                        :approved-p nil
                        :reason nil
                        :timed-out-p nil)))
                ((not approval-required-p)
                 (%make-decision-result
                  pipeline request initial current governance-results
                  nil nil nil nil nil nil
                  effective-correlation-id :allowed
                  (list :required-p nil :requested-p nil
                        :resolved-p nil :approved-p nil
                        :reason nil :timed-out-p nil)))
                (resolved-approval
                 (let* ((approved-p (and (getf resolved-approval :approved-p) t))
                        (reason (getf resolved-approval :reason))
                        (final (if approved-p
                                   (%approved-policy-decision current)
                                   (%approval-denied-policy-decision
                                    current
                                    (or reason "Approval denied.")))))
                   (%make-decision-result
                    pipeline request initial final governance-results
                    t t approved-p reason nil nil effective-correlation-id
                    (if approved-p :allowed :denied)
                    (list :required-p t
                          :requested-p nil
                          :resolved-p t
                          :approved-p approved-p
                          :reason reason
                          :timed-out-p nil))))
                ((eq (security-decision-pipeline-approval-policy pipeline) :defer)
                 (%make-decision-result
                  pipeline request initial current governance-results
                  t nil nil nil nil nil
                  effective-correlation-id :pending-approval
                  (list :required-p t
                        :requested-p nil
                        :resolved-p nil
                        :approved-p nil
                        :reason nil
                        :timed-out-p nil)))
                ((eq (security-decision-pipeline-approval-policy pipeline) :never)
                 (let ((reason "Approval policy :NEVER denied the request without asking."))
                   (%make-decision-result
                    pipeline request initial
                    (%approval-denied-policy-decision current reason)
                    governance-results t t nil reason nil nil
                    effective-correlation-id :denied
                    (list :required-p t
                          :requested-p nil
                          :resolved-p t
                          :approved-p nil
                          :reason reason
                          :timed-out-p nil))))
                (t
                 (let ((hook (security-decision-pipeline-approval-hook pipeline)))
                   (if (null hook)
                       (let ((reason "Approval is required but no approval hook is configured."))
                         (%make-decision-result
                          pipeline request initial
                          (%approval-denied-policy-decision current reason)
                          governance-results t t nil reason nil nil
                          effective-correlation-id :denied
                          (list :required-p t
                                :requested-p nil
                                :resolved-p t
                                :approved-p nil
                                :reason reason
                                :timed-out-p nil)))
                       (let ((approval-request
                               (make-security-approval-request
                                :request request
                                :decision current
                                :context (security-request-context request)
                                :metadata (security-request-metadata request)
                                :correlation-id effective-correlation-id)))
                         (multiple-value-bind (approved-p reason timed-out-p)
                             (%resolve-security-approval
                              pipeline hook approval-request
                              (security-decision-pipeline-approval-timeout pipeline)
                              effective-correlation-id)
                           (let ((final
                                   (if approved-p
                                       (%approved-policy-decision current)
                                       (%approval-denied-policy-decision
                                        current
                                        (or reason "Approval denied.")))))
                             (%make-decision-result
                              pipeline request initial final governance-results
                              t t approved-p reason t timed-out-p
                              effective-correlation-id
                              (if approved-p :allowed :denied)
                              (list :required-p t
                                    :requested-p t
                                    :resolved-p t
                                    :approved-p approved-p
                                    :reason reason
                                    :timed-out-p timed-out-p)))))))))))))))
