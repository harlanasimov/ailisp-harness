(in-package #:ailh-orchestration)

;;; RFC-0005 result aggregation

(defun %merge-plist-values (left right)
  (let ((result (copy-list left)))
    (loop for (key value) on right by #'cddr
          do (let ((tail (loop for candidate on result by #'cddr
                               when (eq (car candidate) key)
                                 return candidate)))
               (if tail
                   (let ((existing (cadr tail)))
                     (setf (cadr tail)
                           (if (and (%plist-p existing) (%plist-p value))
                               (%merge-plist-values existing value)
                               (%copy-data value))))
                   (setf result (append result (list key (%copy-data value)))))))
    result))

(defun %merge-result-outputs (results)
  (let ((merged nil))
    (dolist (result (%completed-agent-results results))
      (let ((output (agent-result-output result)))
        (unless (%plist-p output)
          (%agent-result-invalid
           (format nil "Structured merge requires plist outputs, got ~S from ~S."
                   output (agent-result-id result))))
        (setf merged (%merge-plist-values merged output))))
    merged))

(defun %selected-result-p (result selections conflicts)
  (let* ((task-id (agent-result-task-id result))
         (conflict (find task-id conflicts :key (lambda (item) (getf item :task-id))
                                       :test #'equal)))
    (if (null conflict)
        t
        (some (lambda (selection)
                (equal (getf selection :result-id) (agent-result-id result)))
              selections))))

(defun %effective-results-for-resolution (results resolution)
  (let ((selections (getf resolution :selections))
        (conflicts (getf resolution :conflicts)))
    (if (or (null selections) (null conflicts))
        results
        (remove-if-not (lambda (result)
                         (%selected-result-p result selections conflicts))
                       results))))

(defun %per-task-result-output (results)
  (multiple-value-bind (task-ids by-task) (%agent-results-by-task results)
    (let ((entries
            (mapcar
             (lambda (task-id)
               (let* ((task-results (gethash task-id by-task))
                      (completed (%completed-agent-results task-results))
                      (selected (or (first completed) (first task-results))))
                 (if selected
                     (list :task-id task-id
                           :result-id (agent-result-id selected)
                           :agent-id (agent-result-agent-id selected)
                           :output (agent-result-output selected)
                           :status (agent-result-status selected))
                     (list :task-id task-id :output nil :status :failed))))
             task-ids)))
      (values entries task-ids))))

(defun %union-artifacts (results)
  (let ((seen '()) (union '()))
    (dolist (result results)
      (dolist (artifact (agent-result-artifacts result))
        (unless (member artifact seen :test #'equal)
          (setf seen (append seen (list artifact)))
          (setf union (append union (list (%copy-data artifact)))))))
    union))

(defun %aggregate-status (results)
  (let ((completed (count-if #'agent-result-completed-p results))
        (total (length results)))
    (cond
      ((zerop total) :failed)
      ((= completed total) :completed)
      ((zerop completed) :failed)
      (t :partial))))

(defun %aggregate-result (kind effective-results all-results resolution context)
  (let* ((completed (%completed-agent-results effective-results))
         (output nil)
         (metadata nil)
         (status (%aggregate-status effective-results)))
    (cond
      ((member kind '(:concatenate) :test #'eq)
       (setf output (mapcar #'agent-result-output completed)))
      ((member kind '(:structured-merge) :test #'eq)
       (setf output (%merge-result-outputs effective-results)))
      ((member kind '(:priority) :test #'eq)
       (let ((best (first completed)))
         (dolist (candidate (rest completed))
           (when (> (%agent-result-priority candidate)
                    (if best (%agent-result-priority best) 0))
             (setf best candidate)))
         (when best
           (setf output (agent-result-output best))
           (setf metadata (list :selected-result-id (agent-result-id best)
                                :selected-agent-id (agent-result-agent-id best))))))
      ((member kind '(:vote :consensus :reviewer :reviewer-approval
                      :human-approval :human) :test #'eq)
       (multiple-value-bind (entries ids) (%per-task-result-output effective-results)
         (declare (ignore ids))
         (if (= (length entries) 1)
             (setf output (getf (first entries) :output))
             (setf output (mapcar (lambda (entry) (getf entry :output)) entries)))
         (setf metadata (list :task-outputs entries))))
      ((member kind '(:custom) :test #'eq)
       (let ((function (getf context :custom-aggregator)))
         (unless function
           (error 'invalid-coordination
                  :reason "Custom aggregation requires :CUSTOM-AGGREGATOR in context."))
         (setf output (funcall function effective-results context))))
      (t
       (error 'invalid-coordination
              :reason (format nil "Unknown result aggregator ~S." kind))))
    (unless (%safe-data-p output)
      (%agent-result-invalid "Aggregated output must contain only safe Lisp data."))
    (make-agent-result
     :task-id (if (and effective-results
                       (every (lambda (result)
                                (equal (agent-result-task-id result)
                                       (agent-result-task-id (first effective-results))))
                              effective-results))
                  (agent-result-task-id (first effective-results))
                  :aggregate)
     :agent-id :coordinator
     :status status
     :output output
     :artifacts (%union-artifacts completed)
     :provenance (list :aggregation kind
                       :conflict-resolution (getf resolution :policy)
                       :source-result-ids
                       (mapcar #'agent-result-id all-results))
     :metadata (append
                (list :aggregator kind
                      :result-count (length effective-results)
                      :source-result-ids (mapcar #'agent-result-id all-results)
                      :conflict-resolution (%resolution-summary resolution))
                metadata))))

(defgeneric aggregate-results (aggregator results context)
  (:documentation "Aggregate validated agent RESULTS using AGGREGATOR and optional CONTEXT."))

(defmethod aggregate-results ((aggregator t) results context)
  (unless (%proper-list-p results)
    (%agent-result-invalid
     (format nil "Agent results must be a proper list, got ~S." results)))
  (validate-agent-results results :require-complete-p nil)
  (when (functionp aggregator)
    (let ((produced (funcall aggregator results context)))
      (return-from aggregate-results
        (if (typep produced 'agent-result)
            produced
            (make-agent-result
             :task-id (if (and results
                               (every (lambda (result)
                                        (equal (agent-result-task-id result)
                                               (agent-result-task-id (first results))))
                                      results))
                          (agent-result-task-id (first results))
                          :aggregate)
             :agent-id :coordinator
             :status (%aggregate-status results)
             :output produced
             :artifacts (%union-artifacts (%completed-agent-results results))
             :provenance (list :aggregation :custom-function
                               :source-result-ids (mapcar #'agent-result-id results))
             :metadata (list :aggregator :custom-function
                             :source-result-ids (mapcar #'agent-result-id results)))))))
  (let* ((spec (if (%plist-p aggregator)
                   (or (getf aggregator :aggregator)
                       (getf aggregator :kind)
                       :concatenate)
                   aggregator))
         (conflict-policy
           (or (and (%plist-p aggregator) (getf aggregator :conflict-policy))
               (getf context :conflict-policy)
               (case spec
                 (:priority :priority)
                 (:structured-merge :structured-merge)
                 (:vote :vote)
                 (:consensus :consensus)
                 ((:reviewer :reviewer-approval) :reviewer)
                 ((:human-approval :human) :human-approval)
                 (otherwise :conflict-report))))
         (resolution
           (resolve-result-conflicts results
                                     :policy conflict-policy
                                     :context context))
         (effective-results results))
    (when (member (getf resolution :status)
                  '(:unresolved :requires-reviewer :requires-human-approval)
                  :test #'eq)
      (return-from aggregate-results
        (make-agent-result
         :task-id (if (and results
                           (every (lambda (result)
                                    (equal (agent-result-task-id result)
                                           (agent-result-task-id (first results))))
                                  results))
                      (agent-result-task-id (first results))
                      :aggregate)
         :agent-id :coordinator
         :status :conflict
         :output nil
         :artifacts (%union-artifacts (%completed-agent-results results))
         :provenance (list :aggregation spec
                           :conflict-resolution conflict-policy
                           :source-result-ids (mapcar #'agent-result-id results))
         :metadata (list :aggregator spec
                         :source-result-ids (mapcar #'agent-result-id results)
                         :conflict-resolution (%resolution-summary resolution)
                         :requires-human-approval-p
                         (getf resolution :requires-human-approval-p)
                         :requires-reviewer-p
                         (getf resolution :requires-reviewer-p)))))
    (setf effective-results (%effective-results-for-resolution results resolution))
    (when (and (member spec '(:custom) :test #'eq) (%plist-p aggregator))
      (let ((function (getf aggregator :function)))
        (when function
          (setf context (append (list :custom-aggregator function) context)))))
    (%aggregate-result spec effective-results results resolution context)))
