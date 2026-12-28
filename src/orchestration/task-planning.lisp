(in-package #:ailh-orchestration)

;;; RFC-0011 task coordination plans, assignments, and resource requirements

(defparameter +task-assignment-statuses+
  '(:pending :assigned :accepted :running :completed :failed :cancelled
    :rejected :expired)
  "Recognized task assignment lifecycle statuses.")

(defparameter +task-plan-task-id-keys+
  '(:id :task-id :title :description :blocked-by :depends-on :required-capabilities
    :capabilities :agent-id :assigned-agent-id :parent-task-id :input :metadata
    :budget :deadline :created-at :owner :write-scopes :priority :role :type
    :task-type :resource-requirements :optional :aggregation-policy)
  "Task specification keys preserved by TASK-PLAN normalization.")

(defclass task-resource-requirements ()
  ((model-class :initarg :model-class :initform nil
                :reader task-resource-requirements-model-class)
   (max-model-concurrency :initarg :max-model-concurrency :initform nil
                          :reader task-resource-requirements-max-model-concurrency)
   (max-tool-concurrency :initarg :max-tool-concurrency :initform nil
                         :reader task-resource-requirements-max-tool-concurrency)
   (memory-budget :initarg :memory-budget :initform nil
                  :reader task-resource-requirements-memory-budget)
   (execution-profile :initarg :execution-profile :initform nil
                      :reader task-resource-requirements-execution-profile)
   (timeout :initarg :timeout :initform nil
            :reader task-resource-requirements-timeout)
   (network-access :initarg :network-access :initform nil
                   :reader task-resource-requirements-network-access))
  (:documentation "RFC-0011 task resource requirements checked before scheduling."))

(defun %task-plan-validate-non-negative-integer (value description)
  (unless (or (null value) (and (integerp value) (>= value 0)))
    (%coordination-invalid
     (format nil "~A must be NIL or a non-negative integer, got ~S." description value)))
  value)

(defun make-task-resource-requirements (&key model-class max-model-concurrency
                                             max-tool-concurrency memory-budget
                                             execution-profile timeout network-access)
  "Create validated TASK-RESOURCE-REQUIREMENTS."
  (unless (or (null model-class) (and model-class (symbolp model-class)))
    (%coordination-invalid
     (format nil "Resource model-class must be NIL or a symbol, got ~S." model-class)))
  (%task-plan-validate-non-negative-integer max-model-concurrency
                                            "Resource max-model-concurrency")
  (%task-plan-validate-non-negative-integer max-tool-concurrency
                                            "Resource max-tool-concurrency")
  (%task-plan-validate-non-negative-integer memory-budget "Resource memory-budget")
  (unless (or (null execution-profile)
              (and execution-profile (symbolp execution-profile)))
    (%coordination-invalid
     (format nil "Resource execution-profile must be NIL or a symbol, got ~S."
             execution-profile)))
  (unless (or (null timeout) (and (realp timeout) (>= timeout 0)))
    (%coordination-invalid
     (format nil "Resource timeout must be NIL or a non-negative real, got ~S." timeout)))
  (unless (member network-access '(nil t :allow :deny :restricted) :test #'eq)
    (%coordination-invalid
     (format nil "Resource network-access must be NIL, T, :ALLOW, :DENY, or :RESTRICTED, got ~S."
             network-access)))
  (make-instance 'task-resource-requirements
                 :model-class model-class
                 :max-model-concurrency max-model-concurrency
                 :max-tool-concurrency max-tool-concurrency
                 :memory-budget memory-budget
                 :execution-profile execution-profile
                 :timeout timeout
                 :network-access network-access))

(defun task-resource-requirements-data (requirements)
  "Serialize REQUIREMENTS to a portable plist."
  (check-type requirements task-resource-requirements)
  (list :model-class (task-resource-requirements-model-class requirements)
        :max-model-concurrency (task-resource-requirements-max-model-concurrency requirements)
        :max-tool-concurrency (task-resource-requirements-max-tool-concurrency requirements)
        :memory-budget (task-resource-requirements-memory-budget requirements)
        :execution-profile (task-resource-requirements-execution-profile requirements)
        :timeout (task-resource-requirements-timeout requirements)
        :network-access (task-resource-requirements-network-access requirements)))

(defun task-resource-requirements-from-data (data)
  "Deserialize TASK-RESOURCE-REQUIREMENTS from portable plist DATA."
  (unless (%plist-p data)
    (%coordination-invalid
     (format nil "Task resource requirements data must be a plist, got ~S." data)))
  (make-task-resource-requirements
   :model-class (getf data :model-class nil)
   :max-model-concurrency (getf data :max-model-concurrency nil)
   :max-tool-concurrency (getf data :max-tool-concurrency nil)
   :memory-budget (getf data :memory-budget nil)
   :execution-profile (getf data :execution-profile nil)
   :timeout (getf data :timeout nil)
   :network-access (getf data :network-access nil)))

