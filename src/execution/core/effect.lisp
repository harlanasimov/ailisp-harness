(in-package #:ailh-execution-core)

;;; :execution/submit Effect boundary

(defclass execution-submit-effect-handler (effect-handler)
  ((service :initarg :service
            :initform nil
            :reader execution-submit-effect-handler-service))
  (:documentation "Effect handler executing :EXECUTION/SUBMIT through the Execution Service.

The handler resolves the Execution Service captured at installation or from
the executing Effect context, propagates Effect cancellation/deadline to the
execution request, and delegates the full lifecycle to EXECUTION-SERVICE-SUBMIT."))

(defun %execution-effect-resolve-service (handler context request)
  (or (execution-submit-effect-handler-service handler)
      (and (typep context 'context)
           (context-execution-service context))
      (and (typep context 'context)
           (handler-case
               (multiple-value-bind (service found-p)
                   (context-resolve-service context :execution-service)
                 (and found-p service))
             (error () nil)))
      (let ((request-context (and request (execution-request-context request))))
        (and (typep request-context 'context)
             (context-execution-service request-context)))
      (let ((kernel (current-kernel)))
        (and kernel
             (let ((registry (kernel-service-registry kernel)))
               (and registry
                    (handler-case (service-registry-resolve registry :execution-service
                                                           :context context)
                      (error () nil))))))
      (error 'execution-backend-unavailable
             :reason "No :EXECUTION-SERVICE is available for :EXECUTION/SUBMIT.")))

(defun %execution-effect-combine-tokens (effect-token request-token)
  (cond
    ((and effect-token request-token)
     (let ((combined (make-cancellation-token :parent effect-token)))
       (when (typep request-token 'ailh-platform:cancellation-token)
         (cancellation-token-register-callback
          request-token
          (lambda (token)
            (declare (ignore token))
            (cancel-cancellation-token
             combined
             (or (cancellation-token-reason request-token)
                 "request cancelled")))))
       combined))
    (effect-token effect-token)
    (t request-token)))

(defun %execution-effect-request (effect request context)
  (let* ((effect-token (or (current-effect-cancellation-token)
                           (effect-cancellation-token effect)))
         (request-token (execution-request-cancellation-token request))
         (combined-token (%execution-effect-combine-tokens
                          effect-token request-token))
         (deadline (effect-deadline effect))
         (remaining (and deadline (deadline-remaining deadline)))
         (request-timeout (execution-request-timeout request))
         (effective-timeout
           (cond
             ((and remaining request-timeout) (min remaining request-timeout))
             (remaining remaining)
             (t request-timeout)))
         (request-context (or (execution-request-context request) context))
         (request-deadline (execution-request-deadline request))
         (effective-deadline
           (or request-deadline
               (and deadline
                    (let ((seconds (deadline-remaining deadline)))
                      (and (plusp seconds) seconds))))))
    (copy-execution-request
     request
     :cancellation-token combined-token
     :timeout (and effective-timeout (plusp effective-timeout)
                   effective-timeout)
     :deadline effective-deadline
     :metadata (append
                (when request-context
                  (list :effect-context request-context))
                (copy-tree (execution-request-metadata request))))))

(defmethod effect-handler-execute ((handler execution-submit-effect-handler)
                                   effect context)
  (let* ((payload (effect-payload effect))
         (request (cond
                    ((typep payload 'execution-request) payload)
                    ((and (listp payload) (getf payload :request))
                     (getf payload :request))
                    ((and (listp payload) (getf payload :execution-request))
                     (getf payload :execution-request))
                    (t nil))))
    (unless (typep request 'execution-request)
      (error 'invalid-execution-request
             :reason ":EXECUTION/SUBMIT Effect payload must carry a validated EXECUTION-REQUEST."))
    (let* ((service (%execution-effect-resolve-service handler context request))
           (effective-request (%execution-effect-request effect request context))
           (effective-context (or (execution-request-context effective-request)
                                  context)))
      (execution-service-submit service effective-request
                                :context effective-context))))

(defun install-execution-submit-effect-handler (pipeline service &key owner
                                                                   (replace t))
  "Register the :EXECUTION/SUBMIT Effect handler on PIPELINE for SERVICE.

Returns the registered EXECUTION-SUBMIT-EFFECT-HANDLER."
  (check-type pipeline effect-pipeline)
  (check-type service execution-service)
  (let ((handler
          (make-instance
           'execution-submit-effect-handler
           :id :execution-submit
           :type :execution/submit
           :description "Execute submitted execution requests through the Execution Service."
           :owner owner
           :service service
           :capabilities '(:execution/submit)
           :execution-requirements '(:bounded t :cancellable t :deadline-aware t)
           :result-semantics :execution-result
           :error-semantics :structured
           :resource-ownership :scope
           :retry-policy '(:retryable-p nil :idempotent-p nil
                           :max-attempts 1 :backoff-seconds 0))))
    (effect-pipeline-register-handler pipeline handler
                                      :owner owner :replace replace)
    handler))

(defun install-execution-effect-handlers (pipeline service &key owner)
  "Install all execution Effect handlers on PIPELINE for SERVICE.

Returns the registered :EXECUTION/SUBMIT handler."
  (install-execution-submit-effect-handler pipeline service :owner owner))

(defun submit-execution-effect (pipeline request
                                &key context scope cancellation-token deadline metadata)
  "Submit REQUEST as an :EXECUTION/SUBMIT Effect through PIPELINE.

Returns the EXECUTION-RESULT on success; re-signals the underlying structured
condition for denied, unauthorized, cancelled, timed-out, failed, or
no-handler Effect outcomes."
  (check-type pipeline effect-pipeline)
  (check-type request execution-request)
  (let* ((effect (make-execution-submit-effect
                  request
                  :context context
                  :scope scope
                  :cancellation-token cancellation-token
                  :deadline (or deadline (execution-request-deadline request))
                  :metadata metadata))
         (result (submit-effect pipeline effect :context context)))
    (case (effect-result-status result)
      (:succeeded
       (effect-result-value result))
      (:failed
       (let ((condition (effect-result-condition result)))
         (if condition
             (error condition)
             (error 'execution-core-error
                    :reason " :EXECUTION/SUBMIT Effect failed without a condition."))))
      (:cancelled
       (error 'execution-cancelled
              :execution-id (execution-request-id request)
              :reason (let ((condition (effect-result-condition result)))
                        (or (and (typep condition 'ailh-platform:platform-cancelled)
                                 (ailh-platform:platform-cancelled-reason condition))
                            "Execution Effect was cancelled."))))
      (:timed-out
       (error 'execution-timeout
              :execution-id (execution-request-id request)
              :timeout (execution-request-timeout request)
              :reason "Execution Effect timed out."))
      ((:denied :unauthorized)
       (error 'execution-security-denied
              :reason (or (let ((condition (effect-result-condition result)))
                            (and condition (princ-to-string condition)))
                          "Execution Effect was denied.")))
      (:no-handler
       (error 'execution-backend-unavailable
              :reason "No :EXECUTION/SUBMIT Effect handler is registered."))
      (otherwise
       (error 'execution-core-error
              :reason (format nil "Unexpected :EXECUTION/SUBMIT Effect status ~S."
                              (effect-result-status result)))))))
