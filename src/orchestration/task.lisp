(in-package #:lisp-harness.orchestration)

;;; Durable task DAG records and RFC-0003 task lifecycle

(defparameter +task-rfc-statuses+
  '(:created :queued :assigned :running :waiting :paused
    :completed :failed :cancelled :blocked)
  "Task states defined by RFC-0003 section 9.2.")

(defparameter +task-legacy-statuses+
  '(:pending :in_progress)
  "Legacy M15 task states retained for backward compatibility.")

(defparameter +task-statuses+
  (append +task-rfc-statuses+ +task-legacy-statuses+)
  "All accepted task states, including legacy aliases.")

(defparameter +task-terminal-statuses+
  '(:completed :failed :cancelled)
  "Exactly one terminal state must apply to a task.")

(defparameter +task-transition-table+
  '((:created :queued :assigned)
    (:queued :assigned :cancelled)
    (:assigned :running :cancelled)
    (:running :waiting :paused :completed :failed :cancelled)
    (:waiting :running :failed :cancelled :blocked)
    (:paused :running :cancelled)
    (:blocked :queued)
    ;; Legacy M15 compatibility transitions.
    (:pending :created :queued :assigned :in_progress :running :waiting :paused
              :completed :failed :cancelled :blocked)
    (:in_progress :running :waiting :paused :completed :failed :cancelled
                  :blocked))
  "Allowed task transitions; terminal states have no outgoing transitions.")

(defclass <task-result> ()
  ((task-id :initarg :task-id
            :reader task-result-task-id)
   (status :initarg :status
           :initform :completed
           :reader task-result-status)
   (content :initarg :content
            :initform nil
            :reader %task-result-content)
   (artifacts :initarg :artifacts
              :initform nil
              :reader %task-result-artifacts)
   (metadata :initarg :metadata
             :initform nil
             :reader %task-result-metadata))
  (:documentation "Immutable RFC-0003 task result object."))

(defclass <task-record> ()
  ((id :initarg :id :reader task-id)
   (title :initarg :title :reader task-title)
   (description :initarg :description :initform "" :reader task-description)
   (status :initarg :status :initform :pending :reader task-status)
   (input :initarg :input :initform nil :reader %task-input)
   (assigned-agent-id :initarg :assigned-agent-id
                      :initform nil
                      :reader %task-assigned-agent-id)
   (parent-task-id :initarg :parent-task-id
                   :initform nil
                   :reader task-parent-task-id)
   (blocked-by :initarg :blocked-by :initform nil)
   (owner :initarg :owner :initform nil :reader task-owner)
   (result :initarg :result :initform nil :reader %task-result)
   (error :initarg :error :initform nil :reader %task-error)
   (budget :initarg :budget :initform nil :reader %task-budget)
   (deadline :initarg :deadline :initform nil :reader task-deadline)
   (created-at :initarg :created-at :initform nil :reader task-created-at)
   (write-scopes :initarg :write-scopes :initform nil)
   (revision :initarg :revision :initform 1 :reader task-revision)
   (metadata :initarg :metadata :initform nil))
  (:documentation "Durable task DAG record with RFC-0003 lifecycle state, result, structured error, assignment, budget, and deadline."))

