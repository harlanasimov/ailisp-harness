(in-package #:ailh-tools)

(defclass tool-execution-effect-handler (effect-handler)
  ()
  (:documentation "Effect handler executing guarded tool calls through the tool pipeline."))

(defmethod effect-handler-execute ((handler tool-execution-effect-handler)
                                   effect context)
  (declare (ignore handler context))
  (let* ((metadata (effect-metadata effect))
         (executor (getf metadata :executor))
         (tool-call (getf metadata :tool-call))
         (definition (getf metadata :definition))
         (permission (getf metadata :permission))
         (execution-context (getf metadata :execution-context))
         (payload (effect-payload effect))
         (tool-id (getf payload :tool-id))
         (arguments (getf payload :arguments))
         (handler-function (and executor
                                (tool-executor-find executor tool-id))))
    (unless handler-function
      (error 'unknown-tool-handler :tool-id tool-id))
    (%call-handler-with-wrappers executor tool-call definition permission
                                 handler-function arguments execution-context)))

(defun %ensure-tool-execution-effect-handler (executor)
  (let ((pipeline (tool-executor-effect-pipeline executor)))
    (when pipeline
      (let ((existing (effect-pipeline-handler pipeline :tool/execute)))
        (cond
          ((typep existing 'tool-execution-effect-handler)
           existing)
          (existing
           (error 'effect-handler-conflict
                  :effect-type :tool/execute
                  :existing-handler existing
                  :handler existing))
          (t
           (let ((handler
                   (make-instance
                    'tool-execution-effect-handler
                    :id :tool-execution
                    :type :tool/execute
                    :description "Execute guarded tool calls through the tool pipeline."
                    :owner (current-plugin-id)
                    :capabilities '(:tool/execute)
                    :execution-requirements '(:bounded t)
                    :result-semantics :tool-observation
                    :error-semantics :structured
                    :resource-ownership :scope
                    :retry-policy '(:retryable-p nil
                                    :idempotent-p nil
                                    :max-attempts 1
                                    :backoff-seconds 0))))
             (effect-pipeline-register-handler
              pipeline handler :owner (current-plugin-id)))))))))

(defun tool-executor-enable-effect-pipeline (executor pipeline)
  "Attach PIPELINE to EXECUTOR and ensure the :TOOL/EXECUTE Effect handler exists.

Returns EXECUTOR. Use this during plugin activation or host wiring to route all
guarded tool handler execution through the controlled Effect pipeline."
  (check-type executor tool-executor)
  (unless (typep pipeline 'effect-pipeline)
    (error 'invalid-tool-pipeline
           :reason (format nil "Effect pipeline must be an EFFECT-PIPELINE, got ~S."
                           pipeline)))
  (setf (%tool-executor-effect-pipeline executor) pipeline)
  (%ensure-tool-execution-effect-handler executor)
  executor)

(defun %tool-effect-kernel-context (execution-context)
  (or (tool-execution-context-context execution-context)
      (current-context)
      (and (current-fiber) (fiber-context (current-fiber)))
      (and (current-kernel) (kernel-context (current-kernel)))
      (make-context)))

(defun %effect-result-condition-message (result)
  (let ((condition (effect-result-condition result)))
    (if condition
        (princ-to-string condition)
        (format nil "Tool Effect ended with status ~S."
                (effect-result-status result)))))

(defun %call-handler-through-effect (executor tool-call definition permission
                                     handler frozen-arguments execution-context)
  (declare (ignore handler))
  (let* ((tool-id (tool-call-name tool-call))
         (pipeline (tool-executor-effect-pipeline executor))
         (token (tool-execution-context-cancellation-token execution-context))
         (effect-token (and (typep token 'cancellation-token) token))
         (effect-context (%tool-effect-kernel-context execution-context))
         (effect-scope (tool-execution-context-scope execution-context))
         (effect (make-tool-execution-effect
                  tool-id
                  :arguments frozen-arguments
                  :context effect-context
                  :scope effect-scope
                  :cancellation-token effect-token
                  :side-effect (if (%tool-side-effecting-p definition permission)
                                   :external
                                   :pure)
                  :metadata (list :tool-id tool-id
                                  :tool-call-id (tool-call-id tool-call)
                                  :executor executor
                                  :tool-call tool-call
                                  :definition definition
                                  :permission permission
                                  :execution-context execution-context))))
    (%ensure-tool-execution-effect-handler executor)
    (let ((result (submit-effect pipeline effect)))
      (case (effect-result-status result)
        (:succeeded
         (effect-result-value result))
        (:failed
         (let ((condition (effect-result-condition result)))
           (if condition
               (error condition)
               (error 'invalid-tool-pipeline
                      :reason (format nil "Tool ~S Effect failed without a condition." tool-id)))))
        (:cancelled
         (error (make-condition
                 'tool-execution-cancelled
                 :tool-id tool-id
                 :reason (%effect-result-condition-message result))))
        (:timed-out
         (error (make-condition
                 'tool-timeout-error
                 :tool-id tool-id
                 :timeout (%tool-effective-timeout executor definition execution-context)
                 :reason (%effect-result-condition-message result))))
        ((:denied :unauthorized)
         (error (make-condition
                 'tool-guard-denied
                 :tool-id tool-id
                 :guard :effect-pipeline
                 :reason (%effect-result-condition-message result))))
        (:no-handler
         (error 'invalid-tool-pipeline
                :reason (format nil "No :TOOL/EXECUTE Effect handler is registered for tool ~S."
                                tool-id)))
        (otherwise
         (error 'invalid-tool-pipeline
                :reason (format nil "Unexpected tool Effect result status ~S."
                                (effect-result-status result))))))))
