(in-package #:ailh-workflow)

;;; RFC-0021 workflow activity execution, handler registry, idempotency, and task adaptation

(defgeneric workflow-execute-activity (service activity context)
  (:documentation "Execute ACTIVITY through the guarded workflow activity Effect boundary."))

(defun workflow-service-activity-handler (service activity-type)
  "Return the registered handler for ACTIVITY-TYPE in SERVICE, or NIL."
  (let ((handlers (workflow-service-activity-handlers service))
        (type (percent-workflow-keyword activity-type)))
    (cond
      ((null handlers) nil)
      ((hash-table-p handlers) (gethash type handlers))
      ((%plist-p handlers) (getf handlers type))
      ((%proper-list-p handlers)
       (let ((entry (assoc type handlers :test #'eq)))
         (or (cdr entry)
             (cdr (assoc activity-type handlers :test #'equal)))))
      (t nil))))

(defun percent-workflow-keyword (value)
  (cond
    ((keywordp value) value)
    ((symbolp value) (intern (string-upcase (symbol-name value)) :keyword))
    ((stringp value) (intern (string-upcase value) :keyword))
    (t value)))

(defun register-workflow-activity-handler
    (service activity-type handler &key replace)
  "Register HANDLER for ACTIVITY-TYPE in SERVICE.

The handler receives an activity context plist and may return any safe value."
  (check-type service workflow-service)
  (unless (or (functionp handler)
              (and (symbolp handler) (fboundp handler)))
    (error 'invalid-workflow-execution
           :reason (format nil "Workflow activity handler must be callable, got ~S."
                           handler)))
  (let* ((type (percent-workflow-keyword activity-type))
         (handlers (workflow-service-activity-handlers service))
         (table (cond
                  ((null handlers) (make-hash-table :test #'eq))
                  ((hash-table-p handlers) handlers)
                  ((%plist-p handlers)
                   (let ((new (make-hash-table :test #'eq)))
                     (loop for (key value) on handlers by #'cddr
                           do (setf (gethash key new) value))
                     new))
                  ((%proper-list-p handlers)
                   (let ((new (make-hash-table :test #'eq)))
                     (dolist (entry handlers)
                       (when (consp entry)
                         (setf (gethash (car entry) new) (cdr entry))))
                     new))
                  (t (make-hash-table :test #'eq)))))
    (when (and (gethash type table) (not replace))
      (error 'invalid-workflow-execution
             :reason (format nil "Workflow activity handler for ~S already registered." type)))
    (setf (gethash type table)
          (cond
            ((functionp handler) handler)
            ((and (symbolp handler) (fboundp handler)) (symbol-function handler))
            (t handler))
          (workflow-service-activity-handlers service) table))
  handler)

(defun %workflow-service-task-enabled-p (service)
  (let ((task-service (workflow-service-task-service service)))
    (and task-service
         (or (typep task-service 'task-service)
             (typep task-service 'task-store)))))

(defun %workflow-task-safe-id (value)
  (let ((string (workflow-instance-key-string value)))
    (subseq (map 'string
                 (lambda (character)
                   (if (or (alphanumericp character)
                           (member character '(#\- #\_ #\. #\:) :test #'char=))
                       character
                       #\-))
                 string)
            0 (min 200 (length string)))))

(defun %workflow-activity-task-id (service payload)
  (let ((service-prefix (if (workflow-service-task-service service) "workflow" "wf")))
    (%workflow-task-safe-id
     (format nil "~A:~A:~A"
             service-prefix
             (or (getf payload :workflow-id) :standalone)
             (or (getf payload :step-id) (getf payload :activity-id) :activity)))))

(defun %workflow-service-objective (prefix payload)
  (format nil "~A ~A step ~A"
          prefix
          (or (getf payload :workflow-id) "standalone")
          (or (getf payload :step-id) (getf payload :activity-id) "activity")))

(defun %workflow-task-create-or-find (service task-id objective payload context)
  (let* ((task-service (workflow-service-task-service service))
         (existing (handler-case (find-task task-service task-id context)
                     (error () nil))))
    (or existing
        (handler-case
            (create-task
             task-service
             (list :id task-id
                   :objective objective
                   :state :ready
                   :metadata (list :workflow-id (getf payload :workflow-id)
                                   :step-id (getf payload :step-id)
                                   :activity-id (getf payload :activity-id)
                                   :activity-type (getf payload :activity-type)
                                   :workflow-activity-p t))
             context)
          (error (condition)
            (error 'invalid-workflow-execution
                   :reason (format nil "Failed to create Task for workflow activity: ~A"
                                   condition)))))))

(defun %workflow-task-start-if-needed (service task-id payload context)
  (let* ((task-service (workflow-service-task-service service))
         (task (find-task task-service task-id context)))
    (when task
      (case (task-state task)
        ((:created :pending)
         (task-ready task-service task-id context)
         (task-start task-service task-id (getf payload :workflow-id) context))
        (:ready
         (task-start task-service task-id (getf payload :workflow-id) context))
        (otherwise task)))))

(defun %workflow-task-complete-if-needed (service task-id payload result context)
  (let* ((task-service (workflow-service-task-service service))
         (task (find-task task-service task-id context)))
    (when task
      (case (task-state task)
        (:running
         (task-complete
          task-service task-id
          (list :task-id task-id
                :status :completed
                :content (if (%safe-data-p result) (%copy-data result)
                             (format nil "~A" result))
                :metadata (list :workflow-id (getf payload :workflow-id)
                                :step-id (getf payload :step-id)))
          context))
        (otherwise task)))))

(defun %workflow-task-fail-if-needed (service task-id payload reason context)
  (declare (ignore payload))
  (let* ((task-service (workflow-service-task-service service))
         (task (find-task task-service task-id context)))
    (when task
      (case (task-state task)
        ((:running :blocked)
         (task-fail task-service task-id (princ-to-string reason) context))
        ((:ready :created :pending)
         (task-block task-service task-id (princ-to-string reason) context))
        (otherwise task)))))

(defun %workflow-task-cancel-if-needed (service task-id reason context)
  (let* ((task-service (workflow-service-task-service service))
         (task (handler-case (find-task task-service task-id context)
                 (error () nil))))
    (when task
      (unless (member (task-state task) '(:completed :cancelled) :test #'eq)
        (handler-case
            (task-cancel task-service task-id (princ-to-string reason) context)
          (error () task))))))

(defun %workflow-service-activity-task-id-for (service payload context)
  (let ((provided (and (%plist-p context)
                       (or (getf context :task-id) (getf context :activity-task-id)))))
    (or provided (%workflow-activity-task-id service payload))))

(defun %workflow-service-activity-context (payload context)
  (let* ((plist-context (when (%plist-p context) context))
         (activity-context (list
                            :workflow-id (getf payload :workflow-id)
                            :step-id (getf payload :step-id)
                            :activity-id (getf payload :activity-id)
                            :activity-type (getf payload :activity-type)
                            :attempt (getf payload :attempt)
                            :idempotency-key (getf payload :idempotency-key)
                            :logical-operation-id (getf payload :logical-operation-id)
                            :input-references (getf payload :input-references)
                            :metadata (getf payload :metadata)
                            :input (or (getf plist-context :input)
                                       (getf payload :input))
                            :previous (getf plist-context :previous)
                            :outputs (getf plist-context :outputs)
                            :prompt (or (getf plist-context :prompt)
                                        (getf payload :prompt))
                            :now (or (getf plist-context :now)
                                     (platform-monotonic-seconds))
                            :cancellation-token (or (getf plist-context :cancellation-token)
                                                    (and (typep context 'context)
                                                         (context-cancellation-token
                                                          context)))
                            :context context)))
    (if (typep context 'context)
        (append activity-context (list :kernel-context context))
        activity-context)))

(defun %workflow-service-callable-handler (value)
  (cond
    ((null value) nil)
    ((functionp value) value)
    ((and (symbolp value) (fboundp value)) (symbol-function value))
    (t nil)))

(defun %workflow-service-store-activity-record (service record)
  (with-lock ((%workflow-service-lock service))
    (let* ((key (list (activity-idempotency-key record)
                      (activity-attempt record))))
      (setf (gethash key (%workflow-service-activity-records service)) record)
      (unless (member key (%workflow-service-activity-record-order service)
                      :test #'equal)
        (setf (%workflow-service-activity-record-order service)
              (append (%workflow-service-activity-record-order service)
                      (list key))))))
  record)

(defun workflow-service-activity-record (service idempotency-key attempt)
  "Return the stored activity record for KEY/ATTEMPT, or NIL."
  (with-lock ((%workflow-service-lock service))
    (gethash (list idempotency-key attempt)
             (%workflow-service-activity-records service))))

(defun workflow-service-activity-records (service)
  "Return all stored activity records in dispatch order."
  (check-type service workflow-service)
  (with-lock ((%workflow-service-lock service))
    (loop for key in (%workflow-service-activity-record-order service)
          for record = (gethash key (%workflow-service-activity-records service))
          when record collect record)))

(defun %workflow-service-safe-output (value)
  (if (%safe-data-p value)
      (%copy-data value)
      (format nil "~A" value)))

(defun %workflow-service-activity-record-from-payload (payload)
  (make-workflow-activity-record
   :id (or (getf payload :activity-id) (getf payload :step-id))
   :workflow-id (or (getf payload :workflow-id) :standalone)
   :step-id (or (getf payload :step-id) (getf payload :activity-id))
   :attempt (or (getf payload :attempt) 0)
   :activity-type (or (getf payload :activity-type) :function)
   :idempotency-key (getf payload :idempotency-key)
   :status :starting
   :input-reference (getf payload :input-references)
   :metadata (getf payload :metadata)))

(defmethod workflow-service-execute-effect-activity
    ((service workflow-service) payload
     &key context cancellation-token effect)
  (declare (ignore cancellation-token effect))
  (unless (%plist-p payload)
    (error 'invalid-workflow-execution
           :reason (format nil "Workflow activity Effect payload must be a plist, got ~S."
                           payload)))
  (let* ((idempotency-key (or (getf payload :idempotency-key)
                              (and (getf payload :workflow-id)
                                   (workflow-idempotency-key
                                    (getf payload :workflow-id)
                                    (or (getf payload :step-id)
                                        (getf payload :activity-id))))))
         (attempt (or (getf payload :attempt) 0))
         (payload (if idempotency-key
                      (list* :idempotency-key idempotency-key payload)
                      payload))
         (existing (and idempotency-key
                        (workflow-service-activity-record
                         service idempotency-key attempt))))
    (unless (and (stringp idempotency-key) (plusp (length idempotency-key)))
      (error 'invalid-workflow-execution
             :reason "Workflow activity dispatch requires a stable non-empty idempotency key."))
    (when existing
      (return-from workflow-service-execute-effect-activity
        (let ((reference (activity-result-reference existing)))
          (cond
            ((%plist-p reference)
             (case (getf reference :status)
               (:failed
                (error 'invalid-workflow-execution
                       :reason (or (getf reference :reason)
                                   "Previously dispatched workflow activity failed.")))
               (:indeterminate
                (error 'workflow-activity-indeterminate
                       :workflow-id (getf payload :workflow-id)
                       :activity-id (or (getf payload :activity-id)
                                        (getf payload :step-id))
                       :idempotency-key idempotency-key
                       :reason (or (getf reference :reason)
                                   "Previously dispatched workflow activity is indeterminate.")))
               (otherwise (getf reference :output))))
            (t reference)))))
    (let* ((record (%workflow-service-activity-record-from-payload payload))
           (activity-type (or (getf payload :activity-type) :function))
           (handler (or (workflow-service-activity-handler service activity-type)
                        (%workflow-service-callable-handler (getf payload :handler))))
           (activity-context (%workflow-service-activity-context
                              payload
                              (or (and (typep context 'context) context)
                                  (and (%plist-p context) context))))
           (task-id (and (%workflow-service-task-enabled-p service)
                         (%workflow-service-activity-task-id-for service payload context))))
      (unless handler
        (error 'invalid-workflow-execution
               :reason (format nil "No workflow activity handler registered for type ~S."
                               activity-type)))
      (setf (activity-status record) :executing
            (activity-started-at record) (platform-monotonic-seconds)
            (activity-attempt record) attempt)
      (%workflow-service-store-activity-record service record)
      (when task-id
        (%workflow-task-create-or-find
         service task-id
         (%workflow-service-objective "Workflow activity" payload)
         payload activity-context)
        (%workflow-task-start-if-needed service task-id payload activity-context))
      (when idempotency-key
        (workflow-service-append-event
         service :workflow/activity-dispatched
         (list :instance-id (getf payload :workflow-id)
               :workflow-id (getf payload :workflow-id)
               :step-id (getf payload :step-id)
               :activity-id (getf payload :activity-id)
               :activity-type activity-type
               :attempt attempt
               :idempotency-key idempotency-key)
         :context (if (typep context 'context) context nil)))
      (handler-case
          (let ((result (funcall handler activity-context)))
            (setf (activity-status record) :result-recorded)
            (setf (activity-result-reference record)
                  (list :status :completed :output (%workflow-service-safe-output result)))
            (setf (activity-status record) :committed
                  (activity-completed-at record) (platform-monotonic-seconds))
            (%workflow-service-store-activity-record service record)
            (when task-id
              (%workflow-task-complete-if-needed service task-id payload result context))
            result)
        (workflow-activity-indeterminate (condition)
          (setf (activity-status record) :indeterminate
                (activity-result-reference record)
                (list :status :indeterminate
                      :reason (princ-to-string condition))
                (activity-completed-at record) (platform-monotonic-seconds))
          (%workflow-service-store-activity-record service record)
          (when task-id
            (%workflow-task-fail-if-needed service task-id payload condition context))
          (error condition))
        (error (condition)
          (setf (activity-status record) :failed
                (activity-result-reference record)
                (list :status :failed :reason (princ-to-string condition))
                (activity-completed-at record) (platform-monotonic-seconds))
          (%workflow-service-store-activity-record service record)
          (when task-id
            (%workflow-task-fail-if-needed service task-id payload condition context))
          (error condition))))))

(defun %workflow-service-activity-result (activity status
                                          &key output condition-text condition
                                            attempts waiting-kind waiting-for)
  (make-instance 'workflow-activity-result
                 :activity (and (typep activity 'workflow-activity) activity)
                 :activity-id (cond
                                ((typep activity 'workflow-activity)
                                 (workflow-activity-id activity))
                                ((typep activity 'workflow-activity-record)
                                 (activity-id activity))
                                ((%plist-p activity)
                                 (or (getf activity :id) (getf activity :activity-id)))
                                (t activity))
                 :index 0
                 :kind (cond
                         ((typep activity 'workflow-activity)
                          (workflow-activity-kind activity))
                         ((typep activity 'workflow-activity-record)
                          (activity-type activity))
                         (t :function))
                 :status status
                 :attempts (or attempts 1)
                 :output output
                 :condition-text condition-text
                 :condition condition
                 :waiting-kind waiting-kind
                 :waiting-for waiting-for))

(defun %workflow-service-effective-context (service context)
  (cond
    ((typep context 'context) context)
    ((and (%plist-p context) (typep (getf context :kernel-context) 'context))
     (getf context :kernel-context))
    ((current-context) (current-context))
    ((and (current-kernel) (kernel-context (current-kernel)))
     (kernel-context (current-kernel)))
    ((and (workflow-service-effect-pipeline service) nil) nil)
    (t nil)))

(defmethod workflow-execute-activity ((service workflow-service) activity context)
  (let* ((plist-context (when (%plist-p context) context))
         (activity (cond
                     ((typep activity 'workflow-activity) activity)
                     ((typep activity 'workflow-activity-record) activity)
                     ((typep activity 'workflow-step-instance)
                      (or (let* ((instance (workflow-service-instance
                                            service (step-instance-workflow-id activity)))
                                 (version (and instance
                                               (or (workflow-instance-definition instance)
                                                   (handler-case
                                                       (workflow-service-resolve-version
                                                        service
                                                        (workflow-definition-id-of instance)
                                                        (workflow-version-of instance))
                                                     (error () nil))))))
                            (and version
                                 (workflow-version-activity
                                  version (step-instance-definition-step-id activity))))
                          (make-workflow-activity
                           :id (step-instance-definition-step-id activity)
                           :kind :function
                           :runtime-workflow-id (step-instance-workflow-id activity)
                           :runtime-step-id (step-instance-definition-step-id activity)
                           :attempt (step-instance-attempt activity))))
                     ((%plist-p activity) activity)
                     (t
                      (error 'invalid-workflow-execution
                             :reason (format nil "Unsupported workflow activity ~S." activity)))))
         (workflow-id (or (getf plist-context :workflow-id)
                          (getf plist-context :run-id)
                          (and (typep activity 'workflow-activity)
                               (%workflow-activity-runtime-workflow-id activity))
                          (and (typep activity 'workflow-activity-record)
                               (activity-workflow-id activity))
                          (and (%plist-p activity) (getf activity :workflow-id))
                          :standalone))
         (step-id (or (getf plist-context :step-id)
                      (cond
                        ((typep activity 'workflow-activity)
                         (or (%workflow-activity-runtime-step-id activity)
                             (workflow-activity-id activity)))
                        ((typep activity 'workflow-activity-record)
                         (activity-step-id activity))
                        ((%plist-p activity)
                         (or (getf activity :step-id) (getf activity :id)))
                        (t :activity))))
         (payload (%workflow-activity-effect-payload
                   activity
                   :workflow-id workflow-id
                   :step-id step-id
                   :input-references (or (getf plist-context :input-references)
                                         (and (%plist-p activity)
                                              (getf activity :input-references))
                                         (getf plist-context :input))
                   :handler (and (typep activity 'workflow-activity)
                                 (workflow-activity-handler activity))
                   :metadata (or (getf plist-context :metadata)
                                 (and (typep activity 'workflow-activity)
                                      (workflow-activity-metadata activity))
                                 (and (%plist-p activity) (getf activity :metadata)))))
         (pipeline (or (workflow-service-effect-pipeline service)
                       (and (typep context 'context)
                            (context-kernel context)
                            (ailh-kernel:kernel-effect-pipeline
                             (context-kernel context)))
                       (and (current-kernel)
                            (ailh-kernel:kernel-effect-pipeline (current-kernel)))))
         (token (or (getf plist-context :cancellation-token)
                    (and (typep context 'context)
                                             (context-cancellation-token context)))))
    (if pipeline
        (progn
          (when (null (effect-pipeline-handler pipeline
                                               +workflow-activity-dispatch-effect-type+))
            (install-workflow-activity-effect-handler pipeline service
                                                      :owner :workflow-service))
          (let* ((effect (make-effect +workflow-activity-dispatch-effect-type+
                                      :payload payload
                                      :context (%workflow-service-effective-context service context)
                                      :cancellation-token token
                                      :metadata (list :component :workflow
                                                      :workflow-id workflow-id
                                                      :step-id step-id
                                                      :activity-id (getf payload :activity-id)
                                                      :activity-type (getf payload :activity-type)
                                                      :idempotency-key (getf payload :idempotency-key)
                                                      :attempt (getf payload :attempt))))
                 (effect-result (submit-effect pipeline effect
                                               :context (%workflow-service-effective-context
                                                         service context))))
            (case (effect-result-status effect-result)
              (:succeeded
               (%workflow-service-activity-result
                activity :completed
                :output (effect-result-value effect-result)
                :attempts (1+ (or (getf payload :attempt) 0))))
              (:failed
               (let ((condition (effect-result-condition effect-result)))
                 (%workflow-service-activity-result
                  activity
                  (if (typep condition 'workflow-activity-indeterminate)
                      :indeterminate :failed)
                  :condition condition
                  :condition-text (and condition (princ-to-string condition))
                  :attempts (1+ (or (getf payload :attempt) 0)))))
              (:cancelled
               (%workflow-service-activity-result
                activity :cancelled
                :condition-text "Activity Effect cancelled."
                :attempts (1+ (or (getf payload :attempt) 0))))
              (:timed-out
               (%workflow-service-activity-result
                activity :timed-out
                :condition-text "Activity Effect timed out."
                :attempts (1+ (or (getf payload :attempt) 0))))
              ((:denied :unauthorized)
               (%workflow-service-activity-result
                activity :denied
                :condition-text (format nil "Activity Effect ~A by policy."
                                        (effect-result-status effect-result))
                :condition (effect-result-condition effect-result)
                :attempts (1+ (or (getf payload :attempt) 0))))
              (:no-handler
               (%workflow-service-activity-result
                activity :failed
                :condition-text "No :WORKFLOW/ACTIVITY-DISPATCH handler registered."
                :attempts (1+ (or (getf payload :attempt) 0))))
              (otherwise
               (%workflow-service-activity-result
                activity :failed
                :condition-text (format nil "Unexpected workflow activity Effect status ~S."
                                        (effect-result-status effect-result))
                :attempts (1+ (or (getf payload :attempt) 0)))))))
        (handler-case
            (let ((value (workflow-service-execute-effect-activity
                          service payload
                          :context (or (%workflow-service-effective-context service context)
                                       context)
                          :cancellation-token token)))
              (%workflow-service-activity-result
               activity :completed
               :output value
               :attempts (1+ (or (getf payload :attempt) 0))))
          (workflow-activity-indeterminate (condition)
            (%workflow-service-activity-result
             activity :indeterminate
             :condition condition
             :condition-text (princ-to-string condition)
             :attempts (1+ (or (getf payload :attempt) 0))))
          (error (condition)
            (%workflow-service-activity-result
             activity :failed
             :condition condition
             :condition-text (princ-to-string condition)
             :attempts (1+ (or (getf payload :attempt) 0))))))))

