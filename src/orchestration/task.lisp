(in-package #:ailh-orchestration)

;;; RFC-0003 durable task DAG records and task lifecycle

(defparameter +task-rfc-statuses+
  '(:created :queued :assigned :running :waiting :paused
    :completed :failed :cancelled :blocked)
  "Task states defined by RFC-0003 section 9.2.")

(defparameter +task-legacy-statuses+
  '(:pending :in-progress)
  "V1 task-status aliases retained for persisted task-data compatibility.

These names are data-format compatibility only, not an architectural plugin
fallback.")

(defparameter +task-statuses+
  (append +task-rfc-statuses+ +task-legacy-statuses+)
  "All accepted task states, including persisted v1 compatibility aliases.")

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
    ;; Persisted v1 task-status compatibility transitions.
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
