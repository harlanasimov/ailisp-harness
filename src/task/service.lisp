(in-package #:ailh-task)

(defparameter +task-service-contract-version+ "1.0"
  "Contract version for the :TASK-SERVICE domain service.")

(defclass task-service ()
  ((store :initarg :store :initform nil :reader task-service-store)
   (event-kernel :initarg :event-kernel :initform nil
                 :reader %task-service-event-kernel)
   (event-sink :initarg :event-sink :initform nil
               :reader %task-service-event-sink)
   (lock :initform (make-lock :name "task-service")
         :reader %task-service-lock)
   (id-counter :initform 0 :accessor %task-service-id-counter))
  (:documentation "RFC-0010 Task domain service over a replaceable TASK-STORE."))

(defun make-task-service (&key store event-kernel event-sink)
  "Create a TASK-SERVICE over STORE (in-memory when omitted)."
  (let ((store (or store (make-memory-task-store))))
    (unless (typep store 'task-store)
      (error 'invalid-task
             :reason (format nil "Task service requires a TASK-STORE, got ~S."
                             store)))
    (make-instance 'task-service
                   :store store
                   :event-kernel event-kernel
                   :event-sink event-sink)))

(defun task-service-report (service)
  "Return a safe diagnostic plist describing SERVICE."
  (check-type service task-service)
  (let ((tasks (task-store-list (task-service-store service))))
    (list :service-id :task-service
          :store-type (type-of (task-service-store service))
          :task-count (length tasks)
          :state-counts
          (loop for state in +task-states+
                for count = (count state tasks :key #'task-state)
                when (plusp count)
                  collect (cons state count)))))

(defun %auth-context-plist (context)
  (cond
    ((null context) nil)
    ((%plist-p context) context)
    ((typep context 'context)
     (let ((metadata (handler-case (context-metadata context)
                       (error () nil))))
       (if (%plist-p metadata) metadata nil)))
    (t nil)))

(defun %auth-principal (auth)
  (or (getf auth :principal) (getf auth :actor) (getf auth :agent-id)))

(defun %auth-principal-id (principal)
  (cond
    ((null principal) nil)
    ((stringp principal) principal)
    ((symbolp principal) (symbol-name principal))
    ((and (fboundp 'princ-to-string) principal) (princ-to-string principal))
    (t nil)))

(defun %coerce-auth-decision-allowed (value)
  (cond
    ((null value) nil)
    ((eq value t) t)
    ((eq value :allow) t)
    ((eq value :allowed) t)
    ((and (consp value) (%plist-p value))
     (let ((decision (getf value :decision))
           (allowed (getf value :allowed))
           (allowed-p (getf value :allowed-p)))
       (cond
         ((member decision '(:deny :denied :require-approval :rejected)
                  :test #'eq)
          nil)
         ((member decision '(:allow :allowed :allow-with-constraints)
                  :test #'eq)
          t)
         ((or (eq allowed t) (eq allowed-p t)) t)
         ((or (eq allowed :false) (eq allowed nil)) nil)
         (t t))))
    (t t)))

(defun %evaluate-security-manager-policy (auth action task-id)
  (let* ((manager (getf auth :security-manager))
         (principal (getf auth :principal))
         (principal-symbol (and (null principal)
                                (find-symbol "MAKE-SECURITY-PRINCIPAL" "AILH-SECURITY")))
         (request-symbol (find-symbol "MAKE-SECURITY-REQUEST" "AILH-SECURITY"))
         (evaluate-symbol (find-symbol "EVALUATE-POLICY" "AILH-SECURITY"))
         (denied-symbol (find-symbol "POLICY-DECISION-DENIED-P" "AILH-SECURITY"))
         (allowed-symbol (find-symbol "POLICY-DECISION-ALLOWED-P" "AILH-SECURITY")))
    (when (and manager request-symbol evaluate-symbol
               (fboundp request-symbol) (fboundp evaluate-symbol))
      (handler-case
          (let* ((principal-object
                   (cond
                     ((and (symbolp principal) principal) principal)
                     ((and principal-symbol (fboundp principal-symbol)
                           (stringp principal))
                      (funcall principal-symbol :id principal :kind :user))
                     (t nil)))
                 (request
                   (funcall request-symbol
                            :principal principal-object
                            :action (or action :task-access)
                            :resource (list :task-id task-id)
                            :context auth))
                 (decision (funcall evaluate-symbol manager request)))
            (cond
              ((and denied-symbol (fboundp denied-symbol)
                    (funcall denied-symbol decision))
               (list :allowed-p nil :reason "Security policy denied task operation."))
              ((and allowed-symbol (fboundp allowed-symbol)
                    (not (funcall allowed-symbol decision)))
               (list :allowed-p nil :reason "Security policy did not allow task operation."))
              (t (list :allowed-p t :reason "Security policy allowed task operation."))))
        (error (condition)
          (list :allowed-p nil
                :reason (format nil "Security policy evaluation failed: ~A" condition)))))))

(defun %authorize-task (service task-id action context &key task)
  (declare (ignore service))
  (let* ((auth (%auth-context-plist context))
         (principal (%auth-principal auth))
         (owner (and task (task-owner task)))
         (tenant-id (and task (getf (task-metadata task) :tenant-id)))
         (request-tenant (getf auth :tenant-id)))
    (when (and (or (eq (getf auth :denied) t) (getf auth :deny))
               (not (getf auth :override)))
      (error 'task-access-denied
             :task-id task-id :action action
             :reason (or (getf auth :deny-reason)
                         "Operation explicitly denied by context policy.")))
    (let ((denied-actions (getf auth :denied-actions)))
      (when (and denied-actions (member action denied-actions :test #'eq))
        (error 'task-access-denied
               :task-id task-id :action action
               :reason (format nil "Action ~S is denied by context policy." action))))
    (let ((allowed-actions (getf auth :allowed-actions)))
      (when (and allowed-actions (not (member action allowed-actions :test #'eq)))
        (error 'task-access-denied
               :task-id task-id :action action
               :reason (format nil "Action ~S is not in the allowed actions." action))))
    (when (and owner principal
               (not (eq (getf auth :admin) t))
               (not (eq (getf auth :override) t))
               (not (eq (getf auth :owner-override) t)))
      (let ((principal-string (%auth-principal-id principal)))
        (unless (and principal-string (string= principal-string owner))
          (error 'task-access-denied
                 :task-id task-id :action action
                 :reason (format nil "Principal ~S is not owner ~S." principal owner)))))
    (when (and tenant-id request-tenant
               (not (string= (princ-to-string tenant-id)
                             (princ-to-string request-tenant)))
               (not (eq (getf auth :admin) t)))
      (error 'task-access-denied
             :task-id task-id :action action
             :reason "Principal tenant does not own this Task."))
    (let ((authorizer (getf auth :authorizer)))
      (when authorizer
        (let ((decision (handler-case
                            (funcall authorizer action
                                     (or task task-id) context)
                          (error (condition)
                            (error 'task-access-denied
                                   :task-id task-id :action action
                                   :reason (format nil "Authorizer failed: ~A" condition))))))
          (unless (%coerce-auth-decision-allowed decision)
            (error 'task-access-denied
                   :task-id task-id :action action
                   :reason "Authorizer denied task operation.")))))
    (let ((governance (getf auth :governance-hook)))
      (when governance
        (let ((decision (handler-case
                            (funcall governance action
                                     (or task task-id) context)
                          (error (condition)
                            (error 'task-access-denied
                                   :task-id task-id :action action
                                   :reason (format nil "Governance hook failed: ~A" condition))))))
          (unless (%coerce-auth-decision-allowed decision)
            (error 'task-access-denied
                   :task-id task-id :action action
                   :reason "Governance hook denied task operation.")))))
    (when (getf auth :security-manager)
      (let ((decision (%evaluate-security-manager-policy auth action task-id)))
        (unless (getf decision :allowed-p)
          (error 'task-access-denied
                 :task-id task-id :action action
                 :reason (getf decision :reason)))))
    t))

(defun %emit-task-event (service event-type payload context)
  (let* ((kernel (or (and (typep context 'context) (context-kernel context))
                     (%task-service-event-kernel service)
                     (current-kernel))))
    (let ((sink (%task-service-event-sink service)))
      (when sink
        (funcall sink event-type payload)))
    (when kernel
      (handler-case
          (kernel-emit-event kernel event-type
                             :data payload
                             :source :task-service
                             :correlation-id (or (getf payload :task-id)
                                                 (getf payload :run-id)))
        (error () nil))))
  payload)

(defun %generate-task-id (service)
  (with-lock ((%task-service-lock service))
    (incf (%task-service-id-counter service))
    (format nil "task-~D-~D" (platform-universal-time)
            (%task-service-id-counter service))))

(defun %task-service-for-dispatch (service)
  (if (typep service 'task-service)
      service
      (make-task-service :store service)))

(defun %find-task-or-nil (service task-id)
  (task-store-get (task-service-store (if (typep service 'task-service)
                                          service
                                          (%task-service-for-dispatch service)))
                  task-id))

(defun %require-task (service task-id)
  (or (%find-task-or-nil service task-id)
      (error 'unknown-task :task-id task-id)))

(defun %store-task (service task)
  (task-store-put (task-service-store service) task))

(defun %validate-task-id-for-store (service dependency-id)
  (unless (%find-task-or-nil service dependency-id)
    (error 'unknown-task :task-id dependency-id)))

(defun %validate-dependency-set (service task-id dependencies)
  (let ((all-tasks (task-store-list (task-service-store service))))
    (dolist (dependency dependencies)
      (%validate-task-id-for-store service dependency))
    (when (task-dependency-cycle-p task-id dependencies all-tasks)
      (error 'task-dependency-cycle
             :task-id task-id
             :task-ids (append (list task-id)
                               (remove task-id dependencies :test #'string=)
                               (list task-id))))))

(defun %retry-allowed-p (task)
  (let ((policy (task-retry-policy task)))
    (cond
      ((null policy) nil)
      ((eq policy t) t)
      ((%plist-p policy)
       (let ((enabled (getf policy :enabled-p t))
             (max-retries (getf policy :max-retries)))
         (and enabled
              (or (null max-retries)
                  (< (or (getf (task-metadata task) :retry-count) 0)
                     max-retries)))))
      (t t))))

(defun %dependencies-completed-p (service task)
  (every (lambda (dependency-id)
           (let ((dependency (%find-task-or-nil service dependency-id)))
             (and dependency
                  (eq (task-state dependency) :completed))))
         (task-depends-on task)))

(defun %transition-task (service task-id new-state
                         &key expected-version reason context
                              result-ref failure-reason run-ids
                              event-type extra-payload allow-retry)
  (let* ((service (%task-service-for-dispatch service))
         (current (%require-task service task-id)))
    (%authorize-task service task-id :transition context :task current)
    (when (and expected-version
               (not (= expected-version (task-version current))))
      (error 'task-version-conflict
             :task-id task-id
             :expected-version expected-version
             :actual-version (task-version current)))
    (unless (valid-task-transition-p (task-state current) new-state)
      (error 'invalid-task-transition
             :task-id task-id
             :from (task-state current)
             :to new-state
             :reason reason))
    (when (and (member new-state '(:ready) :test #'eq)
               (task-retryable-state-p (task-state current))
               (not allow-retry)
               (not (%retry-allowed-p current)))
      (error 'task-retry-not-allowed
             :task-id task-id
             :reason (or reason "Task has no explicit retry policy.")))
    (let* ((updated (%copy-task current
                                :state new-state
                                :version (1+ (task-version current))
                                :run-ids (or run-ids (task-run-ids current))
                                :result-ref (or result-ref (task-result-ref current))
                                :failure-reason (or failure-reason
                                                    (task-failure-reason current))))
           (stored (%store-task service updated)))
      (when event-type
        (%emit-task-event
         service event-type
         (append (list :task-id task-id
                       :state new-state
                       :version (task-version stored)
                       :workspace-id (task-workspace-id stored)
                       :session-id (task-session-id stored)
                       :depends-on (task-depends-on stored))
                 extra-payload)
         context))
      stored)))

(defun %normalize-result-ref (result)
  (cond
    ((and (%plist-p result) (getf result :result-ref))
     (%require-safe-data (getf result :result-ref) "Task result reference"))
    ((%safe-data-p result) (%copy-data result))
    (t (error 'invalid-task
              :reason (format nil "Task result must be safe data, got ~S."
                              result)))))

(defun %promote-ready-dependents (service context)
  (let ((tasks (task-store-list (task-service-store service))))
    (dolist (task tasks)
      (when (and (member (task-state task) '(:pending :created :blocked) :test #'eq)
                 (task-depends-on task)
                 (%dependencies-completed-p service task))
        (handler-case
            (%transition-task service (task-id task) :ready
                              :reason "All dependencies completed."
                              :context context
                              :event-type :task/ready)
          (error () nil))))))

(defgeneric create-task (service spec &optional context)
  (:documentation "Create a Task from SPEC under CONTEXT authorization."))
(defgeneric get-task (service task-id &optional context)
  (:documentation "Return the Task entity TASK-ID."))
(defgeneric update-task (service task-id patch &optional context)
  (:documentation "Update mutable Task fields from PATCH."))
(defgeneric add-task-dependency (service task-id depends-on &optional context)
  (:documentation "Add a dependency edge TASK-ID -> DEPENDS-ON."))
(defgeneric remove-task-dependency (service task-id depends-on &optional context)
  (:documentation "Remove a dependency edge TASK-ID -> DEPENDS-ON."))
(defgeneric task-ready (service task-id &optional context)
  (:documentation "Mark a Task ready for execution."))
(defgeneric task-start (service task-id run-id &optional context)
  (:documentation "Start a Task for RUN-ID and associate the Run reference."))
(defgeneric task-attach-run (service task-id run-id &optional context)
  (:documentation "Associate an additional Run id with a Task."))
(defgeneric task-attach-artifact (service task-id artifact-id &optional context)
  (:documentation "Associate an Artifact id with a Task."))
(defgeneric task-complete (service task-id result &optional context)
  (:documentation "Complete a Task after evaluating its completion criteria."))
(defgeneric task-fail (service task-id reason &optional context)
  (:documentation "Explicitly fail a running Task."))
(defgeneric task-cancel (service task-id reason &optional context)
  (:documentation "Cancel a non-completed Task."))
(defgeneric task-block (service task-id reason &optional context)
  (:documentation "Block a Task."))
(defgeneric task-reopen (service task-id reason &optional context)
  (:documentation "Reopen a failed or cancelled Task under its retry policy."))
(defgeneric list-ready-tasks (service &key workspace-id limit context)
  (:documentation "List ready Tasks, optionally filtered by WORKSPACE-ID and LIMIT."))
(defgeneric delete-task (service task-id &optional context)
  (:documentation "Delete a Task record when ownership/retention policy allows."))

(defmethod create-task ((service task-service) spec &optional context)
  (when (typep spec 'task)
    (let ((copy (%copy-task spec)))
      (%authorize-task service (task-id copy) :create context)
      (when (task-store-exists-p (task-service-store service) (task-id copy))
        (error 'duplicate-task :task-id (task-id copy)))
      (%validate-dependency-set service (task-id copy) (task-depends-on copy))
      (let ((stored (%store-task service copy)))
        (%emit-task-event service :task/created
                          (list :task-id (task-id stored)
                                :state (task-state stored)
                                :workspace-id (task-workspace-id stored)
                                :session-id (task-session-id stored))
                          context)
        stored)))
  (unless (%plist-p spec)
    (error 'invalid-task
           :reason (format nil "Task specification must be a plist, got ~S." spec)))
  (let* ((task-id (or (getf spec :task-id) (getf spec :id)
                      (%generate-task-id service)))
         (objective (or (getf spec :objective) (getf spec :title)))
         (state (or (getf spec :state) :created))
         (owner (or (getf spec :owner)
                    (%auth-principal-id (%auth-principal (%auth-context-plist context)))))
         (candidate (make-task
                     :task-id task-id
                     :state state
                     :objective objective
                     :description (getf spec :description nil)
                     :owner owner
                     :assignee (getf spec :assignee nil)
                     :requirements (getf spec :requirements nil)
                     :depends-on (getf spec :depends-on nil)
                     :completion-criteria (getf spec :completion-criteria nil)
                     :run-ids (getf spec :run-ids nil)
                     :result-ref (getf spec :result-ref nil)
                     :artifact-refs (getf spec :artifact-refs nil)
                     :retry-policy (getf spec :retry-policy nil)
                     :workspace-id (getf spec :workspace-id nil)
                     :session-id (getf spec :session-id nil)
                     :metadata (getf spec :metadata nil))))
    (%authorize-task service task-id :create context)
    (when (task-store-exists-p (task-service-store service) (task-id candidate))
      (error 'duplicate-task :task-id (task-id candidate)))
    (%validate-dependency-set service (task-id candidate)
                              (task-depends-on candidate))
    (let ((stored (%store-task service candidate)))
      (%emit-task-event service :task/created
                        (list :task-id (task-id stored)
                              :state (task-state stored)
                              :workspace-id (task-workspace-id stored)
                              :session-id (task-session-id stored))
                        context)
      stored)))

(defmethod create-task ((store task-store) spec &optional context)
  (create-task (make-task-service :store store) spec context))

(defmethod get-task ((service task-service) task-id &optional context)
  (let ((task (%require-task service task-id)))
    (%authorize-task service task-id :read context :task task)
    task))

(defmethod get-task ((store task-store) task-id &optional context)
  (get-task (make-task-service :store store) task-id context))

(defun find-task (service task-id &optional context)
  "Return TASK-ID or NIL; applies read authorization when the task exists."
  (let* ((service (%task-service-for-dispatch service))
         (task (%find-task-or-nil service task-id)))
    (when task
      (%authorize-task service task-id :read context :task task))
    task))

(defun list-tasks (service &key state owner workspace-id session-id limit context)
  "List Tasks with optional filters."
  (let* ((service (%task-service-for-dispatch service))
         (tasks (task-store-list (task-service-store service)))
         (filtered
           (remove-if-not
            (lambda (task)
              (and (or (null state) (eq state (task-state task)))
                   (or (null owner) (equal owner (task-owner task)))
                   (or (null workspace-id)
                       (equal workspace-id (task-workspace-id task)))
                   (or (null session-id)
                       (equal session-id (task-session-id task)))))
            tasks)))
    (when limit
      (unless (and (integerp limit) (>= limit 0))
        (error 'invalid-task
               :reason (format nil "Task list limit must be a non-negative integer, got ~S."
                               limit))))
    (let ((limited (if limit (subseq filtered 0 (min limit (length filtered)))
                       filtered)))
      (dolist (task limited)
        (%authorize-task service (task-id task) :read context :task task))
      limited)))

(defmethod update-task ((service task-service) task-id patch &optional context)
  (unless (%plist-p patch)
    (error 'invalid-task
           :reason (format nil "Task update patch must be a plist, got ~S." patch)))
  (let* ((current (%require-task service task-id))
         (expected-version (getf patch :expected-version))
         (new-depends-on (if (member :depends-on patch)
                             (getf patch :depends-on)
                             (task-depends-on current))))
    (%authorize-task service task-id :update context :task current)
    (when (eq (task-state current) :completed)
      (error 'invalid-task-transition
             :task-id task-id :from :completed :to :completed
             :reason "Completed Tasks are terminal and cannot be updated."))
    (when (and expected-version
               (not (= expected-version (task-version current))))
      (error 'task-version-conflict
             :task-id task-id
             :expected-version expected-version
             :actual-version (task-version current)))
    (when (not (equal new-depends-on (task-depends-on current)))
      (%validate-dependency-set service task-id new-depends-on))
    (let* ((metadata (if (member :metadata patch)
                         (getf patch :metadata)
                         (task-metadata current)))
           (updated
             (%copy-task
              current
              :objective (if (member :objective patch)
                             (getf patch :objective)
                             (task-objective current))
              :description (if (member :description patch)
                               (getf patch :description)
                               (task-description current))
              :owner (if (member :owner patch)
                         (getf patch :owner)
                         (task-owner current))
              :assignee (if (member :assignee patch)
                            (getf patch :assignee)
                            (task-assignee current))
              :requirements (if (member :requirements patch)
                                (getf patch :requirements)
                                (task-requirements current))
              :depends-on new-depends-on
              :completion-criteria (if (member :completion-criteria patch)
                                       (getf patch :completion-criteria)
                                       (task-completion-criteria current))
              :run-ids (if (member :run-ids patch)
                           (getf patch :run-ids)
                           (task-run-ids current))
              :result-ref (if (member :result-ref patch)
                              (getf patch :result-ref)
                              (task-result-ref current))
              :artifact-refs (if (member :artifact-refs patch)
                                 (getf patch :artifact-refs)
                                 (task-artifact-refs current))
              :retry-policy (if (member :retry-policy patch)
                                (getf patch :retry-policy)
                                (task-retry-policy current))
              :workspace-id (if (member :workspace-id patch)
                                (getf patch :workspace-id)
                                (task-workspace-id current))
              :session-id (if (member :session-id patch)
                              (getf patch :session-id)
                              (task-session-id current))
              :metadata metadata
              :version (1+ (task-version current)))))
      (%store-task service updated))))

(defmethod update-task ((store task-store) task-id patch &optional context)
  (update-task (make-task-service :store store) task-id patch context))

(defmethod add-task-dependency ((service task-service) task-id depends-on
                                &optional context)
  (let* ((current (%require-task service task-id)))
    (%authorize-task service task-id :update context :task current)
    (unless (%valid-task-id-p depends-on)
      (error 'task-dependency-error
             :task-id task-id :dependency-id depends-on
             :reason "Dependency id must be a non-empty safe string."))
    (unless (string= task-id depends-on)
      (%validate-task-id-for-store service depends-on))
    (when (member depends-on (task-depends-on current) :test #'string=)
      (return-from add-task-dependency current))
    (let ((dependencies (append (task-depends-on current) (list depends-on))))
      (%validate-dependency-set service task-id dependencies)
      (%store-task service
                   (%copy-task current
                               :depends-on dependencies
                               :version (1+ (task-version current)))))))

(defmethod add-task-dependency ((store task-store) task-id depends-on &optional context)
  (add-task-dependency (make-task-service :store store) task-id depends-on context))

(defmethod remove-task-dependency ((service task-service) task-id depends-on
                                   &optional context)
  (let ((current (%require-task service task-id)))
    (%authorize-task service task-id :update context :task current)
    (%store-task service
                 (%copy-task current
                             :depends-on (remove depends-on (task-depends-on current)
                                                 :test #'string=)
                             :version (1+ (task-version current))))))

(defmethod remove-task-dependency ((store task-store) task-id depends-on &optional context)
  (remove-task-dependency (make-task-service :store store)
                          task-id depends-on context))

(defmethod task-ready ((service task-service) task-id &optional context)
  (let ((current (%require-task service task-id)))
    (%authorize-task service task-id :transition context :task current)
    (unless (%dependencies-completed-p service current)
      (error 'invalid-task-transition
             :task-id task-id
             :from (task-state current)
             :to :ready
             :reason "Task dependencies are not all completed."))
    (when (task-terminal-state-p (task-state current))
      (error 'invalid-task-transition
             :task-id task-id
             :from (task-state current)
             :to :ready
             :reason "Completed Tasks are terminal."))
    (when (and (task-retryable-state-p (task-state current))
               (not (%retry-allowed-p current)))
      (error 'task-retry-not-allowed
             :task-id task-id
             :reason "Task has no explicit retry policy."))
    (%transition-task service task-id :ready
                      :reason "Task ready for execution."
                      :context context
                      :event-type :task/ready)))

(defmethod task-ready ((store task-store) task-id &optional context)
  (task-ready (make-task-service :store store) task-id context))

(defmethod task-start ((service task-service) task-id run-id &optional context)
  (let* ((current (%require-task service task-id))
         (run-id (if (stringp run-id) (copy-seq run-id) run-id)))
    (%authorize-task service task-id :transition context :task current)
    (unless (or (null run-id)
                (%valid-task-id-p run-id)
                (and (symbolp run-id) run-id (not (eq run-id t))))
      (error 'invalid-task
             :reason (format nil "Task run id must be a safe string or symbol, got ~S."
                             run-id)))
    (let ((runs (if (and run-id (not (member run-id (task-run-ids current)
                                           :test #'equal)))
                    (append (task-run-ids current) (list run-id))
                    (task-run-ids current))))
      (cond
        ((eq (task-state current) :ready)
         (%transition-task service task-id :running
                           :context context
                           :run-ids runs
                           :event-type :task/started
                           :extra-payload (list :run-id run-id)))
        ((eq (task-state current) :running)
         (let ((updated (%store-task service
                                     (%copy-task current
                                                 :run-ids runs
                                                 :version (1+ (task-version current))))))
           (%emit-task-event service :task/started
                             (list :task-id task-id :run-id run-id
                                   :state :running :version (task-version updated))
                             context)
           updated))
        (t
         (error 'invalid-task-transition
                :task-id task-id
                :from (task-state current)
                :to :running
                :reason "Task must be ready before starting."))))))

(defmethod task-start ((store task-store) task-id run-id &optional context)
  (task-start (make-task-service :store store) task-id run-id context))

(defmethod task-attach-run ((service task-service) task-id run-id &optional context)
  (let ((current (%require-task service task-id)))
    (%authorize-task service task-id :update context :task current)
    (unless (or (null run-id)
                (%valid-task-id-p run-id)
                (and (symbolp run-id) run-id (not (eq run-id t))))
      (error 'invalid-task
             :reason (format nil "Task run id must be a safe string or symbol, got ~S."
                             run-id)))
    (if (or (null run-id) (member run-id (task-run-ids current) :test #'equal))
        current
        (%store-task service
                     (%copy-task current
                                 :run-ids (append (task-run-ids current) (list run-id))
                                 :version (1+ (task-version current)))))))

(defmethod task-attach-run ((store task-store) task-id run-id &optional context)
  (task-attach-run (make-task-service :store store) task-id run-id context))

(defmethod task-attach-artifact ((service task-service) task-id artifact-id
                                 &optional context)
  (let ((current (%require-task service task-id)))
    (%authorize-task service task-id :update context :task current)
    (unless (%valid-task-id-p artifact-id)
      (error 'invalid-task
             :reason (format nil "Task artifact id must be a safe string, got ~S."
                             artifact-id)))
    (if (member artifact-id (task-artifact-refs current) :test #'string=)
        current
        (%store-task service
                     (%copy-task current
                                 :artifact-refs
                                 (append (task-artifact-refs current)
                                         (list artifact-id))
                                 :version (1+ (task-version current)))))))

(defmethod task-attach-artifact ((store task-store) task-id artifact-id &optional context)
  (task-attach-artifact (make-task-service :store store) task-id artifact-id context))

(defmethod task-complete ((service task-service) task-id result &optional context)
  (let ((current (%require-task service task-id)))
    (%authorize-task service task-id :complete context :task current)
    (unless (eq (task-state current) :running)
      (error 'invalid-task-transition
             :task-id task-id
             :from (task-state current)
             :to :completed
             :reason "Task must be running before completion."))
    (let ((criteria (task-completion-criteria current)))
      (unless (task-completion-criteria-satisfied-p criteria result)
        (error 'task-completion-criteria-failed
               :task-id task-id
               :criteria criteria)))
    (let ((result-ref (%normalize-result-ref result)))
      (let ((completed
              (%transition-task service task-id :completed
                                :context context
                                :result-ref result-ref
                                :reason "Task completed."
                                :event-type :task/completed
                                :extra-payload (list :result-ref result-ref))))
        (%promote-ready-dependents service context)
        completed))))

(defmethod task-complete ((store task-store) task-id result &optional context)
  (task-complete (make-task-service :store store) task-id result context))

(defun complete-task (service task-id result &optional context)
  "Conceptual RFC-0010 alias for TASK-COMPLETE."
  (task-complete service task-id result context))

(defmethod task-fail ((service task-service) task-id reason &optional context)
  (let* ((current (%require-task service task-id))
         (reason-string (if (stringp reason) (copy-seq reason)
                            (princ-to-string reason))))
    (%authorize-task service task-id :fail context :task current)
    (unless (member (task-state current) '(:running :blocked) :test #'eq)
      (error 'invalid-task-transition
             :task-id task-id
             :from (task-state current)
             :to :failed
             :reason "Only a running or blocked Task may fail explicitly."))
    (%transition-task service task-id :failed
                      :context context
                      :reason reason-string
                      :failure-reason reason-string
                      :event-type :task/failed
                      :extra-payload (list :reason reason-string))))

(defmethod task-fail ((store task-store) task-id reason &optional context)
  (task-fail (make-task-service :store store) task-id reason context))

(defmethod task-cancel ((service task-service) task-id reason &optional context)
  (let* ((current (%require-task service task-id))
         (reason-string (if (null reason) nil
                            (if (stringp reason) (copy-seq reason)
                                (princ-to-string reason)))))
    (%authorize-task service task-id :cancel context :task current)
    (when (task-terminal-state-p (task-state current))
      (error 'invalid-task-transition
             :task-id task-id
             :from (task-state current)
             :to :cancelled
             :reason "Completed Tasks cannot be cancelled."))
    (%transition-task service task-id :cancelled
                      :context context
                      :reason reason-string
                      :event-type :task/cancelled
                      :extra-payload (list :reason reason-string))))

(defmethod task-cancel ((store task-store) task-id reason &optional context)
  (task-cancel (make-task-service :store store) task-id reason context))

(defun cancel-task (service task-id reason &optional context)
  "Conceptual RFC-0010 alias for TASK-CANCEL."
  (task-cancel service task-id reason context))

(defmethod task-block ((service task-service) task-id reason &optional context)
  (let* ((current (%require-task service task-id))
         (reason-string (if (stringp reason) (copy-seq reason)
                            (princ-to-string reason))))
    (%authorize-task service task-id :block context :task current)
    (when (task-terminal-state-p (task-state current))
      (error 'invalid-task-transition
             :task-id task-id
             :from (task-state current)
             :to :blocked
             :reason "Completed Tasks cannot be blocked."))
    (%transition-task service task-id :blocked
                      :context context
                      :reason reason-string
                      :event-type :task/blocked
                      :extra-payload (list :reason reason-string))))

(defmethod task-block ((store task-store) task-id reason &optional context)
  (task-block (make-task-service :store store) task-id reason context))

(defmethod task-reopen ((service task-service) task-id reason &optional context)
  (let ((current (%require-task service task-id)))
    (%authorize-task service task-id :reopen context :task current)
    (unless (task-retryable-state-p (task-state current))
      (error 'invalid-task-transition
             :task-id task-id
             :from (task-state current)
             :to :ready
             :reason "Only failed or cancelled Tasks may be reopened."))
    (unless (%retry-allowed-p current)
      (error 'task-retry-not-allowed
             :task-id task-id
             :reason (or reason "Task has no explicit retry policy.")))
    (unless (%dependencies-completed-p service current)
      (error 'invalid-task-transition
             :task-id task-id
             :from (task-state current)
             :to :ready
             :reason "Task dependencies are not all completed."))
    (let ((updated
            (%transition-task
             service task-id :ready
             :context context
             :reason reason
             :event-type :task/ready
             :allow-retry t)))
      (let ((metadata (task-metadata updated)))
        (%store-task
         service
         (%copy-task updated
                     :metadata (append (list :retry-count
                                             (1+ (or (getf metadata :retry-count) 0))
                                             :last-reopen-reason reason)
                                       metadata)))))))

(defmethod task-reopen ((store task-store) task-id reason &optional context)
  (task-reopen (make-task-service :store store) task-id reason context))

(defmethod list-ready-tasks ((service task-service)
                             &key workspace-id limit context)
  (list-tasks service :state :ready :workspace-id workspace-id
              :limit limit :context context))

(defmethod list-ready-tasks ((store task-store)
                             &key workspace-id limit context)
  (list-ready-tasks (make-task-service :store store)
                    :workspace-id workspace-id :limit limit :context context))

(defmethod delete-task ((service task-service) task-id &optional context)
  (let ((current (%require-task service task-id)))
    (%authorize-task service task-id :delete context :task current)
    (when (eq (task-state current) :running)
      (error 'invalid-task-transition
             :task-id task-id
             :from :running
             :to :deleted
             :reason "Running Tasks must be cancelled before deletion."))
    (task-store-delete (task-service-store service) task-id)))

(defmethod delete-task ((store task-store) task-id &optional context)
  (delete-task (make-task-service :store store) task-id context))
