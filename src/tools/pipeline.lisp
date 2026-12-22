(in-package #:lisp-harness.tools)

(defun %notify-tool-observer (execution-context &rest event)
  (let ((observer (tool-execution-context-observer execution-context)))
    (when observer
      (funcall observer event)))
  nil)

(defun %pipeline-security-manager (executor execution-context)
  (or (tool-execution-context-security-manager execution-context)
      (tool-executor-security-manager executor)
      (let ((context (tool-execution-context-context execution-context)))
        (and context (context-security-manager context :create nil)))
      (default-security-manager)))

(defun %evaluate-tool-call-security (executor tool-call definition permission
                                     execution-context frozen-arguments)
  (let* ((tool-id (tool-call-name tool-call))
         (manager (%pipeline-security-manager executor execution-context))
         (request
           (make-security-request
            :action :tool-call
            :resource tool-id
            :context execution-context
            :tool-id tool-id
            :permission permission
            :sandbox-policy (tool-execution-context-sandbox-policy execution-context)
            :risk-level (and permission (tool-permission-risk-level permission))
            :requires-approval-p (and permission
                                      (tool-permission-requires-approval-p permission))
            :metadata (list :definition (and definition (tool-definition-id definition))
                            :arguments-digest (tool-arguments-digest frozen-arguments))))
         (decision (evaluate-policy manager request)))
    (setf (slot-value execution-context 'security-decision) decision)
    (when (policy-decision-denied-p decision)
      (error 'security-policy-denied
             :tool-id tool-id
             :operation :security-policy
             :target tool-id
             :reason (or (policy-decision-reason decision)
                         "Security policy denied the tool call.")
             :decision decision))
    decision))

(defun %deep-copy-tool-value (value)
  (cond
    ((consp value)
     (cons (%deep-copy-tool-value (car value))
           (%deep-copy-tool-value (cdr value))))
    ((stringp value) (copy-seq value))
    ((and (vectorp value) (not (stringp value)))
     (map 'vector #'%deep-copy-tool-value value))
    (t value)))

(defun freeze-tool-arguments (arguments)
  "Return a deep-copied frozen snapshot of tool ARGUMENTS property list."
  (unless (and (listp arguments) (evenp (length arguments)))
    (error 'invalid-tool-pipeline
           :reason (format nil "Tool arguments must be a property list, got ~S."
                           arguments)))
  (%deep-copy-tool-value arguments))

(defun tool-arguments-digest (arguments)
  "Return a deterministic digest for normalized tool ARGUMENTS."
  (let ((*print-readably* t)
        (*print-pretty* nil)
        (*print-circle* nil)
        (*print-length* nil)
        (*print-level* nil))
    (format nil "~16,'0X"
            (let ((hash #xcbf29ce484222325)
                  (prime #x100000001b3)
                  (mask #xffffffffffffffff))
              (loop for character across (prin1-to-string arguments)
                    do (setf hash
                             (logand mask (logxor hash (char-code character)))
                             hash
                             (logand mask (* hash prime))))
              hash))))

(defun %tool-effective-timeout (executor definition execution-context)
  (reduce (lambda (left right)
            (cond ((null left) right)
                  ((null right) left)
                  (t (min left right))))
          (list (tool-executor-timeout executor)
                (and definition (tool-definition-timeout definition))
                (tool-execution-context-timeout execution-context))
          :initial-value nil))

(defun %check-pipeline-cancellation (execution-context stage)
  (when (tool-execution-cancelled-p execution-context)
    (error 'tool-execution-cancelled
           :tool-id (or (let ((permission (tool-execution-context-permission execution-context)))
                          (and permission (tool-permission-tool-id permission)))
                        (let ((definition
                                (tool-execution-context-definition execution-context)))
                          (and definition (tool-definition-id definition))))
           :reason (format nil "Tool execution was cancelled during ~A." stage))))

(defun %run-pre-execute-hooks (executor tool-call definition permission
                               arguments execution-context)
  (let ((current (freeze-tool-arguments arguments))
        (index 0))
    (dolist (hook (%tool-executor-pre-execute-hooks executor) current)
      (incf index)
      (%check-pipeline-cancellation execution-context :pre-execute-hook)
      (let* ((info (list :tool-call tool-call
                         :definition definition
                         :permission permission
                         :arguments (freeze-tool-arguments current)
                         :execution-context execution-context
                         :hook-index index))
             (result (handler-case (funcall hook info)
                       (error (condition)
                         (error 'invalid-tool-pipeline
                                :reason
                                (format nil "Pre-execute hook ~D failed: ~A"
                                        index condition))))))
        (cond
          ((null result) nil)
          ((not (and (listp result) (evenp (length result))))
           (error 'invalid-tool-pipeline
                  :reason
                  (format nil "Pre-execute hook ~D returned ~S, expected NIL or a property list."
                          index result)))
          ((getf result :deny)
           (let ((reason (or (getf result :reason)
                             "Denied by pre-execute hook.")))
             (%notify-tool-observer
              execution-context
              :event :guard
              :tool-call tool-call
              :tool-id (tool-call-name tool-call)
              :arguments (freeze-tool-arguments current)
              :guard :pre-execute-hook
              :allowed-p nil
              :reason reason)
             (error 'tool-guard-denied
                    :tool-id (tool-call-name tool-call)
                    :guard :pre-execute-hook
                    :reason reason)))
          ((loop for (key nil) on result by #'cddr
                 thereis (eq key :arguments))
           (let ((replacement (getf result :arguments)))
             (setf current
                   (if definition
                       (validate-tool-arguments definition replacement)
                       (freeze-tool-arguments replacement)))))
          (t nil))))))

(defun %run-guards (executor tool-call execution-context frozen-arguments)
  (let ((index 0))
    (dolist (guard (%tool-executor-guards executor))
      (incf index)
      (%check-pipeline-cancellation execution-context :guard)
      (let ((guard-name (intern (format nil "GUARD-~D" index) :keyword)))
        (multiple-value-bind (allowed reason)
            (handler-case
                (let ((info (list :tool-call tool-call
                                  :definition (tool-execution-context-definition
                                               execution-context)
                                  :permission (tool-execution-context-permission
                                               execution-context)
                                  :arguments (freeze-tool-arguments frozen-arguments)
                                  :execution-context execution-context
                                  :guard-index index)))
                  (funcall guard info))
              (error (condition)
                (values nil (format nil "Guard signaled ~A" condition))))
          (let* ((allowed-p (and allowed t))
                 (effective-reason (cond (allowed-p nil)
                                        ((stringp reason) reason)
                                        ((null reason) "Denied by tool guard.")
                                        (t (princ-to-string reason)))))
            (%notify-tool-observer
             execution-context
             :event :guard
             :tool-call tool-call
             :tool-id (tool-call-name tool-call)
             :arguments (freeze-tool-arguments frozen-arguments)
             :guard guard-name
             :allowed-p allowed-p
             :reason effective-reason)
            (unless allowed-p
              (error 'tool-guard-denied
                     :tool-id (tool-call-name tool-call)
                     :guard guard-name
                     :reason effective-reason))))))))

(defun %sandbox-backend-name-safe (backend)
  (and backend (sandbox-backend-name backend)))

(defun %resolve-sandbox (executor tool-call execution-context frozen-arguments)
  (let* ((policy (or (tool-executor-sandbox-policy executor)
                     (tool-execution-context-sandbox-policy execution-context)))
         (backend (or (tool-executor-sandbox-backend executor)
                      (tool-execution-context-sandbox-backend execution-context)))
         (tool-id (tool-call-name tool-call)))
    (if (null policy)
        (values nil nil nil)
        (let ((policy-summary (sandbox-policy-summary policy))
              (mode (sandbox-policy-mode policy)))
          (if (eq mode :danger-full-access)
              (let ((enforcement (list :level :none
                                       :mechanism :danger-full-access
                                       :available-p t)))
                (%notify-tool-observer
                 execution-context
                 :event :sandbox
                 :tool-call tool-call
                 :tool-id tool-id
                 :arguments (freeze-tool-arguments frozen-arguments)
                 :policy policy
                 :policy-summary policy-summary
                 :backend-name (or (%sandbox-backend-name-safe backend)
                                   :danger-full-access)
                 :enforcement enforcement
                 :allowed-p t
                 :reason nil)
                (values policy backend enforcement))
              (if (and backend (sandbox-backend-available-p backend))
                  (let ((enforcement (sandbox-backend-enforcement backend)))
                    (%notify-tool-observer
                     execution-context
                     :event :sandbox
                     :tool-call tool-call
                     :tool-id tool-id
                     :arguments (freeze-tool-arguments frozen-arguments)
                     :policy policy
                     :policy-summary policy-summary
                     :backend-name (%sandbox-backend-name-safe backend)
                     :enforcement enforcement
                     :allowed-p t
                     :reason nil)
                    (values policy backend enforcement))
                  (let ((reason
                          (if backend
                              (format nil "Sandbox backend ~S cannot enforce policy ~S."
                                      (%sandbox-backend-name-safe backend) mode)
                              "A sandbox policy is active but no sandbox backend is configured.")))
                    (%notify-tool-observer
                     execution-context
                     :event :sandbox
                     :tool-call tool-call
                     :tool-id tool-id
                     :arguments (freeze-tool-arguments frozen-arguments)
                     :policy policy
                     :policy-summary policy-summary
                     :backend-name (and backend (%sandbox-backend-name-safe backend))
                     :enforcement (and backend (sandbox-backend-enforcement backend))
                     :allowed-p nil
                     :reason reason)
                    (error 'sandbox-unavailable
                           :backend-name (and backend (%sandbox-backend-name-safe backend))
                           :reason reason))))))))

(defun %check-approval (executor tool-call definition permission
                        frozen-arguments execution-context &optional security-decision)
  (let ((approval-required-p
          (or (and permission (tool-permission-requires-approval-p permission))
              (and security-decision
                   (policy-decision-approval-required-p security-decision)))))
    (when approval-required-p
    (let* ((policy (tool-executor-approval-policy executor))
           (tool-id (tool-call-name tool-call))
           (effective-permission
             (or permission (make-tool-permission :tool-id tool-id))))
      (if (eq policy :never)
          (let ((reason "Approval policy :NEVER denied the tool call without asking."))
            (%notify-tool-observer
             execution-context
             :event :approval-decision
             :tool-call tool-call
             :tool-id tool-id
             :approved-p nil
             :reason reason
             :arguments (freeze-tool-arguments frozen-arguments))
            (error 'tool-approval-denied :tool-id tool-id :reason reason))
          (let ((hook (tool-executor-approval-hook executor)))
            (%notify-tool-observer
             execution-context
             :event :approval-request
             :tool-call tool-call
             :tool-id tool-id
             :permission effective-permission
             :arguments (freeze-tool-arguments frozen-arguments))
            (unless hook
              (let ((reason "Tool call requires approval but no approval hook is configured."))
                (%notify-tool-observer
                 execution-context
                 :event :approval-decision
                 :tool-call tool-call
                 :tool-id tool-id
                 :approved-p nil
                 :reason reason
                 :arguments (freeze-tool-arguments frozen-arguments))
                (error 'tool-approval-denied :tool-id tool-id :reason reason)))
            (let ((request
                    (make-approval-request
                     :tool-call tool-call
                     :definition definition
                     :permission effective-permission
                     :arguments (freeze-tool-arguments frozen-arguments)
                     :execution-context execution-context)))
              (multiple-value-bind (approved reason)
                  (request-tool-approval hook request)
                (%notify-tool-observer
                 execution-context
                 :event :approval-decision
                 :tool-call tool-call
                 :tool-id tool-id
                 :approved-p (and approved t)
                 :reason reason
                 :arguments (freeze-tool-arguments frozen-arguments))
                (unless approved
                  (error 'tool-approval-denied
                         :tool-id tool-id
                         :reason (or reason "Approval hook denied the tool call.")))))))))))

(defun %tool-side-effecting-p (definition permission)
  (or (and definition (tool-definition-side-effect-p definition))
      (and permission (member (tool-permission-risk-level permission)
                              '(:medium :high) :test #'eq))
      (and definition (eq (tool-definition-host-mode definition) :process))))

(defun %invoke-with-timeout (timeout function tool-id)
  (if timeout
      (handler-case
          (call-with-platform-timeout timeout function)
        (platform-timeout ()
          (error 'tool-timeout-error
                 :tool-id tool-id
                 :timeout timeout
                 :reason "Tool handler exceeded its execution timeout.")))
      (funcall function)))

(defun %call-handler-with-wrappers (executor tool-call definition permission
                                    handler frozen-arguments execution-context)
  (let* ((tool-id (tool-call-name tool-call))
         (timeout (%tool-effective-timeout executor definition execution-context))
         (max-attempts (tool-executor-max-attempts executor))
         (retry-p (tool-executor-retry-p executor))
         (side-effecting-p (%tool-side-effecting-p definition permission))
         (attempt 0))
    (loop
      (incf attempt)
      (%check-pipeline-cancellation execution-context :handler)
      (handler-case
          (let* ((result
                   (%invoke-with-timeout
                    timeout
                    (lambda ()
                      (funcall handler
                               (freeze-tool-arguments frozen-arguments)
                               execution-context))
                    tool-id)))
            (%check-pipeline-cancellation execution-context :handler-completion)
            (return result))
        (tool-execution-cancelled (condition) (error condition))
        (tool-timeout-error (condition) (error condition))
        (error (condition)
          (when (or (typep condition 'tool-approval-denied)
                    (typep condition 'tool-permission-denied)
                    (typep condition 'tool-guard-denied)
                    (typep condition 'sandbox-denied)
                    (typep condition 'sandbox-unavailable)
                    (typep condition 'tool-outcome-unknown))
            (error condition))
          (let ((should-retry
                  (and retry-p
                       (< attempt max-attempts)
                       (handler-case
                           (not (null (funcall retry-p condition)))
                         (error () nil)))))
            (if should-retry
                (progn
                  (%tool-executor-record-metric executor :retry)
                  nil)
                (if side-effecting-p
                    (error 'tool-outcome-unknown
                           :tool-id tool-id
                           :cause condition
                           :reason (format nil "Handler failed after side-effect intent: ~A"
                                           condition))
                    (error condition)))))))))

(defun execute-tool-pipeline (executor tool-call execution-context)
  "Execute TOOL-CALL through the centralized M11 pipeline.

Pipeline order: handler/argument resolution -> pre-execute waterfall hooks ->
Security Manager policy decision -> permission audit -> monotonic deny-only
guards -> fail-closed sandbox -> one-shot approval (:ASK/:NEVER) -> frozen
argument intent -> timeout/retry/cancellation wrappers -> output
validation/content projection."
  (check-type executor <tool-executor>)
  (check-type tool-call <tool-call>)
  (check-type execution-context <tool-execution-context>)
  (let* ((tool-id (tool-call-name tool-call))
         (handler (or (tool-executor-find executor tool-id)
                      (error 'unknown-tool-handler :tool-id tool-id)))
         (definition (tool-execution-context-definition execution-context))
         (permission (tool-executor-find-permission executor tool-id))
         (arguments (if definition
                        (validate-tool-arguments definition (tool-call-arguments tool-call))
                        (freeze-tool-arguments (tool-call-arguments tool-call)))))
    (let ((previous-permission (tool-execution-context-permission execution-context))
          (previous-sandbox-policy
            (tool-execution-context-sandbox-policy execution-context))
          (previous-sandbox-backend
            (tool-execution-context-sandbox-backend execution-context))
          (previous-sandbox-enforcement
            (tool-execution-context-sandbox-enforcement execution-context))
          (previous-question-hook
            (tool-execution-context-question-hook execution-context))
          (previous-timeout (tool-execution-context-timeout execution-context))
          (previous-security-manager
            (tool-execution-context-security-manager execution-context))
          (previous-security-decision
            (tool-execution-context-security-decision execution-context))
          (previous-execution-service
            (tool-execution-context-execution-service execution-context)))
      (unwind-protect
           (progn
             (setf (slot-value execution-context 'permission) permission
                   (slot-value execution-context 'question-hook)
                   (tool-executor-question-hook executor)
                   (slot-value execution-context 'security-manager)
                   (%pipeline-security-manager executor execution-context)
                   (slot-value execution-context 'execution-service)
                   (or (tool-execution-context-execution-service execution-context)
                       (tool-executor-execution-service executor))
                   (slot-value execution-context 'security-decision) nil)
             (setf arguments
                   (%run-pre-execute-hooks executor tool-call definition permission
                                           arguments execution-context))
             (setf arguments
                   (if definition
                       (validate-tool-arguments definition arguments)
                       (freeze-tool-arguments arguments)))
             (let* ((frozen-arguments (freeze-tool-arguments arguments))
                    (security-decision
                      (%evaluate-tool-call-security
                       executor tool-call definition permission execution-context
                       frozen-arguments)))
               (%notify-tool-observer
                execution-context
                :event :permission
                :tool-call tool-call
                :tool-id tool-id
                :permission permission
                :arguments (freeze-tool-arguments frozen-arguments))
               (%run-guards executor tool-call execution-context frozen-arguments)
               (multiple-value-bind (sandbox-policy sandbox-backend sandbox-enforcement)
                   (%resolve-sandbox executor tool-call execution-context frozen-arguments)
                 (setf (slot-value execution-context 'sandbox-policy) sandbox-policy
                       (slot-value execution-context 'sandbox-backend) sandbox-backend
                       (slot-value execution-context 'sandbox-enforcement) sandbox-enforcement
                       (slot-value execution-context 'timeout)
                       (%tool-effective-timeout executor definition execution-context))
                 (%check-approval executor tool-call definition permission
                                  frozen-arguments execution-context
                                  security-decision)
                 (%notify-tool-observer
                  execution-context
                  :event :side-effect-intent
                  :tool-call tool-call
                  :tool-id tool-id
                  :arguments (freeze-tool-arguments frozen-arguments))
                 (let ((raw-result
                         (%call-handler-with-wrappers
                          executor tool-call definition permission handler
                          frozen-arguments execution-context)))
                   (if definition
                       (project-tool-output definition raw-result execution-context)
                       (if (stringp raw-result)
                           raw-result
                           (format nil "~A" raw-result)))))))
        (setf (slot-value execution-context 'permission) previous-permission
              (slot-value execution-context 'sandbox-policy) previous-sandbox-policy
              (slot-value execution-context 'sandbox-backend) previous-sandbox-backend
              (slot-value execution-context 'sandbox-enforcement) previous-sandbox-enforcement
              (slot-value execution-context 'question-hook) previous-question-hook
              (slot-value execution-context 'timeout) previous-timeout
              (slot-value execution-context 'security-manager) previous-security-manager
              (slot-value execution-context 'security-decision) previous-security-decision
              (slot-value execution-context 'execution-service) previous-execution-service)))))

(defun %tool-telemetry-metric (tool-id status)
  (record-telemetry-metric
   (make-telemetry-metric
    :name "tool.executions"
    :kind :counter
    :value 1
    :attributes (list :tool.id (string-downcase (symbol-name tool-id))
                      :tool.status status))))

(defmethod execute-tool-call ((executor <tool-executor>) tool-call execution-context)
  (check-type tool-call <tool-call>)
  (check-type execution-context <tool-execution-context>)
  (%tool-executor-record-metric executor :execution)
  (let ((tool-id (tool-call-name tool-call))
        (tool-call-id (tool-call-id tool-call)))
    (call-with-telemetry-span
     "tool.execute" :tool
     (lambda ()
       (handler-case
           (let ((result (execute-tool-pipeline executor tool-call execution-context)))
             (%tool-executor-record-metric executor :success)
             (%tool-telemetry-metric tool-id :ok)
             result)
         (tool-approval-denied (condition)
           (%tool-executor-record-metric executor :denied)
           (%tool-telemetry-metric tool-id :denied)
           (error condition))
         (tool-guard-denied (condition)
           (%tool-executor-record-metric executor :denied)
           (%tool-telemetry-metric tool-id :denied)
           (error condition))
         (tool-permission-denied (condition)
           (%tool-executor-record-metric executor :denied)
           (%tool-telemetry-metric tool-id :denied)
           (error condition))
         (sandbox-denied (condition)
           (%tool-executor-record-metric executor :denied)
           (%tool-telemetry-metric tool-id :denied)
           (error condition))
         (sandbox-unavailable (condition)
           (%tool-executor-record-metric executor :error)
           (%tool-telemetry-metric tool-id :error)
           (error condition))
         (tool-execution-cancelled (condition)
           (%tool-executor-record-metric executor :cancelled)
           (%tool-telemetry-metric tool-id :cancelled)
           (error condition))
         (tool-timeout-error (condition)
           (%tool-executor-record-metric executor :timeout)
           (%tool-telemetry-metric tool-id :timeout)
           (error condition))
         (tool-outcome-unknown (condition)
           (%tool-executor-record-metric executor :unknown)
           (%tool-telemetry-metric tool-id :unknown)
           (error condition))
         (error (condition)
           (%tool-executor-record-metric executor :error)
           (%tool-telemetry-metric tool-id :error)
           (error condition))))
     :attributes (list :tool.id (string-downcase (symbol-name tool-id))
                       :tool.call_id (or tool-call-id "")))))
