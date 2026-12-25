(in-package #:ailh-security)

;;; Protected security core plugin and audit service

(defparameter +security-manager-service-contract-version+ "1.0"
  "Contract version for the :SECURITY-MANAGER service.")

(defparameter +security-policy-service-contract-version+ "1.0"
  "Contract version for the :SECURITY-POLICY, :POLICY-SERVICE, and :POLICY services.")

(defparameter +approval-service-contract-version+ "1.0"
  "Contract version for the :APPROVAL-SERVICE and :APPROVAL services.")

(defparameter +capability-service-contract-version+ "1.0"
  "Contract version for the :CAPABILITY-SERVICE and :CAPABILITY-TOKEN services.")

(defparameter +security-audit-service-contract-version+ "1.0"
  "Contract version for the :AUDIT-SERVICE and :SECURITY-AUDIT services.")

(defparameter +security-pipeline-service-contract-version+ "1.0"
  "Contract version for the :SECURITY-PIPELINE service.")

(defclass security-audit-service ()
  ((records :initform '() :accessor %security-audit-service-records)
   (max-records :initarg :max-records :initform 1000
                :reader security-audit-service-max-records)
   (lock :initform (make-lock :name "security-audit-service")
         :reader %security-audit-service-lock))
  (:documentation "Bounded in-memory sink for correlated SECURITY-AUDIT-RECORD values.

The audit service is passed to SECURITY-DECISION-PIPELINEs as their audit sink
and preserves a safe, bounded record list for diagnostics and tests."))

(defun make-security-audit-service (&key (max-records 1000) records)
  "Create a SECURITY-AUDIT-SERVICE bounded to MAX-RECORDS entries."
  (unless (and (integerp max-records) (plusp max-records))
    (%security-invalid 'invalid-security-pipeline
                       (format nil "Audit service max-records must be a positive integer, got ~S."
                               max-records)))
  (unless (or (null records) (%proper-list-p records))
    (%security-invalid 'invalid-security-pipeline
                       "Audit service initial records must be NIL or a proper list."))
  (let ((service (make-instance 'security-audit-service
                                :max-records max-records)))
    (when records
      (with-lock ((%security-audit-service-lock service))
        (let ((bounded (last (copy-tree records) max-records)))
          (setf (%security-audit-service-records service) bounded))))
    service))

(defun security-audit-service-record (service record)
  "Record RECORD in SERVICE and return its safe data plist.

RECORD may be a SECURITY-AUDIT-RECORD or an already-normalized proper list."
  (check-type service security-audit-service)
  (let ((data (cond
                ((typep record 'security-audit-record)
                 (security-audit-record-data record))
                ((%proper-list-p record)
                 (copy-tree record))
                (t
                 (%security-invalid
                  'invalid-security-pipeline
                  (format nil "Audit record must be a SECURITY-AUDIT-RECORD or plist, got ~S."
                          record))))))
    (with-lock ((%security-audit-service-lock service))
      (let ((records (append (%security-audit-service-records service)
                             (list data))))
        (when (> (length records) (security-audit-service-max-records service))
          (setf records (last records
                              (security-audit-service-max-records service))))
        (setf (%security-audit-service-records service) records)))
    data))

(defun security-audit-service-sink (service)
  "Return a callable audit sink backed by SERVICE."
  (check-type service security-audit-service)
  (lambda (record)
    (security-audit-service-record service record)))

(defun security-audit-service-records (service)
  "Return a detached copy of SERVICE's recorded audit data plists."
  (check-type service security-audit-service)
  (with-lock ((%security-audit-service-lock service))
    (copy-tree (%security-audit-service-records service))))

(defun security-audit-service-count (service)
  "Return the number of audit records held by SERVICE."
  (check-type service security-audit-service)
  (with-lock ((%security-audit-service-lock service))
    (length (%security-audit-service-records service))))

(defun security-audit-service-clear (service)
  "Clear SERVICE's recorded audit entries and return SERVICE."
  (check-type service security-audit-service)
  (with-lock ((%security-audit-service-lock service))
    (setf (%security-audit-service-records service) '()))
  service)

(defun security-audit-service-report (service)
  "Return a safe diagnostic plist describing SERVICE."
  (check-type service security-audit-service)
  (list :record-count (security-audit-service-count service)
        :max-records (security-audit-service-max-records service)))

(defclass security-core-plugin (plugin)
  ((manager :initarg :manager :initform nil
            :accessor security-plugin-manager)
   (audit-service :initarg :audit-service :initform nil
                  :accessor security-plugin-audit-service)
   (pipeline-service :initarg :pipeline-service :initform nil
                     :accessor security-plugin-pipeline-service)
   (approval-pipeline :initarg :approval-pipeline :initform nil
                      :accessor security-plugin-approval-pipeline)
   (manager-installed-p :initform nil
                        :accessor security-plugin-manager-installed-p)
   (approval-hook :initarg :approval-hook :initform nil
                  :accessor security-plugin-approval-hook)
   (governance-hooks :initarg :governance-hooks :initform nil
                     :accessor security-plugin-governance-hooks))
  (:documentation "Protected core security plugin providing policy, approval,
capability-token, and audit services.

The plugin creates or reuses a SECURITY-MANAGER, builds a bounded
SECURITY-AUDIT-SERVICE and SECURITY-DECISION-PIPELINE using explicitly injected
approval and governance hooks, and publishes all protected security contracts
with scope-owned cleanup, health, and diagnostics."))

(defmethod plugin-config-spec ((plugin security-core-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :manager-name
                          :type 'string
                          :default "default-security-manager")
        (make-config-spec :audit-max-records
                          :type 'integer
                          :default 1000)
        (make-config-spec :approval-policy
                          :type '(member :ask :never :defer)
                          :default :ask)
        (make-config-spec :approval-timeout
                          :type '(or null (real (0)))
                          :default nil)))

(defun make-security-core-plugin
    (&key (id :core/security-manager) (version +ailisp-harness-version+)
          (manager nil)
          (manager-name nil manager-name-supplied-p)
          (audit-max-records nil audit-max-records-supplied-p)
          (approval-policy nil approval-policy-supplied-p)
          (approval-timeout nil approval-timeout-supplied-p)
          approval-hook governance-hooks)
  "Create the protected built-in core security plugin."
  (make-instance 'security-core-plugin
                 :id id
                 :name "Core security plugin"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :trusted-p t
                 :permissions '(:security :policy :approval)
                 :manager manager
                 :approval-hook (normalize-security-approval-hook approval-hook)
                 :governance-hooks
                 (normalize-security-governance-hooks (or governance-hooks '()))
                 :service-contracts
                 (list (list :id :security-manager
                             :version +security-manager-service-contract-version+)
                       (list :id :security-policy
                             :version +security-policy-service-contract-version+)
                       (list :id :policy-service
                             :version +security-policy-service-contract-version+)
                       (list :id :policy
                             :version +security-policy-service-contract-version+)
                       (list :id :capability-service
                             :version +capability-service-contract-version+)
                       (list :id :capability-token
                             :version +capability-service-contract-version+)
                       (list :id :approval-service
                             :version +approval-service-contract-version+)
                       (list :id :approval
                             :version +approval-service-contract-version+)
                       (list :id :audit-service
                             :version +security-audit-service-contract-version+)
                       (list :id :security-audit
                             :version +security-audit-service-contract-version+)
                       (list :id :security-pipeline
                             :version +security-pipeline-service-contract-version+))
                 :config
                 (append
                  (when manager-name-supplied-p
                    (list :manager-name manager-name))
                  (when audit-max-records-supplied-p
                    (list :audit-max-records audit-max-records))
                  (when approval-policy-supplied-p
                    (list :approval-policy approval-policy))
                  (when approval-timeout-supplied-p
                    (list :approval-timeout approval-timeout)))))

(defmethod plugin-initialize ((plugin security-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defun %security-core-plugin-manager (plugin context)
  (declare (ignore context))
  (let ((manager (or (security-plugin-manager plugin)
                     (make-security-manager
                      :name (plugin-config-value plugin :manager-name)))))
    (unless (typep manager 'security-manager)
      (%security-invalid 'invalid-security-policy
                         (format nil "Security plugin manager must be a SECURITY-MANAGER, got ~S."
                                 manager)))
    manager))

(defmethod plugin-start ((plugin security-core-plugin) context)
  (let* ((event-bus
           (let ((kernel (current-kernel)))
             (and kernel (kernel-event-bus kernel))))
         (manager (%security-core-plugin-manager plugin context))
         (audit-service
           (or (security-plugin-audit-service plugin)
               (make-security-audit-service
                :max-records (plugin-config-value plugin :audit-max-records))))
         (pipeline-service
           (or (security-plugin-pipeline-service plugin)
               (make-security-pipeline-service
                :security-manager manager
                :event-bus event-bus
                :audit-sink (security-audit-service-sink audit-service)
                :approval-hook (security-plugin-approval-hook plugin)
                :approval-policy (plugin-config-value plugin :approval-policy)
                :approval-timeout (plugin-config-value plugin :approval-timeout)
                :governance-hooks (security-plugin-governance-hooks plugin))))
         (pipeline
           (or (security-plugin-approval-pipeline plugin)
               (security-pipeline-service-make-pipeline pipeline-service))))
    (when (and event-bus
               (null (%security-manager-event-bus manager)))
      (setf (%security-manager-event-bus manager) event-bus))
    (when (and event-bus
               (null (%security-decision-pipeline-event-bus pipeline)))
      (setf (%security-decision-pipeline-event-bus pipeline)
            event-bus))
    (setf (%security-manager-pipeline-service manager) pipeline-service
          (security-plugin-manager plugin) manager
          (security-plugin-audit-service plugin) audit-service
          (security-plugin-pipeline-service plugin) pipeline-service
          (security-plugin-approval-pipeline plugin) pipeline)
    (setf (security-plugin-manager-installed-p plugin) t)
    (plugin-provide-service :security-manager
                            :value manager
                            :scope :singleton
                            :contract-version +security-manager-service-contract-version+)
    (plugin-provide-service :security-policy
                            :value manager
                            :scope :singleton
                            :contract-version +security-policy-service-contract-version+)
    (plugin-provide-service :policy-service
                            :value manager
                            :scope :singleton
                            :contract-version +security-policy-service-contract-version+)
    (plugin-provide-service :policy
                            :value manager
                            :scope :singleton
                            :contract-version +security-policy-service-contract-version+)
    (plugin-provide-service :capability-service
                            :value manager
                            :scope :singleton
                            :contract-version +capability-service-contract-version+)
    (plugin-provide-service :capability-token
                            :value manager
                            :scope :singleton
                            :contract-version +capability-service-contract-version+)
    (plugin-provide-service :approval-service
                            :value pipeline
                            :scope :singleton
                            :contract-version +approval-service-contract-version+)
    (plugin-provide-service :approval
                            :value pipeline
                            :scope :singleton
                            :contract-version +approval-service-contract-version+)
    (plugin-provide-service :audit-service
                            :value audit-service
                            :scope :singleton
                            :contract-version +security-audit-service-contract-version+)
    (plugin-provide-service :security-audit
                            :value audit-service
                            :scope :singleton
                            :contract-version +security-audit-service-contract-version+)
    (plugin-provide-service :security-pipeline
                            :value pipeline-service
                            :scope :singleton
                            :contract-version +security-pipeline-service-contract-version+)
    (diagnostics-emit context :info
                      (format nil "Security core plugin ~S started."
                              (plugin-id plugin))
                      :data (append
                             (list :plugin-id (plugin-id plugin)
                                   :service-ids
                                   '(:security-manager :security-policy
                                     :policy-service :policy
                                     :capability-service :capability-token
                                     :approval-service :approval
                                     :audit-service :security-audit
                                     :security-pipeline)
                                   :manager-name (security-manager-name manager)
                                   :policy-count
                                   (length (security-manager-policies manager))
                                   :approval-policy
                                   (security-decision-pipeline-approval-policy pipeline))
                             (security-audit-service-report audit-service)))
    plugin))

(defmethod plugin-stop ((plugin security-core-plugin) context)
  (let ((manager (security-plugin-manager plugin))
        (audit-service (security-plugin-audit-service plugin))
        (pipeline-service (security-plugin-pipeline-service plugin)))
    (when manager
      (setf (security-plugin-manager-installed-p plugin) nil)
      (when (eq (%security-manager-pipeline-service manager) pipeline-service)
        (setf (%security-manager-pipeline-service manager) nil))
      (diagnostics-emit context :info
                        (format nil "Security core plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-ids
                                    '(:security-manager :security-policy
                                      :policy-service :policy
                                      :capability-service :capability-token
                                      :approval-service :approval
                                      :audit-service :security-audit
                                      :security-pipeline)
                                    :audit-record-count
                                    (and audit-service
                                         (security-audit-service-count audit-service)))))
    (setf (security-plugin-manager plugin) nil
          (security-plugin-audit-service plugin) nil
          (security-plugin-pipeline-service plugin) nil
          (security-plugin-approval-pipeline plugin) nil)
    plugin))

(defmethod plugin-dispose ((plugin security-core-plugin) context)
  (declare (ignore context))
  (let ((manager (security-plugin-manager plugin))
        (pipeline-service (security-plugin-pipeline-service plugin)))
    (when (and manager pipeline-service
               (eq (%security-manager-pipeline-service manager) pipeline-service))
      (setf (%security-manager-pipeline-service manager) nil)))
  (setf (security-plugin-manager plugin) nil
        (security-plugin-audit-service plugin) nil
        (security-plugin-pipeline-service plugin) nil
        (security-plugin-approval-pipeline plugin) nil)
  plugin)

(defmethod plugin-health ((plugin security-core-plugin) context)
  (let ((manager (security-plugin-manager plugin))
        (audit-service (security-plugin-audit-service plugin))
        (pipeline-service (security-plugin-pipeline-service plugin))
        (pipeline (security-plugin-approval-pipeline plugin)))
    (if (and manager
             audit-service
             pipeline-service
             pipeline
             (eq (context-resolve-service context :security-manager) manager)
             (eq (context-resolve-service context :security-pipeline)
                 pipeline-service))
        :healthy
        :degraded)))
