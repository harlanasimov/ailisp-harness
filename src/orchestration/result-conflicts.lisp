(in-package #:ailh-orchestration)

;;; RFC-0005 result conflict detection and resolution

(defun %agent-result-priority (result)
  (let ((priority (getf (agent-result-metadata result) :priority)))
    (if (realp priority) priority 0)))

(defun %agent-result-evidence-score (result)
  (let* ((metadata (agent-result-metadata result))
         (provenance (agent-result-provenance result))
         (metadata-score (getf metadata :evidence-score))
         (provenance-score (getf provenance :evidence-score))
         (evidence (getf provenance :evidence)))
    (cond
      ((realp metadata-score) metadata-score)
      ((realp provenance-score) provenance-score)
      ((%proper-list-p evidence) (length evidence))
      (t (let ((confidence (agent-result-confidence result)))
           (if (realp confidence) confidence 0))))))

(defun %completed-agent-results (results)
  (remove-if-not #'agent-result-completed-p results))

(defun %agent-results-by-task (results)
  "Return (values ordered-task-ids table) grouping RESULTS by task-id."
  (let ((table (make-hash-table :test #'equal))
        (order '()))
    (dolist (result results)
      (let ((task-id (agent-result-task-id result)))
        (unless (nth-value 1 (gethash task-id table))
          (setf order (append order (list task-id))))
        (let ((existing (gethash task-id table)))
          (setf (gethash task-id table)
                (append existing (list result))))))
    (values order table)))

(defun %result-output-groups (results)
  (let ((table (make-hash-table :test #'equal))
        (order '()))
    (dolist (result results)
      (let* ((output (agent-result-output result))
             (digest (%orchestration-digest output)))
        (unless (nth-value 1 (gethash digest table))
          (setf order (append order (list digest))))
        (let ((existing (gethash digest table)))
          (setf (gethash digest table)
                (append existing (list result))))))
    (values order table)))

(defun %results-conflicts (results)
  (multiple-value-bind (task-ids by-task) (%agent-results-by-task results)
    (let ((conflicts '()))
      (dolist (task-id task-ids)
        (let* ((task-results (gethash task-id by-task))
               (completed (%completed-agent-results task-results)))
          (when (> (length completed) 1)
            (multiple-value-bind (digests by-digest)
                (%result-output-groups completed)
              (when (> (length digests) 1)
                (let ((groups
                        (mapcar
                         (lambda (digest)
                           (let ((group (gethash digest by-digest)))
                             (list :digest digest
                                   :output (agent-result-output (first group))
                                   :result-ids (mapcar #'agent-result-id group)
                                   :agent-ids (mapcar #'agent-result-agent-id group))))
                         digests)))
                  (setf conflicts
                        (append conflicts
                                (list (list :task-id task-id
                                            :result-ids
                                            (mapcar #'agent-result-id completed)
                                            :agent-ids
                                            (mapcar #'agent-result-agent-id completed)
                                            :outputs groups))))))))))
      conflicts)))

(defun results-conflict-p (results)
  "Return true when completed results for the same task disagree."
  (validate-agent-results results :require-complete-p nil)
  (not (null (%results-conflicts results))))

(defun %conflict-task-ids (conflicts)
  (mapcar (lambda (conflict) (getf conflict :task-id)) conflicts))

(defun %selection-entry (result)
  (list :task-id (agent-result-task-id result)
        :result-id (agent-result-id result)
        :agent-id (agent-result-agent-id result)
        :output (agent-result-output result)))

(defun %find-result-by-id (id results)
  (find id results :key #'agent-result-id :test #'equal))

(defun %normalize-conflict-selections (selection conflicts results)
  "Normalize reviewer/approver/custom SELECTION into selection entries."
  (let ((conflict-task-ids (%conflict-task-ids conflicts))
        (entries '()))
    (labels ((add-result (result)
               (when (typep result 'agent-result)
                 (unless (member (agent-result-task-id result)
                                 conflict-task-ids :test #'equal)
                   (%agent-result-invalid
                    (format nil "Selected result task ~S is not conflicted."
                            (agent-result-task-id result))))
                 (unless (member (agent-result-id result) results
                                 :key #'agent-result-id :test #'equal)
                   (%agent-result-invalid
                    (format nil "Selected result ~S is not part of the result set."
                            (agent-result-id result))))
                 (push (%selection-entry result) entries)))
             (add-id (id)
               (let ((result (%find-result-by-id id results)))
                 (unless result
                   (%agent-result-invalid
                    (format nil "Unknown selected result id ~S." id)))
                 (add-result result)))
             (add-plist (plist)
               (cond
                 ((and (%plist-p plist)
                       (%plist-has-key-p plist :approved)
                       (not (getf plist :approved))
                       (null (getf plist :selections)))
                  nil)
                 ((and (%plist-p plist) (%plist-has-key-p plist :selections))
                  (dolist (item (getf plist :selections))
                    (add-plist item)))
                 ((and (%plist-p plist) (getf plist :result-id))
                  (add-id (getf plist :result-id)))
                 ((and (%plist-p plist) (getf plist :result))
                  (add-plist (getf plist :result)))
                 (t nil))))
      (cond
        ((null selection) nil)
        ((typep selection 'agent-result) (add-result selection))
        ((or (stringp selection) (and selection (symbolp selection)))
         (add-id selection))
        ((%plist-p selection)
         (if (or (getf selection :result-id) (getf selection :selections)
                 (%plist-has-key-p selection :approved))
             (add-plist selection)
             nil))
        ((%proper-list-p selection)
         (dolist (item selection)
           (cond
             ((typep item 'agent-result) (add-result item))
             ((or (stringp item) (and item (symbolp item))) (add-id item))
             ((%plist-p item) (add-plist item)))))
        (t (%agent-result-invalid
            (format nil "Unsupported conflict selection ~S." selection)))))
    (nreverse entries)))

(defun %selections-complete-p (selections conflicts)
  (every (lambda (conflict)
           (some (lambda (selection)
                   (equal (getf selection :task-id) (getf conflict :task-id)))
                 selections))
         conflicts))

(defun %resolve-by-priority (conflicts results)
  (let ((selections '()))
    (dolist (conflict conflicts)
      (let* ((task-id (getf conflict :task-id))
             (candidates
               (remove-if-not (lambda (result)
                                (and (equal (agent-result-task-id result) task-id)
                                     (agent-result-completed-p result)))
                              results))
             (best (first candidates)))
        (dolist (candidate (rest candidates))
          (when (> (%agent-result-priority candidate)
                   (%agent-result-priority best))
            (setf best candidate)))
        (when best
          (push (%selection-entry best) selections))))
    (nreverse selections)))

(defun %resolve-by-evidence (conflicts results)
  (let ((selections '())
        (all-resolved t))
    (dolist (conflict conflicts)
      (let* ((task-id (getf conflict :task-id))
             (candidates
               (remove-if-not (lambda (result)
                                (and (equal (agent-result-task-id result) task-id)
                                     (agent-result-completed-p result)))
                              results))
             (scored (mapcar (lambda (result)
                               (cons (%agent-result-evidence-score result) result))
                             candidates))
             (max-score nil))
        (dolist (entry scored)
          (when (or (null max-score) (> (car entry) max-score))
            (setf max-score (car entry))))
        (if max-score
            (let ((top (remove-if-not (lambda (entry) (= (car entry) max-score))
                                      scored)))
              (if (= (length top) 1)
                  (push (%selection-entry (cdr (first top))) selections)
                  (setf all-resolved nil)))
            (setf all-resolved nil))))
    (values (nreverse selections) all-resolved)))

(defun %resolve-by-vote (conflicts results)
  (let ((selections '())
        (all-resolved t))
    (dolist (conflict conflicts)
      (let* ((task-id (getf conflict :task-id))
             (completed
               (remove-if-not (lambda (result)
                                (and (equal (agent-result-task-id result) task-id)
                                     (agent-result-completed-p result)))
                              results))
             (counts (make-hash-table :test #'equal))
             (order '())
             (first-by-digest (make-hash-table :test #'equal)))
        (dolist (result completed)
          (let* ((digest (%orchestration-digest (agent-result-output result)))
                 (count (gethash digest counts 0)))
            (unless (nth-value 1 (gethash digest first-by-digest))
              (setf order (append order (list digest)))
              (setf (gethash digest first-by-digest) result))
            (setf (gethash digest counts) (1+ count))))
        (let* ((total (length completed))
               (majority (find-if (lambda (digest)
                                    (> (gethash digest counts) (/ total 2)))
                                  order)))
          (if (and total majority (> total 0))
              (push (%selection-entry (gethash majority first-by-digest)) selections)
              (setf all-resolved nil)))))
    (values (nreverse selections) all-resolved)))

(defun resolve-result-conflicts (results &key (policy :conflict-report) context)
  "Resolve conflicting outputs among RESULTS under POLICY.

Returns a plist with :STATUS (:CONSISTENT, :RESOLVED, :UNRESOLVED,
:REQUIRES-REVIEWER, or :REQUIRES-HUMAN-APPROVAL), :CONFLICTS, :SELECTIONS,
:RRESOLUTION, :SELECTED-RESULTS, and approval/reviewer flags."
  (validate-agent-results results :require-complete-p nil)
  (let* ((effective-policy
           (if (and (%plist-p policy) (getf policy :policy))
               (getf policy :policy)
               policy))
         (conflicts (%results-conflicts results)))
    (if (null conflicts)
        (list :status :consistent
              :policy effective-policy
              :resolution :none
              :conflicts nil
              :selections nil
              :selected-results nil
              :requires-human-approval-p nil
              :requires-reviewer-p nil)
        (cond
          ((eq effective-policy :conflict-report)
           (list :status :unresolved
                 :policy effective-policy
                 :resolution :conflict-report
                 :conflicts conflicts
                 :selections nil
                 :selected-results nil
                 :requires-human-approval-p nil
                 :requires-reviewer-p nil))
          ((eq effective-policy :fail)
           (error 'aggregation-conflict :conflicts conflicts))
          ((eq effective-policy :priority)
           (let ((selections (%resolve-by-priority conflicts results)))
             (list :status :resolved
                   :policy effective-policy
                   :resolution :priority
                   :conflicts conflicts
                   :selections selections
                   :selected-results
                   (mapcar (lambda (selection)
                             (%find-result-by-id (getf selection :result-id) results))
                           selections)
                   :requires-human-approval-p nil
                   :requires-reviewer-p nil)))
          ((eq effective-policy :evidence)
           (multiple-value-bind (selections complete)
               (%resolve-by-evidence conflicts results)
             (list :status (if complete :resolved :unresolved)
                   :policy effective-policy
                   :resolution :evidence
                   :conflicts conflicts
                   :selections (if complete selections nil)
                   :selected-results
                   (if complete
                       (mapcar (lambda (selection)
                                 (%find-result-by-id (getf selection :result-id) results))
                               selections)
                       nil)
                   :requires-human-approval-p nil
                   :requires-reviewer-p nil)))
          ((eq effective-policy :vote)
           (multiple-value-bind (selections complete)
               (%resolve-by-vote conflicts results)
             (list :status (if complete :resolved :unresolved)
                   :policy effective-policy
                   :resolution :vote
                   :warning "Voting is not authoritative for factual claims."
                   :conflicts conflicts
                   :selections (if complete selections nil)
                   :selected-results
                   (if complete
                       (mapcar (lambda (selection)
                                 (%find-result-by-id (getf selection :result-id) results))
                               selections)
                       nil)
                   :requires-human-approval-p nil
                   :requires-reviewer-p nil)))
          ((member effective-policy '(:merge :structured-merge) :test #'eq)
           (list :status :resolved
                 :policy effective-policy
                 :resolution :structured-merge
                 :conflicts conflicts
                 :selections nil
                 :selected-results nil
                 :requires-human-approval-p nil
                 :requires-reviewer-p nil))
          ((eq effective-policy :consensus)
           (list :status :unresolved
                 :policy effective-policy
                 :resolution :consensus
                 :conflicts conflicts
                 :selections nil
                 :selected-results nil
                 :requires-human-approval-p nil
                 :requires-reviewer-p nil))
          ((member effective-policy '(:reviewer :reviewer-approval) :test #'eq)
           (let ((callback (or (getf context :reviewer)
                               (getf context :reviewer-callback))))
             (if (null callback)
                 (list :status :requires-reviewer
                       :policy effective-policy
                       :resolution :reviewer
                       :conflicts conflicts
                       :selections nil
                       :selected-results nil
                       :requires-human-approval-p nil
                       :requires-reviewer-p t)
                 (let* ((selection (funcall callback conflicts results context))
                        (selections (%normalize-conflict-selections
                                     selection conflicts results))
                        (complete (%selections-complete-p selections conflicts)))
                   (list :status (if complete :resolved :unresolved)
                         :policy effective-policy
                         :resolution :reviewer
                         :conflicts conflicts
                         :selections (if complete selections nil)
                         :selected-results
                         (if complete
                             (mapcar (lambda (entry)
                                       (%find-result-by-id
                                        (getf entry :result-id) results))
                                     selections)
                             nil)
                         :requires-human-approval-p nil
                         :requires-reviewer-p (not complete))))))
          ((member effective-policy '(:human-approval :human) :test #'eq)
           (let ((callback (or (getf context :human-approval)
                               (getf context :human-approval-callback))))
             (if (null callback)
                 (list :status :requires-human-approval
                       :policy effective-policy
                       :resolution :human-approval
                       :conflicts conflicts
                       :selections nil
                       :selected-results nil
                       :requires-human-approval-p t
                       :requires-reviewer-p nil)
                 (let* ((selection (funcall callback conflicts results context))
                        (selections (%normalize-conflict-selections
                                     selection conflicts results))
                        (complete (%selections-complete-p selections conflicts)))
                   (list :status (if complete :resolved :requires-human-approval)
                         :policy effective-policy
                         :resolution :human-approval
                         :conflicts conflicts
                         :selections (if complete selections nil)
                         :selected-results
                         (if complete
                             (mapcar (lambda (entry)
                                       (%find-result-by-id
                                        (getf entry :result-id) results))
                                     selections)
                             nil)
                         :requires-human-approval-p (not complete)
                         :requires-reviewer-p nil)))))
          ((functionp effective-policy)
           (let* ((selection (funcall effective-policy conflicts results context))
                  (selections (%normalize-conflict-selections
                               selection conflicts results))
                  (complete (%selections-complete-p selections conflicts)))
             (list :status (if complete :resolved :unresolved)
                   :policy :custom
                   :resolution :custom
                   :conflicts conflicts
                   :selections (if complete selections nil)
                   :selected-results
                   (if complete
                       (mapcar (lambda (entry)
                                 (%find-result-by-id
                                  (getf entry :result-id) results))
                               selections)
                       nil)
                   :requires-human-approval-p nil
                   :requires-reviewer-p nil)))
          (t
           (error 'invalid-coordination
                  :reason (format nil "Unknown conflict resolution policy ~S."
                                  effective-policy)))))))

(defun %resolution-summary (resolution)
  (list :status (getf resolution :status)
        :policy (getf resolution :policy)
        :resolution (getf resolution :resolution)
        :conflicts (getf resolution :conflicts)
        :selections (getf resolution :selections)
        :requires-human-approval-p (getf resolution :requires-human-approval-p)
        :requires-reviewer-p (getf resolution :requires-reviewer-p)
        :warning (getf resolution :warning)))
