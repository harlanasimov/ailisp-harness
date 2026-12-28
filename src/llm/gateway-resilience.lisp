(in-package #:ailh-llm)

;;; Gateway policy, health, idempotency, and request-target integration helpers

(defun %gateway-resilience-registry (gateway)
  (or (model-gateway-provider-registry gateway)
      (let ((context (model-gateway-context gateway)))
        (if context
            (context-provider-registry context)
            (error 'provider-registry-missing)))))

(defun gateway-find-provider (gateway provider-id)
  "Return the provider for PROVIDER-ID registered on GATEWAY, or NIL."
  (let ((registry (%gateway-resilience-registry gateway)))
    (and registry provider-id
         (handler-case (provider-registry-find registry provider-id)
           (error () nil)))))

(defun gateway-model-alias (gateway reference)
  "Resolve REFERENCE through GATEWAY model aliases or its router aliases."
  (let ((router (model-gateway-router gateway)))
    (or (resolve-model-alias (model-gateway-model-aliases gateway) reference)
        (and router
             (or (resolve-model-alias (router-aliases router) reference)
                 (and (listp (router-configuration router))
                      (resolve-model-alias
                       (getf (router-configuration router) :aliases)
                       reference)))))))

(defun gateway-request-with-model (request model)
  "Return REQUEST with MODEL applied, preserving all other request fields."
  (if (or (null model)
          (string= model (completion-request-model request)))
      request
      (multiple-value-bind (updated provider-id)
          (%request-with-model-and-provider request model nil)
        (declare (ignore provider-id))
        updated)))

(defun gateway-resolve-request-target (gateway request provider-id &key policy)
  "Resolve PROVIDER-ID, aliases, and configured routing for REQUEST.

Returns (values provider effective-request effective-provider-id)."
  (check-type gateway model-gateway)
  (check-type request completion-request)
  (let* ((alias (gateway-model-alias gateway (completion-request-model request)))
         (alias-provider (and alias (or (getf alias :provider-id)
                                        (getf alias :provider))))
         (alias-model (and alias (getf alias :model)))
         (effective-provider-id (or provider-id alias-provider))
         (effective-request
           (if (and alias-model
                    (or (null provider-id)
                        (null alias-provider)
                        (eq alias-provider provider-id)))
               (gateway-request-with-model request alias-model)
               request)))
    (when (null effective-provider-id)
      (let ((router (model-gateway-router gateway)))
        (if router
            (let ((result (route-request router effective-request :policy policy)))
              (setf effective-provider-id (routing-result-provider-id result)
                    effective-request
                    (gateway-request-with-model
                     effective-request
                     (routing-result-model result))))
            (let* ((registry (%gateway-resilience-registry gateway))
                   (model (completion-request-model effective-request))
                   (provider
                     (and registry
                          (find-if
                           (lambda (candidate)
                             (handler-case
                                 (or (equal model
                                            (getf (provider-config-summary candidate)
                                                  :model))
                                     (and (stringp model)
                                          (provider-model-capability candidate model)))
                               (error () nil)))
                           (provider-registry-providers registry)))))
              (setf effective-provider-id (and provider (provider-id provider)))))))
    (unless (and (symbolp effective-provider-id) effective-provider-id)
      (%gateway-invalid
       (format nil "Provider id must be a non-nil symbol, got ~S."
               effective-provider-id)
       :invalid-request))
    (let ((provider (gateway-find-provider gateway effective-provider-id)))
      (unless provider
        (error 'unknown-provider :provider-id effective-provider-id))
      (values provider effective-request effective-provider-id))))

(defun gateway-enforce-access-policy (gateway request context provider provider-id model)
  "Enforce GATEWAY's provider access policy for a concrete provider target."
  (let ((policy (model-gateway-access-policy gateway)))
    (when policy
      (handler-case
          (progn
            (enforce-provider-access-policy policy request
                                            :provider provider
                                            :provider-id provider-id
                                            :model model)
            (setf (request-context-access-policy-decision context)
                  (list :decision :allowed
                        :provider-id provider-id
                        :model model))
            t)
        (provider-access-denied (condition)
          (setf (request-context-access-policy-decision context)
                (list :decision :denied
                      :provider-id provider-id
                      :model model
                      :rule (provider-access-denied-rule condition)
                      :code (provider-error-code condition)))
          (error condition)))
      (unless (request-context-estimated-input-tokens context)
        (setf (request-context-estimated-input-tokens context)
              (estimate-request-input-tokens request))))))

(defun gateway-effective-health-registry (gateway)
  (or (model-gateway-health-registry gateway)
      (let ((router (model-gateway-router gateway)))
        (and router (router-health-registry router)))))

(defun gateway-health-allow-request-p (gateway provider-id model)
  "Check GATEWAY circuit state for PROVIDER-ID/MODEL before dispatch."
  (let ((registry (gateway-effective-health-registry gateway)))
    (if (null registry)
        t
        (let ((state (provider-health-registry-state registry provider-id
                                                      :model model)))
          (unless (provider-health-registry-allow-request-p
                   registry provider-id :model model)
            (error 'provider-circuit-open
                   :provider-id provider-id
                   :kind :provider-unavailable
                   :code :circuit-open
                   :message (format nil "Circuit breaker for provider ~S model ~S is ~(~A~)."
                                    provider-id model state)))
          (when (eq state :half-open)
            (provider-health-registry-begin-probe registry provider-id :model model))
          t))))

(defun gateway-health-record-success (gateway provider-id model)
  (let ((registry (gateway-effective-health-registry gateway)))
    (when registry
      (provider-health-registry-record-success registry provider-id :model model))))

(defun gateway-health-record-failure (gateway provider-id model condition)
  (let ((registry (gateway-effective-health-registry gateway)))
    (when (and registry
               (typep condition 'provider-error)
               (not (typep condition 'provider-circuit-open))
               (not (typep condition 'provider-access-denied)))
      (provider-health-registry-record-failure
       registry provider-id :model model :condition condition))))

(defparameter +uncertain-execution-categories+
  '(:provider-timeout :transport :parse-error)
  "Failure categories that may have executed remotely without a confirmed result.")

(defparameter +non-idempotent-retry-categories+
  '(:provider-timeout :transport)
  "Failure categories requiring idempotency before a retry is attempted.")

(defun gateway-mark-uncertain-execution (context condition)
  "Mark CONTEXT as having an uncertain provider execution for CONDITION."
  (when (and context condition
             (member (model-error-category condition)
                     +uncertain-execution-categories+ :test #'eq))
    (setf (request-context-uncertain-execution-p context) t
          (request-context-uncertain-execution-reason context)
          (model-error-category condition)
          (request-context-execution-status context) :uncertain
          (request-context-metadata context)
          (append (list :uncertain-execution-p t
                        :uncertain-execution-reason
                        (model-error-category condition))
                  (request-context-metadata context)))
    t))

(defun gateway-clear-uncertain-execution (context)
  "Clear transient uncertain-execution markers after a confirmed success."
  (when (request-context-uncertain-execution-p context)
    (setf (request-context-uncertain-execution-p context) nil
          (request-context-uncertain-execution-reason context) nil
          (request-context-metadata context)
          (loop for (key value) on (request-context-metadata context) by #'cddr
                unless (member key '(:uncertain-execution-p
                                     :uncertain-execution-reason)
                                :test #'eq)
                  append (list key value))))
  context)

(defun gateway-retry-allowed-p (gateway provider context condition)
  "Return true when retrying CONDITION is safe for the current request context.

Timeout/transport retries require an idempotency key or provider idempotency
support; otherwise the request is marked uncertain and not retried."
  (declare (ignore gateway))
  (let ((category (model-error-category condition)))
    (cond
      ((not (member category +non-idempotent-retry-categories+ :test #'eq)) t)
      ((request-context-idempotency-key context) t)
      ((handler-case (provider-supports-idempotency-p provider)
         (error () nil))
       t)
      (t
       (gateway-mark-uncertain-execution context condition)
       nil))))

(defun gateway-circuit-snapshot (gateway)
  "Return a safe circuit-breaker/health snapshot plist for GATEWAY."
  (let ((registry (gateway-effective-health-registry gateway)))
    (and registry (provider-health-registry-snapshot registry))))
