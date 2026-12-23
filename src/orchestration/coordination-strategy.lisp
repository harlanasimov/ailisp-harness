(in-package #:ailh-orchestration)

;;; RFC-0005 coordination strategy interface and member model

(defparameter +coordination-strategy-kinds+
  '(:sequential :parallel :hierarchical :supervisor-worker :debate-review
    :blackboard :dynamic)
  "Built-in coordination strategy kinds.")

(defun %coordination-invalid (reason)
  (error 'invalid-coordination :reason reason))

(defun %coordination-id-p (value)
  (or (and value (symbolp value))
      (%orchestration-non-empty-string-p value)))

(defun %validate-coordination-id (value description)
  (unless (%coordination-id-p value)
    (%coordination-invalid
     (format nil "~A must be a non-NIL symbol or non-empty string, got ~S."
             description value)))
  (if (stringp value) (copy-seq value) value))

(defclass coordination-strategy ()
  ((name :initarg :name :accessor %coordination-strategy-name)
   (kind :initarg :kind :initform :sequential
         :accessor %coordination-strategy-kind)
   (policy :initarg :policy :initform nil
           :accessor %coordination-strategy-policy-slot))
  (:documentation "Base RFC-0005 coordination strategy with pluggable plan/dispatch/aggregate phases."))

(defclass sequential-coordination-strategy (coordination-strategy) ()
  (:documentation "Coordination strategy that runs members sequentially."))
(defclass parallel-coordination-strategy (coordination-strategy) ()
  (:documentation "Coordination strategy that runs independent members in parallel."))
(defclass hierarchical-coordination-strategy (coordination-strategy) ()
  (:documentation "Coordination strategy that delegates through a hierarchy of roles."))
(defclass supervisor-worker-coordination-strategy (coordination-strategy) ()
  (:documentation "Coordination strategy with a supervisor assigning work to workers."))
(defclass debate-review-coordination-strategy (coordination-strategy) ()
  (:documentation "Coordination strategy that runs debate and review rounds."))
(defclass blackboard-coordination-strategy (coordination-strategy)
  ((blackboard :initarg :blackboard :initform nil
               :reader %blackboard-strategy-blackboard))
  (:documentation "Coordination strategy storing shared artifacts on a blackboard."))
(defclass dynamic-coordination-strategy (coordination-strategy) ()
  (:documentation "Coordination strategy that selects sub-strategies dynamically."))

(defmethod initialize-instance :after ((strategy coordination-strategy) &key)
  (let ((name (%coordination-strategy-name strategy))
        (kind (%coordination-strategy-kind strategy))
        (policy (%coordination-strategy-policy-slot strategy)))
    (%validate-coordination-id name "Coordination strategy name")
    (unless (and kind (symbolp kind))
      (%coordination-invalid
       (format nil "Coordination strategy kind must be a non-NIL symbol, got ~S."
               kind)))
    (%validate-metadata policy
                        (lambda (reason) (%coordination-invalid reason)))
    (%require-safe-data policy "Coordination strategy policy"
                        (lambda (reason) (%coordination-invalid reason)))
    (setf (%coordination-strategy-policy-slot strategy) (%copy-data policy)
          (%coordination-strategy-name strategy)
          (if (stringp name) (copy-seq name) name))))

(defun coordination-strategy-name (strategy)
  "Return STRATEGY's stable name."
  (check-type strategy coordination-strategy)
  (let ((name (%coordination-strategy-name strategy)))
    (if (stringp name) (copy-seq name) name)))

(defun coordination-strategy-kind (strategy)
  "Return STRATEGY's kind keyword."
  (check-type strategy coordination-strategy)
  (%coordination-strategy-kind strategy))

(defun coordination-strategy-policy (strategy)
  "Return a fresh copy of STRATEGY's policy plist."
  (check-type strategy coordination-strategy)
  (%copy-data (%coordination-strategy-policy-slot strategy)))

(defun make-sequential-coordination-strategy (&key (name :sequential) policy)
  "Create a sequential coordination strategy."
  (make-instance 'sequential-coordination-strategy
                 :name name :kind :sequential :policy policy))

(defun make-parallel-coordination-strategy (&key (name :parallel) policy)
  "Create a parallel coordination strategy with bounded CONCURRENCY."
  (make-instance 'parallel-coordination-strategy
                 :name name :kind :parallel :policy policy))

(defun make-hierarchical-coordination-strategy (&key (name :hierarchical) policy)
  "Create a hierarchical coordination strategy for a role tree."
  (make-instance 'hierarchical-coordination-strategy
                 :name name :kind :hierarchical :policy policy))

(defun make-supervisor-worker-coordination-strategy
    (&key (name :supervisor-worker) policy)
  "Create a supervisor-worker coordination strategy."
  (make-instance 'supervisor-worker-coordination-strategy
                 :name name :kind :supervisor-worker :policy policy))

(defun make-debate-review-coordination-strategy
    (&key (name :debate-review) policy)
  "Create a debate/review coordination strategy with review ROUNDS."
  (make-instance 'debate-review-coordination-strategy
                 :name name :kind :debate-review :policy policy))

(defun make-blackboard-coordination-strategy
    (&key (name :blackboard) policy blackboard)
  "Create a coordination strategy backed by a shared BLACKBOARD."
  (make-instance 'blackboard-coordination-strategy
                 :name name :kind :blackboard :policy policy
                 :blackboard blackboard))

(defun make-dynamic-coordination-strategy (&key (name :dynamic) policy)
  "Create a dynamic coordination strategy with the given POLICY."
  (make-instance 'dynamic-coordination-strategy
                 :name name :kind :dynamic :policy policy))

(defun make-coordination-strategy (kind &rest arguments)
  "Create a built-in coordination strategy for KIND."
  (case kind
    (:sequential (apply #'make-sequential-coordination-strategy arguments))
    (:parallel (apply #'make-parallel-coordination-strategy arguments))
    (:hierarchical (apply #'make-hierarchical-coordination-strategy arguments))
    ((:supervisor-worker :supervisor_worker :supervisor)
     (apply #'make-supervisor-worker-coordination-strategy arguments))
    ((:debate-review :debate :review) (apply #'make-debate-review-coordination-strategy arguments))
    (:blackboard (apply #'make-blackboard-coordination-strategy arguments))
    ((:dynamic :dynamic-collaboration)
     (apply #'make-dynamic-coordination-strategy arguments))
    (otherwise
     (%coordination-invalid
      (format nil "Unknown coordination strategy kind ~S (expected one of ~S)."
              kind +coordination-strategy-kinds+)))))

(defgeneric initialize-coordination (strategy context)
  (:documentation "Initialize STRATEGY for CONTEXT and return the effective context."))

(defgeneric plan-coordination (strategy task context)
  (:documentation "Build a deterministic coordination plan for TASK in CONTEXT."))

(defgeneric dispatch-coordination (strategy plan context)
  (:documentation "Execute PLAN assignments and return the plan with results."))

(defgeneric collect-coordination-results (strategy plan context)
  (:documentation "Collect and return agent results from an executed PLAN."))

(defgeneric aggregate-coordination-results (strategy results context)
  (:documentation "Aggregate collected agent RESULTS using STRATEGY and CONTEXT."))

(defgeneric finalize-coordination (strategy context)
  (:documentation "Finalize a coordination run and return a summary plist."))

(defgeneric coordination-member-data (member)
  (:documentation "Normalize a coordination participant to a member plist."))

(defmethod coordination-member-data ((member agent-descriptor))
  (list :agent-id (agent-descriptor-id member)
        :role :worker
        :allowed-capabilities (agent-descriptor-capabilities member)
        :capabilities-restricted-p t
        :supported-tasks (agent-descriptor-supported-tasks member)
        :communication-policy nil
        :task-assignment-policy nil
        :metadata (agent-descriptor-metadata member)))

(defmethod coordination-member-data ((member t))
  (cond
    ((%plist-p member)
     (let* ((agent-id (or (getf member :agent-id) (getf member :id)))
            (role (getf member :role :worker))
            (capabilities (or (getf member :allowed-capabilities)
                              (getf member :capabilities)))
            (restricted (or (getf member :capabilities-restricted-p)
                            (%plist-has-key-p member :allowed-capabilities)
                            (%plist-has-key-p member :capabilities)
                            (getf member :supported-tasks)))
            (communication-policy (getf member :communication-policy))
            (task-assignment-policy (getf member :task-assignment-policy))
            (metadata (getf member :metadata)))
       (%validate-coordination-id agent-id "Coordination member agent-id")
       (unless (and role (symbolp role))
         (%coordination-invalid
          (format nil "Coordination member role must be a non-NIL symbol, got ~S."
                  role)))
       (unless (and (%proper-list-p capabilities)
                    (every (lambda (capability)
                             (and capability (symbolp capability)))
                           capabilities))
         (%coordination-invalid
          (format nil "Coordination member capabilities must be a symbol list, got ~S."
                  capabilities)))
       (%validate-metadata communication-policy
                           (lambda (reason) (%coordination-invalid reason)))
       (%require-safe-data communication-policy "Coordination communication policy"
                           (lambda (reason) (%coordination-invalid reason)))
       (%validate-metadata task-assignment-policy
                           (lambda (reason) (%coordination-invalid reason)))
       (%require-safe-data task-assignment-policy "Coordination task assignment policy"
                           (lambda (reason) (%coordination-invalid reason)))
       (%validate-metadata metadata (lambda (reason) (%coordination-invalid reason)))
       (%require-safe-data metadata "Coordination member metadata"
                           (lambda (reason) (%coordination-invalid reason)))
       (list :agent-id (if (stringp agent-id) (copy-seq agent-id) agent-id)
             :role role
             :allowed-capabilities (copy-list capabilities)
             :capabilities-restricted-p (and restricted t)
             :supported-tasks (copy-list (getf member :supported-tasks))
             :communication-policy (%copy-data communication-policy)
             :task-assignment-policy (%copy-data task-assignment-policy)
             :metadata (%copy-data metadata))))
    ((or (and member (symbolp member))
         (%orchestration-non-empty-string-p member))
     (list :agent-id (if (stringp member) (copy-seq member) member)
           :role :worker
           :allowed-capabilities nil
           :capabilities-restricted-p nil
           :supported-tasks nil
           :communication-policy nil
           :task-assignment-policy nil
           :metadata nil))
    (t
     (%coordination-invalid
      (format nil "Coordination member must be a descriptor, member, id, or plist, got ~S."
              member)))))
