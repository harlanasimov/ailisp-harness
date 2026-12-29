(in-package #:ailh-workflow)

;;; RFC-0021 retry policies and workflow budgets

(defparameter +workflow-backoff-kinds+
  '(:fixed :exponential :exponential-jitter :custom)
  "Supported retry backoff strategies.")

(defclass retry-policy ()
  ((max-attempts :initarg :max-attempts :initform 1
                 :reader retry-max-attempts)
   (initial-delay :initarg :initial-delay :initform 0
                  :reader retry-initial-delay)
   (max-delay :initarg :max-delay :initform nil
              :reader retry-max-delay)
   (backoff :initarg :backoff :initform :fixed
            :reader retry-backoff)
   (jitter :initarg :jitter :initform 0
           :reader retry-jitter)
   (retryable-errors :initarg :retryable-errors :initform nil
                     :reader retry-errors)
   (deadline :initarg :deadline :initform nil
             :reader retry-deadline)
   (metadata :initarg :metadata :initform nil
             :reader retry-policy-metadata))
  (:documentation "RFC-0021 bounded retry policy with fixed, exponential, jitter, error, and deadline constraints."))

(defun %workflow-policy-invalid (reason)
  (error 'invalid-workflow :reason reason))

(defun %non-negative-real-p (value)
  (and (realp value) (>= value 0)))

(defun %positive-real-p (value)
  (and (realp value) (plusp value)))

(defun make-retry-policy (&key (max-attempts 1) (initial-delay 0)
                               max-delay (backoff :fixed) (jitter 0)
                               retryable-errors deadline metadata)
  "Create and validate an RFC-0021 RETRY-POLICY."
  (unless (and (integerp max-attempts) (plusp max-attempts))
    (%workflow-policy-invalid
     (format nil "Retry max-attempts must be a positive integer, got ~S." max-attempts)))
  (unless (%non-negative-real-p initial-delay)
    (%workflow-policy-invalid
     (format nil "Retry initial-delay must be a non-negative real, got ~S." initial-delay)))
  (when (and max-delay (not (%non-negative-real-p max-delay)))
    (%workflow-policy-invalid
     (format nil "Retry max-delay must be NIL or a non-negative real, got ~S." max-delay)))
  (unless (member backoff +workflow-backoff-kinds+ :test #'eq)
    (%workflow-policy-invalid
     (format nil "Retry backoff must be one of ~S, got ~S."
             +workflow-backoff-kinds+ backoff)))
  (unless (and (%non-negative-real-p jitter) (<= jitter 1))
    (%workflow-policy-invalid
     (format nil "Retry jitter must be a real in [0, 1], got ~S." jitter)))
  (unless (or (null retryable-errors)
              (and (%proper-list-p retryable-errors)
                   (every (lambda (item)
                            (or (keywordp item) (symbolp item) (stringp item)))
                          retryable-errors)))
    (%workflow-policy-invalid
     (format nil "Retry retryable-errors must be NIL or a list of symbols/keywords/strings, got ~S."
             retryable-errors)))
  (when (and deadline (not (%non-negative-real-p deadline)))
    (%workflow-policy-invalid
     (format nil "Retry deadline must be NIL or a non-negative real, got ~S." deadline)))
  (make-instance 'retry-policy
                 :max-attempts max-attempts
                 :initial-delay initial-delay
                 :max-delay max-delay
                 :backoff backoff
                 :jitter jitter
                 :retryable-errors (copy-list retryable-errors)
                 :deadline deadline
                 :metadata (%require-safe-data metadata "Retry policy metadata"
                                                (lambda (reason)
                                                  (%workflow-policy-invalid reason)))))

(defun retry-policy-data (policy)
  "Return a portable plist representation of POLICY."
  (check-type policy retry-policy)
  (list :max-attempts (retry-max-attempts policy)
        :initial-delay (retry-initial-delay policy)
        :max-delay (retry-max-delay policy)
        :backoff (retry-backoff policy)
        :jitter (retry-jitter policy)
        :retryable-errors (copy-list (retry-errors policy))
        :deadline (retry-deadline policy)
        :metadata (%copy-data (retry-policy-metadata policy))))

(defun retry-policy-from-data (data)
  "Build a RETRY-POLICY from portable DATA."
  (unless (%plist-p data)
    (%workflow-policy-invalid "Retry policy data must be a property list."))
  (apply #'make-retry-policy
         (loop for (key value) on data by #'cddr
               unless (eq key :metadata)
                 append (list key value)
               else
                 append (list key value))))

(defun retryable-error-p (policy condition)
  "Return true when CONDITION is permitted by POLICY's retryable error classification."
  (check-type policy retry-policy)
  (let ((retryable (retry-errors policy)))
    (if (null retryable)
        t
        (let ((type (and (typep condition 'condition)
                         (type-of condition)))
              (text (princ-to-string condition)))
          (some (lambda (entry)
                  (cond
                    ((symbolp entry)
                     (and type
                          (or (eq entry type)
                              (string-equal (symbol-name entry)
                                            (symbol-name type)))))
                    ((stringp entry) (and (search entry text :test #'char-equal) t))
                    (t nil)))
                retryable)))))

(defun retry-delay-for-attempt (policy attempt &key (random-value 0.5))
  "Return the bounded delay in seconds for 1-based ATTEMPT under POLICY.

Jitter is deterministic unless callers pass an explicit RANDOM-VALUE in [0,1]."
  (check-type policy retry-policy)
  (unless (and (integerp attempt) (plusp attempt))
    (%workflow-policy-invalid
     (format nil "Retry attempt must be a positive integer, got ~S." attempt)))
  (unless (and (realp random-value) (<= 0 random-value 1))
    (%workflow-policy-invalid
     (format nil "Retry random-value must be a real in [0, 1], got ~S." random-value)))
  (let* ((initial (retry-initial-delay policy))
         (backoff (retry-backoff policy))
         (exponent (max 0 (1- attempt)))
         (base (case backoff
                 ((:fixed :custom) initial)
                 ((:exponential :exponential-jitter)
                  (let ((factor (expt 2 exponent)))
                    (* initial factor)))
                 (t initial)))
         (capped (if (retry-max-delay policy)
                     (min base (retry-max-delay policy))
                     base))
         (jitter (retry-jitter policy))
         (jittered
           (if (and (> jitter 0)
                    (member backoff '(:exponential-jitter) :test #'eq))
               (let ((delta (* capped jitter (- random-value 0.5))))
                 (max 0 (+ capped delta)))
               capped))
         (deadline (retry-deadline policy)))
    (if deadline
        (max 0 (min jittered deadline))
        jittered)))

(defclass workflow-budget (orchestration-budget)
  ((max-model-tokens :initarg :max-model-tokens :initform nil
                     :reader budget-max-model-tokens)
   (max-model-cost :initarg :max-model-cost :initform nil
                   :reader budget-max-model-cost)
   (max-tool-calls :initarg :max-tool-calls :initform nil
                   :reader budget-max-tool-calls)
   (max-duration :initarg :max-duration :initform nil
                 :reader budget-max-duration)
   (max-concurrency :initarg :max-concurrency :initform nil
                    :reader budget-max-concurrency)
   (current-model-cost :initarg :current-model-cost :initform 0
                       :accessor %workflow-budget-current-model-cost))
  (:documentation "RFC-0021 workflow budget over token, cost, tool-call, duration, and concurrency limits."))

(defun %budget-resource-limit (value resource)
  (when (and value (not (and (integerp value) (>= value 0))))
    (%workflow-policy-invalid
     (format nil "Workflow budget ~A must be NIL or a non-negative integer, got ~S."
             resource value)))
  value)

(defun make-workflow-budget (&key id name
                                  max-model-tokens max-model-cost max-tool-calls
                                  max-duration max-concurrency
                                  (current-usage nil) deadline timeout
                                  metadata (now (platform-monotonic-seconds)))
  "Create and validate an RFC-0021 WORKFLOW-BUDGET."
  (unless (or (and id (symbolp id))
              (%orchestration-non-empty-string-p id))
    (%workflow-policy-invalid
     (format nil "Workflow budget id must be a symbol or non-empty string, got ~S." id)))
  (%budget-resource-limit max-model-tokens "max-model-tokens")
  (%budget-resource-limit max-tool-calls "max-tool-calls")
  (%budget-resource-limit max-concurrency "max-concurrency")
  (when (and max-model-cost (not (%non-negative-real-p max-model-cost)))
    (%workflow-policy-invalid
     (format nil "Workflow budget max-model-cost must be NIL or a non-negative real, got ~S."
             max-model-cost)))
  (when (and max-duration (not (%non-negative-real-p max-duration)))
    (%workflow-policy-invalid
     (format nil "Workflow budget max-duration must be NIL or a non-negative real, got ~S."
             max-duration)))
  (when (and deadline (not (%non-negative-real-p deadline)))
    (%workflow-policy-invalid
     (format nil "Workflow budget deadline must be NIL or a non-negative real, got ~S."
             deadline)))
  (when (and timeout (not (%non-negative-real-p timeout)))
    (%workflow-policy-invalid
     (format nil "Workflow budget timeout must be NIL or a non-negative real, got ~S."
             timeout)))
  (unless (%plist-p current-usage)
    (%workflow-policy-invalid
     (format nil "Workflow budget current-usage must be a property list, got ~S."
             current-usage)))
  (let* ((limits '())
         (effective-deadline deadline)
         (usage-model-cost (or (getf current-usage :model-cost)
                               (getf current-usage :cost) 0)))
    (flet ((add-limit (resource value)
             (when value
               (setf limits (append limits (list resource value))))))
      (add-limit :tokens max-model-tokens)
      (add-limit :tool-calls max-tool-calls)
      (add-limit :concurrent-runs max-concurrency))
    (when max-duration
      (let ((candidate (+ now (max 0 (- max-duration)))))
        (setf effective-deadline
              (if effective-deadline (min effective-deadline candidate) candidate))))
    (when timeout
      (let ((candidate (+ now timeout)))
        (setf effective-deadline
              (if effective-deadline (min effective-deadline candidate) candidate))))
    (let ((budget
            (make-instance 'workflow-budget
                           :id id
                           :name name
                           :limits limits
                           :used nil
                           :deadline effective-deadline
                           :metadata (%require-safe-data metadata "Workflow budget metadata"
                                                         (lambda (reason)
                                                           (%workflow-policy-invalid reason)))
                           :max-model-tokens max-model-tokens
                           :max-model-cost max-model-cost
                           :max-tool-calls max-tool-calls
                           :max-duration max-duration
                           :max-concurrency max-concurrency
                           :current-model-cost usage-model-cost)))
      (dolist (entry (list (cons :tokens (getf current-usage :tokens))
                           (cons :tool-calls (getf current-usage :tool-calls))
                           (cons :wall-clock (getf current-usage :duration))
                           (cons :concurrent-runs (getf current-usage :concurrency))))
        (when (and (cdr entry) (plusp (cdr entry)))
          (charge-budget budget (car entry) :amount (cdr entry) :now now)))
      budget)))

(defun charge-workflow-budget (budget resource &key (amount 1)
                                                       (now (platform-monotonic-seconds)))
  "Charge AMOUNT of RESOURCE against BUDGET, including model cost."
  (check-type budget workflow-budget)
  (when (eq resource :model-cost)
    (unless (%non-negative-real-p amount)
      (%workflow-policy-invalid
       (format nil "Budget charge amount must be a non-negative real, got ~S." amount)))
    (let ((limit (budget-max-model-cost budget))
          (next (+ (%workflow-budget-current-model-cost budget) amount)))
      (when (and limit (> next limit))
        (error 'orchestration-budget-exceeded
               :budget-id (budget-id budget)
               :resource :model-cost
               :limit limit
               :used (%workflow-budget-current-model-cost budget)
               :requested amount))
      (setf (%workflow-budget-current-model-cost budget) next)
      next))
  (unless (eq resource :model-cost)
    (charge-budget budget resource :amount amount :now now))
  budget)

(defun check-workflow-budget (budget &key (now (platform-monotonic-seconds)))
  "Check BUDGET limits and deadline at NOW, signaling on exhaustion."
  (check-type budget workflow-budget)
  (check-budget budget :now now)
  (let ((limit (budget-max-model-cost budget)))
    (when (and limit (> (%workflow-budget-current-model-cost budget) limit))
      (error 'orchestration-budget-exceeded
             :budget-id (budget-id budget)
             :resource :model-cost
             :limit limit
             :used (%workflow-budget-current-model-cost budget)
             :requested 0)))
  budget)

(defun workflow-budget-exceeded-p (budget &key (now (platform-monotonic-seconds)))
  "Return true when BUDGET is exhausted or past its deadline at NOW."
  (check-type budget workflow-budget)
  (flet ((used-exceeds-p (limit resource)
           (and limit (> (%workflow-budget-used budget resource) limit))))
    (or (used-exceeds-p (budget-max-model-tokens budget) :tokens)
        (used-exceeds-p (budget-max-tool-calls budget) :tool-calls)
        (used-exceeds-p (budget-max-concurrency budget) :concurrent-runs)
        (let ((limit (budget-max-model-cost budget)))
          (and limit (> (%workflow-budget-current-model-cost budget) limit)))
        (let ((deadline (budget-deadline budget)))
          (and deadline (>= now deadline))))))

(defun %workflow-budget-used (budget resource)
  (handler-case (or (budget-used budget resource) 0)
    (error () 0)))

(defun budget-current-usage (budget)
  "Return BUDGET's current usage plist."
  (check-type budget workflow-budget)
  (list :tokens (%workflow-budget-used budget :tokens)
        :model-cost (%workflow-budget-current-model-cost budget)
        :tool-calls (%workflow-budget-used budget :tool-calls)
        :duration (%workflow-budget-used budget :wall-clock)
        :concurrency (%workflow-budget-used budget :concurrent-runs)))

(defun workflow-budget-data (budget)
  "Return a portable plist representation of BUDGET."
  (cond
    ((null budget) nil)
    ((typep budget 'workflow-budget)
     (list :id (budget-id budget)
           :max-model-tokens (budget-max-model-tokens budget)
           :max-model-cost (budget-max-model-cost budget)
           :max-tool-calls (budget-max-tool-calls budget)
           :max-duration (budget-max-duration budget)
           :max-concurrency (budget-max-concurrency budget)
           :current-usage (budget-current-usage budget)
           :deadline (budget-deadline budget)))
    ((typep budget 'orchestration-budget)
     (list :id (budget-id budget)
           :deadline (budget-deadline budget)))
    (t budget)))

(defun workflow-budget-from-spec (value &key (id :workflow-budget) name now)
  "Normalize VALUE to NIL, WORKFLOW-BUDGET, or ORCHESTRATION-BUDGET."
  (cond
    ((null value) nil)
    ((typep value 'workflow-budget) value)
    ((typep value 'orchestration-budget) value)
    ((%plist-p value)
     (let ((effective-plist value))
       (apply #'make-workflow-budget
              (append
               (list :id (or (getf effective-plist :id) id)
                     :name (or (getf effective-plist :name) name)
                     :now (or now (platform-monotonic-seconds)))
               (loop for (key val) on effective-plist by #'cddr
                     unless (member key '(:id :name :now) :test #'eq)
                       append (list (case key
                                      (:max-cost :max-model-cost)
                                      (:max-tokens :max-model-tokens)
                                      (otherwise key))
                                    val))))))
    (t
     (%workflow-policy-invalid
      (format nil "Workflow budget spec must be NIL or a plist, got ~S." value)))))
