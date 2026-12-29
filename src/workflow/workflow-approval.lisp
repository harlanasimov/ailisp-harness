(in-package #:ailh-workflow)

;;; RFC-0021 human approval binding, approval manager, and human task model

(defparameter +approval-statuses+
  '(:pending :approved :rejected :expired :cancelled :superseded)
  "RFC-0021 approval request statuses.")

(defparameter +approval-decisions+
  '(:approve :reject :request-changes :request-information :delegate)
  "RFC-0021 supported approval decision kinds.")

(defparameter +human-task-statuses+
  '(:created :assigned :in-progress :completed :rejected :cancelled :expired)
  "RFC-0021 human task lifecycle statuses.")

(defun approval-status-p (status)
  "Return true when STATUS is a defined approval status."
  (member status +approval-statuses+ :test #'eq))

(defun approval-decision-p (decision)
  "Return true when DECISION is a supported approval decision kind."
  (member decision +approval-decisions+ :test #'eq))

(defun valid-approval-transition-p (from to)
  "Return true when approval status FROM may transition to TO."
  (or (eq from to)
      (case from
        (:pending (member to '(:approved :rejected :expired :cancelled
                               :superseded)
                          :test #'eq))
        (otherwise nil))))

(defun compute-approval-action-hash (workflow-id step-id action-parameters
                             &key definition-version target-resource
                               principal-id capability-scope action-summary)
  "Compute the immutable binding hash for an approval operation."
  (%orchestration-digest
   (list :workflow-id workflow-id
         :step-id step-id
         :definition-version definition-version
         :action-summary action-summary
         :action-parameters action-parameters
         :target-resource target-resource
         :principal-id principal-id
         :capability-scope capability-scope)))

(defclass approval-request ()
  ((id :initarg :id :reader approval-id)
   (workflow-id :initarg :workflow-id :reader approval-workflow-id)
   (step-id :initarg :step-id :reader approval-step-id)
   (requested-by :initarg :requested-by :initform nil
                 :reader approval-requested-by)
   (approver-policy :initarg :approver-policy :initform nil
                    :reader approval-approver-policy)
   (action-summary :initarg :action-summary :initform nil
                   :reader approval-action-summary)
   (action-hash :initarg :action-hash :reader approval-action-hash)
   (status :initarg :status :initform :pending
           :accessor approval-status)
   (expires-at :initarg :expires-at :initform nil
               :reader approval-expires-at)
   (decision :initarg :decision :initform nil
             :accessor approval-decision)
   (decided-by :initarg :decided-by :initform nil
               :accessor approval-decided-by)
   (decided-at :initarg :decided-at :initform nil
               :accessor approval-decided-at)
   (action-parameters :initarg :action-parameters :initform nil
                      :reader approval-action-parameters)
   (target-resource :initarg :target-resource :initform nil
                    :reader approval-target-resource)
   (capability-scope :initarg :capability-scope :initform nil
                     :reader approval-capability-scope)
   (definition-version :initarg :definition-version :initform nil
                       :reader approval-definition-version)
   (principal-id :initarg :principal-id :initform nil
                 :reader approval-principal-id)
   (decision-reason :initarg :decision-reason :initform nil
                    :accessor approval-decision-reason)
   (metadata :initarg :metadata :initform nil
             :reader approval-metadata))
  (:documentation "RFC-0021 approval request bound to action parameters, resource, principal, and definition version."))

(defun %approval-invalid (reason)
  (error 'invalid-workflow-execution :reason reason))

(defun make-approval-request
    (&key id workflow-id step-id requested-by approver-policy action-summary
          action-hash expires-at decision decided-by decided-at
          (status :pending) action-parameters target-resource capability-scope
          definition-version principal-id decision-reason metadata)
  "Create and validate an APPROVAL-REQUEST."
  (unless (or (and id (symbolp id))
              (%orchestration-non-empty-string-p id))
    (%approval-invalid
     (format nil "Approval request id must be a symbol or non-empty string, got ~S." id)))
  (unless workflow-id
    (%approval-invalid "Approval request requires a workflow id."))
  (unless step-id
    (%approval-invalid "Approval request requires a step id."))
  (unless (approval-status-p status)
    (%approval-invalid (format nil "Unknown approval status ~S." status)))
  (when (and expires-at (not (%non-negative-real-p expires-at)))
    (%approval-invalid
     (format nil "Approval expiry must be NIL or a non-negative real, got ~S." expires-at)))
  (let* ((parameters (%require-safe-data action-parameters "Approval action parameters"
                                         (lambda (reason)
                                           (%approval-invalid reason))))
         (summary (cond
                    ((null action-summary) nil)
                    ((stringp action-summary) (copy-seq action-summary))
                    (t (%approval-invalid
                        (format nil "Approval action summary must be a string or NIL, got ~S."
                                action-summary)))))
         (hash (or action-hash
                   (compute-approval-action-hash workflow-id step-id parameters
                                         :definition-version definition-version
                                         :target-resource target-resource
                                         :principal-id principal-id
                                         :capability-scope capability-scope
                                         :action-summary summary))))
    (unless (%orchestration-non-empty-string-p hash)
      (%approval-invalid "Approval action hash must be a non-empty string."))
    (let ((request
            (make-instance 'approval-request
                           :id (if (stringp id) (copy-seq id) id)
                           :workflow-id workflow-id
                           :step-id step-id
                           :requested-by requested-by
                           :approver-policy (%copy-data approver-policy)
                           :action-summary summary
                           :action-hash (copy-seq hash)
                           :status status
                           :expires-at expires-at
                           :decision decision
                           :decided-by decided-by
                           :decided-at decided-at
                           :action-parameters parameters
                           :target-resource target-resource
                           :capability-scope (%copy-data capability-scope)
                           :definition-version definition-version
                           :principal-id principal-id
                           :decision-reason decision-reason
                           :metadata (%require-safe-data metadata "Approval metadata"
                                                         (lambda (reason)
                                                           (%approval-invalid reason))))))
      request)))

(defun approval-request-data (approval)
  "Return a portable plist representation of APPROVAL."
  (check-type approval approval-request)
  (list :id (approval-id approval)
        :workflow-id (approval-workflow-id approval)
        :step-id (approval-step-id approval)
        :requested-by (approval-requested-by approval)
        :approver-policy (%copy-data (approval-approver-policy approval))
        :action-summary (approval-action-summary approval)
        :action-hash (approval-action-hash approval)
        :status (approval-status approval)
        :expires-at (approval-expires-at approval)
        :decision (approval-decision approval)
        :decided-by (approval-decided-by approval)
        :decided-at (approval-decided-at approval)
        :action-parameters (%copy-data (approval-action-parameters approval))
        :target-resource (approval-target-resource approval)
        :capability-scope (%copy-data (approval-capability-scope approval))
        :definition-version (approval-definition-version approval)
        :principal-id (approval-principal-id approval)
        :decision-reason (approval-decision-reason approval)
        :metadata (%copy-data (approval-metadata approval))))

(defun approval-request-from-data (data)
  "Build an APPROVAL-REQUEST from portable DATA."
  (unless (%plist-p data)
    (%approval-invalid "Approval request data must be a property list."))
  (apply #'make-approval-request data))

(defun approval-request-expired-p (approval now)
  "Return true when APPROVAL has expired at NOW."
  (and (approval-expires-at approval)
       (realp now)
       (>= now (approval-expires-at approval))))

(defun approval-request-binding-matches-p (approval action-context)
  "Return true when ACTION-CONTEXT matches APPROVAL's immutable binding."
  (let* ((context action-context)
         (workflow-id (getf context :workflow-id))
         (step-id (getf context :step-id))
         (definition-version (getf context :definition-version))
         (target-resource (getf context :target-resource))
         (principal-id (or (getf context :principal-id)
                           (getf context :principal)))
         (capability-scope (getf context :capability-scope))
         (parameters (getf context :action-parameters))
         (summary (getf context :action-summary))
         (expected-hash
           (or (getf context :action-hash)
               (compute-approval-action-hash
                (or workflow-id (approval-workflow-id approval))
                (or step-id (approval-step-id approval))
                (if (member :action-parameters context)
                    parameters
                    (approval-action-parameters approval))
                :definition-version (if (member :definition-version context)
                                        definition-version
                                        (approval-definition-version approval))
                :target-resource (if (member :target-resource context)
                                     target-resource
                                     (approval-target-resource approval))
                :principal-id (if (or (member :principal-id context)
                                      (member :principal context))
                                  principal-id
                                  (approval-principal-id approval))
                :capability-scope (if (member :capability-scope context)
                                      capability-scope
                                      (approval-capability-scope approval))
                :action-summary (if (member :action-summary context)
                                    summary
                                    (approval-action-summary approval))))))
    (and (or (null workflow-id)
             (equal workflow-id (approval-workflow-id approval)))
         (or (null step-id) (equal step-id (approval-step-id approval)))
         (or (null definition-version)
             (equal definition-version (approval-definition-version approval)))
         (or (null target-resource)
             (equal target-resource (approval-target-resource approval)))
         (or (null principal-id)
             (equal principal-id (approval-principal-id approval)))
         (or (null capability-scope)
             (equal capability-scope (approval-capability-scope approval)))
         (or (null parameters)
             (equal parameters (approval-action-parameters approval)))
         (or (null summary)
             (equal summary (approval-action-summary approval)))
         (equal expected-hash (approval-action-hash approval)))))

(defclass approval-manager ()
  ((id :initarg :id :initform :approval-manager :reader approval-manager-id)
   (requests :initform (make-hash-table :test #'equal)
             :reader %approval-manager-requests)
   (order :initform nil :accessor %approval-manager-order)
   (lock :initform (make-lock :name "approval-manager")
         :reader %approval-manager-lock)
   (event-log :initarg :event-log :initform nil
              :reader approval-manager-event-log)
   (counter :initform 0 :accessor %approval-manager-counter))
  (:documentation "Durable approval manager storing pending, decided, expired, and cancelled approval requests."))

(defun make-approval-manager (&key (id :approval-manager) event-log)
  "Create an APPROVAL-MANAGER."
  (make-instance 'approval-manager :id id :event-log event-log))

(defun %approval-manager-append (manager action data)
  (when (approval-manager-event-log manager)
    (%append-extension (approval-manager-event-log manager)
                       :workflow
                       (append (list :action action
                                     :timestamp (platform-monotonic-seconds))
                               data)
                       :source "workflow-approval-manager"
                       :flush t)))

(defun approval-manager-find (manager approval-id)
  "Return the approval request APPROVAL-ID from MANAGER, or NIL."
  (check-type manager approval-manager)
  (with-lock ((%approval-manager-lock manager))
    (gethash approval-id (%approval-manager-requests manager))))

(defun approval-manager-requests (manager)
  "Return all approval requests in MANAGER in creation order."
  (check-type manager approval-manager)
  (with-lock ((%approval-manager-lock manager))
    (loop for id in (%approval-manager-order manager)
          collect (gethash id (%approval-manager-requests manager)))))

(defun %approval-manager-store (manager request)
  (with-lock ((%approval-manager-lock manager))
    (setf (gethash (approval-id request) (%approval-manager-requests manager))
          request)
    (unless (member (approval-id request) (%approval-manager-order manager)
                    :test #'equal)
      (setf (%approval-manager-order manager)
            (append (%approval-manager-order manager)
                    (list (approval-id request))))))
  request)

(defun %approval-manager-next-id (manager workflow-id step-id)
  (with-lock ((%approval-manager-lock manager))
    (incf (%approval-manager-counter manager))
    (format nil "approval-~A-~A-~D"
            (workflow-instance-key-string workflow-id)
            (workflow-instance-key-string step-id)
            (%approval-manager-counter manager))))

(defun %approval-workflow-id-of (workflow)
  (cond
    ((typep workflow 'workflow-instance) (workflow-id workflow))
    ((typep workflow 'workflow-version) (workflow-version-id workflow))
    ((typep workflow 'workflow-definition) (workflow-definition-id workflow))
    ((%plist-p workflow) (or (getf workflow :workflow-id) (getf workflow :id)))
    (t workflow)))

(defun %approval-step-id-of (step)
  (cond
    ((typep step 'workflow-step-instance) (step-instance-definition-step-id step))
    ((typep step 'workflow-activity) (workflow-activity-id step))
    ((typep step 'workflow-step-definition) (step-definition-id step))
    ((%plist-p step) (or (getf step :step-id) (getf step :id)))
    (t step)))

(defun %approval-definition-version-of (workflow)
  (cond
    ((typep workflow 'workflow-instance) (workflow-version-of workflow))
    ((typep workflow 'workflow-version) (workflow-version-version workflow))
    ((typep workflow 'workflow-definition) (workflow-definition-version workflow))
    ((%plist-p workflow) (getf workflow :definition-version))
    (t nil)))

(defmethod create-approval-request ((manager approval-manager) workflow step action)
  (check-type manager approval-manager)
  (let* ((workflow-id (%approval-workflow-id-of workflow))
         (step-id (%approval-step-id-of step))
         (action (cond
                   ((%plist-p action) action)
                   ((functionp action)
                    (list :summary (princ-to-string action)
                          :approval-function action))
                   (t (list :summary (princ-to-string action)))))
         (parameters (or (getf action :parameters)
                         (getf action :action-parameters)
                         nil))
         (summary (or (getf action :summary)
                      (getf action :action-summary)
                      (format nil "Approve workflow ~A step ~A" workflow-id step-id)))
         (expires-at (or (getf action :expires-at)
                         (getf action :expiry)
                         (let ((duration (getf action :expires-in)))
                           (and (realp duration)
                                (+ (platform-monotonic-seconds) duration)))))
         (requested-by (getf action :requested-by))
         (approver-policy (getf action :approver-policy))
         (definition-version (or (getf action :definition-version)
                                 (%approval-definition-version-of workflow)))
         (target-resource (getf action :target-resource))
         (principal-id (getf action :principal-id))
         (capability-scope (getf action :capability-scope))
         (request
           (make-approval-request
            :id (or (getf action :id)
                    (%approval-manager-next-id manager workflow-id step-id))
            :workflow-id workflow-id
            :step-id step-id
            :requested-by requested-by
            :approver-policy approver-policy
            :action-summary summary
            :expires-at expires-at
            :action-parameters parameters
            :target-resource target-resource
            :capability-scope capability-scope
            :definition-version definition-version
            :principal-id principal-id
            :metadata (getf action :metadata))))
    (%approval-manager-store manager request)
    (%approval-manager-append
     manager :workflow/approval-requested
     (list :workflow-id workflow-id
           :step-id step-id
           :approval-id (approval-id request)
           :action-hash (approval-action-hash request)
           :status (approval-status request)))
    request))

(defmethod validate-approval ((manager approval-manager) approval action-context)
  (check-type manager approval-manager)
  (let ((request (if (typep approval 'approval-request)
                     approval
                     (approval-manager-find manager approval))))
    (unless request
      (%approval-invalid
       (format nil "Unknown approval request ~S." approval)))
    (let ((now (or (and (%plist-p action-context)
                        (getf action-context :now))
                   (platform-monotonic-seconds))))
      (when (and (eq (approval-status request) :pending)
                 (approval-request-expired-p request now))
        (setf (approval-status request) :expired
              (approval-decision-reason request) "Approval request expired.")
        (%approval-manager-append
         manager :workflow/approval-decided
         (list :workflow-id (approval-workflow-id request)
               :step-id (approval-step-id request)
               :approval-id (approval-id request)
               :approved-p nil
               :status :expired
               :reason "Approval request expired.")))
      (when (approval-request-expired-p request now)
        (error 'workflow-approval-expired
               :workflow-id (approval-workflow-id request)
               :approval-id (approval-id request)
               :expires-at (approval-expires-at request)
               :reason "Approval request expired.")))
    (unless (eq (approval-status request) :approved)
      (error 'workflow-approval-denied
             :step-id (approval-step-id request)
             :reason "Approval request has not been approved."))
    (unless (approval-request-binding-matches-p request action-context)
      (error 'workflow-approval-denied
             :step-id (approval-step-id request)
             :reason "Approval binding does not match the requested operation."))
    request))

(defun %approval-decision-keyword (decision)
  (cond
    ((null decision) :approve)
    ((approval-decision-p decision) decision)
    ((%plist-p decision)
     (or (getf decision :decision) :approve))
    ((stringp decision)
     (let ((keyword (intern (string-upcase decision) :keyword)))
       (if (approval-decision-p keyword) keyword :approve)))
    (t :approve)))

(defmethod approve-request ((manager approval-manager) approval principal decision)
  (check-type manager approval-manager)
  (let* ((request (if (typep approval 'approval-request)
                      approval
                      (approval-manager-find manager approval)))
         (decision-kind (%approval-decision-keyword decision))
         (reason (and (%plist-p decision) (getf decision :reason)))
         (now (or (and (%plist-p decision) (getf decision :now))
                  (platform-monotonic-seconds))))
    (unless request
      (%approval-invalid (format nil "Unknown approval request ~S." approval)))
    (unless (eq (approval-status request) :pending)
      (error 'workflow-state-conflict
             :workflow-id (approval-workflow-id request)
             :from (approval-status request)
             :to (if (eq decision-kind :reject) :rejected :approved)
             :reason "Approval request is not pending."))
    (when (approval-request-expired-p request now)
      (setf (approval-status request) :expired
            (approval-decision-reason request) "Approval request expired.")
      (error 'workflow-approval-expired
             :workflow-id (approval-workflow-id request)
             :approval-id (approval-id request)
             :expires-at (approval-expires-at request)
             :reason "Approval request expired."))
    (let ((target-status (case decision-kind
                           (:reject :rejected)
                           (:approve :approved)
                           (:request-changes :rejected)
                           (:request-information :pending)
                           (:delegate :pending)
                           (otherwise :approved))))
      (when (and (%plist-p decision) (getf decision :action-context))
        (unless (approval-request-binding-matches-p request
                                                     (getf decision :action-context))
          (error 'workflow-approval-denied
                 :step-id (approval-step-id request)
                 :reason "Approval binding does not match the requested operation.")))
      (setf (approval-decision request) decision-kind
            (approval-decided-by request) principal
            (approval-decided-at request) now
            (approval-decision-reason request) reason)
      (unless (eq target-status :pending)
        (unless (valid-approval-transition-p (approval-status request) target-status)
          (error 'workflow-state-conflict
                 :workflow-id (approval-workflow-id request)
                 :from (approval-status request) :to target-status
                 :reason "Invalid approval status transition."))
        (setf (approval-status request) target-status))
      (%approval-manager-append
       manager :workflow/approval-decided
       (list :workflow-id (approval-workflow-id request)
             :step-id (approval-step-id request)
             :approval-id (approval-id request)
             :approved-p (eq target-status :approved)
             :decision decision-kind
             :principal principal
             :status (approval-status request)
             :reason reason))
      request)))

(defmethod reject-request ((manager approval-manager) approval principal reason)
  (approve-request manager approval principal
                   (list :decision :reject :reason reason)))

(defmethod expire-approval ((manager approval-manager) approval)
  (check-type manager approval-manager)
  (let ((request (if (typep approval 'approval-request)
                     approval
                     (approval-manager-find manager approval))))
    (unless request
      (%approval-invalid (format nil "Unknown approval request ~S." approval)))
    (if (eq (approval-status request) :pending)
        (progn
          (setf (approval-status request) :expired
                (approval-decision-reason request) "Approval request expired.")
          (%approval-manager-append
           manager :workflow/approval-decided
           (list :workflow-id (approval-workflow-id request)
                 :step-id (approval-step-id request)
                 :approval-id (approval-id request)
                 :approved-p nil
                 :decision :expired
                 :status :expired
                 :reason "Approval request expired.")))
        (error 'workflow-state-conflict
               :workflow-id (approval-workflow-id request)
               :from (approval-status request)
               :to :expired
               :reason "Only pending approval requests may expire."))
    request))

;;; Human tasks

(defclass human-task ()
  ((id :initarg :id :reader human-task-id)
   (workflow-id :initarg :workflow-id :reader human-task-workflow-id)
   (step-id :initarg :step-id :reader human-task-step-id)
   (assignment :initarg :assignment :initform nil :accessor human-task-assignment)
   (due-date :initarg :due-date :initform nil :reader human-task-due-date)
   (priority :initarg :priority :initform :normal :reader human-task-priority)
   (status :initarg :status :initform :created :accessor human-task-status)
   (input-schema :initarg :input-schema :initform nil :reader human-task-input-schema)
   (output-schema :initarg :output-schema :initform nil :reader human-task-output-schema)
   (escalation-policy :initarg :escalation-policy :initform nil
                      :reader human-task-escalation-policy)
   (created-at :initarg :created-at :initform nil :reader human-task-created-at)
   (updated-at :initarg :updated-at :initform nil :accessor human-task-updated-at)
   (result :initarg :result :initform nil :accessor human-task-result)
   (metadata :initarg :metadata :initform nil :reader human-task-metadata))
  (:documentation "RFC-0021 human task waiting for a person to provide input or complete work."))

(defun make-human-task (&key id workflow-id step-id assignment due-date
                             (priority :normal) (status :created)
                             input-schema output-schema escalation-policy
                             created-at updated-at result metadata)
  "Create and validate a HUMAN-TASK."
  (unless (or (and id (symbolp id))
              (%orchestration-non-empty-string-p id))
    (%approval-invalid
     (format nil "Human task id must be a symbol or non-empty string, got ~S." id)))
  (unless (member status +human-task-statuses+ :test #'eq)
    (%approval-invalid (format nil "Unknown human task status ~S." status)))
  (let ((now (platform-monotonic-seconds)))
    (make-instance 'human-task
                   :id (if (stringp id) (copy-seq id) id)
                   :workflow-id workflow-id
                   :step-id step-id
                   :assignment assignment
                   :due-date due-date
                   :priority priority
                   :status status
                   :input-schema (%require-safe-data input-schema "Human task input schema"
                                                     (lambda (reason)
                                                       (%approval-invalid reason)))
                   :output-schema (%require-safe-data output-schema "Human task output schema"
                                                      (lambda (reason)
                                                        (%approval-invalid reason)))
                   :escalation-policy (%require-safe-data escalation-policy
                                                         "Human task escalation policy"
                                                         (lambda (reason)
                                                           (%approval-invalid reason)))
                   :created-at (or created-at now)
                   :updated-at (or updated-at created-at now)
                   :result (%require-safe-data result "Human task result"
                                               (lambda (reason)
                                                 (%approval-invalid reason)))
                   :metadata (%require-safe-data metadata "Human task metadata"
                                                 (lambda (reason)
                                                   (%approval-invalid reason))))))

(defun transition-human-task (task to-status &key assignment result reason)
  "Apply a human task lifecycle transition and return TASK."
  (check-type task human-task)
  (unless (member to-status +human-task-statuses+ :test #'eq)
    (%approval-invalid (format nil "Unknown human task status ~S." to-status)))
  (let ((from (human-task-status task)))
    (unless (or (eq from to-status)
                (member to-status
                        (case from
                          (:created '(:assigned :in-progress :cancelled :expired))
                          (:assigned '(:in-progress :completed :rejected :cancelled :expired))
                          (:in-progress '(:completed :rejected :cancelled :expired))
                          (otherwise nil))
                        :test #'eq))
      (error 'workflow-state-conflict
             :workflow-id (human-task-workflow-id task)
             :from from :to to-status
             :reason (or reason "Invalid human task transition.")))
    (when assignment
      (setf (human-task-assignment task) assignment))
    (when result
      (setf (human-task-result task)
            (%require-safe-data result "Human task result"
                                (lambda (why) (%approval-invalid why)))))
    (setf (human-task-status task) to-status
          (human-task-updated-at task) (platform-monotonic-seconds))
    task))
