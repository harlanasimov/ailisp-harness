(in-package #:ailh-orchestration)

;;; RFC-0005 agent result model, validation, aggregation, and conflict resolution

(defvar *agent-result-id-lock* (make-lock :name "agent-result-id"))

(defun %next-agent-result-id ()
  ;; GENSYM's counter is not safe across the parallel coordination workers.
  (with-lock (*agent-result-id-lock*)
    (format nil "result-~A" (gensym "AR-"))))

(defclass agent-result ()
  ((id :initarg :id :reader agent-result-id)
   (task-id :initarg :task-id :reader agent-result-task-id)
   (agent-id :initarg :agent-id :reader agent-result-agent-id)
   (run-id :initarg :run-id :initform nil :reader %agent-result-run-id)
   (status :initarg :status :initform :completed :reader agent-result-status)
   (output :initarg :output :initform nil :reader %agent-result-output)
   (output-schema :initarg :output-schema :initform nil
                  :reader %agent-result-output-schema)
   (artifacts :initarg :artifacts :initform nil :reader %agent-result-artifacts)
   (provenance :initarg :provenance :initform nil
               :reader %agent-result-provenance)
   (confidence :initarg :confidence :initform nil
               :reader agent-result-confidence)
   (created-at :initarg :created-at :initform nil
               :reader agent-result-created-at)
   (metadata :initarg :metadata :initform nil :reader %agent-result-metadata))
  (:documentation "RFC-0005 agent result with validation, provenance, and aggregation metadata."))

(defun %agent-result-invalid (reason)
  (error 'invalid-agent-result :reason reason))

(defun %agent-result-id-p (value)
  (or (and value (symbolp value))
      (%orchestration-non-empty-string-p value)))

(defun %validate-agent-result-id (value description)
  (unless (%agent-result-id-p value)
    (%agent-result-invalid
     (format nil "~A must be a non-NIL symbol or non-empty string, got ~S."
             description value)))
  (if (stringp value) (copy-seq value) value))

(defun make-agent-result (&key id task-id agent-id run-id (status :completed)
                               output output-schema artifacts provenance confidence
                               created-at metadata)
  "Create a validated immutable AGENT-RESULT."
  (let ((effective-id (or id (%next-agent-result-id))))
    (%validate-agent-result-id effective-id "Agent result id")
    (unless (and status (symbolp status))
      (%agent-result-invalid
       (format nil "Agent result status must be a non-NIL symbol, got ~S." status)))
    (%require-safe-data output "Agent result output"
                        (lambda (reason) (%agent-result-invalid reason)))
    (%validate-value-schema output output-schema
                            (lambda (reason) (%agent-result-invalid reason))
                            "Agent result output")
    (unless (and (%proper-list-p artifacts) (%safe-data-p artifacts))
      (%agent-result-invalid
       "Agent result artifacts must be a proper list of safe data."))
    (%validate-metadata provenance
                        (lambda (reason) (%agent-result-invalid reason)))
    (%require-safe-data provenance "Agent result provenance"
                        (lambda (reason) (%agent-result-invalid reason)))
    (unless (or (null confidence)
                (and (realp confidence) (<= 0 confidence 1)))
      (%agent-result-invalid
       (format nil "Agent result confidence must be NIL or a real in [0, 1], got ~S."
               confidence)))
    (unless (or (null created-at) (realp created-at))
      (%agent-result-invalid
       (format nil "Agent result created-at must be NIL or a real, got ~S." created-at)))
    (%validate-metadata metadata (lambda (reason) (%agent-result-invalid reason)))
    (%require-safe-data metadata "Agent result metadata"
                        (lambda (reason) (%agent-result-invalid reason)))
    (make-instance 'agent-result
                   :id (if (stringp effective-id) (copy-seq effective-id) effective-id)
                   :task-id (%validate-agent-result-id task-id "Agent result task-id")
                   :agent-id (%validate-agent-result-id agent-id "Agent result agent-id")
                   :run-id (and run-id
                                (%validate-agent-result-id run-id "Agent result run-id"))
                   :status status
                   :output (%copy-data output)
                   :output-schema output-schema
                   :artifacts (%copy-data artifacts)
                   :provenance (%copy-data provenance)
                   :confidence confidence
                   :created-at (or created-at (platform-monotonic-seconds))
                   :metadata (%copy-data metadata))))

(defun agent-result-run-id (result)
  "Return the run id captured in an agent result."
  (check-type result agent-result)
  (let ((value (%agent-result-run-id result)))
    (if (stringp value) (copy-seq value) value)))

(defun agent-result-output (result)
  "Return a fresh copy of RESULT's output."
  (check-type result agent-result)
  (%copy-data (%agent-result-output result)))

(defun agent-result-output-schema (result)
  "Return RESULT's output schema."
  (check-type result agent-result)
  (%agent-result-output-schema result))

(defun agent-result-artifacts (result)
  "Return a fresh copy of RESULT's artifact references."
  (check-type result agent-result)
  (%copy-data (%agent-result-artifacts result)))

(defun agent-result-provenance (result)
  "Return a fresh copy of RESULT's provenance plist."
  (check-type result agent-result)
  (%copy-data (%agent-result-provenance result)))

(defun agent-result-metadata (result)
  "Return a fresh copy of RESULT's metadata plist."
  (check-type result agent-result)
  (%copy-data (%agent-result-metadata result)))

(defun agent-result-completed-p (result)
  "Return true when RESULT describes a completed agent execution."
  (check-type result agent-result)
  (member (agent-result-status result) '(:completed :success) :test #'eq))

(defun agent-result-to-plist (result)
  "Serialize RESULT to a safe plist."
  (when result
    (check-type result agent-result)
    (list :id (agent-result-id result)
          :task-id (agent-result-task-id result)
          :agent-id (agent-result-agent-id result)
          :run-id (agent-result-run-id result)
          :status (agent-result-status result)
          :output (agent-result-output result)
          :output-schema (agent-result-output-schema result)
          :artifacts (agent-result-artifacts result)
          :provenance (agent-result-provenance result)
          :confidence (agent-result-confidence result)
          :created-at (agent-result-created-at result)
          :metadata (agent-result-metadata result))))

(defun agent-result-from-plist (plist)
  "Deserialize an agent result plist, returning NIL for NIL."
  (when plist
    (unless (%plist-p plist)
      (%agent-result-invalid
       (format nil "Agent result must be a property list, got ~S." plist)))
    (make-agent-result
     :id (getf plist :id nil)
     :task-id (getf plist :task-id nil)
     :agent-id (getf plist :agent-id nil)
     :run-id (getf plist :run-id nil)
     :status (getf plist :status :completed)
     :output (getf plist :output nil)
     :output-schema (getf plist :output-schema nil)
     :artifacts (getf plist :artifacts nil)
     :provenance (getf plist :provenance nil)
     :confidence (getf plist :confidence nil)
     :created-at (getf plist :created-at nil)
     :metadata (getf plist :metadata nil))))

(defun validate-agent-result (result &key expected-task-id expected-agent-id
                                         allowed-agent-ids available-artifacts
                                         stale-before)
  "Validate RESULT against task/source/artifact/schema/staleness expectations."
  (unless (typep result 'agent-result)
    (%agent-result-invalid
     (format nil "Expected an AGENT-RESULT, got ~S." result)))
  (%validate-value-schema (agent-result-output result)
                          (agent-result-output-schema result)
                          (lambda (reason) (%agent-result-invalid reason))
                          "Agent result output")
  (when (and expected-task-id
             (not (equal expected-task-id (agent-result-task-id result))))
    (%agent-result-invalid
     (format nil "Agent result task-id ~S does not match expected ~S."
             (agent-result-task-id result) expected-task-id)))
  (when (and expected-agent-id
             (not (equal expected-agent-id (agent-result-agent-id result))))
    (%agent-result-invalid
     (format nil "Agent result agent-id ~S does not match expected ~S."
             (agent-result-agent-id result) expected-agent-id)))
  (when (and allowed-agent-ids
             (not (member (agent-result-agent-id result)
                          allowed-agent-ids :test #'equal)))
    (%agent-result-invalid
     (format nil "Agent result source ~S is not in the allowed source list ~S."
             (agent-result-agent-id result) allowed-agent-ids)))
  (when available-artifacts
    (dolist (artifact (agent-result-artifacts result))
      (unless (member artifact available-artifacts :test #'equal)
        (%agent-result-invalid
         (format nil "Agent result references unknown artifact ~S." artifact)))))
  (when (and stale-before
             (realp stale-before)
             (realp (agent-result-created-at result))
             (< (agent-result-created-at result) stale-before))
    (%agent-result-invalid
     (format nil "Agent result ~S is stale (created ~A before ~A)."
             (agent-result-id result)
             (agent-result-created-at result) stale-before)))
  result)

(defun validate-agent-results (results &key expected-task-ids allowed-agent-ids
                                         available-artifacts stale-before
                                         (require-complete-p t))
  "Validate a result collection for schema, source, duplicates, staleness, and completeness."
  (unless (%proper-list-p results)
    (%agent-result-invalid
     (format nil "Agent results must be a proper list, got ~S." results)))
  (let ((ids (make-hash-table :test #'equal))
        (sources (make-hash-table :test #'equal))
        (tasks (make-hash-table :test #'equal)))
    (dolist (result results)
      (validate-agent-result result
                             :allowed-agent-ids allowed-agent-ids
                             :available-artifacts available-artifacts
                             :stale-before stale-before)
      (let ((id (agent-result-id result)))
        (when (nth-value 1 (gethash id ids))
          (%agent-result-invalid
           (format nil "Duplicate agent result id ~S." id)))
        (setf (gethash id ids) result))
      (let ((source (list (agent-result-task-id result)
                          (agent-result-agent-id result))))
        (when (nth-value 1 (gethash source sources))
          (%agent-result-invalid
           (format nil "Duplicate agent result for task ~S and agent ~S."
                   (first source) (second source))))
        (setf (gethash source sources) result))
      (setf (gethash (agent-result-task-id result) tasks) t))
    (when (and require-complete-p expected-task-ids)
      (dolist (task-id expected-task-ids)
        (unless (nth-value 1 (gethash task-id tasks))
          (%agent-result-invalid
           (format nil "Incomplete result set: missing result for task ~S."
                   task-id)))))
    results))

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