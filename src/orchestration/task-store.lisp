(in-package #:ailh-orchestration)

;;; Durable task store operations

(defclass task-store ()
  ((target :initarg :target
           :reader task-store-target))
  (:documentation "Event-sourced task DAG store over a session log or write handle."))

(defun make-task-store (&key log handle)
  "Create a TASK-STORE over exactly one of LOG or HANDLE."
  (unless (or (and log (not handle)) (and handle (not log)))
    (error 'invalid-task :reason "Specify exactly one of :LOG or :HANDLE."))
  (let ((target (or log handle)))
    (unless (or (typep target 'session-log) (typep target 'session-handle))
      (error 'invalid-task
             :reason (format nil "Task store target must be a log or handle, got ~S."
                             target)))
    (make-instance 'task-store :target target)))

(defun task-store-log (store)
  "Return STORE's underlying session log or write handle."
  (check-type store task-store)
  (task-store-target store))

(defun %task-validate-references (records candidate)
  (let ((known (make-hash-table :test #'equal)))
    (dolist (record records)
      (setf (gethash (task-id record) known) record))
    (setf (gethash (task-id candidate) known) candidate)
    (dolist (dependency (task-blocked-by candidate))
      (unless (nth-value 1 (gethash dependency known))
        (error 'unknown-task :task-id dependency)))))

(defun %task-append-record (store action record &key previous-status reason)
  (%append-extension (task-store-log store)
                     :task
                     (append (list :action action
                                   :task (task-record-to-plist record))
                             (when previous-status
                               (list :previous-status previous-status))
                             (when reason
                               (list :reason reason)))
                     :source "task-store"
                     :flush t)
  record)

(defun task-store-create (store &key id title (description "") (status :pending)
                                    input assigned-agent-id parent-task-id
                                    blocked-by owner result error budget deadline
                                    created-at write-scopes metadata)
  "Create and durably append a task record, returning the new record."
  (check-type store task-store)
  (let ((records (%project-task-records (task-store-log store))))
    (when (find id records :key #'task-id :test #'string=)
      (error 'duplicate-task :task-id id))
    (let* ((candidate (make-task-record
                       :id id :title title
                       :description description :status status
                       :input input
                       :assigned-agent-id assigned-agent-id
                       :parent-task-id parent-task-id
                       :blocked-by blocked-by :owner owner
                       :result result :error error :budget budget
                       :deadline deadline
                       :created-at (or created-at (platform-monotonic-seconds))
                       :write-scopes write-scopes :metadata metadata))
           (all (append records (list candidate))))
      (%task-validate-references all candidate)
      (let ((cycle (%task-cycle-path all (task-id candidate))))
        (when cycle
          (error 'task-dependency-cycle
                 :task-id (task-id candidate)
                 :task-ids cycle)))
      (%task-append-record store :created candidate))))

(defun task-store-find (store task-id)
  "Return the current task record for TASK-ID, or NIL."
  (check-type store task-store)
  (find task-id (%project-task-records (task-store-log store))
        :key #'task-id :test #'string=))

(defun task-store-tasks (store)
  "Return all current task records for STORE in creation order."
  (check-type store task-store)
  (%project-task-records (task-store-log store)))

(defun %task-ready-p (record records)
  (and (member (task-status record)
               '(:pending :in-progress :created :queued :assigned)
               :test #'eq)
       (every (lambda (dependency-id)
                (let ((dependency (find dependency-id records
                                        :key #'task-id :test #'string=)))
                  (and dependency (eq (task-status dependency) :completed))))
              (task-blocked-by record))))

(defun task-store-query (store &key status owner ready-only)
  "Query current tasks by STATUS, OWNER, and optional READY-ONLY predicate."
  (check-type store task-store)
  (when (and status (not (member status +task-statuses+ :test #'eq)))
    (%task-invalid (format nil "Unknown task status ~S." status)))
  (when (and owner (not (%non-empty-string-p owner)))
    (%task-invalid (format nil "Task owner filter must be NIL or a non-empty string, got ~S."
                           owner)))
  (let ((records (%project-task-records (task-store-log store))))
    (remove-if-not
     (lambda (record)
       (and (or (null status) (eq status (task-status record)))
            (or (null owner) (equal owner (task-owner record)))
            (or (not ready-only) (%task-ready-p record records))))
     records)))

(defun task-store-update (store task-id &key expected-revision
                                             (title nil title-supplied-p)
                                             (description nil description-supplied-p)
                                             (status nil status-supplied-p)
                                             (input nil input-supplied-p)
                                             (assigned-agent-id nil assigned-agent-id-supplied-p)
                                             (parent-task-id nil parent-task-id-supplied-p)
                                             (blocked-by nil blocked-by-supplied-p)
                                             (owner nil owner-supplied-p)
                                             (result nil result-supplied-p)
                                             (error nil error-supplied-p)
                                             (budget nil budget-supplied-p)
                                             (deadline nil deadline-supplied-p)
                                             (created-at nil created-at-supplied-p)
                                             (write-scopes nil write-scopes-supplied-p)
                                             (metadata nil metadata-supplied-p)
                                             reason)
  "Compare-and-set update TASK-ID using EXPECTED-REVISION and return the new record.

When STATUS changes, the RFC-0003 task transition table is enforced. Completed
RFC tasks require a TASK-RESULT; failed tasks require a structured error."
  (check-type store task-store)
  (let* ((records (%project-task-records (task-store-log store)))
         (current (find task-id records :key #'task-id :test #'string=)))
    (unless current
      (error 'unknown-task :task-id task-id))
    (unless (and (integerp expected-revision) (plusp expected-revision))
      (%task-invalid (format nil "Expected revision must be a positive integer, got ~S."
                             expected-revision)))
    (unless (= expected-revision (task-revision current))
      (error 'task-revision-conflict
             :task-id task-id
             :expected expected-revision
             :current (task-revision current)))
    (let* ((old-status (task-status current))
           (new-status (if status-supplied-p status old-status))
           (effective-result (if result-supplied-p
                                 (%normalize-task-result task-id result)
                                 (task-result-of current)))
           (effective-error (if error-supplied-p
                                (%normalize-task-error error)
                                (task-error current))))
      (when status-supplied-p
        (%validate-task-status new-status)
        (unless (valid-task-transition-p current old-status new-status)
          (error 'invalid-task-transition
                 :task-id task-id :from old-status :to new-status))
        (when (and (eq new-status :completed)
                   (not (eq old-status new-status))
                   (not (member old-status '(:pending :in-progress) :test #'eq))
                   (null effective-result))
          (%task-invalid "Completed RFC task requires a task result object."))
        (when (and (eq new-status :failed)
                   (not (eq old-status new-status))
                   (null effective-error))
          (%task-invalid "Failed task requires a structured error.")))
      (let* ((candidate
               (make-task-record
                :id task-id
                :title (if title-supplied-p title (task-title current))
                :description (if description-supplied-p description
                                 (task-description current))
                :status new-status
                :input (if input-supplied-p input (task-input current))
                :assigned-agent-id (if assigned-agent-id-supplied-p
                                        assigned-agent-id
                                        (task-assigned-agent-id current))
                :parent-task-id (if parent-task-id-supplied-p
                                    parent-task-id
                                    (task-parent-task-id current))
                :blocked-by (if blocked-by-supplied-p blocked-by
                                 (task-blocked-by current))
                :owner (if owner-supplied-p owner (task-owner current))
                :result effective-result
                :error effective-error
                :budget (if budget-supplied-p budget (task-budget current))
                :deadline (if deadline-supplied-p deadline (task-deadline current))
                :created-at (if created-at-supplied-p created-at
                                (task-created-at current))
                :write-scopes (if write-scopes-supplied-p
                                  write-scopes (task-write-scopes current))
                :revision (1+ (task-revision current))
                :metadata (if metadata-supplied-p metadata (task-metadata current))))
             (replaced (mapcar (lambda (record)
                                 (if (string= task-id (task-id record)) candidate record))
                               records)))
        (%task-validate-references replaced candidate)
        (let ((cycle (%task-cycle-path replaced task-id)))
          (when cycle
            (error 'task-dependency-cycle :task-id task-id :task-ids cycle)))
        (%task-append-record store :updated candidate
                             :previous-status (when status-supplied-p old-status)
                             :reason reason)))))

(defun task-store-transition (store task-id status &key expected-revision reason result error)
  "Transition TASK-ID to STATUS using the lifecycle table and return the new record."
  (let* ((current (task-store-find store task-id))
         (revision (or expected-revision
                       (and current (task-revision current))))
         (arguments (list :expected-revision revision
                          :status status
                          :reason reason)))
    (when result
      (setf arguments (append arguments (list :result result))))
    (when error
      (setf arguments (append arguments (list :error error))))
    (apply #'task-store-update store task-id arguments)))

(defun task-store-queue (store task-id &key expected-revision reason)
  "Move TASK-ID to :QUEUED."
  (task-store-transition store task-id :queued
                         :expected-revision expected-revision
                         :reason reason))

(defun task-store-assign (store task-id &key agent-id expected-revision reason)
  "Move TASK-ID to :ASSIGNED and record AGENT-ID."
  (unless agent-id
    (%task-invalid "Task assignment requires a non-NIL agent id."))
  (task-store-update store task-id
                     :expected-revision (or expected-revision
                                            (let ((current (task-store-find store task-id)))
                                              (and current (task-revision current))))
                     :status :assigned
                     :assigned-agent-id agent-id
                     :reason reason))

(defun task-store-start (store task-id &key expected-revision reason)
  "Move TASK-ID to :RUNNING."
  (task-store-transition store task-id :running
                         :expected-revision expected-revision
                         :reason reason))

(defun task-store-wait (store task-id &key expected-revision reason)
  "Move TASK-ID to :WAITING."
  (task-store-transition store task-id :waiting
                         :expected-revision expected-revision
                         :reason reason))

(defun task-store-pause (store task-id &key expected-revision reason)
  "Move TASK-ID to :PAUSED."
  (task-store-transition store task-id :paused
                         :expected-revision expected-revision
                         :reason reason))

(defun task-store-resume (store task-id &key expected-revision reason)
  "Resume TASK-ID by moving :WAITING/:PAUSED back to :RUNNING."
  (task-store-transition store task-id :running
                         :expected-revision expected-revision
                         :reason reason))

(defun task-store-block (store task-id &key expected-revision reason)
  "Move TASK-ID to :BLOCKED."
  (task-store-transition store task-id :blocked
                         :expected-revision expected-revision
                         :reason reason))

(defun task-store-requeue (store task-id &key expected-revision reason)
  "Move a :BLOCKED task back to :QUEUED."
  (task-store-transition store task-id :queued
                         :expected-revision expected-revision
                         :reason reason))

(defun task-store-complete (store task-id result &key expected-revision reason)
  "Complete TASK-ID with a TASK-RESULT (or string/plist coerced to one)."
  (let ((normalized (%normalize-task-result task-id result)))
    (unless normalized
      (%task-invalid "Task completion requires a result."))
    (task-store-transition store task-id :completed
                           :expected-revision expected-revision
                           :reason reason
                           :result normalized)))

(defun task-store-fail (store task-id error &key expected-revision reason)
  "Fail TASK-ID while preserving a structured ERROR plist."
  (let ((normalized (%normalize-task-error error)))
    (unless normalized
      (%task-invalid "Task failure requires a structured error."))
    (task-store-transition store task-id :failed
                           :expected-revision expected-revision
                           :reason reason
                           :error normalized)))

(defun task-store-cancel (store task-id &key expected-revision reason error)
  "Cancel TASK-ID from any non-terminal state, auto-queueing :CREATED/:BLOCKED first."
  (let ((current (task-store-find store task-id)))
    (unless current
      (error 'unknown-task :task-id task-id))
    (when (member (task-status current) '(:created :blocked) :test #'eq)
      (setf current
            (task-store-update store task-id
                               :expected-revision (or expected-revision
                                                      (task-revision current))
                               :status :queued
                               :reason reason)))
    (let ((arguments (list :expected-revision (task-revision current)
                           :status :cancelled
                           :reason reason)))
      (when error
        (setf arguments (append arguments (list :error error))))
      (apply #'task-store-update store task-id arguments))))
