(in-package #:lisp-harness.orchestration)

;;; RFC-0005 unified coordination strategy interface and built-in strategies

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

(defclass <coordination-strategy> ()
  ((name :initarg :name :accessor %coordination-strategy-name)
   (kind :initarg :kind :initform :sequential
         :accessor %coordination-strategy-kind)
   (policy :initarg :policy :initform nil
           :accessor %coordination-strategy-policy-slot))
  (:documentation "Base RFC-0005 coordination strategy with pluggable plan/dispatch/aggregate phases."))

(defclass <sequential-coordination-strategy> (<coordination-strategy>) ())
(defclass <parallel-coordination-strategy> (<coordination-strategy>) ())
(defclass <hierarchical-coordination-strategy> (<coordination-strategy>) ())
(defclass <supervisor-worker-coordination-strategy> (<coordination-strategy>) ())
(defclass <debate-review-coordination-strategy> (<coordination-strategy>) ())
(defclass <blackboard-coordination-strategy> (<coordination-strategy>)
  ((blackboard :initarg :blackboard :initform nil
               :reader %blackboard-strategy-blackboard)))
(defclass <dynamic-coordination-strategy> (<coordination-strategy>) ())

(defmethod initialize-instance :after ((strategy <coordination-strategy>) &key)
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
  (check-type strategy <coordination-strategy>)
  (let ((name (%coordination-strategy-name strategy)))
    (if (stringp name) (copy-seq name) name)))

(defun coordination-strategy-kind (strategy)
  "Return STRATEGY's kind keyword."
  (check-type strategy <coordination-strategy>)
  (%coordination-strategy-kind strategy))

(defun coordination-strategy-policy (strategy)
  "Return a fresh copy of STRATEGY's policy plist."
  (check-type strategy <coordination-strategy>)
  (%copy-data (%coordination-strategy-policy-slot strategy)))

(defun make-sequential-coordination-strategy (&key (name :sequential) policy)
  (make-instance '<sequential-coordination-strategy>
                 :name name :kind :sequential :policy policy))

(defun make-parallel-coordination-strategy (&key (name :parallel) policy)
  (make-instance '<parallel-coordination-strategy>
                 :name name :kind :parallel :policy policy))

(defun make-hierarchical-coordination-strategy (&key (name :hierarchical) policy)
  (make-instance '<hierarchical-coordination-strategy>
                 :name name :kind :hierarchical :policy policy))

(defun make-supervisor-worker-coordination-strategy
    (&key (name :supervisor-worker) policy)
  (make-instance '<supervisor-worker-coordination-strategy>
                 :name name :kind :supervisor-worker :policy policy))

(defun make-debate-review-coordination-strategy
    (&key (name :debate-review) policy)
  (make-instance '<debate-review-coordination-strategy>
                 :name name :kind :debate-review :policy policy))

(defun make-blackboard-coordination-strategy
    (&key (name :blackboard) policy blackboard)
  (make-instance '<blackboard-coordination-strategy>
                 :name name :kind :blackboard :policy policy
                 :blackboard blackboard))

(defun make-dynamic-coordination-strategy (&key (name :dynamic) policy)
  (make-instance '<dynamic-coordination-strategy>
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

(defmethod coordination-member-data ((member <agent-descriptor>))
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

(defun %coordination-member-list (context)
  (let ((raw (append (let ((members (getf context :members)))
                       (if members (if (%proper-list-p members)
                                       members
                                       (%coordination-invalid
                                        "Coordination :MEMBERS must be a proper list."))
                           nil))
                     (let ((agents (getf context :agents)))
                       (if agents (if (%proper-list-p agents)
                                      agents
                                      (%coordination-invalid
                                       "Coordination :AGENTS must be a proper list."))
                           nil))
                     (let ((ids (getf context :agent-ids)))
                       (if ids (if (%proper-list-p ids)
                                   ids
                                   (%coordination-invalid
                                    "Coordination :AGENT-IDS must be a proper list."))
                           nil))))
        (members '())
        (seen (make-hash-table :test #'equal)))
    (dolist (raw-member raw)
      (let* ((member (coordination-member-data raw-member))
             (id (getf member :agent-id)))
        (unless (nth-value 1 (gethash id seen))
          (setf (gethash id seen) t)
          (setf members (append members (list member))))))
    members))

(defun %coordination-task-plist-p (value)
  (and (%plist-p value)
       (some (lambda (key) (%plist-has-key-p value key))
             '(:id :task-id :title :description :input :prompt :agent-id
               :assigned-agent-id :required-capabilities :capabilities :role
               :type :task-type :priority :phase :blocked-by :metadata
               :parent-task-id :max-turns))))

(defun %coordination-task-id-p (value)
  (%coordination-id-p value))

(defun %coordination-normalize-task (task &key (index 1))
  (cond
    ((typep task '<task-record>)
     (list :id (task-id task)
           :title (task-title task)
           :description (task-description task)
           :status (task-status task)
           :input (task-input task)
           :assigned-agent-id (task-assigned-agent-id task)
           :blocked-by (task-blocked-by task)
           :priority (getf (task-metadata task) :priority 0)
           :metadata (task-metadata task)))
    ((%plist-p task)
     (unless (%safe-data-p task)
       (%coordination-invalid "Coordination task plist must contain only safe Lisp data."))
     (let* ((plist (%copy-data task))
            (id (or (getf plist :id) (getf plist :task-id)
                    (format nil "coord-task-~D" index))))
       (%validate-coordination-id id "Coordination task id")
       (let ((title (getf plist :title nil))
             (input (if (%plist-has-key-p plist :input)
                        (getf plist :input)
                        (getf plist :prompt nil)))
             (required (or (getf plist :required-capabilities)
                           (getf plist :capabilities))))
         (unless (or (null title) (stringp title))
           (%coordination-invalid
            (format nil "Coordination task title must be a string, got ~S." title)))
         (unless (and (%proper-list-p required)
                      (every (lambda (capability)
                               (and capability (symbolp capability)))
                             required))
           (%coordination-invalid
            (format nil "Coordination task capabilities must be a symbol list, got ~S."
                    required)))
         (let ((normalized
                 (%coordination-plist-put
                  (%coordination-plist-put plist :id id)
                  :title (or title (format nil "Task ~A" id)))))
           (unless (%plist-has-key-p normalized :input)
             (setf normalized (%coordination-plist-put normalized :input input)))
           (when required
             (setf normalized (%coordination-plist-put normalized :required-capabilities required)))
           normalized))))
    ((%safe-data-p task)
     (list :id (format nil "coord-task-~D" index)
           :title (format nil "Task ~D" index)
           :input (%copy-data task)
           :metadata nil))
    (t
     (%coordination-invalid
      (format nil "Coordination task must be a <TASK-RECORD>, plist, or safe data, got ~S."
              task)))))

(defun %coordination-task-list (task context)
  (let ((tasks (getf context :tasks)))
    (cond
      (tasks
       (unless (%proper-list-p tasks)
         (%coordination-invalid "Coordination :TASKS must be a proper list."))
       (loop for item in tasks
             for index from 1
             collect (%coordination-normalize-task item :index index)))
      ((null task)
       (%coordination-invalid "Coordination requires a task or :TASKS context."))
      ((or (typep task '<task-record>) (%coordination-task-plist-p task))
       (list (%coordination-normalize-task task :index 1)))
      ((and (%proper-list-p task) task
            (every (lambda (item)
                     (or (typep item '<task-record>)
                         (%coordination-task-plist-p item)))
                   task))
       (loop for item in task
             for index from 1
             collect (%coordination-normalize-task item :index index)))
      (t
       (list (%coordination-normalize-task task :index 1))))))

(defun %coordination-plist-put (plist key value)
  (let ((copy (copy-list plist)))
    (let ((tail (loop for candidate on copy by #'cddr
                      when (eq (car candidate) key)
                        return candidate)))
      (if tail
          (progn (setf (cadr tail) value) copy)
          (append copy (list key value))))))

(defun %coordination-context-put (context key value)
  (let ((clean '()))
    (loop for (candidate nil) on context by #'cddr
          unless (eq candidate key)
            do (setf clean (append clean (list candidate (getf context candidate)))))
    (append (list key value) clean)))

(defun %coordination-agent-load (agent-id context)
  (let ((loads (getf context :agent-loads)))
    (cond
      ((null loads) 0)
      ((%plist-p loads)
       (let ((value (getf loads agent-id 0)))
         (if (realp value) value 0)))
      ((and (%proper-list-p loads)
            (every #'consp loads))
       (let ((entry (find agent-id loads :key #'car :test #'equal)))
         (if (and entry (realp (cdr entry))) (cdr entry) 0)))
      ((hash-table-p loads)
       (multiple-value-bind (value found) (gethash agent-id loads)
         (if (and found (realp value)) value 0)))
      (t 0))))

(defun %coordination-agent-budget-exhausted-p (agent-id context)
  (let ((budgets (getf context :agent-budgets)))
    (cond
      ((null budgets) nil)
      ((%plist-p budgets)
       (let ((budget (getf budgets agent-id)))
         (cond
           ((realp budget) (<= budget 0))
           ((%plist-p budget)
            (let ((remaining (getf budget :remaining)))
              (and (realp remaining) (<= remaining 0))))
           (t nil))))
      ((and (%proper-list-p budgets) (every #'consp budgets))
       (let ((entry (find agent-id budgets :key #'car :test #'equal)))
         (and entry (realp (cdr entry)) (<= (cdr entry) 0))))
      (t nil))))

(defun %coordination-member-assignable-p (member task context)
  (let* ((agent-id (getf member :agent-id))
         (policy (or (getf context :strategy-policy) '()))
         (assignment-policy (getf member :task-assignment-policy))
         (required-capabilities (getf task :required-capabilities))
         (capabilities (getf member :allowed-capabilities))
         (restricted (getf member :capabilities-restricted-p))
         (required-role (getf task :role))
         (task-type (or (getf task :type) (getf task :task-type)))
         (allowed-ids (or (getf context :allowed-agent-ids)
                          (getf policy :allowed-agent-ids)))
         (denied-ids (or (getf context :denied-agent-ids)
                         (getf policy :denied-agent-ids)))
         (availability (getf context :agent-availability)))
    (and
     (or (null allowed-ids)
         (member agent-id allowed-ids :test #'equal))
     (not (member agent-id denied-ids :test #'equal))
     (not (and (%plist-p availability)
               (%plist-has-key-p availability agent-id)
               (null (getf availability agent-id))))
     (not (%coordination-agent-budget-exhausted-p agent-id context))
     (or (null required-capabilities)
         (and (or restricted (not (null capabilities)))
              (every (lambda (capability)
                       (member capability capabilities :test #'eq))
                     required-capabilities)))
     (or (null required-role)
         (eq required-role (getf member :role)))
     (or (null task-type)
         (let ((supported (getf member :supported-tasks)))
           (or (null supported)
               (member task-type supported :test #'eq))))
     (or (null assignment-policy)
         (and (not (and (%plist-has-key-p assignment-policy :enabled)
                        (null (getf assignment-policy :enabled))))
              (let ((types (getf assignment-policy :allowed-task-types)))
                (or (null types)
                    (null task-type)
                    (member task-type types :test #'eq)))
              (let ((max-tasks (getf assignment-policy :max-tasks)))
                (or (null max-tasks)
                    (and (realp max-tasks)
                         (<= (%coordination-agent-load agent-id context) max-tasks)))))))))

(defun %coordination-select-agent (strategy task members context)
  (declare (ignore strategy))
  (let* ((explicit (or (getf task :agent-id) (getf task :assigned-agent-id))))
    (when explicit
      (%validate-coordination-id explicit "Coordination task agent-id")
      (when members
        (let ((member (find explicit members
                            :key (lambda (item) (getf item :agent-id))
                            :test #'equal)))
          (unless member
            (%coordination-invalid
             (format nil "Agent ~S is not a member of the coordination group." explicit)))
          (unless (%coordination-member-assignable-p member task context)
            (%coordination-invalid
             (format nil "Agent ~S is not allowed or capable for task ~S."
                     explicit (getf task :id))))))
      (return-from %coordination-select-agent explicit))
    (let ((candidates (remove-if-not (lambda (member)
                                       (%coordination-member-assignable-p
                                        member task context))
                                     members)))
      (unless candidates
        (%coordination-invalid
         (format nil "No capable agent found for task ~S." (getf task :id))))
      (let ((best (first candidates))
            (best-load (%coordination-agent-load (getf (first candidates) :agent-id)
                                                 context)))
        (dolist (candidate (rest candidates))
          (let ((load (%coordination-agent-load (getf candidate :agent-id) context)))
            (when (< load best-load)
              (setf best candidate
                    best-load load))))
        (getf best :agent-id)))))

(defun %coordination-build-assignments (strategy task context
                                        &key members members-supplied-p
                                             (phase :execute)
                                             (assignment-prefix "coord"))
  (let* ((tasks (%coordination-task-list task context))
         (effective-members (if members-supplied-p
                                members
                                (%coordination-member-list context)))
         (assignments '()))
    (loop for normalized-task in tasks
          for index from 1
          do (let* ((task-id (getf normalized-task :id))
                    (agent-id (%coordination-select-agent
                               strategy normalized-task effective-members context))
                    (assignment
                      (list :assignment-id
                            (format nil "~A-~D-~A" assignment-prefix index task-id)
                            :task-id task-id
                            :result-task-id task-id
                            :agent-id agent-id
                            :role (or (getf normalized-task :role) :worker)
                            :phase (or (getf normalized-task :phase) phase)
                            :priority (let ((priority (getf normalized-task :priority)))
                                        (if (realp priority) priority 0))
                            :depends-on (getf normalized-task :blocked-by)
                            :parent-agent-id nil
                            :task normalized-task)))
               (setf assignments (append assignments (list assignment)))))
    assignments))

(defun %coordination-plan (strategy kind assignments &key extra)
  (let ((policy (coordination-strategy-policy strategy)))
    (append
     (list :kind kind
           :strategy-name (coordination-strategy-name strategy)
           :assignments assignments
           :order (mapcar (lambda (assignment) (getf assignment :task-id))
                          assignments)
           :task-ids (mapcar (lambda (assignment) (getf assignment :result-task-id))
                             assignments)
           :policy policy
           :status :planned
           :dispatched-p nil
           :results nil
           :audit nil
           :skipped-assignment-ids nil
           :metadata nil)
     extra)))

(defun %coordination-failed-result (assignment condition)
  (let ((task-id (getf assignment :result-task-id))
        (agent-id (getf assignment :agent-id)))
    (make-agent-result
     :task-id task-id
     :agent-id agent-id
     :status :failed
     :output nil
     :provenance (list :source :coordination-executor
                       :assignment-id (getf assignment :assignment-id))
     :metadata (list :coordination-assignment-id (getf assignment :assignment-id)
                     :coordination-task-id task-id
                     :coordination-phase (getf assignment :phase)
                     :coordination-role (getf assignment :role)
                     :error-type (type-of condition)
                     :error-message (princ-to-string condition)))))

(defun %coordination-result-plist-p (value)
  (and (%plist-p value)
       (or (%plist-has-key-p value :output)
           (and (%plist-has-key-p value :status)
                (member (getf value :status)
                        '(:completed :success :failed :cancelled :rejected
                          :conflict :partial :ok)
                        :test #'eq)))))

(defun %coordination-copy-result-with-tags (result assignment)
  (let* ((tags (list :coordination-assignment-id (getf assignment :assignment-id)
                     :coordination-task-id (getf assignment :result-task-id)
                     :coordination-phase (getf assignment :phase)
                     :coordination-role (getf assignment :role)))
         (metadata (getf result :metadata)))
    (make-agent-result
     :id (getf result :id)
     :task-id (getf result :task-id)
     :agent-id (getf result :agent-id)
     :run-id (getf result :run-id)
     :status (getf result :status)
     :output (getf result :output)
     :output-schema (getf result :output-schema)
     :artifacts (getf result :artifacts)
     :provenance (getf result :provenance)
     :confidence (getf result :confidence)
     :created-at (getf result :created-at)
     :metadata (append tags (copy-list metadata)))))

(defun %coordination-agent-result-from-value (assignment result-task-id agent-id value)
  (let* ((tags (list :coordination-assignment-id (getf assignment :assignment-id)
                     :coordination-task-id result-task-id
                     :coordination-phase (getf assignment :phase)
                     :coordination-role (getf assignment :role)))
         (result
           (cond
             ((typep value '<agent-result>)
              (validate-agent-result value
                                     :expected-task-id result-task-id
                                     :expected-agent-id agent-id)
              (%coordination-copy-result-with-tags
               (agent-result-to-plist value)
               assignment))
             ((%coordination-result-plist-p value)
              (make-agent-result
               :id (getf value :id nil)
               :task-id result-task-id
               :agent-id agent-id
               :run-id (getf value :run-id nil)
               :status (getf value :status :completed)
               :output (getf value :output nil)
               :output-schema (getf value :output-schema nil)
               :artifacts (getf value :artifacts nil)
               :provenance (getf value :provenance nil)
               :confidence (getf value :confidence nil)
               :created-at (getf value :created-at nil)
               :metadata (append tags (copy-list (getf value :metadata nil)))))
             (t
              (make-agent-result
               :task-id result-task-id
               :agent-id agent-id
               :status :completed
               :output value
               :provenance (list :source :coordination-executor
                                 :assignment-id (getf assignment :assignment-id))
               :metadata tags)))))
    result))

(defun %coordination-executor (context)
  (let ((executor (or (getf context :agent-executor)
                      (getf context :executor))))
    (or (%normalize-callable
         executor "Coordination agent executor"
         (lambda (reason) (%coordination-invalid reason)))
        (%coordination-invalid
         "Coordination requires :AGENT-EXECUTOR or :EXECUTOR in context."))))

(defun %coordination-run-assignment (assignment context previous-results)
  (let* ((executor (%coordination-executor context))
         (task (getf assignment :task))
         (agent-id (getf assignment :agent-id))
         (result-task-id (or (getf assignment :result-task-id)
                             (getf assignment :task-id)))
         (execution-context
           (%coordination-context-put
            (%coordination-context-put
             (%coordination-context-put context
                                        :previous-results previous-results)
             :assignment assignment)
            :coordination-task-id result-task-id)))
    (multiple-value-bind (value failure)
        (handler-case
            (values (funcall executor agent-id task execution-context) nil)
          (error (condition)
            (values nil condition)))
      (if failure
          (%coordination-failed-result assignment failure)
          (%coordination-agent-result-from-value
           assignment result-task-id agent-id value)))))

(defun %coordination-status (results)
  (let ((completed (count-if #'agent-result-completed-p results))
        (total (length results)))
    (cond
      ((zerop total) :failed)
      ((= completed total) :completed)
      ((zerop completed) :failed)
      (t :partial))))

(defun %coordination-set-plan-key (plan key value)
  (let ((copy (copy-list plan)))
    (let ((tail (loop for candidate on copy by #'cddr
                      when (eq (car candidate) key)
                        return candidate)))
      (if tail
          (progn (setf (cadr tail) value) copy)
          (append copy (list key value))))))

(defun %coordination-plan-with-results (plan results &key skipped)
  (let* ((updated (%coordination-set-plan-key (copy-list plan) :results results))
         (updated (%coordination-set-plan-key updated :dispatched-p t))
         (updated (%coordination-set-plan-key updated :status
                                              (%coordination-status results))))
    (%coordination-set-plan-key updated :skipped-assignment-ids skipped)))

(defun %coordination-stop-on-error-p (strategy context default)
  (let* ((policy (coordination-strategy-policy strategy))
         (value (if (%plist-has-key-p context :stop-on-error)
                    (getf context :stop-on-error)
                    (getf policy :stop-on-error default))))
    (and value t)))

(defun %coordination-dispatch-sequential-plan (plan context &key (stop-on-error nil))
  (let ((results '())
        (skipped '())
        (remaining (copy-list (getf plan :assignments)))
        (stopped nil))
    (loop while remaining
          do (let ((assignment (pop remaining)))
               (if stopped
                   (setf skipped (append skipped
                                         (list (getf assignment :assignment-id))))
                   (let ((result (%coordination-run-assignment
                                  assignment context (reverse results))))
                     (setf results (append results (list result)))
                     (when (and stop-on-error (not (agent-result-completed-p result)))
                       (setf stopped t))))))
    (%coordination-plan-with-results plan results :skipped skipped)))

(defun %coordination-dispatch-parallel-plan (plan context max-concurrency)
  (unless (and (integerp max-concurrency) (plusp max-concurrency))
    (%coordination-invalid
     (format nil "Parallel max-concurrency must be a positive integer, got ~S."
             max-concurrency)))
  (let ((assignments (copy-list (getf plan :assignments)))
        (results '()))
    (if (and (platform-threading-supported-p)
             (> max-concurrency 1)
             (> (length assignments) 1))
        (loop while assignments
              for chunk-size = (min max-concurrency (length assignments))
              for chunk = (subseq assignments 0 chunk-size)
              do (setf assignments (nthcdr chunk-size assignments))
                 (let* ((prior (reverse results))
                        (threads
                          (mapcar
                           (lambda (assignment)
                             (let ((assignment assignment))
                               (spawn-thread
                                (lambda ()
                                  (handler-case
                                      (%coordination-run-assignment assignment
                                                                     context prior)
                                    (error (condition)
                                      (%coordination-failed-result assignment condition))))
                                :name "coordination-worker")))
                           chunk))
                        (chunk-results (mapcar #'join-thread threads)))
                   (setf results (append results chunk-results))))
        (setf results
              (mapcar (lambda (assignment)
                        (handler-case
                            (%coordination-run-assignment
                             assignment context (reverse results))
                          (error (condition)
                            (%coordination-failed-result assignment condition))))
                      assignments)))
    (%coordination-plan-with-results plan results :skipped nil)))

(defun %coordination-max-concurrency (strategy context default)
  (let* ((policy (coordination-strategy-policy strategy))
         (value (or (getf context :max-concurrency)
                    (getf policy :max-concurrency)
                    default)))
    (unless (and (integerp value) (plusp value))
      (%coordination-invalid
       (format nil "Max concurrency must be a positive integer, got ~S." value)))
    value))

(defmethod initialize-coordination ((strategy <coordination-strategy>) context)
  (check-type strategy <coordination-strategy>)
  (cond
    ((null context)
     (list :strategy-policy (coordination-strategy-policy strategy)
           :coordination-strategy strategy))
    ((%plist-p context)
     (%coordination-context-put
      (%coordination-context-put context
                                 :strategy-policy
                                 (coordination-strategy-policy strategy))
      :coordination-strategy strategy))
    (t (%coordination-invalid
        (format nil "Coordination context must be NIL or a plist, got ~S." context)))))

(defmethod collect-coordination-results ((strategy <coordination-strategy>) plan context)
  (check-type strategy <coordination-strategy>)
  (cond
    ((and (%plist-p plan) (%plist-has-key-p plan :results))
     (copy-list (getf plan :results)))
    ((and (%plist-p plan) (%plist-has-key-p plan :plan))
     (collect-coordination-results strategy (getf plan :plan) context))
    ((getf context :results) (copy-list (getf context :results)))
    (t nil)))

(defmethod aggregate-coordination-results ((strategy <coordination-strategy>)
                                          results context)
  (check-type strategy <coordination-strategy>)
  (let* ((plan (getf context :coordination-plan))
         (override (and (%plist-p plan) (getf plan :aggregation-override)))
         (policy (coordination-strategy-policy strategy))
         (aggregator (or (getf context :aggregator)
                         (and (%plist-p override) (getf override :aggregator))
                         (getf policy :aggregator)
                         :concatenate))
         (conflict-policy (or (getf context :conflict-policy)
                              (and (%plist-p override) (getf override :conflict-policy))
                              (getf policy :conflict-policy)))
         (effective-context
           (if conflict-policy
               (%coordination-context-put context :conflict-policy conflict-policy)
               context)))
    (aggregate-results aggregator results effective-context)))

(defmethod finalize-coordination ((strategy <coordination-strategy>) context)
  (declare (ignore context))
  (check-type strategy <coordination-strategy>)
  (list :name (coordination-strategy-name strategy)
        :kind (coordination-strategy-kind strategy)
        :policy (coordination-strategy-policy strategy)
        :status :finalized))

;;; Sequential strategy

(defmethod plan-coordination ((strategy <sequential-coordination-strategy>) task context)
  (let ((assignments (%coordination-build-assignments
                      strategy task context :phase :execute)))
    (%coordination-plan strategy :sequential assignments)))

(defmethod dispatch-coordination ((strategy <sequential-coordination-strategy>) plan context)
  (%coordination-dispatch-sequential-plan
   plan context
   :stop-on-error (%coordination-stop-on-error-p strategy context t)))

;;; Parallel strategy

(defmethod plan-coordination ((strategy <parallel-coordination-strategy>) task context)
  (let* ((assignments (%coordination-build-assignments
                       strategy task context :phase :execute))
         (max-concurrency (%coordination-max-concurrency
                           strategy context 2)))
    (%coordination-plan strategy :parallel assignments
                        :extra (list :max-concurrency max-concurrency))))

(defmethod dispatch-coordination ((strategy <parallel-coordination-strategy>) plan context)
  (let ((max-concurrency (or (getf plan :max-concurrency)
                             (%coordination-max-concurrency strategy context 2))))
    (%coordination-dispatch-parallel-plan plan context max-concurrency)))

;;; Hierarchical strategy

(defun %coordination-hierarchy-parent-map (hierarchy)
  (when hierarchy
    (unless (%plist-p hierarchy)
      (%coordination-invalid "Coordination :HIERARCHY must be a plist mapping leads to workers."))
    (let ((map (make-hash-table :test #'equal)))
      (loop for (lead workers) on hierarchy by #'cddr
            do (%validate-coordination-id lead "Hierarchy lead id")
               (unless (and (%proper-list-p workers)
                            (every #'%coordination-id-p workers))
                 (%coordination-invalid
                  (format nil "Hierarchy workers for ~S must be a list of ids." lead)))
               (dolist (worker workers)
                 (setf (gethash worker map) lead)))
      map)))

(defun %coordination-sort-assignments (assignments key-function)
  (stable-sort (copy-list assignments)
               (lambda (left right)
                 (< (funcall key-function left) (funcall key-function right)))))

(defmethod plan-coordination ((strategy <hierarchical-coordination-strategy>) task context)
  (let* ((assignments (%coordination-build-assignments
                       strategy task context :phase :execute))
         (hierarchy (getf context :hierarchy))
         (parent-map (%coordination-hierarchy-parent-map hierarchy))
         (coordinator (getf context :coordinator nil))
         (enriched
           (mapcar
            (lambda (assignment)
              (let ((agent-id (getf assignment :agent-id)))
                (%coordination-plist-put
                 (%coordination-plist-put
                  assignment
                  :parent-agent-id
                  (or (gethash agent-id parent-map) coordinator))
                 :level
                 (cond
                   ((equal agent-id coordinator) 0)
                   ((or (eq (getf assignment :role) :coordinator)
                        (eq (getf assignment :role) :lead))
                    1)
                   (t 2)))))
            assignments))
         (ordered (%coordination-sort-assignments
                   enriched (lambda (assignment) (getf assignment :level)))))
    (%coordination-plan strategy :hierarchical ordered
                        :extra (list :hierarchy (and hierarchy (%copy-data hierarchy))
                                     :coordinator coordinator))))

(defmethod dispatch-coordination ((strategy <hierarchical-coordination-strategy>)
                                  plan context)
  (%coordination-dispatch-sequential-plan
   plan context
   :stop-on-error (%coordination-stop-on-error-p strategy context t)))

;;; Supervisor-worker strategy

(defun %coordination-worker-members (context)
  (let* ((all (%coordination-member-list context))
         (workers
           (remove-if (lambda (member)
                        (member (getf member :role)
                                '(:supervisor :coordinator :reviewer :judge :lead)
                                :test #'eq))
                      all)))
    (or workers all)))

(defun %coordination-supervisor-id (context)
  (or (getf context :supervisor)
      (getf context :coordinator)
      (let ((members (%coordination-member-list context)))
        (loop for member in members
              when (member (getf member :role)
                           '(:supervisor :coordinator) :test #'eq)
                return (getf member :agent-id)))))

(defmethod plan-coordination ((strategy <supervisor-worker-coordination-strategy>)
                              task context)
  (let* ((workers (%coordination-worker-members context))
         (assignments (%coordination-build-assignments
                       strategy task context
                       :members workers
                       :members-supplied-p t
                       :phase :execute
                       :assignment-prefix "worker"))
         (supervisor (%coordination-supervisor-id context)))
    (%coordination-plan strategy :supervisor-worker assignments
                        :extra (list :supervisor-id supervisor
                                     :supervisor-decisions nil))))

(defun %coordination-alternate-worker (assignment context)
  (let* ((members (%coordination-worker-members context))
         (task (getf assignment :task))
         (current (getf assignment :agent-id)))
    (loop for member in members
          for agent-id = (getf member :agent-id)
          when (and (not (equal agent-id current))
                    (%coordination-member-assignable-p member task context))
            return agent-id)))

(defmethod dispatch-coordination ((strategy <supervisor-worker-coordination-strategy>)
                                  plan context)
  (let* ((policy (coordination-strategy-policy strategy))
         (reassign (if (%plist-has-key-p policy :reassign-failed-p)
                       (getf policy :reassign-failed-p)
                       t))
         (results '())
         (decisions '())
         (remaining (copy-list (getf plan :assignments)))
         (skipped '()))
    (loop while remaining
          do (let* ((assignment (pop remaining))
                    (result (%coordination-run-assignment assignment context (reverse results))))
               (when (and reassign
                          (not (agent-result-completed-p result)))
                 (let ((alternate (%coordination-alternate-worker assignment context)))
                   (when alternate
                     (let* ((old-agent (getf assignment :agent-id))
                            (retried-assignment
                              (%coordination-plist-put assignment :agent-id alternate))
                            (retry-result
                              (%coordination-run-assignment
                               retried-assignment context (reverse results))))
                       (setf decisions
                             (append decisions
                                     (list (list :action :reassign
                                                 :task-id (getf assignment :task-id)
                                                 :from old-agent
                                                 :to alternate
                                                 :reason (getf (agent-result-metadata result)
                                                               :error-type)))))
                       (setf result retry-result)))))
               (setf results (append results (list result)))))
    (%coordination-plan-with-results
     (%coordination-set-plan-key plan :supervisor-decisions decisions)
     results :skipped skipped)))

;;; Debate / review strategy

(defun %coordination-reviewer-id (context members)
  (or (getf context :reviewer-agent-id)
      (loop for member in members
            when (member (getf member :role) '(:reviewer :judge) :test #'eq)
              return (getf member :agent-id))))

(defmethod plan-coordination ((strategy <debate-review-coordination-strategy>)
                              task context)
  (let* ((tasks (%coordination-task-list task context))
         (members (%coordination-member-list context))
         (reviewer (%coordination-reviewer-id context members))
         (proposers
           (let ((explicit (getf context :proposer-agent-ids)))
             (if explicit
                 (mapcar #'coordination-member-data explicit)
                 (remove-if (lambda (member)
                              (or (member (getf member :role)
                                          '(:reviewer :judge) :test #'eq)
                                  (equal (getf member :agent-id) reviewer)))
                            members))))
         (proposer-members (if proposers proposers members))
         (assignments '()))
    (unless proposer-members
      (%coordination-invalid "Debate/review coordination requires proposer agents."))
    (dolist (normalized-task tasks)
      (let ((base-id (getf normalized-task :id)))
        (loop for member in proposer-members
              for index from 1
              do (let* ((agent-id (getf member :agent-id))
                        (proposal-task
                          (%coordination-plist-put
                           (%coordination-plist-put
                            normalized-task :role :proposer)
                           :phase :proposal)))
                   (setf assignments
                         (append
                          assignments
                          (list (list :assignment-id
                                      (format nil "debate-~A-proposal-~D-~A"
                                              base-id index agent-id)
                                      :task-id
                                      (format nil "~A:proposal:~D:~A"
                                              base-id index agent-id)
                                      :result-task-id base-id
                                      :agent-id agent-id
                                      :role :proposer
                                      :phase :proposal
                                      :priority (if (realp (getf normalized-task :priority))
                                                    (getf normalized-task :priority)
                                                    0)
                                      :depends-on (getf normalized-task :blocked-by)
                                      :parent-agent-id reviewer
                                      :task proposal-task))))))
        (when reviewer
          (let ((review-task
                  (%coordination-plist-put
                   (%coordination-plist-put normalized-task :role :reviewer)
                   :phase :review)))
            (setf assignments
                  (append
                   assignments
                   (list (list :assignment-id (format nil "debate-~A-review" base-id)
                               :task-id (format nil "~A:review" base-id)
                               :result-task-id base-id
                               :agent-id reviewer
                               :role :reviewer
                               :phase :review
                               :priority 0
                               :depends-on nil
                               :parent-agent-id nil
                               :task review-task))))))))
    (%coordination-plan strategy :debate-review assignments
                        :extra (list :reviewer-id reviewer
                                     :proposer-agent-ids
                                     (mapcar (lambda (member) (getf member :agent-id))
                                             proposer-members)))))

(defmethod dispatch-coordination ((strategy <debate-review-coordination-strategy>)
                                  plan context)
  (let* ((policy (coordination-strategy-policy strategy))
         (parallel-proposals
           (if (%plist-has-key-p context :parallel-proposals)
               (getf context :parallel-proposals)
               (getf policy :parallel-proposals t)))
         (assignments (copy-list (getf plan :assignments)))
         (proposals (remove-if-not (lambda (assignment)
                                     (eq (getf assignment :phase) :proposal))
                                   assignments))
         (reviews (remove-if-not (lambda (assignment)
                                   (eq (getf assignment :phase) :review))
                                 assignments))
         (results '()))
    (let ((proposal-results
            (if (and parallel-proposals
                     (platform-threading-supported-p)
                     (> (length proposals) 1))
                (let* ((max-concurrency
                         (%coordination-max-concurrency strategy context 2))
                       (chunks
                         (loop for remaining = proposals then (nthcdr max-concurrency remaining)
                               while remaining
                               collect (subseq remaining 0
                                               (min max-concurrency (length remaining)))))
                       (collected '()))
                  (dolist (chunk chunks)
                    (let* ((prior (reverse collected))
                           (threads
                             (mapcar
                              (lambda (assignment)
                                (let ((assignment assignment))
                                  (spawn-thread
                                   (lambda ()
                                     (handler-case
                                         (%coordination-run-assignment
                                          assignment context prior)
                                       (error (condition)
                                         (%coordination-failed-result
                                          assignment condition))))
                                   :name "debate-proposer")))
                              chunk)))
                      (setf collected (append collected (mapcar #'join-thread threads)))))
                  collected)
                (mapcar (lambda (assignment)
                          (%coordination-run-assignment
                           assignment context (reverse results)))
                        proposals))))
      (setf results (append results proposal-results))
      (dolist (review reviews)
        (let* ((base-task-id (getf review :result-task-id))
               (proposal-results-for-task
                 (remove-if-not (lambda (result)
                                  (equal (agent-result-task-id result) base-task-id))
                                proposal-results))
               (review-context
                 (%coordination-context-put
                  (%coordination-context-put context
                                             :proposals proposal-results-for-task)
                  :proposal-results proposal-results-for-task))
               (result (%coordination-run-assignment review review-context
                                                     (reverse results))))
          (setf results (append results (list result))))))
    (%coordination-plan-with-results plan results :skipped nil)))

(defun %aggregate-status-from-review (selected-entries results)
  (cond
    ((null selected-entries) :failed)
    ((every (lambda (entry) (member (getf entry :source) '(:reviewer :proposals)))
            selected-entries)
     (if (some (lambda (result) (not (agent-result-completed-p result))) results)
         :partial
         :completed))
    (t :partial)))

(defmethod aggregate-coordination-results ((strategy <debate-review-coordination-strategy>)
                                          results context)
  (let* ((plan (getf context :coordination-plan))
         (reviewer-id (and (%plist-p plan) (getf plan :reviewer-id)))
         (base-ids
           (let ((seen '()) (ids '()))
             (dolist (result results)
               (let ((task-id (or (getf (agent-result-metadata result)
                                        :coordination-task-id)
                                  (agent-result-task-id result))))
                 (unless (member task-id seen :test #'equal)
                   (setf seen (append seen (list task-id)))
                   (setf ids (append ids (list task-id))))))
             ids))
         (selected-entries '())
         (unresolved nil))
    (dolist (base-id base-ids)
      (let* ((task-results
               (remove-if-not
                (lambda (result)
                  (equal (or (getf (agent-result-metadata result)
                                   :coordination-task-id)
                             (agent-result-task-id result))
                         base-id))
                results))
             (review-result
               (find-if (lambda (result)
                          (and (eq (getf (agent-result-metadata result)
                                         :coordination-phase)
                                   :review)
                               (or (null reviewer-id)
                                   (equal (agent-result-agent-id result) reviewer-id))))
                        task-results))
             (proposal-results
               (remove-if (lambda (result)
                            (eq (getf (agent-result-metadata result)
                                      :coordination-phase)
                                :review))
                          task-results)))
        (cond
          ((and review-result (agent-result-completed-p review-result))
           (setf selected-entries
                 (append selected-entries
                         (list (list :task-id base-id
                                     :result-id (agent-result-id review-result)
                                     :agent-id (agent-result-agent-id review-result)
                                     :output (agent-result-output review-result)
                                     :source :reviewer)))))
          (review-result
           (setf unresolved t))
          (proposal-results
           (let ((conflict-resolution
                   (resolve-result-conflicts
                    proposal-results
                    :policy (or (getf context :conflict-policy)
                                (getf (coordination-strategy-policy strategy)
                                      :conflict-policy)
                                :consensus)
                    :context context)))
             (if (eq (getf conflict-resolution :status) :resolved)
                 (let ((selected (first (getf conflict-resolution :selected-results))))
                   (when selected
                     (setf selected-entries
                           (append selected-entries
                                   (list (list :task-id base-id
                                               :result-id (agent-result-id selected)
                                               :agent-id (agent-result-agent-id selected)
                                               :output (agent-result-output selected)
                                               :source :proposals))))))
                 (setf unresolved t))))
          (t (setf unresolved t)))))
    (if unresolved
        (make-agent-result
         :task-id (if (= (length base-ids) 1) (first base-ids) :aggregate)
         :agent-id :coordinator
         :status :conflict
         :output nil
         :provenance (list :aggregation :debate-review
                           :source-result-ids (mapcar #'agent-result-id results))
         :metadata (list :reviewer-id reviewer-id
                         :source-result-ids (mapcar #'agent-result-id results)
                         :unresolved-p t))
        (make-agent-result
         :task-id (if (= (length base-ids) 1) (first base-ids) :aggregate)
         :agent-id :coordinator
         :status (%aggregate-status-from-review selected-entries results)
         :output (if (= (length selected-entries) 1)
                     (getf (first selected-entries) :output)
                     (mapcar (lambda (entry) (getf entry :output)) selected-entries))
         :artifacts (%union-artifacts (%completed-agent-results results))
         :provenance (list :aggregation :debate-review
                           :reviewer-id reviewer-id
                           :source-result-ids (mapcar #'agent-result-id results))
         :metadata (list :reviewer-id reviewer-id
                         :task-outputs selected-entries
                         :source-result-ids (mapcar #'agent-result-id results))))))



;;; Blackboard strategy

(defun %coordination-blackboard (strategy context plan)
  (or (getf context :blackboard)
      (getf plan :blackboard)
      (%blackboard-strategy-blackboard strategy)
      (create-shared-context
       (or (getf context :group-id) (format nil "group-~A" (gensym "G-"))))))

(defmethod plan-coordination ((strategy <blackboard-coordination-strategy>) task context)
  (let* ((assignments (%coordination-build-assignments
                       strategy task context :phase :execute
                       :assignment-prefix "blackboard"))
         (board (or (getf context :blackboard)
                    (%blackboard-strategy-blackboard strategy)
                    (create-shared-context
                     (or (getf context :group-id)
                         (format nil "group-~A" (gensym "G-")))))))
    (%coordination-plan strategy :blackboard assignments
                        :extra (list :blackboard board
                                     :blackboard-id (blackboard-id board)
                                     :blackboard-artifact-ids nil))))

(defmethod dispatch-coordination ((strategy <blackboard-coordination-strategy>)
                                  plan context)
  (let* ((board (%coordination-blackboard strategy context plan))
         (results '())
         (artifact-ids '())
         (remaining (copy-list (getf plan :assignments))))
    (loop while remaining
          do (let* ((assignment (pop remaining))
                    (input-artifact
                      (publish-task-artifact
                       board
                       (getf assignment :task-id)
                       (list :assignment-id (getf assignment :assignment-id)
                             :task (getf assignment :task))
                       :owner "coordinator"))
                    (execution-context
                      (%coordination-context-put
                       (%coordination-context-put
                        (%coordination-context-put context
                                                   :blackboard board)
                        :blackboard-snapshot (blackboard-snapshot board))
                       :assignment assignment))
                    (result (%coordination-run-assignment
                             assignment execution-context (reverse results))))
               (setf artifact-ids
                     (append artifact-ids
                             (list (shared-artifact-id input-artifact))))
               (let ((output-artifact
                       (publish-task-artifact
                        board
                        (getf assignment :task-id)
                        (list :result-id (agent-result-id result)
                              :status (agent-result-status result)
                              :output (agent-result-output result)
                              :artifacts (agent-result-artifacts result))
                        :owner (getf assignment :agent-id)
                        :provenance (list :source-agent (getf assignment :agent-id)
                                          :assignment-id
                                          (getf assignment :assignment-id)
                                          :trust-level :untrusted)
                        :trust-level :untrusted)))
                 (setf artifact-ids
                       (append artifact-ids
                               (list (shared-artifact-id output-artifact)))))
               (setf results (append results (list result)))))
    (%coordination-set-plan-key
     (%coordination-set-plan-key
      (%coordination-plan-with-results plan results :skipped nil)
      :blackboard board)
     :blackboard-artifact-ids artifact-ids)))

;;; Dynamic collaboration strategy

(defun %coordination-normalize-adjustments (adjustments)
  (cond
    ((null adjustments) nil)
    ((and (%plist-p adjustments)
          (%plist-has-key-p adjustments :action))
     (list adjustments))
    ((%proper-list-p adjustments) adjustments)
    (t (%coordination-invalid
        (format nil "Dynamic adjustments must be NIL, a plist, or a list of plists, got ~S."
                adjustments)))))

(defun %coordination-apply-adjustment (adjustment plan context remaining)
  (unless (%plist-p adjustment)
    (%coordination-invalid
     (format nil "Dynamic adjustment must be a plist, got ~S." adjustment)))
  (let ((action (getf adjustment :action)))
    (unless (member action
                    '(:add-agent :remove-agent :reassign-task :raise-priority
                      :request-human-approval :change-aggregation-policy)
                    :test #'eq)
      (%coordination-invalid
       (format nil "Unknown dynamic adjustment action ~S." action)))
    (cond
      ((eq action :add-agent)
       (let ((agent-id (getf adjustment :agent-id)))
         (%validate-coordination-id agent-id "Dynamic add-agent id")
         (let ((agents (getf plan :dynamic-agents)))
           (unless (member agent-id agents :test #'equal)
             (setf plan (%coordination-set-plan-key
                         plan :dynamic-agents
                         (append (copy-list agents) (list agent-id))))))
         (values plan remaining
                 (list :action :add-agent :agent-id agent-id
                       :reason (getf adjustment :reason)))))
      ((eq action :remove-agent)
       (let ((agent-id (getf adjustment :agent-id))
             (removed '()))
         (%validate-coordination-id agent-id "Dynamic remove-agent id")
         (let ((kept '()))
           (dolist (assignment remaining)
             (if (equal (getf assignment :agent-id) agent-id)
                 (setf removed (append removed
                                       (list (getf assignment :assignment-id))))
                 (setf kept (append kept (list assignment)))))
           (values plan kept
                   (list :action :remove-agent :agent-id agent-id
                         :removed-assignment-ids removed
                         :reason (getf adjustment :reason))))))
      ((eq action :reassign-task)
       (let ((task-id (getf adjustment :task-id))
             (agent-id (getf adjustment :agent-id))
             (found nil))
         (%validate-coordination-id task-id "Dynamic reassign task-id")
         (%validate-coordination-id agent-id "Dynamic reassign agent-id")
         (dolist (assignment remaining)
           (when (equal (getf assignment :task-id) task-id)
             (setf found t)
             (setf (getf assignment :agent-id) agent-id)))
         (unless found
           (%coordination-invalid
            (format nil "Cannot reassign task ~S: no pending assignment." task-id)))
         (values plan remaining
                 (list :action :reassign-task :task-id task-id
                       :agent-id agent-id :reason (getf adjustment :reason)))))
      ((eq action :raise-priority)
       (let ((task-id (getf adjustment :task-id))
             (priority (getf adjustment :priority))
             (found nil))
         (%validate-coordination-id task-id "Dynamic raise-priority task-id")
         (unless (realp priority)
           (%coordination-invalid "Dynamic :RAISE-PRIORITY requires a numeric :PRIORITY."))
         (dolist (assignment remaining)
           (when (equal (getf assignment :task-id) task-id)
             (setf found t)
             (setf (getf assignment :priority) priority)))
         (unless found
           (%coordination-invalid
            (format nil "Cannot raise priority for task ~S: no pending assignment."
                    task-id)))
         (values plan remaining
                 (list :action :raise-priority :task-id task-id
                       :priority priority :reason (getf adjustment :reason)))))
      ((eq action :request-human-approval)
       (let ((callback (or (getf context :human-approval)
                           (getf context :human-approval-callback))))
         (if (null callback)
             (values (%coordination-set-plan-key plan :human-approval-requested t)
                     remaining
                     (list :action :request-human-approval
                           :status :pending
                           :reason (getf adjustment :reason)))
             (let ((approved (funcall callback
                                      (list :adjustment adjustment :plan plan)
                                      context)))
               (if approved
                   (values plan remaining
                           (list :action :request-human-approval
                                 :status :approved
                                 :reason (getf adjustment :reason)))
                   (values (%coordination-set-plan-key plan :human-approval-requested t)
                           remaining
                           (list :action :request-human-approval
                                 :status :rejected
                                 :reason (getf adjustment :reason))))))))
      ((eq action :change-aggregation-policy)
       (let ((override (copy-list (or (getf plan :aggregation-override) '()))))
         (when (getf adjustment :aggregator)
           (setf override (%coordination-plist-put
                           override :aggregator (getf adjustment :aggregator))))
         (when (getf adjustment :conflict-policy)
           (setf override (%coordination-plist-put
                           override :conflict-policy
                           (getf adjustment :conflict-policy))))
         (values (%coordination-set-plan-key plan :aggregation-override override)
                 remaining
                 (list :action :change-aggregation-policy
                       :aggregator (getf adjustment :aggregator)
                       :conflict-policy (getf adjustment :conflict-policy)
                       :reason (getf adjustment :reason)))))
      (t
       (%coordination-invalid
        (format nil "Unhandled dynamic adjustment action ~S." action))))))

(defmethod plan-coordination ((strategy <dynamic-coordination-strategy>) task context)
  (let ((assignments (%coordination-build-assignments
                      strategy task context :phase :execute
                      :assignment-prefix "dynamic")))
    (%coordination-plan strategy :dynamic assignments
                        :extra (list :audit nil
                                     :dynamic-agents
                                     (mapcar (lambda (member) (getf member :agent-id))
                                             (%coordination-member-list context))))))

(defmethod dispatch-coordination ((strategy <dynamic-coordination-strategy>) plan context)
  (let* ((planner (or (getf context :dynamic-planner)
                      (getf context :adjust-plan)))
         (results '())
         (audit '())
         (remaining (copy-list (getf plan :assignments)))
         (waiting-for-approval nil))
    (setf plan (%coordination-set-plan-key plan :dynamic-agents
                                           (copy-list (getf plan :dynamic-agents))))
    (loop while (and remaining (not waiting-for-approval))
          do (let* ((assignment (pop remaining))
                    (result (%coordination-run-assignment
                             assignment context (reverse results))))
               (setf results (append results (list result)))
               (when planner
                 (let* ((state (list :plan plan
                                     :results results
                                     :remaining remaining
                                     :audit audit))
                        (adjustments
                          (%coordination-normalize-adjustments
                           (funcall planner state context))))
                   (dolist (adjustment adjustments)
                     (multiple-value-bind (updated-plan updated-remaining entry)
                         (%coordination-apply-adjustment
                          adjustment plan context remaining)
                       (setf plan updated-plan
                             remaining updated-remaining
                             audit (append audit (list entry)))
                       (when (and (eq (getf entry :action) :request-human-approval)
                                  (not (eq (getf entry :status) :approved)))
                         (setf waiting-for-approval t))))))))
    (let ((final
            (%coordination-set-plan-key
             (%coordination-plan-with-results
              plan results :skipped
              (mapcar (lambda (assignment) (getf assignment :assignment-id))
                      remaining))
             :audit audit)))
      (if waiting-for-approval
          (%coordination-set-plan-key final :status :waiting-approval)
          final))))

;;; High-level strategy execution

(defun run-coordination-strategy (strategy task &optional context)
  "Run all phases of STRATEGY for TASK and return a deterministic result plist."
  (check-type strategy <coordination-strategy>)
  (let* ((initial-context (initialize-coordination strategy context))
         (plan (plan-coordination strategy task initial-context))
         (dispatched (dispatch-coordination strategy plan initial-context))
         (results (collect-coordination-results strategy dispatched initial-context))
         (aggregation-context
           (%coordination-context-put
            (%coordination-context-put initial-context
                                       :coordination-plan dispatched)
            :coordination-results results))
         (aggregated
           (aggregate-coordination-results strategy results aggregation-context))
         (finalized (finalize-coordination strategy aggregation-context)))
    (list :strategy strategy
          :name (coordination-strategy-name strategy)
          :kind (coordination-strategy-kind strategy)
          :plan dispatched
          :results results
          :aggregated aggregated
          :finalized finalized
          :status (if (eq (getf dispatched :status) :waiting-approval)
                      :waiting-approval
                      (if (typep aggregated '<agent-result>)
                          (agent-result-status aggregated)
                          :failed)))))