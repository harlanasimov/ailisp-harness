(in-package #:ailh-orchestration)

;;; Durable supervisor with delegation depth and cancellation propagation

(defclass supervisor-child ()
  ((id :initarg :id :reader supervisor-child-id)
   (parent-id :initarg :parent-id :initform nil :reader supervisor-child-parent-id)
   (agent-id :initarg :agent-id :initform nil :reader supervisor-child-agent-id)
   (task :initarg :task :initform "" :reader supervisor-child-task)
   (depth :initarg :depth :initform 0 :reader supervisor-child-depth)
   (status :initarg :status :initform :pending :accessor supervisor-child-status)
   (budget :initarg :budget :initform nil :reader supervisor-child-budget)
   (cancellation-token :initarg :cancellation-token
                       :reader supervisor-child-cancellation-token)
   (result :initarg :result :initform nil :accessor supervisor-child-result)
   (condition-text :initarg :condition-text :initform nil
                   :accessor supervisor-child-condition-text)
   (restart-count :initarg :restart-count :initform 0
                  :accessor supervisor-child-restart-count)
   (started-at :initarg :started-at :initform nil :accessor supervisor-child-started-at)
   (settled-at :initarg :settled-at :initform nil :accessor supervisor-child-settled-at)
   (metadata :initarg :metadata :initform nil :reader %supervisor-child-metadata)
   (created-at :initarg :created-at :initform nil :reader supervisor-child-created-at))
  (:documentation "One delegated child tracked by a supervisor."))

(defclass supervisor ()
  ((id :initarg :id :reader supervisor-id)
   (target :initarg :target :initform nil :reader supervisor-target)
   (registry :initarg :registry :initform nil :reader supervisor-registry)
   (budget :initarg :budget :initform nil :reader supervisor-budget)
   (cancellation-token :initarg :cancellation-token
                       :reader supervisor-cancellation-token)
   (max-depth :initarg :max-depth :initform 2 :reader supervisor-max-depth)
   (supervision-policy :initarg :supervision-policy :initform :never-restart
                       :reader supervisor-policy)
   (max-restarts :initarg :max-restarts :initform 0
                 :reader supervisor-max-restarts)
   (restart-backoff :initarg :restart-backoff :initform 0
                    :reader supervisor-restart-backoff)
   (message-router :initarg :message-router :initform nil
                   :reader supervisor-message-router)
   (children :initform (make-hash-table :test #'equal))
   (order :initform '())
   (lock :initform (make-lock :name "supervisor") :reader %supervisor-lock))
  (:documentation "Durable supervisor for delegated children, budgets, depth, and cancellation."))

(defun %supervisor-invalid (reason)
  (error 'invalid-supervisor :reason reason))

(defun %supervisor-id-valid-p (value)
  (or (and value (symbolp value))
      (%orchestration-non-empty-string-p value)))

(defparameter +supervision-policies+ '(:never-restart :on-failure :limited-retry
                                 :restart-with-backoff :manual-recovery)
  "Recognized RFC-0011 supervision policies.")

(defun %supervisor-normalize-policy (policy)
  (case policy
    (:never-restart :never-restart)
    (:on-failure :on-failure)
    (:limited-retry :limited-retry)
    (:restart-with-backoff :restart-with-backoff)
    (:manual-recovery :manual-recovery)
    (otherwise nil)))

(defun %supervisor-default-max-restarts (policy supplied-p value)
  (cond
    (supplied-p value)
    ((member policy '(:on-failure :limited-retry :restart-with-backoff) :test #'eq) 1)
    (t 0)))

(defun make-supervisor (&key id target log handle registry budget
                             (max-depth 2) cancellation-token message-router
                             (policy :never-restart)
                             (max-restarts nil max-restarts-supplied-p)
                             (restart-backoff 0))
  "Create a supervisor with optional durable LOG/HANDLE target."
  (when (and target (or log handle))
    (%supervisor-invalid "Specify at most one of :TARGET, :LOG, or :HANDLE."))
  (let ((effective-target (or target log handle)))
    (when (and effective-target
               (not (or (typep effective-target 'session-log)
                        (typep effective-target 'session-handle))))
      (%supervisor-invalid
       (format nil "Supervisor target must be NIL, SESSION-LOG, or SESSION-HANDLE, got ~S."
               effective-target)))
    (unless (or (null registry) (typep registry 'agent-descriptor-registry))
      (%supervisor-invalid
       (format nil "Supervisor registry must be NIL or AGENT-DESCRIPTOR-REGISTRY, got ~S."
               registry)))
    (when (and budget (not (typep budget 'orchestration-budget)))
      (%supervisor-invalid
       (format nil "Supervisor budget must be NIL or ORCHESTRATION-BUDGET, got ~S." budget)))
    (unless (and (integerp max-depth) (>= max-depth 0))
      (%supervisor-invalid
       (format nil "Supervisor max depth must be a non-negative integer, got ~S." max-depth)))
    (when (and message-router (not (typep message-router 'message-router)))
      (%supervisor-invalid
       (format nil "Supervisor message router must be NIL or MESSAGE-ROUTER, got ~S."
               message-router)))
    (when (and cancellation-token (not (typep cancellation-token 'cancellation-token)))
      (%supervisor-invalid
       (format nil "Supervisor cancellation token must be NIL or CANCELLATION-TOKEN, got ~S."
               cancellation-token)))
    (let ((normalized-policy (%supervisor-normalize-policy policy)))
      (unless normalized-policy
        (%supervisor-invalid
         (format nil "Supervisor policy must be one of ~S, got ~S."
                 +supervision-policies+ policy)))
      (let ((effective-max-restarts
              (%supervisor-default-max-restarts normalized-policy
                                                max-restarts-supplied-p
                                                max-restarts)))
        (unless (and (integerp effective-max-restarts)
                     (>= effective-max-restarts 0))
          (%supervisor-invalid
           (format nil "Supervisor max-restarts must be a non-negative integer, got ~S."
                   effective-max-restarts)))
        (unless (and (realp restart-backoff) (>= restart-backoff 0))
          (%supervisor-invalid
           (format nil "Supervisor restart-backoff must be a non-negative real, got ~S."
                   restart-backoff)))
        (let ((effective-id (or id (format nil "supervisor-~A" (gensym "S-")))))
          (unless (%supervisor-id-valid-p effective-id)
            (%supervisor-invalid
             (format nil "Supervisor id must be a symbol or non-empty string, got ~S." id)))
          (make-instance 'supervisor
                         :id effective-id
                         :target effective-target
                         :registry registry
                         :budget budget
                         :cancellation-token (or cancellation-token (make-cancellation-token))
                         :max-depth max-depth
                         :supervision-policy normalized-policy
                         :max-restarts effective-max-restarts
                         :restart-backoff restart-backoff
                         :message-router message-router))))))

(defun supervisor-child-metadata (child)
  "Return a fresh copy of CHILD's metadata plist."
  (check-type child supervisor-child)
  (%copy-data (%supervisor-child-metadata child)))

(defun supervisor-children (supervisor)
  "Return SUPERVISOR's children in delegation order."
  (check-type supervisor supervisor)
  (with-lock ((%supervisor-lock supervisor))
    (mapcar (lambda (id) (gethash id (slot-value supervisor 'children)))
            (slot-value supervisor 'order))))

(defun supervisor-find-child (supervisor id)
  "Return the child with ID in SUPERVISOR, or NIL."
  (check-type supervisor supervisor)
  (with-lock ((%supervisor-lock supervisor))
    (gethash id (slot-value supervisor 'children))))

(defun supervisor-child-data (child)
  "Return a portable plist representation of CHILD."
  (check-type child supervisor-child)
  (list :id (supervisor-child-id child)
        :parent-id (supervisor-child-parent-id child)
        :agent-id (supervisor-child-agent-id child)
        :task (supervisor-child-task child)
        :depth (supervisor-child-depth child)
        :status (supervisor-child-status child)
        :budget-id (and (supervisor-child-budget child)
                        (budget-id (supervisor-child-budget child)))
        :budget (and (supervisor-child-budget child)
                     (budget-data (supervisor-child-budget child)))
        :result (%copy-data (supervisor-child-result child))
        :condition-text (supervisor-child-condition-text child)
        :restart-count (supervisor-child-restart-count child)
        :started-at (supervisor-child-started-at child)
        :settled-at (supervisor-child-settled-at child)
        :metadata (supervisor-child-metadata child)
        :created-at (supervisor-child-created-at child)))

(defun %supervisor-append-event (supervisor data)
  (let ((target (supervisor-target supervisor)))
    (when target
      (%append-extension target :supervisor
                         (append (list :supervisor-id (supervisor-id supervisor))
                                 data)
                         :source "supervisor"
                         :flush t))))

(defun %supervisor-result-summary (value)
  (if (%safe-data-p value)
      (%copy-data value)
      (format nil "~A" value)))

(defun supervisor-delegate (supervisor child-id &key parent-id agent-id task
                                                    budget metadata)
  "Register a delegated child under SUPERVISOR, enforcing depth and budgets.

If BUDGET is NIL, the child receives a hierarchy child of its parent's budget
(or the supervisor's root budget when present)."
  (check-type supervisor supervisor)
  (unless (%supervisor-id-valid-p child-id)
    (%supervisor-invalid
     (format nil "Child id must be a symbol or non-empty string, got ~S." child-id)))
  (unless (stringp task)
    (%supervisor-invalid (format nil "Child task must be a string, got ~S." task)))
  (with-lock ((%supervisor-lock supervisor))
    (when (nth-value 1 (gethash child-id (slot-value supervisor 'children)))
      (error 'duplicate-supervisor-child :id child-id)))
  (let* ((parent (and parent-id (supervisor-find-child supervisor parent-id)))
         (depth (if parent-id
                    (progn
                      (unless parent
                        (error 'unknown-supervisor-child :id parent-id))
                      (1+ (supervisor-child-depth parent)))
                    0)))
    (when (> depth (supervisor-max-depth supervisor))
      (error 'delegation-depth-exceeded :depth depth
             :limit (supervisor-max-depth supervisor)))
    (when (and agent-id (supervisor-registry supervisor))
      (unless (find-agent-descriptor (supervisor-registry supervisor) agent-id)
        (error 'unknown-agent-descriptor :id agent-id)))
    (when (and budget (not (typep budget 'orchestration-budget)))
      (%supervisor-invalid
       (format nil "Child budget must be NIL or ORCHESTRATION-BUDGET, got ~S." budget)))
    (let* ((base-budget (or (and parent (supervisor-child-budget parent))
                            (supervisor-budget supervisor)))
           (effective-budget
             (or budget
                 (and base-budget
                      (budget-child
                       base-budget
                       :id (format nil "supervisor-child-~A" child-id)
                       :name (format nil "Supervisor child ~A" child-id)))))
           (token (make-cancellation-token))
           (root-cancelled-p
             (cancellation-token-cancelled-p
              (supervisor-cancellation-token supervisor)))
           (status (if root-cancelled-p :cancelled :pending))
           (child
             (make-instance 'supervisor-child
                            :id child-id
                            :parent-id (and parent (supervisor-child-id parent))
                            :agent-id agent-id
                            :task task
                            :depth depth
                            :status status
                            :budget effective-budget
                            :cancellation-token token
                            :result nil
                            :condition-text (if root-cancelled-p
                                                (or (cancellation-token-reason
                                                     (supervisor-cancellation-token supervisor))
                                                    "Supervisor cancelled.")
                                                nil)
                            :metadata (%require-safe-data
                                       metadata "Supervisor child metadata"
                                       (lambda (reason)
                                         (error 'invalid-supervisor :reason reason)))
                            :created-at (platform-monotonic-seconds))))
      (when root-cancelled-p
        (cancel-cancellation-token token "Supervisor cancelled."))
      (with-lock ((%supervisor-lock supervisor))
        (setf (gethash child-id (slot-value supervisor 'children)) child)
        (setf (slot-value supervisor 'order)
              (append (slot-value supervisor 'order) (list child-id))))
      (%supervisor-append-event
       supervisor
       (list :action :child-created
             :child-id child-id
             :child (supervisor-child-data child)))
      (when (supervisor-message-router supervisor)
        (message-router-publish
         (supervisor-message-router supervisor)
         (make-orchestration-message
          :sender (supervisor-id supervisor)
          :recipient child-id
          :kind :supervisor
          :payload (list :action :child-created :child-id child-id :depth depth))))
      child)))

(defun %supervisor-descendants (supervisor id)
  (let ((result '()))
    (labels ((walk (parent-id)
               (dolist (child (supervisor-children supervisor))
                 (when (equal (supervisor-child-parent-id child) parent-id)
                   (push child result)
                   (walk (supervisor-child-id child))))))
      (walk id))
    (nreverse result)))

(defun %supervisor-cancel-one (supervisor child reason)
  (unless (member (supervisor-child-status child)
                  '(:completed :failed :cancelled)
                  :test #'eq)
    (setf (supervisor-child-status child) :cancelled
          (supervisor-child-condition-text child) (or reason "Cancelled."))
    (cancel-cancellation-token (supervisor-child-cancellation-token child)
                               (or reason "Cancelled."))
    (%supervisor-append-event
     supervisor
     (list :action :child-cancelled
           :child-id (supervisor-child-id child)
           :reason reason
           :child (supervisor-child-data child))))
  child)

(defun supervisor-cancel-child (supervisor child-id &key reason)
  "Cancel CHILD-ID and all of its descendants under SUPERVISOR."
  (check-type supervisor supervisor)
  (let ((child (supervisor-find-child supervisor child-id)))
    (unless child
      (error 'unknown-supervisor-child :id child-id))
    (let ((effective-reason (or reason "Supervisor child cancelled.")))
      (dolist (descendant (reverse (%supervisor-descendants supervisor child-id)))
        (%supervisor-cancel-one supervisor descendant effective-reason))
      (%supervisor-cancel-one supervisor child effective-reason))
    child))

(defun supervisor-cancel (supervisor &key reason child-id)
  "Cancel SUPERVISOR (or CHILD-ID) and propagate to all active descendants."
  (check-type supervisor supervisor)
  (if child-id
      (supervisor-cancel-child supervisor child-id :reason reason)
      (let ((effective-reason (or reason "Supervisor cancelled.")))
        (cancel-cancellation-token (supervisor-cancellation-token supervisor)
                                   effective-reason)
        (dolist (child (reverse (supervisor-children supervisor)))
          (%supervisor-cancel-one supervisor child effective-reason))
        (%supervisor-append-event
         supervisor
         (list :action :supervisor-cancelled :reason effective-reason))
        (when (supervisor-message-router supervisor)
          (message-router-publish
           (supervisor-message-router supervisor)
           (make-orchestration-message
            :sender (supervisor-id supervisor)
            :recipient :all
            :kind :supervisor
            :payload (list :action :supervisor-cancelled
                           :reason effective-reason))))
        supervisor)))

(defun %supervisor-restart-allowed-p (supervisor child status)
  (when (eq status :failed)
    (let ((policy (supervisor-policy supervisor)))
      (case policy
        ((:never-restart :manual-recovery) nil)
        (:on-failure
         (< (supervisor-child-restart-count child)
            (max 1 (supervisor-max-restarts supervisor))))
        ((:limited-retry :restart-with-backoff)
         (< (supervisor-child-restart-count child)
            (supervisor-max-restarts supervisor)))
        (otherwise nil)))))

(defun %supervisor-attempt (supervisor child context metadata)
  (declare (ignore supervisor metadata))
  (let ((status :completed)
        (result nil)
        (condition-text nil)
        (budget-exceeded-p nil))
    (handler-case
        (setf result (funcall (%normalize-callable
                               (getf context :callable)
                               "Supervisor child function"
                               (lambda (reason) (error 'invalid-supervisor :reason reason)))
                              (getf context :context)))
      (agent-cancelled (condition)
        (setf status :cancelled
              condition-text (princ-to-string condition)))
      (tool-execution-cancelled (condition)
        (setf status :cancelled
              condition-text (princ-to-string condition)))
      (orchestration-budget-exceeded (condition)
        (setf status :failed
              budget-exceeded-p t
              condition-text (princ-to-string condition)))
      (error (condition)
        (if (cancellation-token-cancelled-p
             (supervisor-child-cancellation-token child))
            (setf status :cancelled
                  condition-text (princ-to-string condition))
            (setf status :failed
                  condition-text (princ-to-string condition)))))
    (values status result condition-text budget-exceeded-p)))

(defun supervisor-run-child (supervisor child-id function &key metadata)
  "Run FUNCTION for CHILD-ID, tracking status, budget context, and cancellation.

FUNCTION receives a context plist containing the child, budget, cancellation
token, supervisor, and task. Supervision policies may retry a failed attempt
according to SUPERVISOR-POLICY, SUPERVISOR-MAX-RESTARTS, and
SUPERVISOR-RESTART-BACKOFF. Returns CHILD after settlement."
  (check-type supervisor supervisor)
  (let ((child (supervisor-find-child supervisor child-id)))
    (unless child
      (error 'unknown-supervisor-child :id child-id))
    (let ((callable (%normalize-callable
                     function "Supervisor child function"
                     (lambda (reason)
                       (error 'invalid-supervisor :reason reason)))))
      (unless callable
        (%supervisor-invalid "Supervisor child function must be callable."))
      (cond
        ((member (supervisor-child-status child)
                 '(:completed :failed :cancelled)
                 :test #'eq)
         child)
        ((cancellation-token-cancelled-p
          (supervisor-child-cancellation-token child))
         (%supervisor-cancel-one supervisor child "Supervisor child cancelled.")
         child)
        (t
         (setf (supervisor-child-status child) :running
               (supervisor-child-result child) nil
               (supervisor-child-condition-text child) nil
               (supervisor-child-started-at child) (platform-monotonic-seconds)
               (supervisor-child-settled-at child) nil)
         (%supervisor-append-event
          supervisor
          (list :action :child-started
                :child-id child-id
                :child (supervisor-child-data child)))
         (loop
           (let* ((context
                    (list :supervisor supervisor
                          :supervisor-id (supervisor-id supervisor)
                          :child child
                          :child-id child-id
                          :parent-id (supervisor-child-parent-id child)
                          :agent-id (supervisor-child-agent-id child)
                          :task (supervisor-child-task child)
                          :depth (supervisor-child-depth child)
                          :budget (supervisor-child-budget child)
                          :cancellation-token
                          (supervisor-child-cancellation-token child)
                          :attempt (supervisor-child-restart-count child)
                          :metadata (or metadata
                                        (supervisor-child-metadata child))))
                  (call-context (list :callable callable :context context)))
             (multiple-value-bind (status result condition-text budget-exceeded-p)
                 (%supervisor-attempt supervisor child call-context metadata)
               (when (cancellation-token-cancelled-p
                      (supervisor-child-cancellation-token child))
                 (unless (eq status :cancelled)
                   (setf status :cancelled
                         condition-text (or condition-text
                                            "Supervisor child cancelled."))))
               (cond
                 ((eq status :completed)
                  (setf (supervisor-child-status child) status
                        (supervisor-child-result child) result
                        (supervisor-child-condition-text child) condition-text
                        (supervisor-child-settled-at child)
                        (platform-monotonic-seconds))
                  (%supervisor-append-event
                   supervisor
                   (list :action :child-settled
                         :child-id child-id
                         :status status
                         :result-summary (%supervisor-result-summary result)
                         :condition-text condition-text
                         :child (supervisor-child-data child)))
                  (when (supervisor-message-router supervisor)
                    (message-router-publish
                     (supervisor-message-router supervisor)
                     (make-orchestration-message
                      :sender child-id
                      :recipient (supervisor-id supervisor)
                      :kind :supervisor
                      :payload (list :action :child-settled
                                     :child-id child-id
                                     :status status))))
                  (return-from supervisor-run-child child))
                 ((and (not budget-exceeded-p)
                       (%supervisor-restart-allowed-p supervisor child status))
                  (incf (supervisor-child-restart-count child))
                  (when (and (eq (supervisor-policy supervisor) :restart-with-backoff)
                             (plusp (supervisor-restart-backoff supervisor)))
                    (platform-sleep (supervisor-restart-backoff supervisor)))
                  (%supervisor-append-event
                   supervisor
                   (list :action :child-retrying
                         :child-id child-id
                         :restart-count (supervisor-child-restart-count child)
                         :reason condition-text
                         :child (supervisor-child-data child)))
                  (when (supervisor-message-router supervisor)
                    (message-router-publish
                     (supervisor-message-router supervisor)
                     (make-orchestration-message
                      :sender (supervisor-id supervisor)
                      :recipient child-id
                      :kind :supervisor
                      :payload (list :action :child-retrying
                                     :child-id child-id
                                     :restart-count
                                     (supervisor-child-restart-count child)))))
                  (setf (supervisor-child-status child) :running
                        (supervisor-child-condition-text child) nil))
                 (t
                  (setf (supervisor-child-status child) status
                        (supervisor-child-result child) result
                        (supervisor-child-condition-text child) condition-text
                        (supervisor-child-settled-at child)
                        (platform-monotonic-seconds))
                  (when (and (eq status :failed)
                             (member (supervisor-policy supervisor)
                                     '(:limited-retry :restart-with-backoff :manual-recovery)
                                     :test #'eq))
                    (%supervisor-append-event
                     supervisor
                     (list :action :child-escalated
                           :child-id child-id
                           :restart-count (supervisor-child-restart-count child)
                           :reason condition-text
                           :child (supervisor-child-data child))))
                  (%supervisor-append-event
                   supervisor
                   (list :action :child-settled
                         :child-id child-id
                         :status status
                         :result-summary (%supervisor-result-summary result)
                         :condition-text condition-text
                         :child (supervisor-child-data child)))
                  (when (supervisor-message-router supervisor)
                    (message-router-publish
                     (supervisor-message-router supervisor)
                     (make-orchestration-message
                      :sender child-id
                      :recipient (supervisor-id supervisor)
                      :kind :supervisor
                      :payload (list :action :child-settled
                                     :child-id child-id
                                     :status status))))
                  (return-from supervisor-run-child child)))))))))))

(defun supervisor-detect-stuck-children (supervisor &key now (timeout 30))
  "Return running children whose start time exceeds TIMEOUT seconds."
  (check-type supervisor supervisor)
  (unless (and (realp timeout) (>= timeout 0))
    (%supervisor-invalid
     (format nil "Stuck child timeout must be a non-negative real, got ~S." timeout)))
  (let ((current-now (or now (platform-monotonic-seconds))))
    (remove-if-not
     (lambda (child)
       (and (eq (supervisor-child-status child) :running)
            (let ((started (supervisor-child-started-at child)))
              (and started (>= (- current-now started) timeout)))))
     (supervisor-children supervisor))))

(defun supervisor-health (supervisor)
  "Return a deterministic health report for SUPERVISOR."
  (check-type supervisor supervisor)
  (let* ((children (supervisor-children supervisor))
         (counts (list :pending 0 :running 0 :completed 0 :failed 0 :cancelled 0)))
    (dolist (child children)
      (let ((status (supervisor-child-status child)))
        (when (member status '(:pending :running :completed :failed :cancelled) :test #'eq)
          (incf (getf counts status)))))
    (list :id (supervisor-id supervisor)
          :status (if (cancellation-token-cancelled-p
                       (supervisor-cancellation-token supervisor))
                      :cancelled
                      (if (plusp (getf counts :failed)) :degraded :healthy))
          :policy (supervisor-policy supervisor)
          :max-restarts (supervisor-max-restarts supervisor)
          :restart-backoff (supervisor-restart-backoff supervisor)
          :children (length children)
          :counts counts)))

(defun supervisor-report (supervisor)
  "Return a deterministic status report for SUPERVISOR."
  (check-type supervisor supervisor)
  (list :id (supervisor-id supervisor)
        :status (if (cancellation-token-cancelled-p
                     (supervisor-cancellation-token supervisor))
                    :cancelled :active)
        :max-depth (supervisor-max-depth supervisor)
        :policy (supervisor-policy supervisor)
        :max-restarts (supervisor-max-restarts supervisor)
        :restart-backoff (supervisor-restart-backoff supervisor)
        :root-budget (and (supervisor-budget supervisor)
                          (budget-data (supervisor-budget supervisor)))
        :children (mapcar #'supervisor-child-data
                          (supervisor-children supervisor))))

;;; Durable projection and restore

(defun project-supervisors (target)
  "Project durable supervisor state plists from TARGET."
  (let ((states (make-hash-table :test #'equal))
        (order '()))
    (dolist (event (%extension-events target :kind :supervisor))
      (let* ((data (%copy-extension-data event))
             (supervisor-id (getf data :supervisor-id))
             (action (getf data :action))
             (child-id (getf data :child-id))
             (child-data (getf data :child)))
        (when supervisor-id
          (unless (nth-value 1 (gethash supervisor-id states))
            (setf order (append order (list supervisor-id)))
            (setf (gethash supervisor-id states)
                  (list :supervisor-id supervisor-id
                        :status :active
                        :cancel-reason nil
                        :children '())))
          (let ((state (gethash supervisor-id states)))
            (cond
              ((and child-id child-data)
               (let* ((children (getf state :children))
                      (existing (find child-id children
                                      :key (lambda (item) (getf item :id))
                                      :test #'equal)))
                 (if existing
                     (setf (getf state :children)
                           (mapcar (lambda (item)
                                     (if (equal child-id (getf item :id))
                                         (%copy-data child-data)
                                         item))
                                   children))
                     (setf (getf state :children)
                           (append children (list (%copy-data child-data))))))
               (when (eq action :child-cancelled)
                 (setf (getf state :cancel-reason)
                       (or (getf state :cancel-reason) (getf data :reason))))
               (setf (gethash supervisor-id states) state))
              ((eq action :supervisor-cancelled)
               (setf (getf state :status) :cancelled
                     (getf state :cancel-reason) (getf data :reason)
                     (gethash supervisor-id states) state)))))))
    (loop for supervisor-id in order
          for state = (gethash supervisor-id states)
          collect (list :supervisor-id supervisor-id
                        :status (getf state :status)
                        :cancel-reason (getf state :cancel-reason)
                        :children (getf state :children)))))

(defun project-supervisor-state (target supervisor-id)
  "Return the projected state plist for SUPERVISOR-ID, or NIL."
  (find supervisor-id (project-supervisors target)
        :key (lambda (state) (getf state :supervisor-id))
        :test #'equal))

(defun restore-supervisor (target supervisor-id &key registry budget max-depth
                                                   message-router
                                                   (policy :never-restart)
                                                   (max-restarts nil max-restarts-supplied-p)
                                                   (restart-backoff 0))
  "Reconstruct a supervisor and its children from TARGET's durable events.

Children that were still running at projection time are restored as cancelled
because no live worker owns them in the new supervisor."
  (let* ((state (project-supervisor-state target supervisor-id))
         (supervisor
           (apply #'make-supervisor
                  :id supervisor-id
                  :target target
                  :registry registry
                  :budget budget
                  :max-depth (or max-depth 2)
                  :message-router message-router
                  :policy policy
                  :restart-backoff restart-backoff
                  (when max-restarts-supplied-p
                    (list :max-restarts max-restarts)))))
    (unless state
      (error 'invalid-supervisor
             :reason (format nil "No projected supervisor ~S in target." supervisor-id)))
    (dolist (child-data (getf state :children))
      (let* ((status (getf child-data :status :pending))
             (restored-status (if (eq status :running) :cancelled status))
             (condition-text
               (if (eq status :running)
                   "Recovered after supervisor interruption."
                   (getf child-data :condition-text)))
             (token (make-cancellation-token))
             (child
               (make-instance 'supervisor-child
                              :id (getf child-data :id)
                              :parent-id (getf child-data :parent-id)
                              :agent-id (getf child-data :agent-id)
                              :task (getf child-data :task "")
                              :depth (getf child-data :depth 0)
                              :status restored-status
                              :budget (and budget
                                           (budget-child
                                            budget
                                            :id (format nil "supervisor-child-~A"
                                                        (getf child-data :id))))
                              :cancellation-token token
                              :result (%copy-data (getf child-data :result))
                              :condition-text condition-text
                              :restart-count (getf child-data :restart-count 0)
                              :started-at (getf child-data :started-at nil)
                              :settled-at (getf child-data :settled-at nil)
                              :metadata (getf child-data :metadata)
                              :created-at (getf child-data :created-at))))
        (when (member restored-status '(:cancelled :failed))
          (cancel-cancellation-token token (or condition-text "Supervisor restored.")))
        (with-lock ((%supervisor-lock supervisor))
          (setf (gethash (supervisor-child-id child)
                         (slot-value supervisor 'children))
                child)
          (setf (slot-value supervisor 'order)
                (append (slot-value supervisor 'order)
                        (list (supervisor-child-id child)))))))
    (when (eq (getf state :status) :cancelled)
      (cancel-cancellation-token (supervisor-cancellation-token supervisor)
                                 (or (getf state :cancel-reason)
                                     "Supervisor cancelled.")))
    supervisor))
