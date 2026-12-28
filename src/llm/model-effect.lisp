(in-package #:ailh-llm)

;;; Model Effect boundary: :model/complete and :model/stream-open

(defparameter +model-complete-effect-type+ :model/complete
  "Effect type for provider-neutral model completion requests.")

(defparameter +model-stream-open-effect-type+ :model/stream-open
  "Effect type for opening a provider-neutral model stream.")

(defclass model-effect-handler (effect-handler)
  ()
  (:documentation "Base Effect handler for model gateway Effects owned by :core/model-gateway."))

(defclass model-complete-effect-handler (model-effect-handler)
  ()
  (:documentation "Effect handler executing :model/complete through the model gateway."))

(defclass model-stream-open-effect-handler (model-effect-handler)
  ()
  (:documentation "Effect handler executing :model/stream-open through the model gateway."))

(defun %model-effect-invalid (reason &optional (code :invalid-model-effect))
  (error 'model-effect-error :reason reason :code code))

(defun %model-effect-proper-plist-p (value)
  (and (listp value)
       (handler-case (progn (length value) t)
         (type-error () nil))
       (evenp (length value))
       (or (null value) (keywordp (first value)))))

(defun %model-effect-deadline-value (deadline)
  (cond
    ((null deadline) nil)
    ((typep deadline 'deadline) deadline)
    ((and (realp deadline) (>= deadline 0))
     (make-platform-deadline deadline))
    (t
     (%model-effect-invalid
      (format nil "Model Effect deadline must be NIL, a non-negative real, or a DEADLINE, got ~S."
              deadline)
      :invalid-effect-payload))))

(defun %model-effect-validate-request (request)
  (unless (typep request 'completion-request)
    (%model-effect-invalid
     (format nil "Model Effect :REQUEST must be a COMPLETION-REQUEST, got ~S."
             request)
     :invalid-effect-payload))
  request)

(defun %model-effect-validate-payload (request provider-id timeout budget)
  (%model-effect-validate-request request)
  (when (and provider-id (not (and (symbolp provider-id) provider-id)))
    (%model-effect-invalid
     (format nil "Model Effect :PROVIDER-ID must be NIL or a non-nil symbol, got ~S."
             provider-id)
     :invalid-effect-payload))
  (when (and timeout (not (and (realp timeout) (plusp timeout))))
    (%model-effect-invalid
     (format nil "Model Effect :TIMEOUT must be NIL or a positive real, got ~S."
             timeout)
     :invalid-effect-payload))
  (when (and budget (not (%model-effect-proper-plist-p budget)))
    (%model-effect-invalid
     (format nil "Model Effect :BUDGET must be NIL or a property list, got ~S."
             budget)
     :invalid-effect-payload)))

(defun %model-effect-metadata (request provider-id operation metadata)
  (append (list :operation operation
                :provider-id provider-id
                :model (completion-request-model request)
                :request-id (completion-request-id request))
          (copy-tree metadata)))

(defun %make-model-effect (type request &key provider-id context scope
                                             cancellation-token deadline
                                             (timeout nil) policy budget metadata)
  (let ((payload-timeout timeout))
    (%model-effect-validate-payload request provider-id payload-timeout budget)
    (when context (check-type context context))
    (make-effect
     type
     :payload (list :request request
                    :provider-id provider-id
                    :timeout payload-timeout
                    :policy policy
                    :budget (copy-tree budget))
     :context context
     :scope scope
     :cancellation-token cancellation-token
     :deadline deadline
     :metadata (%model-effect-metadata
                request provider-id
                (if (eq type +model-stream-open-effect-type+)
                    :stream-open :complete)
                metadata)
     :side-effect :external)))

(defun make-model-complete-effect
    (request &key provider-id context scope cancellation-token deadline timeout
                  policy budget metadata)
  "Create a declarative :MODEL/COMPLETE Effect for REQUEST.

The Effect carries provider-neutral request data, optional provider id,
timeout, policy, and budget; execution happens only through SUBMIT-EFFECT."
  (%make-model-effect +model-complete-effect-type+ request
                      :provider-id provider-id :context context
                      :scope scope :cancellation-token cancellation-token
                      :deadline deadline :timeout timeout
                      :policy policy :budget budget :metadata metadata))

(defun make-model-stream-open-effect
    (request &key provider-id context scope cancellation-token deadline timeout
                  policy budget metadata)
  "Create a declarative :MODEL/STREAM-OPEN Effect for REQUEST."
  (%make-model-effect +model-stream-open-effect-type+ request
                      :provider-id provider-id :context context
                      :scope scope :cancellation-token cancellation-token
                      :deadline deadline :timeout timeout
                      :policy policy :budget budget :metadata metadata))

(defun context-model-effect-pipeline (context)
  "Return the Kernel Effect pipeline associated with CONTEXT, or signal MODEL-EFFECT-ERROR."
  (check-type context context)
  (let* ((kernel (or (context-kernel context) (current-kernel)))
         (pipeline (and kernel (kernel-effect-pipeline kernel))))
    (unless (typep pipeline 'effect-pipeline)
      (%model-effect-invalid
       "Model Effect execution requires a Kernel Effect pipeline."
       :effect-pipeline-missing))
    pipeline))

(defun %model-effect-budget-exceeded (provider-id budget-kind limit observed message)
  (error 'model-request-budget-error
         :provider-id (or provider-id :model-effect)
         :kind :invalid-request
         :code :budget-exceeded
         :budget-kind budget-kind
         :limit limit
         :observed observed
         :message message))

(defun %model-effect-enforce-budget (request budget provider-id)
  (when budget
    (let* ((provider-id (or provider-id :model-effect))
           (estimate (estimate-request-input-tokens request))
           (requested-output
             (or (completion-request-max-tokens request)
                 (getf (completion-request-limits request) :max-output-tokens)
                 0))
           (max-prompt (getf budget :max-prompt-tokens))
           (max-total (getf budget :max-total-tokens))
           (max-output (getf budget :max-output-tokens))
           (max-cost (getf budget :max-cost))
           (request-cost (getf (completion-request-limits request) :max-cost)))
      (when (and max-prompt (not (and (integerp max-prompt) (plusp max-prompt))))
        (%model-effect-invalid "Model Effect budget :MAX-PROMPT-TOKENS must be a positive integer."))
      (when (and max-total (not (and (integerp max-total) (plusp max-total))))
        (%model-effect-invalid "Model Effect budget :MAX-TOTAL-TOKENS must be a positive integer."))
      (when (and max-output (not (and (integerp max-output) (plusp max-output))))
        (%model-effect-invalid "Model Effect budget :MAX-OUTPUT-TOKENS must be a positive integer."))
      (when (and max-cost (not (and (realp max-cost) (>= max-cost 0))))
        (%model-effect-invalid "Model Effect budget :MAX-COST must be a non-negative real."))
      (when (and max-prompt (> estimate max-prompt))
        (%model-effect-budget-exceeded
         provider-id :prompt-tokens max-prompt estimate
         (format nil "Estimated prompt tokens ~D exceed Model Effect budget ~D."
                 estimate max-prompt)))
      (when (and max-output (> requested-output max-output))
        (%model-effect-budget-exceeded
         provider-id :output-tokens max-output requested-output
         (format nil "Requested output tokens ~D exceed Model Effect budget ~D."
                 requested-output max-output)))
      (when (and max-total (> (+ estimate requested-output) max-total))
        (%model-effect-budget-exceeded
         provider-id :total-tokens max-total (+ estimate requested-output)
         (format nil "Estimated total tokens ~D exceed Model Effect budget ~D."
                 (+ estimate requested-output) max-total)))
      (when (and max-cost request-cost (> request-cost max-cost))
        (%model-effect-budget-exceeded
         provider-id :cost max-cost request-cost
         (format nil "Requested max cost ~A exceeds Model Effect budget ~A."
                 request-cost max-cost))))))

(defun %model-effect-enforce-policy (gateway policy request provider-id)
  (when (typep policy 'provider-access-policy)
    (let* ((provider (and provider-id (gateway-find-provider gateway provider-id)))
           (model (completion-request-model request)))
      (enforce-provider-access-policy policy request
                                      :provider provider
                                      :provider-id provider-id
                                      :model model))))

(defun %model-effect-call-arguments (gateway effect)
  (let* ((payload (effect-payload effect))
         (request (%model-effect-validate-request (getf payload :request)))
         (provider-id (getf payload :provider-id))
         (timeout (getf payload :timeout))
         (policy (getf payload :policy))
         (budget (getf payload :budget))
         (deadline (%model-effect-deadline-value (effect-deadline effect)))
         (token (or (current-effect-cancellation-token)
                    (effect-cancellation-token effect))))
    (%model-effect-validate-payload request provider-id timeout budget)
    (%model-effect-enforce-budget request budget provider-id)
    (%model-effect-enforce-policy gateway policy request provider-id)
    (values request provider-id timeout policy budget deadline token)))

(defun %gateway-call-arguments (request provider-id timeout policy deadline
                                token context)
  (declare (ignore request))
  (let ((arguments (list :provider-id provider-id
                         :policy (if (typep policy 'provider-access-policy)
                                     nil policy)
                         :deadline deadline
                         :cancellation-token token
                         :kernel-context context)))
    (if timeout
        (append arguments (list :timeout timeout))
        arguments)))

(defmethod effect-handler-execute ((handler model-complete-effect-handler)
                                   effect context)
  (declare (ignore handler))
  (let* ((gateway (context-model-gateway context)))
    (multiple-value-bind (request provider-id timeout policy budget deadline token)
        (%model-effect-call-arguments gateway effect)
      (declare (ignore budget))
      (apply #'gateway-complete gateway request
             (%gateway-call-arguments request provider-id timeout policy
                                      deadline token context)))))

(defmethod effect-handler-execute ((handler model-stream-open-effect-handler)
                                   effect context)
  (declare (ignore handler))
  (let* ((gateway (context-model-gateway context)))
    (multiple-value-bind (request provider-id timeout policy budget deadline token)
        (%model-effect-call-arguments gateway effect)
      (declare (ignore budget))
      (multiple-value-bind (stream request-context)
          (apply #'gateway-stream gateway request
                 (%gateway-call-arguments request provider-id timeout policy
                                          deadline token context))
        (declare (ignore request-context))
        stream))))

(defun %model-effect-handler-instance (type owner)
  (flet ((instance (class id description capabilities result-semantics)
           (make-instance
            class
            :id id
            :type type
            :description description
            :owner owner
            :capabilities capabilities
            :execution-requirements '(:bounded t :cancellable t :deadline-aware t)
            :result-semantics result-semantics
            :error-semantics :structured
            :resource-ownership :scope
            :retry-policy '(:retryable-p nil :idempotent-p nil
                            :max-attempts 1 :backoff-seconds 0))))
    (ecase type
      (:model/complete
       (instance 'model-complete-effect-handler
                 :model-complete
                 "Execute :model/complete through the model gateway."
                 '(:model/complete)
                 :model-response))
      (:model/stream-open
       (instance 'model-stream-open-effect-handler
                 :model-stream-open
                 "Open a model stream through the model gateway."
                 '(:model/stream-open)
                 :model-stream)))))

(defun install-model-effect-handlers (pipeline &key owner)
  "Register :MODEL/COMPLETE and :MODEL/STREAM-OPEN handlers on PIPELINE.

Returns (VALUES COMPLETE-HANDLER STREAM-OPEN-HANDLER). The handlers resolve the
:MODEL-GATEWAY service from the executing Effect context and are owned by OWNER
when supplied (normally the :core/model-gateway plugin identifier)."
  (check-type pipeline effect-pipeline)
  (let* ((complete
           (%model-effect-handler-instance +model-complete-effect-type+ owner))
         (stream-open
           (%model-effect-handler-instance +model-stream-open-effect-type+ owner)))
    (effect-pipeline-register-handler pipeline complete :owner owner)
    (handler-case
        (effect-pipeline-register-handler pipeline stream-open :owner owner)
      (error (condition)
        (effect-pipeline-unregister-handler pipeline complete)
        (error condition)))
    (values complete stream-open)))

(defun %model-effect-result-reason (result condition)
  (cond
    ((and (typep condition 'effect-cancelled))
     (effect-cancelled-reason condition))
    (t
     (or (getf (effect-result-audit-record result) :reason)
         (and condition (format nil "~A" condition))))))

(defun %model-effect-result-value (result effect expected-type)
  (let* ((status (effect-result-status result))
         (condition (effect-result-condition result))
         (payload (effect-payload effect))
         (provider-id (or (getf payload :provider-id) :model-effect)))
    (case status
      (:succeeded
       (let ((value (effect-result-value result)))
         (unless (typep value expected-type)
           (error 'provider-response-error
                  :provider-id provider-id
                  :code :invalid-model-effect-result
                  :message (format nil "Model Effect returned ~S, not a ~S."
                                   value expected-type)))
         value))
      (:failed
       (if condition
           (error condition)
           (%model-effect-invalid
            (format nil "Model Effect failed: ~A"
                    (%model-effect-result-reason result condition))
            :model-effect-failed)))
      (:cancelled
       (error (make-provider-error
               :cancelled provider-id
               :code :cancelled
               :message (or (%model-effect-result-reason result condition)
                            "Model Effect was cancelled."))))
      (:timed-out
       (error (make-provider-error
               :timeout provider-id
               :code :timeout
               :message (format nil "Model Effect timed out~@[ after ~A second~:P~]."
                                (and (typep condition 'effect-timeout)
                                     (effect-timeout-seconds condition))))))
      ((:denied :unauthorized :no-handler)
       (if condition
           (error condition)
           (%model-effect-invalid
            (format nil "Model Effect ended with status ~S." status)
            :model-effect-denied)))
      (otherwise
       (%model-effect-invalid
        (format nil "Unexpected Model Effect result status ~S." status)
        :model-effect-failed)))))

(defun submit-model-complete-effect (pipeline effect)
  "Submit a :MODEL/COMPLETE Effect through PIPELINE and return its response.

Policy, authorization, cancellation, deadline, and audit checks are performed by
the Kernel Effect pipeline; failures and denials are mapped to typed model or
Kernel conditions."
  (check-type pipeline effect-pipeline)
  (check-type effect effect)
  (unless (eq (effect-type effect) +model-complete-effect-type+)
    (%model-effect-invalid
     (format nil "Expected a ~S Effect, got ~S."
             +model-complete-effect-type+ (effect-type effect))))
  (%model-effect-result-value
   (submit-effect pipeline effect)
   effect 'completion-response))

(defun submit-model-stream-open-effect (pipeline effect)
  "Submit a :MODEL/STREAM-OPEN Effect through PIPELINE and return its stream."
  (check-type pipeline effect-pipeline)
  (check-type effect effect)
  (unless (eq (effect-type effect) +model-stream-open-effect-type+)
    (%model-effect-invalid
     (format nil "Expected a ~S Effect, got ~S."
             +model-stream-open-effect-type+ (effect-type effect))))
  (%model-effect-result-value
   (submit-effect pipeline effect)
   effect 'llm-stream))
