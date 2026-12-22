(in-package #:lisp-harness.orchestration)

;;; Security Manager-aware agent selection and execution budget feedback

(defun %selection-invalid (reason)
  (error 'invalid-coordination :reason reason))

(defun %selection-id-p (value)
  (or (and value (symbolp value))
      (%orchestration-non-empty-string-p value)))

(defun %selection-validate-id (value description)
  (unless (%selection-id-p value)
    (%selection-invalid
     (format nil "~A must be a non-NIL symbol or non-empty string, got ~S."
             description value)))
  (if (stringp value) (copy-seq value) value))

(defun %selection-context-security-manager (context)
  (let ((manager (getf context :security-manager)))
    (when (and manager (not (typep manager '<security-manager>)))
      (%selection-invalid
       (format nil "Coordination :SECURITY-MANAGER must be NIL or <SECURITY-MANAGER>, got ~S."
               manager)))
    manager))

(defun %selection-context-principal (context)
  (let ((principal (or (getf context :principal)
                       (getf context :security-principal))))
    (when (and principal (not (typep principal '<security-principal>)))
      (%selection-invalid
       (format nil "Coordination :PRINCIPAL must be NIL or <SECURITY-PRINCIPAL>, got ~S."
               principal)))
    principal))

(defun %selection-task-data (task)
  (cond
    ((typep task '<task-record>)
     (let ((metadata (task-metadata task)))
       (list :id (task-id task)
             :title (task-title task)
             :type (or (getf metadata :task-type)
                       (getf metadata :type))
             :role (getf metadata :role)
             :required-capabilities
             (or (getf metadata :required-capabilities)
                 (getf metadata :capabilities)))))
    ((%plist-p task)
     (list :id (or (getf task :id) (getf task :task-id))
           :title (getf task :title nil)
           :type (or (getf task :type) (getf task :task-type))
           :role (getf task :role)
           :required-capabilities
           (or (getf task :required-capabilities)
               (getf task :capabilities))))
    (t
     (list :id nil :title nil :type nil :role nil
           :required-capabilities nil))))

(defun evaluate-agent-selection-security (agent-id task
                                          &key security-manager principal
                                               context metadata)
  "Evaluate Security Manager policy for selecting AGENT-ID for TASK.

Returns NIL when no security manager is supplied, otherwise a <POLICY-DECISION>.
The default action is :AGENT-DISPATCH with AGENT-ID as the resource and task
metadata included in the security request metadata."
  (%selection-validate-id agent-id "Agent selection security agent-id")
  (when (and security-manager
             (not (typep security-manager '<security-manager>)))
    (%selection-invalid
     (format nil "Security manager must be NIL or <SECURITY-MANAGER>, got ~S."
             security-manager)))
  (when (and principal (not (typep principal '<security-principal>)))
    (%selection-invalid
     (format nil "Security principal must be NIL or <SECURITY-PRINCIPAL>, got ~S."
             principal)))
  (when (and metadata (not (%plist-p metadata)))
    (%selection-invalid
     (format nil "Agent selection security metadata must be NIL or a plist, got ~S."
             metadata)))
  (when security-manager
    (let* ((task-data (%selection-task-data task))
           (task-id (getf task-data :id))
           (action (or (getf metadata :security-action)
                       (and (%plist-p context)
                            (getf context :security-action))
                       :agent-dispatch))
           (request-metadata
             (append
              (list :component :orchestration
                    :agent-id agent-id
                    :task-id task-id
                    :task-type (getf task-data :type)
                    :required-capabilities
                    (copy-list (getf task-data :required-capabilities))
                    :role (getf task-data :role))
              (copy-list metadata)))
           (request
             (make-security-request
              :principal principal
              :action action
              :resource agent-id
              :context context
              :metadata request-metadata)))
      (%validate-metadata request-metadata
                          (lambda (reason) (%selection-invalid reason)))
      (evaluate-policy security-manager request))))

(defun authorize-agent-selection (agent-id task
                                  &key security-manager principal context metadata)
  "Authorize selecting AGENT-ID for TASK or signal AGENT-SELECTION-DENIED."
  (let ((decision (evaluate-agent-selection-security
                   agent-id task
                   :security-manager security-manager
                   :principal principal
                   :context context
                   :metadata metadata)))
    (when (and decision (not (policy-decision-allowed-p decision)))
      (error 'agent-selection-denied
             :reason (or (policy-decision-reason decision)
                         (if (policy-decision-approval-required-p decision)
                             "Security policy requires approval before selecting this agent."
                             "Security policy denied agent selection."))
             :agent-id agent-id
             :task-id (getf (%selection-task-data task) :id)
             :decision decision
             :denied-agent-ids (list agent-id)))
    decision))

;;; Execution budget feedback

(defclass <coordination-budget-feedback> ()
  ((entries :initform (make-hash-table :test #'equal)
            :reader %feedback-entries)
   (order :initform '() :accessor %feedback-order)
   (cursors :initform (make-hash-table :test #'equal)
            :reader %feedback-cursors)
   (lock :initform (make-lock :name "coordination-budget-feedback")
         :reader %feedback-lock))
  (:documentation "Thread-safe per-agent execution usage and limit feedback used by agent selection."))

(defun %selection-validate-usage-plist (usage description)
  (unless (or (null usage) (%plist-p usage))
    (%selection-invalid
     (format nil "~A must be NIL or a property list, got ~S." description usage)))
  (let ((normalized '()))
    (dolist (resource +budget-resources+)
      (let ((value (getf usage resource)))
        (when value
          (unless (and (integerp value) (>= value 0))
            (%selection-invalid
             (format nil "~A ~S must be a non-negative integer, got ~S."
                     description resource value)))
          (setf normalized (append normalized (list resource value))))))
    normalized))

(defun %selection-normalize-agent-limits (limits description)
  (cond
    ((null limits) nil)
    ((and (integerp limits) (>= limits 0))
     (list :turns limits))
    ((%plist-p limits)
     (let ((normalized '()))
       (loop for (key value) on limits by #'cddr
             do (unless (member key +budget-resources+ :test #'eq)
                  (%selection-invalid
                   (format nil "~A has unknown budget resource ~S." description key)))
                (unless (and (integerp value) (>= value 0))
                  (%selection-invalid
                   (format nil "~A ~S limit must be a non-negative integer, got ~S."
                           description key value)))
                (setf normalized (append normalized (list key value))))
       normalized))
    (t
     (%selection-invalid
      (format nil "~A must be NIL, a non-negative integer, or a budget plist, got ~S."
              description limits)))))

(defun make-coordination-budget-feedback (&key limits)
  "Create a <COORDINATION-BUDGET-FEEDBACK>.

LIMITS maps agent ids to per-agent budgets as a plist (:TURNS N :TOOL-CALLS N
:TOKENS N), or a non-negative integer interpreted as a :TURNS limit."
  (when (and limits (not (%plist-p limits)))
    (%selection-invalid
     (format nil "Feedback limits must be a plist mapping agent ids to budgets, got ~S."
             limits)))
  (let ((feedback (make-instance '<coordination-budget-feedback>)))
    (loop for (agent-id agent-limits) on limits by #'cddr
          do (%selection-validate-id agent-id "Feedback agent id")
             (let ((normalized (%selection-normalize-agent-limits
                                agent-limits
                                (format nil "Agent ~S budget" agent-id))))
               (setf (gethash agent-id (%feedback-entries feedback))
                     (list :limits normalized :used nil :load 0))
               (setf (%feedback-order feedback)
                     (append (%feedback-order feedback) (list agent-id)))))
    feedback))

(defun %feedback-entry-locked (feedback agent-id)
  (gethash agent-id (%feedback-entries feedback)))

(defun %feedback-remaining (limits used)
  (let ((remaining '()))
    (dolist (resource +budget-resources+)
      (let ((limit (getf limits resource)))
        (when limit
          (setf remaining
                (append remaining
                        (list resource
                              (- limit (getf used resource 0))))))))
    remaining))

(defun %feedback-entry-data (agent-id entry)
  (let* ((limits (getf entry :limits))
         (used (getf entry :used))
         (remaining (%feedback-remaining limits used)))
    (list :agent-id agent-id
          :limits (copy-list limits)
          :used (copy-list used)
          :remaining remaining
          :load (getf entry :load 0)
          :exhausted-p
          (some (lambda (resource)
                  (let ((limit (getf limits resource)))
                    (and limit
                         (>= (getf used resource 0) limit))))
                +budget-resources+))))

(defun %selection-execution-ledger (context)
  (let ((ledger (or (getf context :execution-ledger)
                    (getf context :execution-usage-ledger))))
    (when (and ledger
               (not (typep ledger '<execution-usage-ledger>)))
      (%selection-invalid
       (format nil "Coordination execution ledger must be NIL or an <EXECUTION-USAGE-LEDGER>, got ~S."
               ledger)))
    ledger))

(defun coordination-budget-feedback-agent-usage (feedback agent-id)
  "Return a portable usage plist for AGENT-ID in FEEDBACK."
  (check-type feedback <coordination-budget-feedback>)
  (%selection-validate-id agent-id "Feedback agent id")
  (with-lock ((%feedback-lock feedback))
    (let ((entry (%feedback-entry-locked feedback agent-id)))
      (when entry
        (%feedback-entry-data agent-id entry)))))

(defun coordination-budget-feedback-agent-load (feedback agent-id)
  "Return the recorded execution load for AGENT-ID in FEEDBACK."
  (check-type feedback <coordination-budget-feedback>)
  (%selection-validate-id agent-id "Feedback agent id")
  (with-lock ((%feedback-lock feedback))
    (let ((entry (%feedback-entry-locked feedback agent-id)))
      (if entry (getf entry :load 0) 0))))

(defun coordination-budget-feedback-exhausted-p (feedback agent-id)
  "Return true when AGENT-ID has reached any configured feedback budget."
  (check-type feedback <coordination-budget-feedback>)
  (%selection-validate-id agent-id "Feedback agent id")
  (with-lock ((%feedback-lock feedback))
    (let ((entry (%feedback-entry-locked feedback agent-id)))
      (and entry
           (some (lambda (resource)
                   (let ((limit (getf (getf entry :limits) resource)))
                     (and limit
                          (>= (getf (getf entry :used) resource 0) limit))))
                 +budget-resources+)))))

(defun coordination-budget-feedback-record-usage (feedback agent-id usage
                                                  &key (load-delta 1))
  "Record execution USAGE for AGENT-ID and increment its load; return usage data."
  (check-type feedback <coordination-budget-feedback>)
  (%selection-validate-id agent-id "Feedback agent id")
  (unless (and (integerp load-delta) (>= load-delta 0))
    (%selection-invalid
     (format nil "Feedback load delta must be a non-negative integer, got ~S."
             load-delta)))
  (let ((normalized (%selection-validate-usage-plist usage "Feedback usage")))
    (with-lock ((%feedback-lock feedback))
      (let ((entry (or (%feedback-entry-locked feedback agent-id)
                       (progn
                         (setf (%feedback-order feedback)
                               (append (%feedback-order feedback) (list agent-id)))
                         (list :limits nil :used nil :load 0)))))
        (let ((used (copy-list (getf entry :used))))
          (dolist (resource +budget-resources+)
            (let ((amount (getf normalized resource 0)))
              (when (plusp amount)
                (setf (getf used resource)
                      (+ (getf used resource 0) amount)))))
          (setf (getf entry :used) used
                (getf entry :load) (+ (getf entry :load 0) load-delta)
                (gethash agent-id (%feedback-entries feedback)) entry)
          (%feedback-entry-data agent-id entry))))))

(defun coordination-budget-feedback-snapshot (feedback)
  "Return a deterministic portable snapshot of FEEDBACK."
  (check-type feedback <coordination-budget-feedback>)
  (with-lock ((%feedback-lock feedback))
    (mapcar (lambda (agent-id)
              (let ((entry (%feedback-entry-locked feedback agent-id)))
                (%feedback-entry-data agent-id entry)))
            (copy-list (%feedback-order feedback)))))

(defun %feedback-standard-from-ledger-usage (usage)
  (list :turns (max 1 (getf usage :turns 0))
        :tool-calls (getf usage :tool-calls 0)
        :tokens (getf usage :tokens 0)))

(defun %selection-usage-add (left right)
  (let ((result (copy-list left)))
    (loop for (key value) on right by #'cddr
          do (setf (getf result key) (+ (getf result key 0) value)))
    result))

(defun coordination-budget-feedback-sync-execution-ledger (feedback ledger agent-id
                                                            &key backend-id)
  "Sync new execution ledger usage records for AGENT-ID into FEEDBACK.

Tracks a per-feedback cursor so repeated synchronization is idempotent. Returns
the updated feedback usage entry for AGENT-ID (or NIL when none exists)."
  (check-type feedback <coordination-budget-feedback>)
  (check-type ledger <execution-usage-ledger>)
  (%selection-validate-id agent-id "Feedback agent id")
  (let* ((cursor-key (list :ledger agent-id backend-id))
         (cursor 0))
    (with-lock ((%feedback-lock feedback))
      (setf cursor (gethash cursor-key (%feedback-cursors feedback) 0)))
    (let* ((records (execution-usage-ledger-records
                     ledger :since cursor :agent-id agent-id
                            :backend-id backend-id))
           (aggregate nil)
           (executions 0)
           (max-sequence cursor))
      (dolist (record records)
        (let ((usage (getf record :usage)))
          (setf aggregate
                (%selection-usage-add aggregate
                                      (list :turns (max 1 (getf usage :turns 0))
                                            :tool-calls (getf usage :tool-calls 0)
                                            :tokens (getf usage :tokens 0)))
                executions (+ executions (max 1 (getf usage :executions 1)))
                max-sequence (max max-sequence (getf record :sequence 0)))))
      (when records
        (coordination-budget-feedback-record-usage
         feedback agent-id aggregate :load-delta executions)
        (with-lock ((%feedback-lock feedback))
          (setf (gethash cursor-key (%feedback-cursors feedback)) max-sequence)))
      (coordination-budget-feedback-agent-usage feedback agent-id))))

(defun coordination-budget-feedback-record-execution-result (feedback agent-id result
                                                               &key (load-delta 1))
  "Record usage from an <EXECUTION-RESULT> into FEEDBACK for AGENT-ID."
  (check-type feedback <coordination-budget-feedback>)
  (%selection-validate-id agent-id "Feedback agent id")
  (let* ((usage (execution-result-usage result :include-execution t))
         (budget-usage
           (list :turns (max 1 (getf usage :turns 0))
                 :tool-calls (getf usage :tool-calls 0)
                 :tokens (getf usage :tokens 0))))
    (coordination-budget-feedback-record-usage
     feedback agent-id budget-usage :load-delta load-delta)))

(defun %selection-clone-feedback (feedback)
  "Return a thread-safe copy of FEEDBACK for planning-time selection prediction."
  (check-type feedback <coordination-budget-feedback>)
  (let ((copy (make-instance '<coordination-budget-feedback>)))
    (with-lock ((%feedback-lock feedback))
      (dolist (agent-id (copy-list (%feedback-order feedback)))
        (let ((entry (%feedback-entry-locked feedback agent-id)))
          (setf (gethash agent-id (%feedback-entries copy))
                (%copy-data entry)
                (%feedback-order copy)
                (append (%feedback-order copy) (list agent-id)))))
      (maphash (lambda (key value)
                 (setf (gethash (copy-tree key) (%feedback-cursors copy)) value))
               (%feedback-cursors feedback)))
    copy))

(defun %selection-context-feedback (context)
  (let ((feedback (or (getf context :budget-feedback)
                      (getf context :coordination-budget-feedback))))
    (when (and feedback
               (not (typep feedback '<coordination-budget-feedback>)))
      (%selection-invalid
       (format nil "Coordination :BUDGET-FEEDBACK must be NIL or <COORDINATION-BUDGET-FEEDBACK>, got ~S."
               feedback)))
    feedback))

(defun %selection-agent-feedback-load (context agent-id)
  (let ((feedback (%selection-context-feedback context)))
    (if feedback
        (coordination-budget-feedback-agent-load feedback agent-id)
        0)))

(defun %selection-agent-feedback-exhausted-p (context agent-id)
  (let ((feedback (%selection-context-feedback context)))
    (and feedback
         (coordination-budget-feedback-exhausted-p feedback agent-id))))

;;; Budget helpers and result usage feedback

(defun %selection-root-budget (context)
  (let ((budget (or (getf context :budget)
                    (getf context :orchestration-budget))))
    (when (and budget (not (typep budget '<orchestration-budget>)))
      (%selection-invalid
       (format nil "Coordination budget must be NIL or <ORCHESTRATION-BUDGET>, got ~S."
               budget)))
    budget))

(defun %selection-budget-exhausted-p (budget)
  (and budget
       (or (budget-exceeded-p budget)
           (some (lambda (resource)
                   (let ((limit (budget-limit budget resource)))
                     (and limit
                          (<= (budget-remaining budget resource) 0))))
                 +budget-resources+))))

(defun %selection-assert-budget-available (context)
  (let ((budget (%selection-root-budget context)))
    (when budget
      (check-budget budget)
      (dolist (resource +budget-resources+)
        (let ((limit (budget-limit budget resource)))
          (when (and limit
                     (<= (budget-remaining budget resource) 0))
            (error 'orchestration-budget-exceeded
                   :budget-id (budget-id budget)
                   :resource resource
                   :limit limit
                   :used (budget-used budget resource)
                   :requested 1)))))
    budget))

(defun coordination-result-usage (result)
  "Extract normalized execution usage (:TURNS :TOOL-CALLS :TOKENS) from RESULT."
  (check-type result <agent-result>)
  (let* ((metadata (agent-result-metadata result))
         (provenance (agent-result-provenance result))
         (usage-sources
           (remove nil
                   (list (getf metadata :execution-usage)
                         (getf metadata :backend-usage)
                         (getf metadata :resource-usage)
                         (getf metadata :usage)
                         (getf metadata :coordination-usage)
                         (getf provenance :usage)))))
    (dolist (source usage-sources)
      (%selection-validate-usage-plist source "Agent result usage"))
    (let ((usage (list :turns 0 :tool-calls 0 :tokens 0)))
      (dolist (resource +budget-resources+)
        (let ((value
                (or (loop for source in usage-sources
                          for candidate = (getf source resource)
                          when candidate return candidate)
                    (let ((metadata-value (getf metadata resource))
                          (provenance-value (getf provenance resource)))
                      (cond
                        ((and (integerp metadata-value) (>= metadata-value 0))
                         metadata-value)
                        ((and (integerp provenance-value) (>= provenance-value 0))
                         provenance-value)
                        (t nil))))))
          (when value
            (setf (getf usage resource) value))))
      usage)))

(defun %selection-record-result-feedback (context agent-id result)
  (let ((feedback (%selection-context-feedback context))
        (ledger (%selection-execution-ledger context)))
    (when feedback
      (let* ((metadata (agent-result-metadata result))
             (backend-id (getf metadata :execution-backend-id))
             (sequence (getf metadata :execution-usage-sequence)))
        (if (and ledger backend-id sequence)
            (coordination-budget-feedback-sync-execution-ledger
             feedback ledger agent-id :backend-id backend-id)
            (let* ((usage (coordination-result-usage result))
                   (effective-usage
                     (list :turns (max 1 (getf usage :turns 0))
                           :tool-calls (getf usage :tool-calls 0)
                           :tokens (getf usage :tokens 0))))
              (coordination-budget-feedback-record-usage
               feedback agent-id effective-usage :load-delta 1)))))))

(defun %selection-charge-result-usage (budget usage &key (turn-already-charged 1))
  (when budget
    (let* ((turns (getf usage :turns 0))
           (extra-turns (max 0 (- turns turn-already-charged)))
           (tool-calls (getf usage :tool-calls 0))
           (tokens (getf usage :tokens 0))
           (charges
             (remove nil
                     (list (when (plusp extra-turns) (cons :turns extra-turns))
                           (when (plusp tool-calls) (cons :tool-calls tool-calls))
                           (when (plusp tokens) (cons :tokens tokens))))))
      ;; Pre-check every resource before mutating so a failed charge leaves the
      ;; budget unchanged apart from the turn charged before execution.
      (dolist (charge charges)
        (let ((limit (budget-limit budget (car charge))))
          (when (and limit
                     (< (budget-remaining budget (car charge)) (cdr charge)))
            (charge-budget budget (car charge) :amount (cdr charge)))))
      (dolist (charge charges)
        (charge-budget budget (car charge) :amount (cdr charge)))))
  usage)

(defun coordination-result-budget-exceeded-p (result)
  "Return true when RESULT records an orchestration budget failure."
  (and (typep result '<agent-result>)
       (let ((metadata (agent-result-metadata result)))
         (or (getf metadata :budget-exceeded-p)
             (getf metadata :coordination-budget-exceeded)
             (getf metadata :orchestration-budget-exceeded)
             (and (eq (getf metadata :error-type) :orchestration-budget-exceeded) t)))))