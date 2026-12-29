(in-package #:ailh-workflow)

;;; RFC-0021 :WORKFLOW/ACTIVITY-DISPATCH Effect boundary

(defparameter +workflow-activity-dispatch-effect-type+
  :workflow/activity-dispatch
  "Kernel Effect type reserved for durable workflow activity dispatch.")

(defun %workflow-activity-effect-payload (activity &key activity-type workflow-id
                                                       step-id input-references
                                                       idempotency-key attempt
                                                       logical-operation-id
                                                       handler metadata)
  (let* ((effective-activity
           (cond
             ((null activity) nil)
             ((%plist-p activity) activity)
             ((typep activity 'workflow-activity) activity)
             ((typep activity 'workflow-activity-record) activity)
             ((typep activity 'workflow-step-instance) activity)
             (t nil)))
         (resolved-workflow-id
           (or workflow-id
               (and effective-activity
                    (activity-workflow-id effective-activity))
               (and (typep effective-activity 'workflow-step-instance)
                    (step-instance-workflow-id effective-activity))))
         (resolved-step-id
           (or step-id
               (and effective-activity
                    (activity-step-id effective-activity))
               (and (typep effective-activity 'workflow-step-instance)
                    (step-instance-definition-step-id effective-activity))))
         (resolved-type
           (or activity-type
               (and effective-activity
                    (cond
                      ((typep effective-activity 'workflow-activity-record)
                       (activity-type effective-activity))
                      ((typep effective-activity 'workflow-activity)
                       (workflow-activity-kind effective-activity))
                      ((%plist-p effective-activity)
                       (or (getf effective-activity :activity-type)
                           (getf effective-activity :kind)
                           (getf effective-activity :type)))
                      (t nil)))
               :function))
         (resolved-key
           (or idempotency-key
               (and effective-activity
                    (activity-idempotency-key effective-activity))
               (and resolved-workflow-id
                    (workflow-idempotency-key resolved-workflow-id
                                              (or resolved-step-id :activity)
                                              logical-operation-id))))
         (resolved-attempt
           (or attempt
               (and effective-activity
                    (cond
                      ((typep effective-activity 'workflow-activity-record)
                       (activity-attempt effective-activity))
                      ((typep effective-activity 'workflow-activity)
                       (%workflow-activity-attempt effective-activity))
                      ((typep effective-activity 'workflow-step-instance)
                       (step-instance-attempt effective-activity))
                      (t 0)))
               0))
         (resolved-activity-id
           (or (cond
                 ((typep effective-activity 'workflow-activity-record)
                  (activity-id effective-activity))
                 ((typep effective-activity 'workflow-activity)
                  (workflow-activity-id effective-activity))
                 ((typep effective-activity 'workflow-step-instance)
                  (step-instance-definition-step-id effective-activity))
                 ((%plist-p effective-activity)
                  (or (getf effective-activity :activity-id)
                      (getf effective-activity :id)))
                 (t nil))
               resolved-step-id))
         (resolved-handler
           (or handler
               (and (typep effective-activity 'workflow-activity)
                    (workflow-activity-handler effective-activity))
               (and (%plist-p effective-activity)
                    (getf effective-activity :handler)))))
    (list :workflow-id resolved-workflow-id
          :step-id resolved-step-id
          :activity-id resolved-activity-id
          :activity-type resolved-type
          :attempt resolved-attempt
          :idempotency-key resolved-key
          :logical-operation-id (or logical-operation-id resolved-step-id)
          :input-references
          (%require-safe-data input-references
                              "Workflow activity input references"
                              (lambda (reason)
                                (error 'invalid-workflow-execution
                                       :reason reason)))
          :handler resolved-handler
          :metadata
          (%require-safe-data metadata "Workflow activity metadata"
                              (lambda (reason)
                                (error 'invalid-workflow-execution
                                       :reason reason))))))

(defun make-workflow-activity-dispatch-effect
    (activity &key context scope cancellation-token deadline metadata)
  "Build a :WORKFLOW/ACTIVITY-DISPATCH EFFECT for ACTIVITY."
  (unless (%safe-data-p (let ((payload (%workflow-activity-effect-payload activity)))
                           (list (getf payload :workflow-id)
                                 (getf payload :step-id)
                                 (getf payload :activity-id)
                                 (getf payload :input-references)
                                 (getf payload :metadata))))
    (error 'invalid-workflow-execution
           :reason "Workflow activity dispatch payload must contain safe data."))
  (let ((payload (%workflow-activity-effect-payload activity)))
    (make-effect +workflow-activity-dispatch-effect-type+
                 :payload payload
                 :context context
                 :scope scope
                 :cancellation-token cancellation-token
                 :deadline deadline
                 :metadata (append (list :component :workflow
                                         :workflow-id (getf payload :workflow-id)
                                         :step-id (getf payload :step-id)
                                         :activity-id (getf payload :activity-id)
                                         :activity-type (getf payload :activity-type)
                                         :idempotency-key (getf payload :idempotency-key)
                                         :attempt (getf payload :attempt))
                                   (copy-tree metadata)))))

(defclass workflow-activity-dispatch-effect-handler (effect-handler)
  ((service :initarg :service :initform nil
            :reader workflow-activity-dispatch-service))
  (:documentation "Effect handler dispatching :WORKFLOW/ACTIVITY-DISPATCH through a workflow service."))

(defun %workflow-effect-resolve-service (handler payload context)
  (or (workflow-activity-dispatch-service handler)
      (and (%plist-p payload) (getf payload :workflow-service))
      (and (typep context 'context)
           (multiple-value-bind (service found-p)
               (context-resolve-service context :workflow-service)
             (and found-p service)))
      (and (current-kernel)
           (let ((kernel (current-kernel)))
             (handler-case
                 (multiple-value-bind (service found-p)
                     (context-resolve-service (kernel-context kernel) :workflow-service)
                   (and found-p service))
               (error () nil))))
      (error 'invalid-workflow-execution
             :reason "No :WORKFLOW-SERVICE is available for :WORKFLOW/ACTIVITY-DISPATCH.")))

(defun %workflow-effect-callable (handler)
  (cond
    ((null handler) nil)
    ((functionp handler) handler)
    ((and (symbolp handler) (fboundp handler)) (symbol-function handler))
    (t nil)))

(defmethod effect-handler-execute ((handler workflow-activity-dispatch-effect-handler)
                                   effect context)
  (let* ((payload (effect-payload effect))
         (service (%workflow-effect-resolve-service handler payload context))
         (cancellation (or (current-effect-cancellation-token)
                           (effect-cancellation-token effect)))
         (effective-context (or context (effect-context effect))))
    (unless (typep service 'workflow-service)
      (error 'invalid-workflow-execution
             :reason (format nil ":WORKFLOW-SERVICE must be a WORKFLOW-SERVICE, got ~S."
                             service)))
    (workflow-service-execute-effect-activity
     service payload
     :context effective-context
     :cancellation-token cancellation
     :effect effect)))

(defun install-workflow-activity-effect-handler
    (pipeline service &key owner (replace t))
  "Register the :WORKFLOW/ACTIVITY-DISPATCH Effect handler on PIPELINE for SERVICE."
  (check-type pipeline effect-pipeline)
  (check-type service workflow-service)
  (let ((handler
          (make-instance
           'workflow-activity-dispatch-effect-handler
           :id :workflow-activity-dispatch
           :type +workflow-activity-dispatch-effect-type+
           :description "Dispatch durable workflow activities with idempotency and governance."
           :owner (or owner (current-plugin-id))
           :service service
           :capabilities '(:workflow/activity-dispatch)
           :execution-requirements '(:bounded t :cancellable t :deadline-aware t
                                     :idempotency-keyed t)
           :result-semantics :workflow-activity-result
           :error-semantics :structured
           :resource-ownership :scope
           :retry-policy '(:retryable-p nil :idempotent-p t :max-attempts 1
                           :backoff-seconds 0))))
    (effect-pipeline-register-handler pipeline handler
                                      :owner (or owner (current-plugin-id))
                                      :replace replace)
    (setf (workflow-service-activity-effect-handler service) handler)
    handler))

(defun uninstall-workflow-activity-effect-handler (pipeline handler)
  "Unregister HANDLER from PIPELINE when present."
  (when (and pipeline handler)
    (effect-pipeline-unregister-handler pipeline handler)
    (let ((service (workflow-activity-dispatch-service handler)))
      (when (and service
                 (eq (workflow-service-activity-effect-handler service) handler))
        (setf (workflow-service-activity-effect-handler service) nil))))
  handler)

(defun submit-workflow-activity-effect
    (pipeline activity &key context scope cancellation-token deadline metadata)
  "Submit ACTIVITY as a :WORKFLOW/ACTIVITY-DISPATCH Effect through PIPELINE.

Returns the raw EFFECT-RESULT so callers can inspect policy/authorization,
timeout, cancellation, and handler outcomes without bypassing governance."
  (check-type pipeline effect-pipeline)
  (let ((effect (make-workflow-activity-dispatch-effect
                 activity
                 :context context
                 :scope scope
                 :cancellation-token cancellation-token
                 :deadline deadline
                 :metadata metadata)))
    (submit-effect pipeline effect :context context)))
