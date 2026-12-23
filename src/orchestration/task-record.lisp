(in-package #:ailh-orchestration)

;;; Task record construction, accessors, and plist codec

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
