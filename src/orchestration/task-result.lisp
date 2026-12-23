(in-package #:ailh-orchestration)

;;; Task result model and plist codec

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
