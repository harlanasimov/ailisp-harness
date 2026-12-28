(in-package #:ailh-orchestration)

;;; Hierarchical orchestration budgets and deadlines

(defparameter +budget-resources+
  '(:turns :tool-calls :tokens :model-requests :input-tokens :output-tokens
    :agent-runs :child-tasks :recursion-depth :delegation-depth
    :wall-clock :execution-time :memory :network :concurrent-runs)
  "Recognized RFC-0011 hierarchical budget resource dimensions.")

(defclass orchestration-budget ()
  ((id :initarg :id :reader budget-id)
   (name :initarg :name :initform nil :reader budget-name)
   (limits :initarg :limits :initform nil :reader %budget-limits)
   (used :initarg :used :initform nil :accessor %budget-used)
   (deadline :initarg :deadline :initform nil :reader %budget-deadline)
   (parent :initarg :parent :initform nil :reader budget-parent)
   (children :initform '() :accessor %budget-children)
   (exceeded-info :initform nil :accessor budget-exceeded-info)
   (metadata :initarg :metadata :initform nil :reader %budget-metadata)
   (lock :initform (make-lock :name "orchestration-budget")
         :reader %budget-lock))
  (:documentation "Thread-safe hierarchical resource budget with inherited deadlines."))

(defun %budget-invalid (reason)
  (error 'invalid-coordinator :reason reason))

(defun %budget-id-valid-p (value)
  (or (%orchestration-non-empty-string-p value)
      (and (symbolp value) value)))

(defun %budget-validate-limit (value resource)
  (unless (and (integerp value) (>= value 0))
    (%budget-invalid
     (format nil "Budget ~A limit must be a non-negative integer, got ~S."
             resource value))))

(defun %budget-chain (budget)
  (loop for current = budget then (budget-parent current)
        while current
        collect current))

(defun %with-budget-chain-locks (chain function)
  (if (null chain)
      (funcall function)
      (with-lock ((%budget-lock (car chain)))
        (%with-budget-chain-locks (cdr chain) function))))

(defun %budget-own-deadline (budget)
  (%budget-deadline budget))

(defun %budget-effective-deadline-unlocked (budget)
  (let ((deadline nil))
    (dolist (node (%budget-chain budget) deadline)
      (let ((candidate (%budget-own-deadline node)))
        (when (and candidate
                   (or (null deadline) (< candidate deadline)))
          (setf deadline candidate))))))

(defun make-orchestration-budget (&key id name
                                        (max-turns nil max-turns-supplied-p)
                                        (max-tool-calls nil max-tool-calls-supplied-p)
                                        (max-tokens nil max-tokens-supplied-p)
                                        (max-model-requests nil max-model-requests-supplied-p)
                                        (max-input-tokens nil max-input-tokens-supplied-p)
                                        (max-output-tokens nil max-output-tokens-supplied-p)
                                        (max-agent-runs nil max-agent-runs-supplied-p)
                                        (max-child-tasks nil max-child-tasks-supplied-p)
                                        (max-recursion-depth nil max-recursion-depth-supplied-p)
                                        (max-delegation-depth nil max-delegation-depth-supplied-p)
                                        (max-wall-clock nil max-wall-clock-supplied-p)
                                        (max-execution-time nil max-execution-time-supplied-p)
                                        (max-memory nil max-memory-supplied-p)
                                        (max-network nil max-network-supplied-p)
                                        (max-concurrent-runs nil max-concurrent-runs-supplied-p)
                                        (timeout nil timeout-supplied-p)
                                        (deadline nil deadline-supplied-p)
                                        parent metadata
                                        (now (platform-monotonic-seconds)))
  "Create a hierarchical ORCHESTRATION-BUDGET.

Limits are non-negative integer capacities for RFC-0011 resources such as
:TURNS, :TOOL-CALLS, :TOKENS, :MODEL-REQUESTS, :INPUT-TOKENS, :OUTPUT-TOKENS,
:AGENT-RUNS, :CHILD-TASKS, :RECURSION-DEPTH, :WALL-CLOCK, and :EXECUTION-TIME.
:TIMEOUT is a non-negative duration measured against NOW; :DEADLINE is an
absolute monotonic time. Children inherit the stricter deadline and cannot
consume resources beyond any ancestor's remaining capacity."
  (unless (%budget-id-valid-p id)
    (%budget-invalid (format nil "Budget id must be a non-empty string or symbol, got ~S." id)))
  (when parent
    (unless (typep parent 'orchestration-budget)
      (%budget-invalid (format nil "Budget parent must be NIL or ORCHESTRATION-BUDGET, got ~S."
                               parent))))
  (when (and timeout-supplied-p (not (and (realp timeout) (>= timeout 0))))
    (%budget-invalid (format nil "Budget timeout must be a non-negative real, got ~S." timeout)))
  (when (and deadline-supplied-p (not (and (realp deadline) (>= deadline 0))))
    (%budget-invalid (format nil "Budget deadline must be a non-negative real, got ~S."
                             deadline)))
  (when (and timeout-supplied-p (not (realp now)))
    (%budget-invalid (format nil "Budget origin time must be a real, got ~S." now)))
  (let* ((limits nil)
         (own-deadline nil)
         (entries
           (list (list :turns max-turns max-turns-supplied-p)
                 (list :tool-calls max-tool-calls max-tool-calls-supplied-p)
                 (list :tokens max-tokens max-tokens-supplied-p)
                 (list :model-requests max-model-requests max-model-requests-supplied-p)
                 (list :input-tokens max-input-tokens max-input-tokens-supplied-p)
                 (list :output-tokens max-output-tokens max-output-tokens-supplied-p)
                 (list :agent-runs max-agent-runs max-agent-runs-supplied-p)
                 (list :child-tasks max-child-tasks max-child-tasks-supplied-p)
                 (list :recursion-depth max-recursion-depth max-recursion-depth-supplied-p)
                 (list :delegation-depth max-delegation-depth max-delegation-depth-supplied-p)
                 (list :wall-clock max-wall-clock max-wall-clock-supplied-p)
                 (list :execution-time max-execution-time max-execution-time-supplied-p)
                 (list :memory max-memory max-memory-supplied-p)
                 (list :network max-network max-network-supplied-p)
                 (list :concurrent-runs max-concurrent-runs max-concurrent-runs-supplied-p))))
    (dolist (entry entries)
      (destructuring-bind (resource value supplied-p) entry
        (when supplied-p
          (%budget-validate-limit value resource)
          (setf limits (append limits (list resource value))))))
    (when deadline-supplied-p
      (setf own-deadline deadline))
    (when timeout-supplied-p
      (let ((candidate (+ now timeout)))
        (setf own-deadline
              (if own-deadline (min own-deadline candidate) candidate))))
    (when max-wall-clock-supplied-p
      (let ((candidate (+ now max-wall-clock)))
        (setf own-deadline
              (if own-deadline (min own-deadline candidate) candidate))))
    (let ((budget
            (make-instance 'orchestration-budget
                           :id id
                           :name name
                           :limits limits
                           :used nil
                           :deadline own-deadline
                           :parent parent
                           :metadata (%require-safe-data
                                      metadata "Budget metadata"
                                      (lambda (reason)
                                        (error 'invalid-coordinator :reason reason))))))
      (when parent
        (with-lock ((%budget-lock parent))
          (push budget (%budget-children parent))))
      budget)))

(defun budget-child (parent &key id name
                                (max-turns nil max-turns-supplied-p)
                                (max-tool-calls nil max-tool-calls-supplied-p)
                                (max-tokens nil max-tokens-supplied-p)
                                (max-model-requests nil max-model-requests-supplied-p)
                                (max-input-tokens nil max-input-tokens-supplied-p)
                                (max-output-tokens nil max-output-tokens-supplied-p)
                                (max-agent-runs nil max-agent-runs-supplied-p)
                                (max-child-tasks nil max-child-tasks-supplied-p)
                                (max-recursion-depth nil max-recursion-depth-supplied-p)
                                (max-delegation-depth nil max-delegation-depth-supplied-p)
                                (max-wall-clock nil max-wall-clock-supplied-p)
                                (max-execution-time nil max-execution-time-supplied-p)
                                (max-memory nil max-memory-supplied-p)
                                (max-network nil max-network-supplied-p)
                                (max-concurrent-runs nil max-concurrent-runs-supplied-p)
                                (timeout nil timeout-supplied-p)
                                (deadline nil deadline-supplied-p)
                                metadata
                                (now (platform-monotonic-seconds)))
  "Create a child budget attached to PARENT with inherited constraints."
  (check-type parent orchestration-budget)
  (apply #'make-orchestration-budget
         :id (or id (format nil "~A-child-~D" (budget-id parent)
                            (1+ (length (budget-children parent)))))
         :name name
         :parent parent
         :metadata metadata
         :now now
         (append
          (when max-turns-supplied-p (list :max-turns max-turns))
          (when max-tool-calls-supplied-p (list :max-tool-calls max-tool-calls))
          (when max-tokens-supplied-p (list :max-tokens max-tokens))
          (when max-model-requests-supplied-p
            (list :max-model-requests max-model-requests))
          (when max-input-tokens-supplied-p
            (list :max-input-tokens max-input-tokens))
          (when max-output-tokens-supplied-p
            (list :max-output-tokens max-output-tokens))
          (when max-agent-runs-supplied-p (list :max-agent-runs max-agent-runs))
          (when max-child-tasks-supplied-p
            (list :max-child-tasks max-child-tasks))
          (when max-recursion-depth-supplied-p
            (list :max-recursion-depth max-recursion-depth))
          (when max-delegation-depth-supplied-p
            (list :max-delegation-depth max-delegation-depth))
          (when max-wall-clock-supplied-p
            (list :max-wall-clock max-wall-clock))
          (when max-execution-time-supplied-p
            (list :max-execution-time max-execution-time))
          (when max-memory-supplied-p (list :max-memory max-memory))
          (when max-network-supplied-p (list :max-network max-network))
          (when max-concurrent-runs-supplied-p
            (list :max-concurrent-runs max-concurrent-runs))
          (when timeout-supplied-p (list :timeout timeout))
          (when deadline-supplied-p (list :deadline deadline)))))

(defun budget-children (budget)
  "Return BUDGET's direct children in creation order."
  (check-type budget orchestration-budget)
  (with-lock ((%budget-lock budget))
    (reverse (copy-list (%budget-children budget)))))

(defun budget-limit (budget resource)
  "Return BUDGET's own limit for RESOURCE, or NIL when unbounded."
  (check-type budget orchestration-budget)
  (unless (member resource +budget-resources+ :test #'eq)
    (%budget-invalid (format nil "Unknown budget resource ~S." resource)))
  (getf (%budget-limits budget) resource))

(defun budget-used (budget resource)
  "Return aggregate usage recorded on BUDGET for RESOURCE."
  (check-type budget orchestration-budget)
  (unless (member resource +budget-resources+ :test #'eq)
    (%budget-invalid (format nil "Unknown budget resource ~S." resource)))
  (with-lock ((%budget-lock budget))
    (or (getf (%budget-used budget) resource) 0)))

(defun budget-deadline (budget)
  "Return the effective monotonic deadline for BUDGET, inheriting from parents."
  (check-type budget orchestration-budget)
  (%budget-effective-deadline-unlocked budget))

(defun budget-remaining (budget resource &key now)
  "Return remaining capacity for RESOURCE, bounded by all ancestors.

For :DEADLINE return remaining seconds or NIL when unbounded."
  (check-type budget orchestration-budget)
  (if (eq resource :deadline)
      (let ((deadline (budget-deadline budget)))
        (and deadline
             (max 0 (- deadline (or now (platform-monotonic-seconds))))))
      (progn
        (unless (member resource +budget-resources+ :test #'eq)
          (%budget-invalid (format nil "Unknown budget resource ~S." resource)))
        (%with-budget-chain-locks
         (%budget-chain budget)
         (lambda ()
           (let ((remaining nil))
             (dolist (node (%budget-chain budget) remaining)
               (let ((limit (getf (%budget-limits node) resource)))
                 (when limit
                   (let ((left (- limit (or (getf (%budget-used node) resource) 0))))
                     (setf remaining
                           (if remaining (min remaining left) left))))))))))))

(defun budget-expired-p (budget &key now)
  "Return true when BUDGET's effective deadline has expired."
  (check-type budget orchestration-budget)
  (let ((deadline (budget-deadline budget)))
    (and deadline
         (>= (or now (platform-monotonic-seconds)) deadline))))

(defun budget-exceeded-p (budget &key now)
  "Return true when BUDGET has exceeded a limit or its deadline."
  (check-type budget orchestration-budget)
  (or (not (null (budget-exceeded-info budget)))
      (budget-expired-p budget :now now)
      (some (lambda (resource)
              (let ((limit (budget-limit budget resource)))
                (and limit (> (budget-used budget resource) limit))))
            +budget-resources+)))

(defun %budget-signal-exceeded (budget resource limit used requested)
  (error 'orchestration-budget-exceeded
         :budget-id (budget-id budget)
         :resource resource
         :limit limit
         :used used
         :requested requested))

(defun charge-budget (budget resource &key (amount 1) (now nil now-supplied-p))
  "Charge AMOUNT of RESOURCE against BUDGET and its ancestors.

Signals ORCHESTRATION-BUDGET-EXCEEDED without mutating usage when any limit or
the effective deadline would be exceeded."
  (check-type budget orchestration-budget)
  (unless (member resource +budget-resources+ :test #'eq)
    (%budget-invalid (format nil "Unknown budget resource ~S." resource)))
  (unless (and (integerp amount) (>= amount 0))
    (%budget-invalid (format nil "Budget charge amount must be a non-negative integer, got ~S."
                             amount)))
  (%with-budget-chain-locks
   (%budget-chain budget)
   (lambda ()
     (let* ((current-now (if now-supplied-p now (platform-monotonic-seconds)))
            (deadline (%budget-effective-deadline-unlocked budget)))
       (when (and deadline (>= current-now deadline))
         (setf (budget-exceeded-info budget)
               (list :resource :deadline :limit deadline
                     :used current-now :requested amount))
         (%budget-signal-exceeded budget :deadline deadline current-now amount))
       (dolist (node (%budget-chain budget))
         (let ((limit (getf (%budget-limits node) resource)))
           (when limit
             (let ((used (or (getf (%budget-used node) resource) 0)))
               (when (> (+ used amount) limit)
                 (setf (budget-exceeded-info budget)
                       (list :resource resource :limit limit
                             :used used :requested amount))
                 (%budget-signal-exceeded budget resource limit used amount))))))
       (dolist (node (%budget-chain budget))
         (setf (getf (%budget-used node) resource)
               (+ (or (getf (%budget-used node) resource) 0) amount)))
       budget))))

(defun check-budget (budget &key (now nil now-supplied-p))
  "Signal ORCHESTRATION-BUDGET-EXCEEDED when BUDGET is exceeded or expired.

Return BUDGET when healthy."
  (check-type budget orchestration-budget)
  (let ((info (budget-exceeded-info budget)))
    (when info
      (%budget-signal-exceeded budget
                               (getf info :resource)
                               (getf info :limit)
                               (getf info :used)
                               (getf info :requested))))
  (let ((current-now (if now-supplied-p now (platform-monotonic-seconds))))
    (when (budget-expired-p budget :now current-now)
      (let ((deadline (budget-deadline budget)))
        (setf (budget-exceeded-info budget)
              (list :resource :deadline :limit deadline
                    :used current-now :requested 0))
        (%budget-signal-exceeded budget :deadline deadline current-now 0))))
  budget)

(defclass coordination-budget (orchestration-budget)
  ()
  (:documentation "RFC-0011 coordination budget alias over ORCHESTRATION-BUDGET."))

(defun make-coordination-budget (&rest arguments)
  "Create an RFC-0011 COORDINATION-BUDGET using RFC field names.

Supports :MAX-CHILD-TASKS, :MAX-AGENT-RUNS, :MAX-MODEL-REQUESTS,
:MAX-INPUT-TOKENS, :MAX-OUTPUT-TOKENS, :MAX-TOOL-CALLS, :MAX-WALL-CLOCK, and
:MAX-RECURSION-DEPTH in addition to ORCHESTRATION-BUDGET options."
  (let ((budget (apply #'make-orchestration-budget arguments)))
    (change-class budget 'coordination-budget)))

(defun coordination-budget-max-child-tasks (budget)
  "Return BUDGET's :CHILD-TASKS limit."
  (budget-limit budget :child-tasks))

(defun coordination-budget-max-agent-runs (budget)
  "Return BUDGET's :AGENT-RUNS limit."
  (budget-limit budget :agent-runs))

(defun coordination-budget-max-model-requests (budget)
  "Return BUDGET's :MODEL-REQUESTS limit."
  (budget-limit budget :model-requests))

(defun coordination-budget-max-input-tokens (budget)
  "Return BUDGET's :INPUT-TOKENS limit."
  (budget-limit budget :input-tokens))

(defun coordination-budget-max-output-tokens (budget)
  "Return BUDGET's :OUTPUT-TOKENS limit."
  (budget-limit budget :output-tokens))

(defun coordination-budget-max-tool-calls (budget)
  "Return BUDGET's :TOOL-CALLS limit."
  (budget-limit budget :tool-calls))

(defun coordination-budget-max-wall-clock (budget)
  "Return BUDGET's :WALL-CLOCK limit."
  (budget-limit budget :wall-clock))

(defun coordination-budget-max-recursion-depth (budget)
  "Return BUDGET's :RECURSION-DEPTH limit."
  (budget-limit budget :recursion-depth))

(defun %budget-data-unlocked (budget)
  (list :id (budget-id budget)
        :name (budget-name budget)
        :limits (copy-list (%budget-limits budget))
        :used (copy-list (%budget-used budget))
        :remaining (loop for resource in +budget-resources+
                         append
                         (list resource
                               (let ((limit (getf (%budget-limits budget) resource)))
                                 (and limit
                                      (- limit (or (getf (%budget-used budget)
                                                         resource)
                                                   0))))))
        :deadline (%budget-own-deadline budget)
        :effective-deadline (%budget-effective-deadline-unlocked budget)
        :exceeded (copy-tree (budget-exceeded-info budget))
        :metadata (%copy-data (%budget-metadata budget))
        :children (mapcar #'%budget-data-unlocked
                          (reverse (copy-list (%budget-children budget))))))

(defun budget-data (budget)
  "Return a portable snapshot plist for BUDGET and its descendants."
  (check-type budget orchestration-budget)
  (with-lock ((%budget-lock budget))
    (%budget-data-unlocked budget)))
