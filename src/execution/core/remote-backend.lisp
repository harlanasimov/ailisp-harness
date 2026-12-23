(in-package #:ailh-execution-core)

;;; Remote worker execution backend

(defclass remote-worker-execution-backend (execution-backend)
  ((registry :initarg :registry
             :reader remote-execution-backend-registry)
   (channel :initarg :channel
            :reader remote-execution-backend-channel)
   (max-timestamp-skew :initarg :max-timestamp-skew
                       :initform nil
                       :reader remote-execution-backend-max-timestamp-skew)
   (active-executions :initform (make-hash-table :test #'equal)
                      :accessor %remote-backend-active-executions)
   (active-order :initform nil
                 :accessor %remote-backend-active-order)
   (seen-executions :initform (make-hash-table :test #'equal)
                    :reader %remote-backend-seen-executions)
   (seen-order :initform nil
               :accessor %remote-backend-seen-order)
   (lock :initform (make-lock :name "remote-worker-execution-backend")
         :reader %remote-backend-lock))
  (:documentation "Execution backend that dispatches requests to authenticated remote workers."))

(defun make-remote-worker-execution-backend (&key (id :remote-worker)
                                                   (name "Remote worker execution backend")
                                                   (operations :all)
                                                   registry channel
                                                   (max-timestamp-skew nil)
                                                   capabilities configuration)
  "Create a REMOTE-WORKER-EXECUTION-BACKEND.

The backend declares L5 remote isolation and native resource quota enforcement."
  (unless (typep registry 'worker-registry)
    (%execution-invalid-backend "Remote execution backend requires a worker-registry."))
  (unless (typep channel 'remote-execution-channel)
    (%execution-invalid-backend "Remote execution backend requires a remote-execution-channel."))
  (when (and max-timestamp-skew
             (not (and (realp max-timestamp-skew) (plusp max-timestamp-skew))))
    (%execution-invalid-backend "Remote backend max-timestamp-skew must be NIL or a positive real."))
  (let ((declared-capabilities
          (append (list :operations operations
                        :isolation-level :l5
                        :remote-execution t
                        :cancellation t
                        :artifact-transfer t
                        :enforced-resources (copy-list +remote-enforced-resources+))
                  (copy-tree capabilities))))
    (make-instance 'remote-worker-execution-backend
                   :id id
                   :name name
                   :registry registry
                   :channel channel
                   :max-timestamp-skew max-timestamp-skew
                   :capabilities declared-capabilities
                   :configuration configuration)))

(defmethod backend-isolation-descriptor ((backend remote-worker-execution-backend))
  (append (call-next-method)
          (list :remote-protocol-version +remote-execution-protocol-version+
                :remote-worker-registry-p t)))

(defun remote-backend-active-executions (backend)
  "Return active remote execution summaries for BACKEND."
  (check-type backend remote-worker-execution-backend)
  (let (result)
    (with-lock ((%remote-backend-lock backend))
      (dolist (execution-id (%remote-backend-active-order backend))
        (let ((entry (gethash execution-id (%remote-backend-active-executions backend))))
          (when entry
            (setf result
                  (append result
                          (list (list :execution-id execution-id
                                      :worker-id (remote-worker-id (getf entry :worker))
                                      :last-sequence (getf entry :last-sequence)
                                      :cancel-requested-p
                                      (and (getf entry :cancel-requested-p) t)))))))))
    result))

(defun %remote-backend-select-worker (backend request plan)
  (let* ((operation (execution-request-operation request))
         (profile (execution-request-profile request))
         (profile-id (and profile (execution-profile-id profile)))
         (metadata (execution-request-metadata request))
         (requested-worker-id (getf metadata :remote-worker-id))
         (limits (execution-isolation-plan-limits plan))
         (registry (remote-execution-backend-registry backend))
         (channel (remote-execution-backend-channel backend)))
    (if requested-worker-id
        (let ((worker (find-remote-worker registry requested-worker-id)))
          (unless worker
            (error 'remote-worker-unavailable
                   :worker-id requested-worker-id
                   :reason "Requested remote worker is not registered."))
          (unless (and (remote-worker-authenticated-p worker)
                       (eq (remote-worker-health-status worker) :healthy)
                       (worker-supports-operation-p worker operation)
                       (worker-supports-profile-p worker profile-id)
                       (worker-has-capacity-p worker limits)
                       (remote-channel-available-p channel worker))
            (error 'remote-worker-unavailable
                   :worker-id requested-worker-id
                   :reason "Requested remote worker is unhealthy, incapable, or lacks capacity."))
          worker)
        (let* ((discovered (discover-workers
                            registry
                            :capabilities (list operation)
                            :profile profile-id
                            :healthy-only t))
               (candidates (remove-if-not
                            (lambda (worker)
                              (and (remote-worker-authenticated-p worker)
                                   (worker-has-capacity-p worker limits)
                                   (remote-channel-available-p channel worker)))
                            discovered)))
          (or (first candidates)
              (error 'remote-worker-unavailable
                     :reason (if discovered
                                 "No healthy remote worker has sufficient resource capacity."
                                 "No authenticated healthy remote worker supports the request.")))))))

(defun %coerce-remote-message (value)
  (if (typep value 'remote-execution-message)
      value
      (if (%proper-plist-p value)
          (make-remote-execution-message
           :type (getf value :type)
           :protocol-version (or (getf value :protocol-version)
                                 +remote-execution-protocol-version+)
           :worker-id (getf value :worker-id)
           :execution-id (getf value :execution-id)
           :request-id (getf value :request-id)
           :correlation-id (getf value :correlation-id)
           :sequence (or (getf value :sequence) 1)
           :timestamp (or (getf value :timestamp) (platform-universal-time))
           :auth-context (getf value :auth-context)
           :payload (getf value :payload))
          (%remote-protocol-error "Remote channel must return a message or message plist."))))

(defun %remote-backend-register-seen (backend execution-id state &optional response)
  (with-lock ((%remote-backend-lock backend))
    (let ((id (list :execution-id execution-id)))
      (setf (gethash id (%remote-backend-seen-executions backend))
            (list :state state :response response)))
    (unless (member execution-id (%remote-backend-seen-order backend) :test #'equal)
      (setf (%remote-backend-seen-order backend)
            (append (%remote-backend-seen-order backend) (list execution-id))))
    (when (> (length (%remote-backend-seen-order backend)) 1024)
      (let ((oldest (first (%remote-backend-seen-order backend))))
        (remhash (list :execution-id oldest) (%remote-backend-seen-executions backend))
        (setf (%remote-backend-seen-order backend)
              (rest (%remote-backend-seen-order backend)))))))

(defun %remote-backend-seen-execution (backend execution-id)
  (with-lock ((%remote-backend-lock backend))
    (gethash (list :execution-id execution-id)
             (%remote-backend-seen-executions backend))))

(defun %remote-backend-register-active (backend execution-id worker submit-message)
  (with-lock ((%remote-backend-lock backend))
    (setf (gethash execution-id (%remote-backend-active-executions backend))
          (list :worker worker
                :submit-message submit-message
                :last-sequence (remote-message-sequence submit-message)
                :started-at (platform-monotonic-seconds)
                :cancel-requested-p nil))
    (unless (member execution-id (%remote-backend-active-order backend) :test #'equal)
      (setf (%remote-backend-active-order backend)
            (append (%remote-backend-active-order backend) (list execution-id)))))
  submit-message)

(defun %remote-backend-unregister-active (backend execution-id)
  (with-lock ((%remote-backend-lock backend))
    (remhash execution-id (%remote-backend-active-executions backend))
    (setf (%remote-backend-active-order backend)
          (remove execution-id (%remote-backend-active-order backend)
                  :test #'equal))))

(defun %remote-backend-active-entry (backend execution-id)
  (with-lock ((%remote-backend-lock backend))
    (gethash execution-id (%remote-backend-active-executions backend))))

(defun %remote-backend-next-message (backend execution-id type &key payload)
  (let ((entry (%remote-backend-active-entry backend execution-id)))
    (unless entry
      (return-from %remote-backend-next-message nil))
    (let* ((submit (getf entry :submit-message))
           (worker (getf entry :worker))
           (sequence (1+ (getf entry :last-sequence)))
           (message
             (make-remote-execution-message
              :type type
              :protocol-version +remote-execution-protocol-version+
              :worker-id (remote-worker-id worker)
              :execution-id execution-id
              :request-id (remote-message-request-id submit)
              :correlation-id (remote-message-correlation-id submit)
              :sequence sequence
              :timestamp (platform-universal-time)
              :auth-context (remote-auth-context worker)
              :payload payload)))
      (with-lock ((%remote-backend-lock backend))
        (let ((table (%remote-backend-active-executions backend))
              (current (gethash execution-id
                                (%remote-backend-active-executions backend))))
          (when current
            (setf (getf current :last-sequence) sequence)
            (when (eq type :execution-cancel)
              (setf (getf current :cancel-requested-p) t))
            (setf (gethash execution-id table) current))))
      message)))

(defun %remote-submit-payload (backend request plan execution-id)
  (declare (ignore backend))
  (let* ((profile (execution-request-profile request))
         (token (execution-request-capability-token request))
         (capability (cond ((typep token 'capability) (capability-data token))
                           (token token)
                           (t nil)))
         (limits (execution-isolation-plan-limits plan)))
    (list :operation (execution-request-operation request)
          :parameters (copy-tree (execution-request-parameters request))
          :profile (and profile (execution-profile-data profile))
          :resource-limits (copy-tree limits)
          :isolation-plan (execution-isolation-plan-data plan)
          :capability capability
          :timeout (execution-request-timeout request)
          :idempotency-key (or (getf (execution-request-metadata request)
                                     :idempotency-key)
                               execution-id)
          :artifacts (copy-tree (getf (execution-request-metadata request)
                                      :artifacts)))))

(defun %remote-result-from-message (backend request response worker submit)
  (let* ((execution-id (execution-request-id request))
         (worker-id (remote-worker-id worker))
         (payload (remote-message-payload response)))
    (validate-remote-execution-message
     response
     :worker worker
     :expected-execution-id execution-id
     :expected-request-id (remote-message-request-id submit)
     :expected-correlation-id (remote-message-correlation-id submit)
     :min-sequence (remote-message-sequence submit)
     :now (platform-universal-time)
     :max-age (remote-execution-backend-max-timestamp-skew backend))
    (unless (member (remote-message-type response)
                    '(:execution-completed :execution-failed) :test #'eq)
      (%remote-protocol-error
       (format nil "Unexpected remote response type ~S." (remote-message-type response))
       :worker-id worker-id :execution-id execution-id))
    (%validate-remote-result-payload payload request execution-id worker-id)
    (let* ((payload-status (getf payload :status))
           (status (cond (payload-status payload-status)
                         ((eq (remote-message-type response) :execution-failed) :failed)
                         (t :completed)))
           (usage (copy-tree (getf payload :resource-usage)))
           (stdout (or (getf payload :stdout) ""))
           (stderr (or (getf payload :stderr) "")))
      (unless (member status '(:completed :failed :cancelled :timed-out :rejected
                               :indeterminate :running) :test #'eq)
        (%remote-protocol-error
         (format nil "Invalid remote result status ~S." status)
         :worker-id worker-id :execution-id execution-id))
      (when (and usage (not (%proper-plist-p usage)))
        (%remote-protocol-error "Remote result resource-usage must be a property list."
                                :worker-id worker-id :execution-id execution-id))
      (let ((usage (copy-list usage)))
        (unless (loop for (key nil) on usage by #'cddr thereis (eq key :wall-clock-time))
          (setf (getf usage :wall-clock-time) (or (getf payload :duration) 0)))
        (unless (loop for (key nil) on usage by #'cddr thereis (eq key :output-bytes))
          (setf (getf usage :output-bytes) (+ (length stdout) (length stderr))))
        (make-execution-result
         :execution-id execution-id
         :backend-id (execution-backend-id backend)
         :status status
         :exit-code (getf payload :exit-code)
         :stdout stdout
         :stderr stderr
         :value (getf payload :value)
         :started-at (getf payload :started-at)
         :completed-at (getf payload :completed-at)
         :duration (getf payload :duration)
         :resource-usage usage
         :metadata (append (list :remote-worker-id worker-id
                                 :remote-runtime-id (remote-worker-runtime-id worker)
                                 :remote-protocol-version
                                 (remote-message-protocol-version response)
                                 :remote-message-sequence
                                 (remote-message-sequence response)
                                 :remote-integrity (getf payload :integrity)
                                 :remote-idempotency-key (getf payload :idempotency-key))
                           (getf payload :metadata)))))))

(defmethod execute ((backend remote-worker-execution-backend) request)
  (let* ((execution-id (execution-request-id request))
         (profile (execution-request-profile request))
         (plan (or (execution-request-isolation-plan request)
                   (prepare-execution-isolation
                    backend request
                    (execution-effective-resource-limits profile request)))))
    (when (%remote-backend-seen-execution backend execution-id)
      (%remote-protocol-error "Duplicate remote execution id."
                              :execution-id execution-id))
    (let* ((worker (%remote-backend-select-worker backend request plan))
           (metadata (execution-request-metadata request))
           (request-id (or (getf metadata :request-id) execution-id))
           (correlation-id (or (getf metadata :correlation-id) execution-id))
           (submit (make-remote-execution-message
                    :type :execution-submit
                    :protocol-version +remote-execution-protocol-version+
                    :worker-id (remote-worker-id worker)
                    :execution-id execution-id
                    :request-id request-id
                    :correlation-id correlation-id
                    :sequence 1
                    :timestamp (platform-universal-time)
                    :auth-context (remote-auth-context worker)
                    :payload (%remote-submit-payload backend request plan execution-id)))
           (channel (remote-execution-backend-channel backend)))
      (%remote-backend-register-active backend execution-id worker submit)
      (unwind-protect
           (handler-case
               (let* ((raw-response (remote-channel-submit channel submit))
                      (response (%coerce-remote-message raw-response))
                      (result (%remote-result-from-message
                               backend request response worker submit)))
                 (execution-enforce-resource-limits
                  (execution-result-resource-usage result)
                  (execution-isolation-plan-limits plan)
                  (execution-backend-id backend))
                 (%remote-backend-register-seen backend execution-id
                                               (execution-result-status result)
                                               result)
                 result)
             (error (condition)
               (%remote-backend-register-seen backend execution-id :failed nil)
               (error condition)))
        (%remote-backend-unregister-active backend execution-id)))))

(defmethod cancel-execution ((backend remote-worker-execution-backend) execution-id
                             &key reason)
  (let ((entry (%remote-backend-active-entry backend execution-id)))
    (when entry
      (let ((message (%remote-backend-next-message
                      backend execution-id :execution-cancel
                      :payload (list :reason (or reason "cancelled")))))
        (when message
          (remote-channel-cancel (remote-execution-backend-channel backend) message)
          t)))))

(defmethod terminate-execution ((backend remote-worker-execution-backend) execution-id
                                &key reason)
  (let ((entry (%remote-backend-active-entry backend execution-id)))
    (when entry
      (let ((message (%remote-backend-next-message
                      backend execution-id :execution-cancel
                      :payload (list :reason (or reason "terminated")
                                     :terminate t))))
        (when message
          (remote-channel-terminate (remote-execution-backend-channel backend) message)
          t)))))

(defmethod execution-status ((backend remote-worker-execution-backend) execution-id)
  (let ((entry (%remote-backend-active-entry backend execution-id)))
    (if entry
        (let ((message (%remote-backend-next-message
                        backend execution-id :execution-status :payload nil)))
          (if message
              (remote-channel-status (remote-execution-backend-channel backend) message)
              :running))
        (let ((seen (%remote-backend-seen-execution backend execution-id)))
          (if seen (getf seen :state) :not-found)))))

(defmethod cleanup-execution ((backend remote-worker-execution-backend) execution-id)
  (let ((entry (%remote-backend-active-entry backend execution-id)))
    (when entry
      (%remote-backend-unregister-active backend execution-id)
      t)))

(defmethod stop-backend ((backend remote-worker-execution-backend))
  (with-lock ((%remote-backend-lock backend))
    (setf (%remote-backend-active-executions backend)
          (make-hash-table :test #'equal)
          (%remote-backend-active-order backend) nil))
  (call-next-method))

(defmethod dispose-backend ((backend remote-worker-execution-backend))
  (stop-backend backend)
  (call-next-method))