(defclass task-assignment ()
  ((id :initarg :id :reader task-assignment-id)
   (task-id :initarg :task-id :reader task-assignment-task-id)
   (agent-id :initarg :agent-id :reader task-assignment-agent-id)
   (assigned-at :initarg :assigned-at :initform nil :reader task-assignment-assigned-at)
   (deadline :initarg :deadline :initform nil :reader task-assignment-deadline)
   (capability-grants :initarg :capability-grants :initform nil
                      :reader %task-assignment-capability-grants)
   (budget :initarg :budget :initform nil :reader task-assignment-budget)
   (status :initarg :status :initform :pending :accessor task-assignment-status)
   (idempotency-key :initarg :idempotency-key :initform nil
                    :reader task-assignment-idempotency-key)
   (metadata :initarg :metadata :initform nil
             :reader %task-assignment-metadata))
  (:documentation "RFC-0011 task assignment binding a Task to an Agent."))

(defun %task-plan-agent-id-p (value)
  (or (and value (symbolp value))
      (%orchestration-non-empty-string-p value)))

(defun make-task-assignment (&key id task-id agent-id assigned-at deadline
                                  capability-grants budget (status :pending)
                                  idempotency-key metadata)
  "Create a validated TASK-ASSIGNMENT."
  (unless (%orchestration-non-empty-string-p task-id)
    (%coordination-invalid
     (format nil "Task assignment task-id must be a non-empty string, got ~S." task-id)))
  (unless (%task-plan-agent-id-p agent-id)
    (%coordination-invalid
     (format nil "Task assignment agent-id must be a non-NIL symbol or non-empty string, got ~S."
             agent-id)))
  (unless (or (null deadline) (and (realp deadline) (>= deadline 0)))
    (%coordination-invalid
     (format nil "Task assignment deadline must be NIL or a non-negative real, got ~S."
             deadline)))
  (unless (and (%proper-list-p capability-grants)
               (every (lambda (value) (and value (symbolp value))) capability-grants))
    (%coordination-invalid
     (format nil "Task assignment capability-grants must be a symbol list, got ~S."
             capability-grants)))
  (when (and budget (not (typep budget 'orchestration-budget)))
    (%require-safe-data budget "Task assignment budget"
                        (lambda (reason) (%coordination-invalid reason))))
  (unless (and status (symbolp status) (member status +task-assignment-statuses+ :test #'eq))
    (%coordination-invalid
     (format nil "Task assignment status must be one of ~S, got ~S."
             +task-assignment-statuses+ status)))
  (unless (or (null idempotency-key)
              (%orchestration-non-empty-string-p idempotency-key))
    (%coordination-invalid
     (format nil "Task assignment idempotency-key must be NIL or a non-empty string, got ~S."
             idempotency-key)))
  (%validate-metadata metadata (lambda (reason) (%coordination-invalid reason)))
  (%require-safe-data metadata "Task assignment metadata"
                      (lambda (reason) (%coordination-invalid reason)))
  (make-instance 'task-assignment
                 :id (or id (format nil "assignment-~A" (gensym "ASG-")))
                 :task-id (copy-seq task-id)
                 :agent-id (if (stringp agent-id) (copy-seq agent-id) agent-id)
                 :assigned-at (or assigned-at (platform-monotonic-seconds))
                 :deadline deadline
                 :capability-grants (copy-list capability-grants)
                 :budget budget
                 :status status
                 :idempotency-key (copy-if-string idempotency-key)
                 :metadata (%copy-data metadata)))

(defun task-assignment-capability-grants (assignment)
  "Return a fresh copy of ASSIGNMENT's capability grants."
  (check-type assignment task-assignment)
  (copy-list (%task-assignment-capability-grants assignment)))

(defun task-assignment-metadata (assignment)
  "Return a fresh copy of ASSIGNMENT's metadata plist."
  (check-type assignment task-assignment)
  (%copy-data (%task-assignment-metadata assignment)))

(defun task-assignment-to-plist (assignment)
  "Serialize ASSIGNMENT to a portable plist."
  (check-type assignment task-assignment)
  (let ((budget (task-assignment-budget assignment)))
    (list :id (task-assignment-id assignment)
          :task-id (task-assignment-task-id assignment)
          :agent-id (task-assignment-agent-id assignment)
          :assigned-at (task-assignment-assigned-at assignment)
          :deadline (task-assignment-deadline assignment)
          :capability-grants (task-assignment-capability-grants assignment)
          :budget (cond
                    ((typep budget 'orchestration-budget) (budget-data budget))
                    ((%safe-data-p budget) (%copy-data budget))
                    (t nil))
          :status (task-assignment-status assignment)
          :idempotency-key (task-assignment-idempotency-key assignment)
          :metadata (task-assignment-metadata assignment))))

(defun task-assignment-from-plist (plist)
  "Deserialize TASK-ASSIGNMENT from portable plist PLIST."
  (unless (%plist-p plist)
    (%coordination-invalid
     (format nil "Task assignment data must be a plist, got ~S." plist)))
  (make-task-assignment
   :id (getf plist :id nil)
   :task-id (getf plist :task-id)
   :agent-id (getf plist :agent-id)
   :assigned-at (getf plist :assigned-at nil)
   :deadline (getf plist :deadline nil)
   :capability-grants (getf plist :capability-grants nil)
   :budget (getf plist :budget nil)
   :status (getf plist :status :pending)
   :idempotency-key (getf plist :idempotency-key nil)
   :metadata (getf plist :metadata nil)))

(defclass task-plan ()
  ((id :initarg :id :reader task-plan-id)
   (root-task-id :initarg :root-task-id :reader task-plan-root-task-id)
   (tasks :initarg :tasks :reader %task-plan-tasks)
   (dependencies :initarg :dependencies :reader %task-plan-dependencies)
   (assignments :initarg :assignments :reader %task-plan-assignments)
   (aggregation-policy :initarg :aggregation-policy :reader %task-plan-aggregation-policy)
   (budget :initarg :budget :reader task-plan-budget)
   (metadata :initarg :metadata :reader %task-plan-metadata)
   (status :initarg :status :initform :draft :accessor task-plan-status))
  (:documentation "RFC-0011 task decomposition plan with validation and commit lifecycle."))

(defun %task-plan-plist-p (value)
  (and (%plist-p value)
       (loop for (key nil) on value by #'cddr
             always (and key (symbolp key)))))

(defun %task-plan-normalize-task-id (value description)
  (cond
    ((%orchestration-non-empty-string-p value) (copy-seq value))
    ((and value (symbolp value) (not (keywordp value)))
     (string-downcase (symbol-name value)))
    (t
     (%coordination-invalid
      (format nil "~A must be a non-empty string or non-keyword symbol, got ~S."
              description value)))))

(defun %task-plan-task-id-list (values description)
  (unless (and (%proper-list-p values)
               (every (lambda (value)
                        (or (%orchestration-non-empty-string-p value)
                            (and value (symbolp value) (not (keywordp value)))))
                      values))
    (%coordination-invalid
     (format nil "~A must be a proper list of task ids, got ~S." description values)))
  (mapcar (lambda (value)
            (%task-plan-normalize-task-id value description))
          values))

(defun %task-plan-symbol-list (values description)
  (unless (and (%proper-list-p values)
               (every (lambda (value) (and value (symbolp value))) values))
    (%coordination-invalid
     (format nil "~A must be a proper list of non-NIL symbols, got ~S."
             description values)))
  (copy-list values))

(defun %task-plan-normalize-task (task &key (index 1))
  (cond
    ((typep task 'task-record)
     (let ((plist (task-record-to-plist task)))
       (setf (getf plist :id) (task-id task)
             (getf plist :title) (or (task-title task) (task-id task)))
       plist))
    ((%task-plan-plist-p task)
     (let* ((copy (%copy-data task))
            (raw-id (or (getf copy :id) (getf copy :task-id)))
            (id (if raw-id
                    (%task-plan-normalize-task-id raw-id "Task id")
                    (format nil "task-~D" index)))
            (title (or (getf copy :title) id))
            (blocked-by (%task-plan-task-id-list
                         (or (getf copy :blocked-by) (getf copy :depends-on))
                         (format nil "Task ~S blocked-by" id))))
       (unless (stringp title)
         (%coordination-invalid
          (format nil "Task ~S title must be a string, got ~S." id title)))
       (setf (getf copy :id) id
             (getf copy :title) title
             (getf copy :blocked-by) blocked-by)
       (when (%plist-has-key-p copy :required-capabilities)
         (setf (getf copy :required-capabilities)
               (%task-plan-symbol-list (getf copy :required-capabilities)
                                       (format nil "Task ~S required-capabilities" id))))
       (when (%plist-has-key-p copy :capabilities)
         (setf (getf copy :capabilities)
               (%task-plan-symbol-list (getf copy :capabilities)
                                       (format nil "Task ~S capabilities" id))))
       (when (%plist-has-key-p copy :resource-requirements)
         (let ((requirements (getf copy :resource-requirements)))
           (setf (getf copy :resource-requirements)
                 (cond
                   ((null requirements) nil)
                   ((typep requirements 'task-resource-requirements)
                    (task-resource-requirements-data requirements))
                   ((%plist-p requirements)
                    (task-resource-requirements-data
                     (task-resource-requirements-from-data requirements)))
                   (t
                    (%coordination-invalid
                     (format nil "Task ~S resource-requirements must be NIL, a TASK-RESOURCE-REQUIREMENTS, or a plist, got ~S."
                             id requirements)))))))
       copy))
    (t
     (%coordination-invalid
      (format nil "Task plan entry must be a TASK-RECORD or plist, got ~S." task)))))

(defun %task-plan-normalize-dependency-edge (entry)
  (cond
    ((typep entry 'task-assignment)
     (%coordination-invalid "Task dependency entry must not be a TASK-ASSIGNMENT."))
    ((and (consp entry) (not (listp (cdr entry))))
     (list :task-id (%task-plan-normalize-task-id (car entry) "Dependency task id")
           :depends-on (%task-plan-normalize-task-id (cdr entry) "Dependency target id")))
    ((%task-plan-plist-p entry)
     (let* ((raw-task-id (or (getf entry :task-id) (getf entry :id)))
            (task-id (%task-plan-normalize-task-id raw-task-id "Dependency task id"))
            (raw-deps (or (getf entry :depends-on) (getf entry :blocked-by)
                          (getf entry :dependency)))
            (deps (cond
                    ((null raw-deps)
                     (%coordination-invalid
                      (format nil "Dependency for task ~S has no target." task-id)))
                    ((or (%orchestration-non-empty-string-p raw-deps)
                         (and raw-deps (symbolp raw-deps) (not (keywordp raw-deps))))
                     (list raw-deps))
                    ((%proper-list-p raw-deps) raw-deps)
                    (t
                     (%coordination-invalid
                      (format nil "Dependency targets for task ~S must be an id or list, got ~S."
                              task-id raw-deps))))))
       (mapcar (lambda (dep)
                 (list :task-id task-id
                       :depends-on (%task-plan-normalize-task-id
                                    dep (format nil "Dependency target for ~S" task-id))))
               deps)))
    ((and (%proper-list-p entry) (= (length entry) 2))
     (list :task-id (%task-plan-normalize-task-id (first entry) "Dependency task id")
           :depends-on (%task-plan-normalize-task-id (second entry) "Dependency target id")))
    (t
     (%coordination-invalid
      (format nil "Task dependency entry must be a plist or id pair, got ~S." entry)))))

(defun %task-plan-normalize-dependencies (dependencies)
  (unless (or (null dependencies) (%proper-list-p dependencies))
    (%coordination-invalid
     (format nil "Task plan dependencies must be a proper list, got ~S." dependencies)))
  (loop for entry in dependencies
        append (%task-plan-normalize-dependency-edge entry)))

(defun %task-plan-normalize-assignment (assignment &key (index 1))
  (cond
    ((typep assignment 'task-assignment) assignment)
    ((%task-plan-plist-p assignment)
     (let* ((copy (%copy-data assignment))
            (task-id (%task-plan-normalize-task-id
                      (or (getf copy :task-id) (getf copy :id))
                      (format nil "Assignment ~D task-id" index)))
            (agent-id (or (getf copy :agent-id) (getf copy :assigned-agent-id))))
       (make-task-assignment
        :id (getf copy :id nil)
        :task-id task-id
        :agent-id agent-id
        :assigned-at (getf copy :assigned-at nil)
        :deadline (getf copy :deadline nil)
        :capability-grants (getf copy :capability-grants nil)
        :budget (getf copy :budget nil)
        :status (getf copy :status :pending)
        :idempotency-key (getf copy :idempotency-key nil)
        :metadata (getf copy :metadata nil))))
    (t
     (%coordination-invalid
      (format nil "Task plan assignment must be a TASK-ASSIGNMENT or plist, got ~S."
              assignment)))))

(defun %task-plan-normalize-assignments (assignments)
  (unless (or (null assignments) (%proper-list-p assignments))
    (%coordination-invalid
     (format nil "Task plan assignments must be a proper list, got ~S." assignments)))
  (loop for assignment in assignments
        for index from 1
        collect (%task-plan-normalize-assignment assignment :index index)))

(defun %task-plan-normalize-tasks (tasks)
  (unless (and (%proper-list-p tasks) tasks)
    (%coordination-invalid "Task plan tasks must be a non-empty proper list."))
  (loop for task in tasks
        for index from 1
        collect (%task-plan-normalize-task task :index index)))

(defun make-task-plan (&key id root-task-id tasks dependencies assignments
                            aggregation-policy budget metadata (status :draft))
  "Create a validated TASK-PLAN from task specifications and dependency data."
  (let* ((normalized-tasks (%task-plan-normalize-tasks tasks))
         (raw-dependencies (%task-plan-normalize-dependencies dependencies))
         (task-dependencies
           (loop for task in normalized-tasks
                 append
                 (mapcar (lambda (dependency)
                           (list :task-id (getf task :id)
                                 :depends-on dependency))
                         (getf task :blocked-by))))
         (normalized-dependencies
           (remove-duplicates (append raw-dependencies task-dependencies)
                              :test #'equal :from-end t))
         (normalized-assignments (%task-plan-normalize-assignments assignments))
         (effective-root
           (if root-task-id
               (%task-plan-normalize-task-id root-task-id "Task plan root-task-id")
               (getf (first normalized-tasks) :id))))
    (unless (and effective-root
                 (%orchestration-non-empty-string-p effective-root))
      (%coordination-invalid "Task plan requires a root task id."))
    (unless (or (null aggregation-policy) (and aggregation-policy (symbolp aggregation-policy))
                (%task-plan-plist-p aggregation-policy))
      (%coordination-invalid
       (format nil "Task plan aggregation-policy must be NIL, a symbol, or a plist, got ~S."
               aggregation-policy)))
    (when aggregation-policy
      (%require-safe-data aggregation-policy "Task plan aggregation-policy"
                          (lambda (reason) (%coordination-invalid reason))))
    (%validate-metadata metadata (lambda (reason) (%coordination-invalid reason)))
    (%require-safe-data metadata "Task plan metadata"
                        (lambda (reason) (%coordination-invalid reason)))
    (when (and budget (not (typep budget 'orchestration-budget))
               (not (%safe-data-p budget)))
      (%coordination-invalid
       (format nil "Task plan budget must be NIL, an ORCHESTRATION-BUDGET, or safe data, got ~S."
               budget)))
    (unless (and status (symbolp status) (member status '(:draft :validated :committed :rejected) :test #'eq))
      (%coordination-invalid
       (format nil "Task plan status must be one of :DRAFT :VALIDATED :COMMITTED :REJECTED, got ~S."
               status)))
    (make-instance 'task-plan
                   :id (or id (format nil "plan-~A" (gensym "PLAN-")))
                   :root-task-id effective-root
                   :tasks normalized-tasks
                   :dependencies normalized-dependencies
                   :assignments normalized-assignments
                   :aggregation-policy (and aggregation-policy (%copy-data aggregation-policy))
                   :budget budget
                   :metadata (%copy-data metadata)
                   :status status)))

(defun task-plan-tasks (plan)
  "Return a fresh copy of PLAN's task specifications."
  (check-type plan task-plan)
  (%copy-data (%task-plan-tasks plan)))

(defun task-plan-dependencies (plan)
  "Return a fresh copy of PLAN's normalized dependency edges."
  (check-type plan task-plan)
  (%copy-data (%task-plan-dependencies plan)))

(defun task-plan-assignments (plan)
  "Return PLAN's normalized TASK-ASSIGNMENT list."
  (check-type plan task-plan)
  (copy-list (%task-plan-assignments plan)))

(defun task-plan-aggregation-policy (plan)
  "Return a fresh copy of PLAN's aggregation policy."
  (check-type plan task-plan)
  (%copy-data (%task-plan-aggregation-policy plan)))

(defun task-plan-metadata (plan)
  "Return a fresh copy of PLAN's metadata."
  (check-type plan task-plan)
  (%copy-data (%task-plan-metadata plan)))

(defun %task-plan-edges (plan)
  (%task-plan-dependencies plan))

(defun %task-plan-cycle-path (task-ids edges)
  (let ((by-id (make-hash-table :test #'equal))
        (state (make-hash-table :test #'equal))
        (found nil))
    (dolist (edge edges)
      (let ((from (getf edge :task-id))
            (to (getf edge :depends-on)))
        (setf (gethash from by-id)
              (append (gethash from by-id) (list to)))))
    (labels ((visit (id stack)
               (when (or found (not (nth-value 1 (gethash id by-id)))) (return-from visit nil))
               (case (gethash id state)
                 (:done nil)
                 (:visiting
                  (let* ((tail (member id stack :test #'equal))
                         (cycle (reverse (cons id tail))))
                    (setf found cycle)))
                 (otherwise
                  (setf (gethash id state) :visiting)
                  (dolist (dependency (gethash id by-id))
                    (visit dependency (cons id stack)))
                  (setf (gethash id state) :done)))))
      (dolist (id task-ids)
        (visit id nil)))
    found))

(defun %task-plan-budget-limits (budget)
  (cond
    ((null budget) nil)
    ((typep budget 'orchestration-budget)
     (loop for resource in +budget-resources+
           when (budget-limit budget resource)
             collect (cons resource (budget-limit budget resource))))
    ((%plist-p budget)
     (loop for (key value) on budget by #'cddr
           do (unless (member key +budget-resources+ :test #'eq)
                (%coordination-invalid
                 (format nil "Task plan budget has unknown resource ~S." key)))
              (unless (and (integerp value) (>= value 0))
                (%coordination-invalid
                 (format nil "Task plan budget ~S must be a non-negative integer, got ~S."
                         key value))))
     (loop for resource in +budget-resources+
           for value = (getf budget resource)
           when value collect (cons resource value)))
    (t
     (%coordination-invalid
      (format nil "Task plan budget must be NIL, an ORCHESTRATION-BUDGET, or a budget plist, got ~S."
              budget)))))

(defun %task-plan-validate-budget (plan coordinator context)
  (let* ((budget (task-plan-budget plan))
         (parent (or (getf context :parent-budget)
                     (and coordinator
                          (typep coordinator 'orchestration-coordinator)
                          (coordinator-budget coordinator))))
         (limits (%task-plan-budget-limits budget)))
    (when (typep budget 'orchestration-budget)
      (handler-case
          (check-budget budget)
        (orchestration-budget-exceeded (condition)
          (error 'coordination-budget-exceeded
                 :budget-id (orchestration-budget-exceeded-budget-id condition)
                 :resource (orchestration-budget-exceeded-resource condition)
                 :limit (orchestration-budget-exceeded-limit condition)
                 :used (orchestration-budget-exceeded-used condition)
                 :requested (orchestration-budget-exceeded-requested condition)))))
    (when parent
      (dolist (entry limits)
        (let ((parent-limit (budget-limit parent (car entry))))
          (when (and parent-limit (> (cdr entry) parent-limit))
            (error 'coordination-budget-exceeded
                   :budget-id (if (typep budget 'orchestration-budget)
                                  (budget-id budget)
                                  (task-plan-id plan))
                   :resource (car entry)
                   :limit parent-limit
                   :used (budget-used parent (car entry))
                   :requested (cdr entry))))))
    budget))

(defun %task-plan-capability-check (coordinator task-or-spec assignment context)
  (let* ((registry (and (typep coordinator 'orchestration-coordinator)
                        (coordinator-agent-registry coordinator)))
         (agent-id (task-assignment-agent-id assignment))
         (required (or (getf task-or-spec :required-capabilities)
                       (getf task-or-spec :capabilities)))
         (grants (task-assignment-capability-grants assignment))
         (parent-capabilities (getf context :parent-capabilities))
         (delegation-policy (getf context :delegation-policy))
         (descriptor (and registry (find-agent-descriptor registry agent-id))))
    (when (and registry descriptor)
      (let ((capabilities (agent-descriptor-capabilities descriptor)))
        (dolist (capability required)
          (unless (member capability capabilities :test #'eq)
            (error 'task-assignment-failed
                   :task-id (task-assignment-task-id assignment)
                   :agent-id agent-id
                   :reason (format nil "Agent ~S lacks required capability ~S."
                                   agent-id capability))))
        (dolist (grant grants)
          (unless (member grant capabilities :test #'eq)
            (error 'delegation-denied
                   :agent-id agent-id
                   :requested-capabilities (copy-list grants)
                   :reason (format nil "Agent ~S cannot be granted capability ~S it does not declare."
                                   agent-id grant))))))
    (when (and registry (not descriptor))
      (error 'agent-not-registered
             :id agent-id
             :reason "Agent descriptor is not registered in the coordinator registry."))
    (when (and parent-capabilities grants)
      (dolist (grant grants)
        (unless (member grant parent-capabilities :test #'eq)
          (error 'delegation-denied
                 :agent-id agent-id
                 :requested-capabilities (copy-list grants)
                 :reason (format nil "Grant ~S broadens parent capabilities." grant)))))
    (when (and delegation-policy (eq (getf delegation-policy :deny) t))
      (error 'delegation-denied
             :agent-id agent-id
             :requested-capabilities (copy-list grants)
             :reason "Delegation policy denies task assignment."))
    (let ((allowed (getf delegation-policy :allowed-capabilities)))
      (when allowed
        (dolist (grant (or grants required))
          (unless (member grant allowed :test #'eq)
            (error 'delegation-denied
                   :agent-id agent-id
                   :requested-capabilities (copy-list (or grants required))
                   :reason (format nil "Capability ~S is outside delegation policy." grant))))))
    assignment))

(defun validate-task-plan (coordinator plan &optional context)
  "Validate PLAN schema, dependencies, cycles, capabilities, budget, and policy.

COORDINATOR may be an ORCHESTRATION-COORDINATOR or NIL. Returns PLAN with
status :VALIDATED or signals an RFC-0011 condition."
  (unless (typep plan 'task-plan)
    (setf plan (if (%task-plan-plist-p plan)
                   (apply #'make-task-plan plan)
                   (%coordination-invalid
                    (format nil "Task plan must be a TASK-PLAN or plist, got ~S." plan)))))
  (let* ((context (or context '()))
         (tasks (%task-plan-tasks plan))
         (task-ids (mapcar (lambda (task) (getf task :id)) tasks))
         (root-id (task-plan-root-task-id plan)))
    (unless (= (length task-ids) (length (remove-duplicates task-ids :test #'equal)))
      (%coordination-invalid "Task plan contains duplicate task ids."))
    (let* ((known (append (copy-list task-ids) (list root-id)))
           (edges (%task-plan-edges plan)))
      (dolist (edge edges)
        (let ((from (getf edge :task-id))
              (to (getf edge :depends-on)))
          (unless (member from known :test #'equal)
            (error 'task-dependency-error
                   :task-id from :dependency-id to
                   :reason "Dependency references an unknown task."))
          (unless (member to known :test #'equal)
            (error 'task-dependency-error
                   :task-id from :dependency-id to
                   :reason "Dependency target is not present in the plan."))
          (when (equal from to)
            (error 'task-cycle-detected
                   :task-id from :task-ids (list from from)))))
      (let ((cycle (%task-plan-cycle-path (remove-duplicates known :test #'equal) edges)))
        (when cycle
          (error 'task-cycle-detected :task-id (first cycle) :task-ids cycle))))
    (let ((assignments (task-plan-assignments plan))
          (seen-assignments (make-hash-table :test #'equal)))
      (dolist (assignment assignments)
        (let ((task-id (task-assignment-task-id assignment))
              (agent-id (task-assignment-agent-id assignment)))
          (unless (member task-id task-ids :test #'equal)
            (error 'task-assignment-failed
                   :task-id task-id :agent-id agent-id
                   :reason "Assignment references an unknown plan task."))
          (when (nth-value 1 (gethash task-id seen-assignments))
            (error 'task-assignment-failed
                   :task-id task-id :agent-id agent-id
                   :reason "A task may have only one active assignment in a plan."))
          (setf (gethash task-id seen-assignments) assignment)
          (let ((task (find task-id tasks
                            :key (lambda (item) (getf item :id))
                            :test #'equal)))
            (%task-plan-capability-check coordinator task assignment context)
            (when (and (typep coordinator 'orchestration-coordinator)
                       (coordinator-security-manager coordinator))
              (authorize-agent-selection
               agent-id task
               :security-manager (coordinator-security-manager coordinator)
               :principal (coordinator-principal coordinator)
               :context context))))))
    (%task-plan-validate-budget plan
                                 (and (typep coordinator 'orchestration-coordinator)
                                      coordinator)
                                 context)
    (unless (eq (task-plan-status plan) :committed)
      (setf (task-plan-status plan) :validated))
    plan))

(defun %task-plan-context-put (context key value)
  (%coordination-plist-put context key value))

(defun decompose-task (coordinator task &optional context)
  "Build a TASK-PLAN from TASK and CONTEXT.

TASK may be a task specification plist, TASK-RECORD, or task id string. The
subtasks may be supplied on :TASKS/:SUBTASKS in TASK or CONTEXT."
  (declare (ignore coordinator))
  (let* ((context (or context '()))
         (task-plist (cond
                       ((typep task 'task-record)
                        (list :id (task-id task) :title (task-title task)
                              :description (task-description task)
                              :metadata (task-metadata task)))
                       ((%task-plan-plist-p task) (%copy-data task))
                       ((%orchestration-non-empty-string-p task)
                        (list :id task :title task))
                       (t
                        (%coordination-invalid
                         (format nil "Decompose task input must be a task, plist, or id, got ~S."
                                 task)))))
         (root-id (or (and (getf task-plist :id)
                           (%task-plan-normalize-task-id (getf task-plist :id)
                                                         "Decomposed root task id"))
                      (and (getf context :root-task-id)
                           (%task-plan-normalize-task-id (getf context :root-task-id)
                                                         "Decomposed root task id"))
                      (format nil "root-~A" (gensym "TASK-"))))
         (task-list (or (getf context :tasks)
                        (getf context :subtasks)
                        (getf task-plist :tasks)
                        (getf task-plist :subtasks)))
         (dependencies (or (getf context :dependencies)
                           (getf task-plist :dependencies)))
         (assignments (or (getf context :assignments)
                          (getf task-plist :assignments)))
         (aggregation-policy (or (getf context :aggregation-policy)
                                 (getf task-plist :aggregation-policy)))
         (budget (or (let ((value (getf context :budget nil)))
                       (and (%plist-has-key-p context :budget) value))
                     (getf task-plist :budget nil)))
         (metadata (append (getf task-plist :metadata nil)
                           (getf context :metadata nil)))
         (plan-id (or (getf context :plan-id)
                      (format nil "plan-~A" (gensym "PLAN-")))))
    (unless task-list
      (%coordination-invalid
       "Task decomposition requires :TASKS/:SUBTASKS in the task or context."))
    (make-task-plan :id plan-id
                    :root-task-id root-id
                    :tasks task-list
                    :dependencies dependencies
                    :assignments assignments
                    :aggregation-policy aggregation-policy
                    :budget budget
                    :metadata metadata)))

(defparameter +task-plan-metadata-fields+
  '(:required-capabilities :capabilities :priority :role :type :task-type
    :resource-requirements :optional :aggregation-policy :parent-task-id)
  "Task plan fields preserved in task metadata for scheduler and service use.")

(defun %task-plan-task-metadata (plan-id task-plist)
  (let ((result (list :plan-id plan-id)))
    (dolist (key +task-plan-metadata-fields+)
      (when (%plist-has-key-p task-plist key)
        (setf result (append result
                             (list key (%copy-data (getf task-plist key)))))))
    (append result (getf task-plist :metadata nil))))

(defun %task-plan-sync-task-service-create (coordinator task-plist &key plan-id)
  (let ((service (and (typep coordinator 'orchestration-coordinator)
                      (coordinator-task-service coordinator))))
    (when service
      (let* ((id (getf task-plist :id))
             (objective (or (getf task-plist :title) id)))
        (unless (handler-case (ailh-task:get-task service id) (error () nil))
          (handler-case
              (ailh-task:create-task
               service
               (list :task-id id
                     :objective objective
                     :description (or (getf task-plist :description) "")
                     :depends-on (getf task-plist :blocked-by)
                     :metadata (append
                                (%task-plan-task-metadata plan-id task-plist)
                                (list :orchestration-task-id id
                                      :title objective))))
            (error () nil)))))))

(defun %task-plan-sync-task-service-assignment (coordinator assignment)
  (let ((service (and (typep coordinator 'orchestration-coordinator)
                      (coordinator-task-service coordinator))))
    (when service
      (let ((task-id (task-assignment-task-id assignment)))
        (handler-case
            (let ((task (ailh-task:get-task service task-id)))
              (when (member (ailh-task:task-state task) '(:created :pending :ready) :test #'eq)
                (handler-case (ailh-task:task-ready service task-id)
                  (error () nil))
                (handler-case
                    (ailh-task:task-start service task-id
                                          (format nil "assignment-~A"
                                                  (task-assignment-id assignment)))
                  (error () nil))))
          (error () nil))))))

(defun %task-plan-strip-plan-id (metadata)
  (let ((result '()))
    (loop for (key value) on metadata by #'cddr
          unless (eq key :plan-id)
            do (setf result (append result (list key value))))
    result))

(defun commit-task-plan (coordinator plan &optional context)
  "Validate and commit PLAN's tasks and assignments into COORDINATOR's task store."
  (check-type coordinator orchestration-coordinator)
  (unless (typep plan 'task-plan)
    (setf plan (if (%task-plan-plist-p plan)
                   (apply #'make-task-plan plan)
                   (%coordination-invalid
                    (format nil "Task plan must be a TASK-PLAN or plist, got ~S." plan)))))
  (when (eq (task-plan-status plan) :committed)
    (return-from commit-task-plan plan))
  (validate-task-plan coordinator plan context)
  (let ((store (coordinator-task-store coordinator))
        (tasks (task-plan-tasks plan))
        (assignments (task-plan-assignments plan)))
    (dolist (task-plist tasks)
      (let ((id (getf task-plist :id)))
        (unless (task-store-find store id)
          (%task-plan-sync-task-service-create
           coordinator task-plist :plan-id (task-plan-id plan))
          (task-store-create
           store
           :id id
           :title (getf task-plist :title id)
           :description (or (getf task-plist :description) "")
           :status :created
           :input (getf task-plist :input nil)
           :assigned-agent-id (getf task-plist :assigned-agent-id nil)
           :parent-task-id (or (getf task-plist :parent-task-id)
                               (unless (equal id (task-plan-root-task-id plan))
                                 (task-plan-root-task-id plan)))
           :blocked-by nil
           :owner (getf task-plist :owner nil)
           :budget (getf task-plist :budget nil)
           :deadline (getf task-plist :deadline nil)
           :created-at (getf task-plist :created-at nil)
           :write-scopes (getf task-plist :write-scopes nil)
           :metadata (%task-plan-task-metadata (task-plan-id plan) task-plist)))))
    (dolist (task-plist tasks)
      (let* ((id (getf task-plist :id))
             (current (task-store-find store id))
             (blockers (getf task-plist :blocked-by))
             (expected-metadata
               (%task-plan-task-metadata (task-plan-id plan) task-plist))
             (current-metadata (%task-plan-strip-plan-id (task-metadata current))))
        (when (or (not (equal blockers (task-blocked-by current)))
                  (not (equal (%task-plan-strip-plan-id expected-metadata)
                              current-metadata)))
          (setf current
                (task-store-update
                 store id
                 :expected-revision (task-revision current)
                 :blocked-by blockers
                 :metadata expected-metadata
                 :reason "task-plan-commit")))))
    (dolist (assignment assignments)
      (let ((task-id (task-assignment-task-id assignment))
            (agent-id (task-assignment-agent-id assignment)))
        (with-lock ((%coordinator-lock coordinator))
          (unless (nth-value 1 (gethash task-id (slot-value coordinator 'assignments)))
            (setf (slot-value coordinator 'assignment-order)
                  (append (slot-value coordinator 'assignment-order) (list task-id))))
          (setf (gethash task-id (slot-value coordinator 'assignments)) assignment))
        (let* ((current (task-store-find store task-id))
               (arguments (list :expected-revision (task-revision current)
                                :assigned-agent-id agent-id
                                :reason "task-plan-assignment")))
          (when (and (eq (task-status current) :created)
                     (null (task-blocked-by current)))
            (setf arguments (append arguments (list :status :assigned))))
          (apply #'task-store-update store task-id arguments))
        (%task-plan-sync-task-service-assignment coordinator assignment)))
    (%append-extension
     (%coordinator-target coordinator)
     :task-plan
     (list :plan-id (task-plan-id plan)
           :root-task-id (task-plan-root-task-id plan)
           :tasks (mapcar #'%copy-data tasks)
           :dependencies (task-plan-dependencies plan)
           :assignments (mapcar #'task-assignment-to-plist assignments)
           :aggregation-policy (task-plan-aggregation-policy plan)
           :status :committed))
    (setf (task-plan-status plan) :committed)
    plan))

(defun coordinator-assignments (coordinator)
  "Return COORDINATOR's committed task assignments in commit order."
  (check-type coordinator orchestration-coordinator)
  (with-lock ((%coordinator-lock coordinator))
    (mapcar (lambda (task-id)
              (gethash task-id (slot-value coordinator 'assignments)))
            (slot-value coordinator 'assignment-order))))

(defun project-task-plans (target)
  "Project committed task-plan snapshots from TARGET extension events."
  (let ((plans '()))
    (dolist (event (%extension-events target :kind :task-plan) plans)
      (setf plans (append plans (list (%copy-extension-data event)))))
    plans))

(defun task-plan-to-plist (plan)
  "Serialize PLAN to a portable plist."
  (check-type plan task-plan)
  (let ((budget (task-plan-budget plan)))
    (list :id (task-plan-id plan)
          :root-task-id (task-plan-root-task-id plan)
          :tasks (task-plan-tasks plan)
          :dependencies (task-plan-dependencies plan)
          :assignments (mapcar #'task-assignment-to-plist
                               (task-plan-assignments plan))
          :aggregation-policy (task-plan-aggregation-policy plan)
          :budget (cond
                    ((typep budget 'orchestration-budget) (budget-data budget))
                    ((%safe-data-p budget) (%copy-data budget))
                    (t nil))
          :metadata (task-plan-metadata plan)
          :status (task-plan-status plan))))

(defun task-plan-from-plist (plist)
  "Deserialize a TASK-PLAN from portable plist PLIST."
  (unless (%plist-p plist)
    (%coordination-invalid
     (format nil "Task plan data must be a plist, got ~S." plist)))
  (make-task-plan
   :id (getf plist :id nil)
   :root-task-id (getf plist :root-task-id nil)
   :tasks (getf plist :tasks nil)
   :dependencies (getf plist :dependencies nil)
   :assignments (getf plist :assignments nil)
   :aggregation-policy (getf plist :aggregation-policy nil)
   :budget (getf plist :budget nil)
   :metadata (getf plist :metadata nil)
   :status (getf plist :status :draft)))
