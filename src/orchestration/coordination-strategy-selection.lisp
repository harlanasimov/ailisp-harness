(in-package #:ailh-orchestration)

;;; Coordination member, task, and agent-selection helpers

(defun %coordination-member-list (context)
  (let ((raw (append (let ((members (getf context :members)))
                       (if members (if (%proper-list-p members)
                                       members
                                       (%coordination-invalid
                                        "Coordination :MEMBERS must be a proper list."))
                           nil))
                     (let ((agents (getf context :agents)))
                       (if agents (if (%proper-list-p agents)
                                      agents
                                      (%coordination-invalid
                                       "Coordination :AGENTS must be a proper list."))
                           nil))
                     (let ((ids (getf context :agent-ids)))
                       (if ids (if (%proper-list-p ids)
                                   ids
                                   (%coordination-invalid
                                    "Coordination :AGENT-IDS must be a proper list."))
                           nil))))
        (members '())
        (seen (make-hash-table :test #'equal)))
    (dolist (raw-member raw)
      (let* ((member (coordination-member-data raw-member))
             (id (getf member :agent-id)))
        (unless (nth-value 1 (gethash id seen))
          (setf (gethash id seen) t)
          (setf members (append members (list member))))))
    members))

(defun %coordination-task-plist-p (value)
  (and (%plist-p value)
       (some (lambda (key) (%plist-has-key-p value key))
             '(:id :task-id :title :description :input :prompt :agent-id
               :assigned-agent-id :required-capabilities :capabilities :role
               :type :task-type :priority :phase :blocked-by :metadata
               :parent-task-id :max-turns))))

(defun %coordination-task-id-p (value)
  (%coordination-id-p value))

(defun %coordination-normalize-task (task &key (index 1))
  (cond
    ((typep task 'task-record)
     (list :id (task-id task)
           :title (task-title task)
           :description (task-description task)
           :status (task-status task)
           :input (task-input task)
           :assigned-agent-id (task-assigned-agent-id task)
           :blocked-by (task-blocked-by task)
           :priority (getf (task-metadata task) :priority 0)
           :metadata (task-metadata task)))
    ((%plist-p task)
     (unless (%safe-data-p task)
       (%coordination-invalid "Coordination task plist must contain only safe Lisp data."))
     (let* ((plist (%copy-data task))
            (id (or (getf plist :id) (getf plist :task-id)
                    (format nil "coord-task-~D" index))))
       (%validate-coordination-id id "Coordination task id")
       (let ((title (getf plist :title nil))
             (input (if (%plist-has-key-p plist :input)
                        (getf plist :input)
                        (getf plist :prompt nil)))
             (required (or (getf plist :required-capabilities)
                           (getf plist :capabilities))))
         (unless (or (null title) (stringp title))
           (%coordination-invalid
            (format nil "Coordination task title must be a string, got ~S." title)))
         (unless (and (%proper-list-p required)
                      (every (lambda (capability)
                               (and capability (symbolp capability)))
                             required))
           (%coordination-invalid
            (format nil "Coordination task capabilities must be a symbol list, got ~S."
                    required)))
         (let ((normalized
                 (%coordination-plist-put
                  (%coordination-plist-put plist :id id)
                  :title (or title (format nil "Task ~A" id)))))
           (unless (%plist-has-key-p normalized :input)
             (setf normalized (%coordination-plist-put normalized :input input)))
           (when required
             (setf normalized (%coordination-plist-put normalized :required-capabilities required)))
           normalized))))
    ((%safe-data-p task)
     (list :id (format nil "coord-task-~D" index)
           :title (format nil "Task ~D" index)
           :input (%copy-data task)
           :metadata nil))
    (t
     (%coordination-invalid
      (format nil "Coordination task must be a TASK-RECORD, plist, or safe data, got ~S."
              task)))))

(defun %coordination-task-list (task context)
  (let ((tasks (getf context :tasks)))
    (cond
      (tasks
       (unless (%proper-list-p tasks)
         (%coordination-invalid "Coordination :TASKS must be a proper list."))
       (loop for item in tasks
             for index from 1
             collect (%coordination-normalize-task item :index index)))
      ((null task)
       (%coordination-invalid "Coordination requires a task or :TASKS context."))
      ((or (typep task 'task-record) (%coordination-task-plist-p task))
       (list (%coordination-normalize-task task :index 1)))
      ((and (%proper-list-p task) task
            (every (lambda (item)
                     (or (typep item 'task-record)
                         (%coordination-task-plist-p item)))
                   task))
       (loop for item in task
             for index from 1
             collect (%coordination-normalize-task item :index index)))
      (t
       (list (%coordination-normalize-task task :index 1))))))

(defun %coordination-plist-put (plist key value)
  (let ((copy (copy-list plist)))
    (let ((tail (loop for candidate on copy by #'cddr
                      when (eq (car candidate) key)
                        return candidate)))
      (if tail
          (progn (setf (cadr tail) value) copy)
          (append copy (list key value))))))

(defun %coordination-context-put (context key value)
  (let ((clean '()))
    (loop for (candidate nil) on context by #'cddr
          unless (eq candidate key)
            do (setf clean (append clean (list candidate (getf context candidate)))))
    (append (list key value) clean)))

(defun %coordination-agent-load (agent-id context)
  (let* ((loads (getf context :agent-loads))
         (base
           (cond
             ((null loads) 0)
             ((%plist-p loads)
              (let ((value (getf loads agent-id 0)))
                (if (realp value) value 0)))
             ((and (%proper-list-p loads)
                   (every #'consp loads))
              (let ((entry (find agent-id loads :key #'car :test #'equal)))
                (if (and entry (realp (cdr entry))) (cdr entry) 0)))
             ((hash-table-p loads)
              (multiple-value-bind (value found) (gethash agent-id loads)
                (if (and found (realp value)) value 0)))
             (t 0)))
         (feedback-load (%selection-agent-feedback-load context agent-id)))
    (max base feedback-load)))

(defun %coordination-agent-budget-exhausted-p (agent-id context)
  (or
   (%selection-agent-feedback-exhausted-p context agent-id)
   (let ((budgets (getf context :agent-budgets)))
     (cond
       ((null budgets) nil)
       ((%plist-p budgets)
        (let ((budget (getf budgets agent-id)))
          (cond
            ((realp budget) (<= budget 0))
            ((%plist-p budget)
             (let ((remaining (getf budget :remaining)))
               (and (realp remaining) (<= remaining 0))))
            (t nil))))
       ((and (%proper-list-p budgets) (every #'consp budgets))
        (let ((entry (find agent-id budgets :key #'car :test #'equal)))
          (and entry (realp (cdr entry)) (<= (cdr entry) 0))))
       ((hash-table-p budgets)
        (multiple-value-bind (budget found) (gethash agent-id budgets)
          (cond
            ((not found) nil)
            ((realp budget) (<= budget 0))
            ((%plist-p budget)
             (let ((remaining (getf budget :remaining)))
               (and (realp remaining) (<= remaining 0))))
            (t nil))))
       (t nil)))))

(defun %coordination-member-assignable-p (member task context)
  (let* ((agent-id (getf member :agent-id))
         (policy (or (getf context :strategy-policy) '()))
         (assignment-policy (getf member :task-assignment-policy))
         (required-capabilities (getf task :required-capabilities))
         (capabilities (getf member :allowed-capabilities))
         (restricted (getf member :capabilities-restricted-p))
         (required-role (getf task :role))
         (task-type (or (getf task :type) (getf task :task-type)))
         (allowed-ids (or (getf context :allowed-agent-ids)
                          (getf policy :allowed-agent-ids)))
         (denied-ids (or (getf context :denied-agent-ids)
                         (getf policy :denied-agent-ids)))
         (availability (getf context :agent-availability)))
    (and
     (or (null allowed-ids)
         (member agent-id allowed-ids :test #'equal))
     (not (member agent-id denied-ids :test #'equal))
     (not (and (%plist-p availability)
               (%plist-has-key-p availability agent-id)
               (null (getf availability agent-id))))
     (not (%coordination-agent-budget-exhausted-p agent-id context))
     (or (null required-capabilities)
         (and (or restricted (not (null capabilities)))
              (every (lambda (capability)
                       (member capability capabilities :test #'eq))
                     required-capabilities)))
     (or (null required-role)
         (eq required-role (getf member :role)))
     (or (null task-type)
         (let ((supported (getf member :supported-tasks)))
           (or (null supported)
               (member task-type supported :test #'eq))))
     (or (null assignment-policy)
         (and (not (and (%plist-has-key-p assignment-policy :enabled)
                        (null (getf assignment-policy :enabled))))
              (let ((types (getf assignment-policy :allowed-task-types)))
                (or (null types)
                    (null task-type)
                    (member task-type types :test #'eq)))
              (let ((max-tasks (getf assignment-policy :max-tasks)))
                (or (null max-tasks)
                    (and (realp max-tasks)
                         (<= (%coordination-agent-load agent-id context) max-tasks)))))))))

(defun %coordination-select-agent (strategy task members context)
  (declare (ignore strategy))
  (%selection-assert-budget-available context)
  (let* ((explicit (or (getf task :agent-id) (getf task :assigned-agent-id)))
         (security-manager (%selection-context-security-manager context))
         (principal (%selection-context-principal context))
         (task-id (getf task :id)))
    (when explicit
      (%validate-coordination-id explicit "Coordination task agent-id")
      (when members
        (let ((member (find explicit members
                            :key (lambda (item) (getf item :agent-id))
                            :test #'equal)))
          (unless member
            (%coordination-invalid
             (format nil "Agent ~S is not a member of the coordination group." explicit)))
          (when (%selection-agent-feedback-exhausted-p context explicit)
            (error 'agent-selection-denied
                   :reason (format nil "Agent ~S exhausted its execution budget feedback."
                                   explicit)
                   :agent-id explicit
                   :task-id task-id
                   :denied-agent-ids (list explicit)))
          (unless (%coordination-member-assignable-p member task context)
            (%coordination-invalid
             (format nil "Agent ~S is not allowed or capable for task ~S."
                     explicit task-id)))))
      (let ((decision (authorize-agent-selection
                       explicit task
                       :security-manager security-manager
                       :principal principal
                       :context context)))
        (return-from %coordination-select-agent (values explicit decision))))
    (let ((candidates (remove-if-not (lambda (member)
                                       (%coordination-member-assignable-p
                                        member task context))
                                     members)))
      (unless candidates
        (if (and members
                 (every (lambda (member)
                          (%selection-agent-feedback-exhausted-p
                           context (getf member :agent-id)))
                        members))
            (error 'agent-selection-denied
                   :reason "All candidate agents exhausted their execution budgets."
                   :task-id task-id
                   :denied-agent-ids (mapcar (lambda (member)
                                               (getf member :agent-id))
                                             members))
            (%coordination-invalid
             (format nil "No capable agent found for task ~S." task-id))))
      (let ((allowed '())
            (denied '())
            (denied-decision nil))
        (dolist (candidate candidates)
          (let ((agent-id (getf candidate :agent-id)))
            (handler-case
                (let ((decision (authorize-agent-selection
                                 agent-id task
                                 :security-manager security-manager
                                 :principal principal
                                 :context context)))
                  (setf allowed (append allowed (list (cons candidate decision)))))
              (agent-selection-denied (condition)
                (setf denied (append denied (list agent-id)))
                (unless denied-decision
                  (setf denied-decision
                        (agent-selection-denied-decision condition)))))))
        (unless allowed
          (if denied
              (error 'agent-selection-denied
                     :reason (or (and denied-decision
                                      (policy-decision-reason denied-decision))
                                 "Security policy denied all capable candidate agents.")
                     :task-id task-id
                     :decision denied-decision
                     :denied-agent-ids denied)
              (%coordination-invalid
               (format nil "No eligible agent found for task ~S." task-id))))
        (let* ((best-entry (first allowed))
               (best (car best-entry))
               (best-load (%coordination-agent-load
                           (getf (car best-entry) :agent-id) context)))
          (dolist (entry (rest allowed))
            (let ((load (%coordination-agent-load
                         (getf (car entry) :agent-id) context)))
              (when (< load best-load)
                (setf best-entry entry
                      best (car entry)
                      best-load load))))
          (values (getf best :agent-id) (cdr best-entry)))))))
