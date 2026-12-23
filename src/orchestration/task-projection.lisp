(in-package #:ailh-orchestration)

;;; Task DAG projection helpers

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
  "Project TARGET (SESSION-LOG or SESSION-HANDLE) into current task records."
  (unless (or (typep target 'session-log) (typep target 'session-handle))
    (error 'invalid-orchestration-target
           :reason (format nil "Expected a SESSION-LOG or SESSION-HANDLE, got ~S."
                           target)))
  (%project-task-records target))

(defun task-projection (target)
  "Return a deterministic list of task record plists from TARGET."
  (mapcar #'task-record-to-plist (project-tasks target)))
