(in-package #:ailh-orchestration)

;;; RFC-0003 durable task DAG records and task lifecycle

(defparameter +task-rfc-statuses+
  '(:created :queued :assigned :running :waiting :paused
    :completed :failed :cancelled :blocked)
  "Task states defined by RFC-0003 section 9.2.")

(defparameter +task-legacy-statuses+
  '(:pending :in-progress)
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
    (:pending :created :queued :assigned :in-progress :running :waiting :paused
              :completed :failed :cancelled :blocked)
    (:in-progress :running :waiting :paused :completed :failed :cancelled
                  :blocked))
  "Allowed task transitions; terminal states have no outgoing transitions.")

(defclass task-result ()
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

(defclass task-record ()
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
    ((typep budget 'orchestration-budget) (budget-data budget))
    ((%safe-data-p budget) (%copy-data budget))
    (t (%task-invalid
        (format nil "Task budget must be NIL, ORCHESTRATION-BUDGET, or safe data, got ~S."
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
  "Create a validated RFC-0003 TASK-RESULT."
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
  (make-instance 'task-result
                 :task-id (copy-seq task-id)
                 :status status
                 :content (%copy-data content)
                 :artifacts (%copy-data artifacts)
                 :metadata (%copy-data metadata)))

(defun task-result-content (result)
  "Return a fresh copy of RESULT's content."
  (check-type result task-result)
  (%copy-data (%task-result-content result)))

(defun task-result-artifacts (result)
  "Return a fresh copy of RESULT's artifacts."
  (check-type result task-result)
  (%copy-data (%task-result-artifacts result)))

(defun task-result-metadata (result)
  "Return a fresh copy of RESULT's metadata."
  (check-type result task-result)
  (%copy-data (%task-result-metadata result)))

(defun task-result-to-plist (result)
  "Serialize RESULT to a safe plist."
  (when result
    (check-type result task-result)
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
    ((typep value 'task-result)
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
        (format nil "Task result must be NIL, a string, plist, or TASK-RESULT, got ~S."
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
  "Create and validate a TASK-RECORD."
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
    (make-instance 'task-record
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
  (check-type task task-record)
  (task-status task))

(defun task-input (task)
  "Return a fresh copy of TASK's input payload."
  (check-type task task-record)
  (%copy-data (%task-input task)))

(defun task-assigned-agent-id (task)
  "Return TASK's assigned agent id, or NIL."
  (check-type task task-record)
  (let ((value (%task-assigned-agent-id task)))
    (if (stringp value) (copy-seq value) value)))

(defun task-result-of (task)
  "Return TASK's TASK-RESULT object, or NIL."
  (check-type task task-record)
  (%task-result task))

(defun task-error (task)
  "Return a fresh copy of TASK's structured error plist, or NIL."
  (check-type task task-record)
  (%copy-data (%task-error task)))

(defun task-budget (task)
  "Return a fresh copy of TASK's budget snapshot, or NIL."
  (check-type task task-record)
  (%copy-data (%task-budget task)))

(defun task-blocked-by (task)
  "Return a fresh copy of TASK's blockedBy task ids."
  (check-type task task-record)
  (copy-list (slot-value task 'blocked-by)))

(defun task-write-scopes (task)
  "Return a fresh copy of TASK's advisory write scopes."
  (check-type task task-record)
  (copy-list (slot-value task 'write-scopes)))

(defun task-metadata (task)
  "Return a fresh copy of TASK's metadata plist."
  (check-type task task-record)
  (copy-list (slot-value task 'metadata)))

(defun task-record-to-plist (task)
  "Serialize TASK to a safe plist."
  (check-type task task-record)
  (list :id (task-id task)
        :title (task-title task)
        :description (task-description task)
        :status (task-status task)
        :input (task-input task)
        :assigned-agent-id (task-assigned-agent-id task)
        :parent-task-id (task-parent-task-id task)
        :blocked-by (task-blocked-by task)
        :owner (task-owner task)
        :result (task-result-to-plist (task-result-of task))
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
