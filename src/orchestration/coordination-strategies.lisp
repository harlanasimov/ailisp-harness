(in-package #:ailh-orchestration)

;;; Sequential, parallel, hierarchical, and supervisor-worker strategies

(defmethod plan-coordination ((strategy sequential-coordination-strategy) task context)
  (let ((assignments (%coordination-build-assignments
                      strategy task context :phase :execute)))
    (%coordination-plan strategy :sequential assignments)))

(defmethod dispatch-coordination ((strategy sequential-coordination-strategy) plan context)
  (%coordination-dispatch-sequential-plan
   plan context
   :stop-on-error (%coordination-stop-on-error-p strategy context t)))

;;; Parallel strategy

(defmethod plan-coordination ((strategy parallel-coordination-strategy) task context)
  (let* ((assignments (%coordination-build-assignments
                       strategy task context :phase :execute))
         (max-concurrency (%coordination-max-concurrency
                           strategy context 2)))
    (%coordination-plan strategy :parallel assignments
                        :extra (list :max-concurrency max-concurrency))))

(defmethod dispatch-coordination ((strategy parallel-coordination-strategy) plan context)
  (let ((max-concurrency (or (getf plan :max-concurrency)
                             (%coordination-max-concurrency strategy context 2))))
    (%coordination-dispatch-parallel-plan plan context max-concurrency)))

;;; Hierarchical strategy

(defun %coordination-hierarchy-parent-map (hierarchy)
  (when hierarchy
    (unless (%plist-p hierarchy)
      (%coordination-invalid "Coordination :HIERARCHY must be a plist mapping leads to workers."))
    (let ((map (make-hash-table :test #'equal)))
      (loop for (lead workers) on hierarchy by #'cddr
            do (%validate-coordination-id lead "Hierarchy lead id")
               (unless (and (%proper-list-p workers)
                            (every #'%coordination-id-p workers))
                 (%coordination-invalid
                  (format nil "Hierarchy workers for ~S must be a list of ids." lead)))
               (dolist (worker workers)
                 (setf (gethash worker map) lead)))
      map)))

(defun %coordination-sort-assignments (assignments key-function)
  (stable-sort (copy-list assignments)
               (lambda (left right)
                 (< (funcall key-function left) (funcall key-function right)))))

(defmethod plan-coordination ((strategy hierarchical-coordination-strategy) task context)
  (let* ((assignments (%coordination-build-assignments
                       strategy task context :phase :execute))
         (hierarchy (getf context :hierarchy))
         (parent-map (%coordination-hierarchy-parent-map hierarchy))
         (coordinator (getf context :coordinator nil))
         (enriched
           (mapcar
            (lambda (assignment)
              (let ((agent-id (getf assignment :agent-id)))
                (%coordination-plist-put
                 (%coordination-plist-put
                  assignment
                  :parent-agent-id
                  (or (gethash agent-id parent-map) coordinator))
                 :level
                 (cond
                   ((equal agent-id coordinator) 0)
                   ((or (eq (getf assignment :role) :coordinator)
                        (eq (getf assignment :role) :lead))
                    1)
                   (t 2)))))
            assignments))
         (ordered (%coordination-sort-assignments
                   enriched (lambda (assignment) (getf assignment :level)))))
    (%coordination-plan strategy :hierarchical ordered
                        :extra (list :hierarchy (and hierarchy (%copy-data hierarchy))
                                     :coordinator coordinator))))

(defmethod dispatch-coordination ((strategy hierarchical-coordination-strategy)
                                  plan context)
  (%coordination-dispatch-sequential-plan
   plan context
   :stop-on-error (%coordination-stop-on-error-p strategy context t)))

;;; Supervisor-worker strategy

(defun %coordination-worker-members (context)
  (let* ((all (%coordination-member-list context))
         (workers
           (remove-if (lambda (member)
                        (member (getf member :role)
                                '(:supervisor :coordinator :reviewer :judge :lead)
                                :test #'eq))
                      all)))
    (or workers all)))

(defun %coordination-supervisor-id (context)
  (or (getf context :supervisor)
      (getf context :coordinator)
      (let ((members (%coordination-member-list context)))
        (loop for member in members
              when (member (getf member :role)
                           '(:supervisor :coordinator) :test #'eq)
                return (getf member :agent-id)))))

(defmethod plan-coordination ((strategy supervisor-worker-coordination-strategy)
                              task context)
  (let* ((workers (%coordination-worker-members context))
         (assignments (%coordination-build-assignments
                       strategy task context
                       :members workers
                       :members-supplied-p t
                       :phase :execute
                       :assignment-prefix "worker"))
         (supervisor (%coordination-supervisor-id context)))
    (%coordination-plan strategy :supervisor-worker assignments
                        :extra (list :supervisor-id supervisor
                                     :supervisor-decisions nil))))

(defun %coordination-alternate-worker (assignment context)
  (let* ((members (%coordination-worker-members context))
         (task (getf assignment :task))
         (current (getf assignment :agent-id)))
    (loop for member in members
          for agent-id = (getf member :agent-id)
          when (and (not (equal agent-id current))
                    (%coordination-member-assignable-p member task context))
            return agent-id)))

(defmethod dispatch-coordination ((strategy supervisor-worker-coordination-strategy)
                                  plan context)
  (let* ((policy (coordination-strategy-policy strategy))
         (reassign (if (%plist-has-key-p policy :reassign-failed-p)
                       (getf policy :reassign-failed-p)
                       t))
         (results '())
         (decisions '())
         (remaining (copy-list (getf plan :assignments)))
         (skipped '()))
    (loop while remaining
          do (let* ((assignment (pop remaining))
                    (result (%coordination-run-assignment assignment context (reverse results))))
               (when (and reassign
                          (not (agent-result-completed-p result)))
                 (let ((alternate (%coordination-alternate-worker assignment context)))
                   (when alternate
                     (let* ((old-agent (getf assignment :agent-id))
                            (retried-assignment
                              (%coordination-plist-put assignment :agent-id alternate))
                            (retry-result
                              (%coordination-run-assignment
                               retried-assignment context (reverse results))))
                       (setf decisions
                             (append decisions
                                     (list (list :action :reassign
                                                 :task-id (getf assignment :task-id)
                                                 :from old-agent
                                                 :to alternate
                                                 :reason (getf (agent-result-metadata result)
                                                               :error-type)))))
                       (setf result retry-result)))))
               (setf results (append results (list result)))))
    (%coordination-plan-with-results
     (%coordination-set-plan-key plan :supervisor-decisions decisions)
     results :skipped skipped)))