(defun %task-invalid (reason)
  (error 'invalid-task :reason reason))

(defun %non-empty-string-p (value)
  (and (stringp value) (plusp (length value))))

(defun %validate-task-id (id description)
  (unless (%non-empty-string-p id)
    (%task-invalid (format nil "~A must be a non-empty string, got ~S." description id)))
  (copy-seq id))

(defun %validate-task-string-list (values description &key allow-nil)
  (unless (or (and allow-nil (null values))
              (and (%proper-list-p values) (every #'%non-empty-string-p values)))
    (%task-invalid (format nil "~A must be a list of non-empty strings, got ~S."
                           description values)))
  (copy-list values))

(defun %validate-task-status (status)
  (unless (member status +task-statuses+ :test #'eq)
    (%task-invalid (format nil "Task status must be one of ~S, got ~S."
                           +task-statuses+ status)))
  status)

(defun task-terminal-status-p (status)
  "Return true when STATUS is a terminal RFC-0003 task state."
  (member status +task-terminal-statuses+ :test #'eq))

(defun valid-task-transition-p (task-or-from &optional (old-or-to nil old-or-to-supplied-p) new)
  "Return true when a task may move to NEW from OLD.

Supports both (valid-task-transition-p task old new) and
(valid-task-transition-p old new)."
  (let* ((old (if (and old-or-to-supplied-p new) old-or-to task-or-from))
         (target (if (and old-or-to-supplied-p new) new old-or-to)))
    (cond
      ((or (not (member old +task-statuses+ :test #'eq))
           (not (member target +task-statuses+ :test #'eq)))
       nil)
      ((eq old target) t)
      (t (member target (cdr (assoc old +task-transition-table+)) :test #'eq)))))

(defun %validate-task-assigned-agent-id (value)
  (unless (or (null value)
              (%orchestration-non-empty-string-p value)
              (and (symbolp value) value (not (eq value t))))
    (%task-invalid
     (format nil "Task assigned-agent-id must be NIL, a non-empty string, or a symbol, got ~S."
             value)))
  (if (stringp value) (copy-seq value) value))

(defun %validate-task-parent-id (value)
  (unless (or (null value) (%orchestration-non-empty-string-p value))
    (%task-invalid
     (format nil "Task parent-task-id must be NIL or a non-empty string, got ~S." value)))
  (when value (copy-seq value)))

(defun %validate-task-deadline (value)
  (unless (or (null value) (and (realp value) (>= value 0)))
    (%task-invalid
     (format nil "Task deadline must be NIL or a non-negative real, got ~S." value)))
  value)

(defun %validate-task-created-at (value)
  (unless (or (null value) (realp value))
    (%task-invalid
     (format nil "Task created-at must be NIL or a real, got ~S." value)))
  value)

(defun %normalize-task-budget (budget)
  (cond
    ((null budget) nil)
    ((typep budget '<orchestration-budget>) (budget-data budget))
    ((%safe-data-p budget) (%copy-data budget))
    (t (%task-invalid
        (format nil "Task budget must be NIL, <ORCHESTRATION-BUDGET>, or safe data, got ~S."
                budget)))))

(defun %normalize-task-error (error)
  (cond
    ((null error) nil)
    ((typep error 'condition)
     (list :type (intern (string-upcase (prin1-to-string (type-of error))) :keyword)
           :message (princ-to-string error)))
    ((stringp error)
     (list :type :task-error :message (copy-seq error)))
    ((and (%plist-p error) (%safe-data-p error)) (%copy-data error))
    (t (%task-invalid
        (format nil "Task error must be NIL, a condition, a string, or a safe plist, got ~S."
                error)))))

(defun make-task-result (&key task-id (status :completed) content artifacts metadata)
  "Create a validated RFC-0003 <TASK-RESULT>."
  (%validate-task-id task-id "Task result task-id")
  (unless (member status +task-terminal-statuses+ :test #'eq)
    (%task-invalid
     (format nil "Task result status must be one of ~S, got ~S."
             +task-terminal-statuses+ status)))
  (%require-safe-data content "Task result content"
                      (lambda (reason) (%task-invalid reason)))
  (unless (or (null artifacts)
              (and (%proper-list-p artifacts) (%safe-data-p artifacts)))
    (%task-invalid "Task result artifacts must be NIL or a proper list of safe data."))
  (%validate-metadata metadata (lambda (reason) (%task-invalid reason)))
  (%require-safe-data metadata "Task result metadata"
                      (lambda (reason) (%task-invalid reason)))
  (make-instance '<task-result>
                 :task-id (copy-seq task-id)
                 :status status
                 :content (%copy-data content)
                 :artifacts (%copy-data artifacts)
                 :metadata (%copy-data metadata)))

(defun task-result-content (result)
  "Return a fresh copy of RESULT's content."
  (check-type result <task-result>)
  (%copy-data (%task-result-content result)))

(defun task-result-artifacts (result)
  "Return a fresh copy of RESULT's artifacts."
  (check-type result <task-result>)
  (%copy-data (%task-result-artifacts result)))

(defun task-result-metadata (result)
  "Return a fresh copy of RESULT's metadata."
  (check-type result <task-result>)
  (%copy-data (%task-result-metadata result)))

(defun task-result-to-plist (result)
  "Serialize RESULT to a safe plist."
  (when result
    (check-type result <task-result>)
    (list :task-id (task-result-task-id result)
          :status (task-result-status result)
          :content (task-result-content result)
          :artifacts (task-result-artifacts result)
          :metadata (task-result-metadata result))))

(defun task-result-from-plist (plist)
  "Deserialize a task result plist, returning NIL for NIL."
  (when plist
    (unless (%plist-p plist)
      (%task-invalid (format nil "Task result must be a property list, got ~S." plist)))
    (make-task-result
     :task-id (getf plist :task-id)
     :status (getf plist :status :completed)
     :content (getf plist :content nil)
     :artifacts (getf plist :artifacts nil)
     :metadata (getf plist :metadata nil))))

(defun %normalize-task-result (task-id value)
  (cond
    ((null value) nil)
    ((typep value '<task-result>)
     (unless (string= task-id (task-result-task-id value))
       (%task-invalid
        (format nil "Task result task-id ~S does not match task ~S."
                (task-result-task-id value) task-id)))
     (make-task-result
      :task-id (task-result-task-id value)
      :status (task-result-status value)
      :content (task-result-content value)
      :artifacts (task-result-artifacts value)
      :metadata (task-result-metadata value)))
    ((stringp value)
     (make-task-result :task-id task-id :status :completed :content value))
    ((%plist-p value)
     (if (or (%plist-has-key-p value :task-id)
             (%plist-has-key-p value :status)
             (%plist-has-key-p value :content)
             (%plist-has-key-p value :artifacts)
             (%plist-has-key-p value :metadata))
         (let ((result-task-id (getf value :task-id task-id)))
           (unless (string= task-id result-task-id)
             (%task-invalid
              (format nil "Task result task-id ~S does not match task ~S."
                      result-task-id task-id)))
           (make-task-result
            :task-id result-task-id
            :status (getf value :status :completed)
            :content (getf value :content nil)
            :artifacts (getf value :artifacts nil)
            :metadata (getf value :metadata nil)))
         (make-task-result :task-id task-id :status :completed :content value)))
    (t (%task-invalid
        (format nil "Task result must be NIL, a string, plist, or <TASK-RESULT>, got ~S."
                value)))))

(defun %validate-task-metadata (metadata)
  (let ((result (%validate-metadata metadata
                                    (lambda (reason) (%task-invalid reason)))))
    (unless (or (null result)
                (and (listp result)
                     (every (lambda (value)
                              (or (null value) (symbolp value) (stringp value)
                                  (integerp value)))
                            (loop for (nil value) on result by #'cddr collect value))))
      (%task-invalid "Task metadata values must be NIL, symbols, strings, or integers."))
    (copy-list result)))

(defun make-task-record (&key id title (description "") (status :pending)
                              input assigned-agent-id parent-task-id
                              blocked-by owner result error budget deadline
                              created-at write-scopes (revision 1) metadata)
  "Create and validate a <TASK-RECORD>."
  (%validate-task-id id "Task id")
  (unless (stringp title)
    (%task-invalid (format nil "Task title must be a string, got ~S." title)))
  (unless (or (null description) (stringp description))
    (%task-invalid (format nil "Task description must be NIL or a string, got ~S." description)))
  (%validate-task-status status)
  (let ((blockers (%validate-task-string-list blocked-by "Task blockedBy" :allow-nil t))
        (scopes (%validate-task-string-list write-scopes "Task write scopes" :allow-nil t)))
    (when (member id blockers :test #'string=)
      (error 'task-dependency-cycle :task-id id :task-ids (list id id)))
    (unless (or (null owner) (%non-empty-string-p owner))
      (%task-invalid (format nil "Task owner must be NIL or a non-empty string, got ~S."
                             owner)))
    (unless (and (integerp revision) (plusp revision))
      (%task-invalid (format nil "Task revision must be a positive integer, got ~S."
                             revision)))
    (make-instance '<task-record>
                   :id (copy-seq id)
                   :title title
                   :description (or description "")
                   :status status
                   :input (%require-safe-data input "Task input"
                                              (lambda (reason) (%task-invalid reason)))
                   :assigned-agent-id (%validate-task-assigned-agent-id assigned-agent-id)
                   :parent-task-id (%validate-task-parent-id parent-task-id)
                   :blocked-by blockers
                   :owner (when owner (copy-seq owner))
                   :result (%normalize-task-result id result)
                   :error (%normalize-task-error error)
                   :budget (%normalize-task-budget budget)
                   :deadline (%validate-task-deadline deadline)
                   :created-at (%validate-task-created-at created-at)
                   :write-scopes scopes
                   :revision revision
                   :metadata (%validate-task-metadata metadata))))

(defun task-state (task)
  "Return TASK's lifecycle state (alias for TASK-STATUS)."
  (check-type task <task-record>)
  (task-status task))

(defun task-input (task)
  "Return a fresh copy of TASK's input payload."
  (check-type task <task-record>)
  (%copy-data (%task-input task)))

(defun task-assigned-agent-id (task)
  "Return TASK's assigned agent id, or NIL."
  (check-type task <task-record>)
  (let ((value (%task-assigned-agent-id task)))
    (if (stringp value) (copy-seq value) value)))

(defun task-result (task)
  "Return TASK's <TASK-RESULT> object, or NIL."
  (check-type task <task-record>)
  (%task-result task))

(defun task-error (task)
  "Return a fresh copy of TASK's structured error plist, or NIL."
  (check-type task <task-record>)
  (%copy-data (%task-error task)))

(defun task-budget (task)
  "Return a fresh copy of TASK's budget snapshot, or NIL."
  (check-type task <task-record>)
  (%copy-data (%task-budget task)))

(defun task-blocked-by (task)
  "Return a fresh copy of TASK's blockedBy task ids."
  (check-type task <task-record>)
  (copy-list (slot-value task 'blocked-by)))

(defun task-write-scopes (task)
  "Return a fresh copy of TASK's advisory write scopes."
  (check-type task <task-record>)
  (copy-list (slot-value task 'write-scopes)))

(defun task-metadata (task)
  "Return a fresh copy of TASK's metadata plist."
  (check-type task <task-record>)
  (copy-list (slot-value task 'metadata)))

(defun task-record-to-plist (task)
  "Serialize TASK to a safe plist."
  (check-type task <task-record>)
  (list :id (task-id task)
        :title (task-title task)
        :description (task-description task)
        :status (task-status task)
        :input (task-input task)
        :assigned-agent-id (task-assigned-agent-id task)
        :parent-task-id (task-parent-task-id task)
        :blocked-by (task-blocked-by task)
        :owner (task-owner task)
        :result (task-result-to-plist (task-result task))
        :error (task-error task)
        :budget (task-budget task)
        :deadline (task-deadline task)
        :created-at (task-created-at task)
        :write-scopes (task-write-scopes task)
        :revision (task-revision task)
        :metadata (task-metadata task)))

(defun task-record-from-plist (plist)
  "Deserialize a task record plist."
  (unless (%plist-p plist)
    (%task-invalid (format nil "Task record must be a property list, got ~S." plist)))
  (make-task-record
   :id (getf plist :id)
   :title (getf plist :title)
   :description (getf plist :description "")
   :status (getf plist :status :pending)
   :input (getf plist :input nil)
   :assigned-agent-id (getf plist :assigned-agent-id nil)
   :parent-task-id (getf plist :parent-task-id nil)
   :blocked-by (getf plist :blocked-by nil)
   :owner (getf plist :owner nil)
   :result (task-result-from-plist (getf plist :result nil))
   :error (getf plist :error nil)
   :budget (getf plist :budget nil)
   :deadline (getf plist :deadline nil)
   :created-at (getf plist :created-at nil)
   :write-scopes (getf plist :write-scopes nil)
   :revision (getf plist :revision 1)
   :metadata (getf plist :metadata nil)))

;;; Projection

(defun %task-cycle-path (records candidate-id)
  (let ((by-id (make-hash-table :test #'equal))
        (state (make-hash-table :test #'equal))
        (found nil))
    (dolist (record records)
      (setf (gethash (task-id record) by-id) record))
    (labels ((visit (id stack)
               (when (or found (not (nth-value 1 (gethash id by-id)))) (return-from visit nil))
               (case (gethash id state)
                 (:done nil)
                 (:visiting
                  (let* ((tail (member id stack :test #'string=))
                         (cycle (reverse (cons id tail))))
                    (setf found cycle)))
                 (otherwise
                  (setf (gethash id state) :visiting)
                  (dolist (dependency (task-blocked-by (gethash id by-id)))
                    (visit dependency (cons id stack)))
                  (setf (gethash id state) :done)))))
      (visit candidate-id nil))
    found))

(defun %project-task-records (target)
  (let ((by-id (make-hash-table :test #'equal))
        (order '()))
    (dolist (event (%extension-events target :kind :task))
      (let* ((data (%copy-extension-data event))
             (plist (getf data :task))
             (record (task-record-from-plist plist))
             (id (task-id record)))
        (unless (nth-value 1 (gethash id by-id))
          (setf order (append order (list id))))
        (setf (gethash id by-id) record)))
    (mapcar (lambda (id) (gethash id by-id)) order)))

(defun project-tasks (target)
  "Project TARGET (<SESSION-LOG> or <SESSION-HANDLE>) into current task records."
  (unless (or (typep target '<session-log>) (typep target '<session-handle>))
    (error 'invalid-orchestration-target
           :reason (format nil "Expected a <SESSION-LOG> or <SESSION-HANDLE>, got ~S."
                           target)))
  (%project-task-records target))

(defun task-projection (target)
  "Return a deterministic list of task record plists from TARGET."
  (mapcar #'task-record-to-plist (project-tasks target)))

;;; Task store operations

(defclass <task-store> ()
  ((target :initarg :target
           :reader task-store-target))
  (:documentation "Event-sourced task DAG store over a session log or write handle."))

(defun make-task-store (&key log handle)
  "Create a <TASK-STORE> over exactly one of LOG or HANDLE."
  (unless (or (and log (not handle)) (and handle (not log)))
    (error 'invalid-task :reason "Specify exactly one of :LOG or :HANDLE."))
  (let ((target (or log handle)))
    (unless (or (typep target '<session-log>) (typep target '<session-handle>))
      (error 'invalid-task
             :reason (format nil "Task store target must be a log or handle, got ~S."
                             target)))
    (make-instance '<task-store> :target target)))

(defun task-store-log (store)
  "Return STORE's underlying session log or write handle."
  (check-type store <task-store>)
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
  (check-type store <task-store>)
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
  (check-type store <task-store>)
  (find task-id (%project-task-records (task-store-log store))
        :key #'task-id :test #'string=))

(defun task-store-tasks (store)
  "Return all current task records for STORE in creation order."
  (check-type store <task-store>)
  (%project-task-records (task-store-log store)))

(defun %task-ready-p (record records)
  (and (member (task-status record)
               '(:pending :in_progress :created :queued :assigned)
               :test #'eq)
       (every (lambda (dependency-id)
                (let ((dependency (find dependency-id records
                                        :key #'task-id :test #'string=)))
                  (and dependency (eq (task-status dependency) :completed))))
              (task-blocked-by record))))

(defun task-store-query (store &key status owner ready-only)
  "Query current tasks by STATUS, OWNER, and optional READY-ONLY predicate."
  (check-type store <task-store>)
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
RFC tasks require a <TASK-RESULT>; failed tasks require a structured error."
  (check-type store <task-store>)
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
                                 (task-result current)))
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
                   (not (member old-status '(:pending :in_progress) :test #'eq))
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
  "Complete TASK-ID with a <TASK-RESULT> (or string/plist coerced to one)."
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

;;; Model-facing task tools

(defun %parse-task-status-string (value)
  (when value
    (let* ((normalized (substitute #\_ #\- (string-upcase value)))
           (keyword (intern normalized :keyword)))
      (unless (member keyword +task-statuses+ :test #'eq)
        (%task-invalid (format nil "Unknown task status string ~S." value)))
      keyword)))

(defun task-tool-definitions ()
  "Return model tool definitions for creating, updating, and querying tasks."
  (list
   (make-tool-definition
    :id :task_create
    :description "Create task."
    :parameters
    (list (make-tool-parameter :name :id :type 'string :required-p t)
          (make-tool-parameter :name :title :type 'string :required-p t)
          (make-tool-parameter :name :description :type 'string :default "")
          (make-tool-parameter :name :blocked_by :type 'list :default nil)
          (make-tool-parameter :name :owner :type '(or null string) :default nil)
          (make-tool-parameter :name :write_scopes :type 'list :default nil)
          (make-tool-parameter :name :status :type '(or null string) :default nil)
          (make-tool-parameter :name :input :type t :default nil)
          (make-tool-parameter :name :assigned_agent_id :type t :default nil)
          (make-tool-parameter :name :parent_task_id :type '(or null string) :default nil)
          (make-tool-parameter :name :budget :type t :default nil)
          (make-tool-parameter :name :deadline :type '(or null real) :default nil)))
   (make-tool-definition
    :id :task_update
    :description "Update task lifecycle or fields."
    :parameters
    (list (make-tool-parameter :name :id :type 'string :required-p t)
          (make-tool-parameter :name :expected_revision :type 'integer :required-p t)
          (make-tool-parameter :name :title :type '(or null string) :default nil)
          (make-tool-parameter :name :description :type '(or null string) :default nil)
          (make-tool-parameter :name :status :type '(or null string) :default nil)
          (make-tool-parameter :name :blocked_by :type 'list :default nil)
          (make-tool-parameter :name :owner :type '(or null string) :default nil)
          (make-tool-parameter :name :write_scopes :type 'list :default nil)
          (make-tool-parameter :name :input :type t :default nil)
          (make-tool-parameter :name :assigned_agent_id :type t :default nil)
          (make-tool-parameter :name :parent_task_id :type '(or null string) :default nil)
          (make-tool-parameter :name :result :type t :default nil)
          (make-tool-parameter :name :error :type t :default nil)
          (make-tool-parameter :name :budget :type t :default nil)
          (make-tool-parameter :name :deadline :type '(or null real) :default nil)
          (make-tool-parameter :name :reason :type '(or null string) :default nil)))
   (make-tool-definition
    :id :task_query
    :description "Query tasks."
    :parameters
    (list (make-tool-parameter :name :status :type '(or null string) :default nil)
          (make-tool-parameter :name :owner :type '(or null string) :default nil)
          (make-tool-parameter :name :ready_only :type 'boolean :default nil)))))

(defun %render-task-line (record)
  (format nil "~A [~A] rev=~D owner=~A~@[ assigned=~A~] blockedBy=~{~A~^,~} scopes=~{~A~^,~}~@[ result=~A~] title=~A"
          (task-id record)
          (task-status record)
          (task-revision record)
          (or (task-owner record) "-")
          (task-assigned-agent-id record)
          (task-blocked-by record)
          (task-write-scopes record)
          (let ((result (task-result record)))
            (and result (task-result-status result)))
          (task-title record)))

(defun task-tool-handlers (store)
  "Return a tool-handler plist for task create/update/query over STORE."
  (check-type store <task-store>)
  (labels ((present-p (arguments key)
             (loop for (candidate nil) on arguments by #'cddr
                   thereis (eq candidate key))))
    (list
     :task_create
     (lambda (arguments execution-context)
       (declare (ignore execution-context))
       (let ((record
               (task-store-create
                store
                :id (getf arguments :id)
                :title (getf arguments :title)
                :description (or (getf arguments :description) "")
                :status (or (%parse-task-status-string (getf arguments :status nil))
                            :pending)
                :blocked-by (getf arguments :blocked_by nil)
                :owner (getf arguments :owner nil)
                :write-scopes (getf arguments :write_scopes nil)
                :input (getf arguments :input nil)
                :assigned-agent-id (getf arguments :assigned_agent_id nil)
                :parent-task-id (getf arguments :parent_task_id nil)
                :budget (getf arguments :budget nil)
                :deadline (getf arguments :deadline nil))))
         (%render-task-line record)))
     :task_update
     (lambda (arguments execution-context)
       (declare (ignore execution-context))
       (let ((update-args
               (list :expected-revision (getf arguments :expected_revision))))
         (when (getf arguments :title nil)
           (setf update-args (append update-args (list :title (getf arguments :title)))))
         (when (getf arguments :description nil)
           (setf update-args (append update-args
                                     (list :description (getf arguments :description)))))
         (when (getf arguments :status nil)
           (setf update-args (append update-args
                                     (list :status
                                           (%parse-task-status-string
                                            (getf arguments :status))))))
         (when (getf arguments :blocked_by nil)
           (setf update-args (append update-args
                                     (list :blocked-by (getf arguments :blocked_by)))))
         (when (getf arguments :owner nil)
           (setf update-args (append update-args
                                     (list :owner (getf arguments :owner)))))
         (when (getf arguments :write_scopes nil)
           (setf update-args (append update-args
                                     (list :write-scopes
                                           (getf arguments :write_scopes)))))
         (dolist (mapping '((:input . :input)
                            (:assigned_agent_id . :assigned-agent-id)
                            (:parent_task_id . :parent-task-id)
                            (:result . :result)
                            (:error . :error)
                            (:budget . :budget)
                            (:deadline . :deadline)
                            (:reason . :reason)))
           (let ((source (car mapping))
                 (target (cdr mapping)))
             (when (present-p arguments source)
               (setf update-args
                     (append update-args (list target (getf arguments source)))))))
         (%render-task-line
          (apply #'task-store-update store (getf arguments :id) update-args))))
   :task_query
   (lambda (arguments execution-context)
     (declare (ignore execution-context))
     (let ((records
             (task-store-query
              store
              :status (%parse-task-status-string (getf arguments :status nil))
              :owner (getf arguments :owner nil)
              :ready-only (getf arguments :ready_only nil))))
       (if (null records)
           "(no tasks)"
           (with-output-to-string (stream)
             (dolist (record records)
               (write-string (%render-task-line record) stream)
               (terpri stream)))))))))

(defun make-task-tool-executor (store)
  "Create a <TOOL-EXECUTOR> with the model task tools bound to STORE."
  (make-tool-executor :handlers (task-tool-handlers store)))
