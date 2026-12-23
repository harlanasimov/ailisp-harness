(in-package #:ailh-orchestration)

;;; Durable blackboard projection and restore

;;; Durable projection and restore

(defun blackboard-to-plist (board)
  "Serialize BOARD into a portable plist including current artifacts and version history."
  (check-type board blackboard)
  (with-lock ((%blackboard-lock board))
    (let ((artifacts
            (mapcar (lambda (id)
                      (shared-artifact-to-plist
                       (gethash id (%blackboard-artifact-table board))))
                    (%blackboard-order board)))
          (history
            (loop for id in (%blackboard-order board)
                  append (mapcar #'shared-artifact-to-plist
                                 (gethash id (%blackboard-history-table board))))))
      (list :id (blackboard-id board)
            :default-access-policy (%copy-data (%blackboard-default-access-policy board))
            :metadata (%copy-data (%blackboard-metadata board))
            :artifacts artifacts
            :history history))))

(defun blackboard-from-plist (plist &key target)
  "Restore a BLACKBOARD from portable PLIST, preserving artifact version history."
  (unless (%plist-p plist)
    (%blackboard-invalid
     (format nil "Blackboard data must be a plist, got ~S." plist)))
  (let* ((board (make-blackboard
                 :id (getf plist :id)
                 :default-access-policy (getf plist :default-access-policy :group)
                 :metadata (getf plist :metadata nil)
                 :target target))
         (history-data (or (getf plist :history)
                           (getf plist :artifacts)
                           nil))
         (current-data (or (getf plist :artifacts) nil)))
    (unless (%proper-list-p history-data)
      (%blackboard-invalid "Blackboard data :history must be a proper list."))
    (let ((history-table (make-hash-table :test #'equal))
          (current-table (make-hash-table :test #'equal))
          (order '()))
      (dolist (artifact-plist history-data)
        (let ((artifact (shared-artifact-from-plist artifact-plist))
              (id (getf artifact-plist :id)))
          (unless (member id order :test #'equal)
            (setf order (append order (list id))))
          (setf (gethash id history-table)
                (append (gethash id history-table)
                        (list artifact)))))
      (dolist (history (loop for id in order
                             collect (stable-sort (copy-list (gethash id history-table))
                                                  #'< :key #'shared-artifact-version)))
        (let ((id (shared-artifact-id (first history))))
          (setf (gethash id history-table) history)
          (setf (gethash id current-table) (first (last history)))))
      (dolist (artifact-plist current-data)
        (let* ((artifact (shared-artifact-from-plist artifact-plist))
               (id (shared-artifact-id artifact)))
          (unless (member id order :test #'equal)
            (setf order (append order (list id))))
          (setf (gethash id current-table) artifact)
          (unless (gethash id history-table)
            (setf (gethash id history-table) (list artifact)))))
      (with-lock ((%blackboard-lock board))
        (setf (slot-value board 'artifacts) current-table
              (slot-value board 'history) history-table
              (%blackboard-order board) order)))
    board))

(defun project-blackboards (target)
  "Project durable blackboards and version histories from TARGET extension events."
  (let ((boards (make-hash-table :test #'equal))
        (board-order '()))
    (dolist (event (%extension-events target :kind :blackboard))
      (let* ((data (%copy-extension-data event))
             (board-id (getf data :board-id))
             (action (getf data :action))
             (artifact-data (getf data :artifact))
             (board-meta (getf data :board)))
        (when board-id
          (unless (nth-value 1 (gethash board-id boards))
            (setf board-order (append board-order (list board-id)))
            (setf (gethash board-id boards)
                  (list :id board-id
                        :default-access-policy
                        (or (getf board-meta :default-access-policy) :group)
                        :metadata (or (getf board-meta :metadata) nil)
                        :artifact-order '()
                        :artifacts (make-hash-table :test #'equal)
                        :history '())))
          (let ((state (gethash board-id boards)))
            (when board-meta
              (setf (getf state :default-access-policy)
                    (or (getf board-meta :default-access-policy)
                        (getf state :default-access-policy))
                    (getf state :metadata)
                    (or (getf board-meta :metadata)
                        (getf state :metadata))))
            (when (and (%plist-p artifact-data) (getf artifact-data :id))
              (let* ((artifact-id (getf artifact-data :id))
                     (snapshot (%copy-data artifact-data)))
                (unless (member artifact-id (getf state :artifact-order)
                                :test #'equal)
                  (setf (getf state :artifact-order)
                        (append (getf state :artifact-order)
                                (list artifact-id))))
                (setf (gethash artifact-id (getf state :artifacts)) snapshot)
                (setf (getf state :history)
                      (append (getf state :history) (list snapshot)))))
            (when action
              (setf (getf state :last-action) action))
            (setf (gethash board-id boards) state)))))
    (mapcar
     (lambda (board-id)
       (let* ((state (gethash board-id boards))
              (artifacts
                (mapcar (lambda (artifact-id)
                          (gethash artifact-id (getf state :artifacts)))
                        (getf state :artifact-order))))
         (list :id board-id
               :default-access-policy (getf state :default-access-policy)
               :metadata (%copy-data (getf state :metadata))
               :artifacts artifacts
               :history (getf state :history))))
     board-order)))

(defun project-blackboard (target board-id)
  "Project a durable blackboard plist for BOARD-ID, or NIL."
  (%validate-blackboard-id board-id "Blackboard id")
  (find board-id (project-blackboards target)
        :key (lambda (board) (getf board :id))
        :test #'equal))

(defun restore-blackboard (target board-id)
  "Restore BOARD-ID from TARGET extension events, retaining the audit target for future updates."
  (let ((data (project-blackboard target board-id)))
    (unless data
      (%blackboard-invalid
       (format nil "No durable blackboard data for ~S." board-id)))
    (blackboard-from-plist data :target target)))

(defun restore-blackboards (target)
  "Restore all projected blackboards from TARGET."
  (mapcar (lambda (data)
            (blackboard-from-plist data :target target))
          (project-blackboards target)))
