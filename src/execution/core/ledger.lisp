(in-package #:ailh-execution-core)

;;; Execution backend usage ledger and backend-level budgets

(defparameter +execution-usage-resources+
  '(:executions :turns :tool-calls :tokens :cpu-time :wall-clock-time
    :memory-bytes :disk-bytes :output-bytes :network-bytes :process-count
    :artifacts)
  "Standard execution usage resource keys understood by the ledger.")

(defun %ledger-invalid (condition-type reason)
  (error condition-type :reason reason))

(defun %usage-normalize (usage description)
  (unless (or (null usage) (%proper-plist-p usage))
    (%ledger-invalid 'invalid-execution-usage
                     (format nil "~A must be NIL or a property list, got ~S." description usage)))
  (let ((normalized '()))
    (loop for (key value) on usage by #'cddr
          do (unless (keywordp key)
               (%ledger-invalid 'invalid-execution-usage
                                (format nil "~A keys must be keywords, got ~S." description key)))
             (unless (and (realp value) (not (minusp value)))
               (%ledger-invalid 'invalid-execution-usage
                                (format nil "~A ~S must be a non-negative real, got ~S."
                                        description key value)))
             (setf (getf normalized key) value))
    normalized))

(defun normalize-execution-usage (usage &optional (description "Execution usage"))
  "Return a validated copy of USAGE as a plist of non-negative numeric resources."
  (%usage-normalize usage description))

(defun %usage-add (left right)
  (let ((result (copy-list left)))
    (loop for (key value) on right by #'cddr
          do (setf (getf result key) (+ (getf result key 0) value)))
    result))

(defun %usage-subtract (left right)
  (let ((result (copy-list left)))
    (loop for (key value) on right by #'cddr
          do (setf (getf result key) (- (getf result key 0) value)))
    result))

(defun %usage-zeroed ()
  (loop for resource in +execution-usage-resources+
        append (list resource 0)))

(defun %usage-with-standard-zeros (usage)
  (let ((result (%usage-zeroed)))
    (loop for (key value) on usage by #'cddr
          do (setf (getf result key) value))
    result))

(defun %usage-key-order (usage extra)
  (let ((keys '()))
    (dolist (resource +execution-usage-resources+)
      (unless (member resource keys :test #'eq)
        (setf keys (append keys (list resource)))))
    (loop for (key nil) on usage by #'cddr
          do (unless (member key keys :test #'eq)
               (setf keys (append keys (list key)))))
    (loop for (key nil) on extra by #'cddr
          do (unless (member key keys :test #'eq)
               (setf keys (append keys (list key)))))
    keys))

(defun %ledger-usage-resources-valid (limits)
  (and (%proper-plist-p limits)
       (loop for (key value) on limits by #'cddr
             always (and (keywordp key)
                         (realp value)
                         (not (minusp value))))))

(defun %ledger-normalize-backend-limits (limits)
  (unless (or (null limits) (%proper-plist-p limits))
    (%ledger-invalid 'invalid-execution-backend
                     "Execution ledger limits must be NIL or a property list."))
  (when limits
    (loop for (key value) on limits by #'cddr
          do (unless (or (keywordp key)
                         (and (symbolp key) key)
                         (and (stringp key) (plusp (length key))))
               (%ledger-invalid 'invalid-execution-backend
                                (format nil "Execution ledger backend id must be an identifier, got ~S." key)))
             (unless (or (null value) (%ledger-usage-resources-valid value))
               (%ledger-invalid 'invalid-execution-backend
                                (format nil "Execution ledger limits for ~S must be resource plist, got ~S."
                                        key value)))))
  (copy-tree limits))

(defclass execution-reservation ()
  ((id :initarg :id :reader execution-reservation-id)
   (backend-id :initarg :backend-id :reader execution-reservation-backend-id)
   (usage :initarg :usage :reader %execution-reservation-usage)
   (principal-id :initarg :principal-id :initform nil
                 :reader execution-reservation-principal-id)
   (agent-id :initarg :agent-id :initform nil
             :reader execution-reservation-agent-id)
   (active-p :initform t :accessor %execution-reservation-active-p))
  (:documentation "Pending backend budget reservation created before execution and committed or released afterwards."))

(defun execution-reservation-usage (reservation)
  "Return the usage recorded for RESERVATION."
  (check-type reservation execution-reservation)
  (copy-tree (%execution-reservation-usage reservation)))

(defun execution-reservation-active-p (reservation)
  "Return true when RESERVATION is still active."
  (check-type reservation execution-reservation)
  (and (%execution-reservation-active-p reservation) t))

(defclass execution-usage-ledger ()
  ((limits :initarg :limits :initform nil :accessor %execution-usage-ledger-limits)
   (default-limits :initarg :default-limits :initform nil
                   :accessor %execution-usage-ledger-default-limits)
   (backend-usage :initform (make-hash-table :test #'equal)
                  :reader %ledger-backend-usage)
   (principal-usage :initform (make-hash-table :test #'equal)
                    :reader %ledger-principal-usage)
   (agent-usage :initform (make-hash-table :test #'equal)
                :reader %ledger-agent-usage)
   (backend-order :initform nil :accessor %ledger-backend-order)
   (reserved :initform (make-hash-table :test #'equal)
             :reader %ledger-reserved)
   (reservations :initform (make-hash-table :test #'equal)
                 :reader %ledger-reservations)
   (reservation-order :initform nil :accessor %ledger-reservation-order)
   (next-reservation :initform 1 :accessor %ledger-next-reservation)
   (records :initform nil :accessor %ledger-records)
   (next-sequence :initform 1 :accessor %ledger-next-sequence)
   (max-records :initarg :max-records :initform 1000
                :reader execution-usage-ledger-max-records)
   (lock :initform (make-lock :name "execution-usage-ledger")
         :reader %ledger-lock))
  (:documentation "Thread-safe execution resource usage ledger with per-backend budgets and bounded execution records."))

(defmethod initialize-instance :after ((ledger execution-usage-ledger) &key)
  (let ((limits (execution-usage-ledger-limits ledger))
        (default-limits (execution-usage-ledger-default-limits ledger))
        (max-records (execution-usage-ledger-max-records ledger)))
    (when (and limits (%ledger-usage-resources-valid limits))
      ;; Convenience: a flat resource plist is treated as default limits.
      (setf (slot-value ledger 'default-limits)
            (or default-limits (copy-tree limits))
            (slot-value ledger 'limits) nil)
      (setf limits nil))
    (setf (slot-value ledger 'limits) (%ledger-normalize-backend-limits limits)
          (slot-value ledger 'default-limits)
          (or (and default-limits
                   (progn
                     (unless (%ledger-usage-resources-valid default-limits)
                       (%ledger-invalid 'invalid-execution-backend
                                        "Execution ledger default-limits must be a resource limit plist."))
                     (copy-tree default-limits)))
              nil))
    (unless (and (integerp max-records) (plusp max-records))
      (%ledger-invalid 'invalid-execution-backend
                       "Execution ledger max-records must be a positive integer."))))

(defun make-execution-usage-ledger (&key limits default-limits (max-records 1000))
  "Create an EXECUTION-USAGE-LEDGER.

LIMITS maps backend ids to resource limit plists (for example
`(:echo (:executions 5 :tokens 1000))`); a flat resource plist or
DEFAULT-LIMITS applies to all backends. Explicit per-backend limits override
default resources."
  (make-instance 'execution-usage-ledger
                 :limits limits
                 :default-limits default-limits
                 :max-records max-records))

(defun execution-usage-ledger-limits (ledger)
  "Return a copy of LEDGER's configured budget limits."
  (check-type ledger execution-usage-ledger)
  (copy-tree (%execution-usage-ledger-limits ledger)))

(defun execution-usage-ledger-default-limits (ledger)
  "Return the default budget limits for an execution usage ledger."
  (check-type ledger execution-usage-ledger)
  (copy-tree (%execution-usage-ledger-default-limits ledger)))

(defun %ledger-effective-limits (ledger backend-id)
  (let ((result '()))
    (dolist (source (list (%execution-usage-ledger-default-limits ledger)
                          (getf (%execution-usage-ledger-limits ledger) :default)
                          (getf (%execution-usage-ledger-limits ledger) backend-id)))
      (when source
        (loop for (key value) on source by #'cddr
              do (setf (getf result key) value))))
    result))

(defun %ledger-lookup-usage (table key)
  (%usage-with-standard-zeros
   (or (gethash key table) nil)))

(defun execution-usage-ledger-backend-usage (ledger backend-id)
  "Return the cumulative usage plist for BACKEND-ID (zero-filled for standard resources)."
  (check-type ledger execution-usage-ledger)
  (with-lock ((%ledger-lock ledger))
    (%ledger-lookup-usage (%ledger-backend-usage ledger) backend-id)))

(defun %ledger-principal-usage-locked (ledger principal-id backend-id)
  (let ((aggregate nil))
    (maphash (lambda (key usage)
               (when (and (equal (car key) principal-id)
                          (or (null backend-id) (equal (cdr key) backend-id)))
                 (setf aggregate (%usage-add aggregate usage))))
             (%ledger-principal-usage ledger))
    (%usage-with-standard-zeros aggregate)))

(defun execution-usage-ledger-principal-usage (ledger principal-id &key backend-id)
  "Return cumulative usage attributed to PRINCIPAL-ID, optionally for BACKEND-ID."
  (check-type ledger execution-usage-ledger)
  (with-lock ((%ledger-lock ledger))
    (%ledger-principal-usage-locked ledger principal-id backend-id)))

(defun execution-usage-ledger-agent-usage (ledger agent-id &key backend-id)
  "Return cumulative usage attributed to AGENT-ID, optionally for BACKEND-ID."
  (check-type ledger execution-usage-ledger)
  (let ((aggregate nil))
    (with-lock ((%ledger-lock ledger))
      (maphash (lambda (key usage)
                 (when (and (equal (car key) agent-id)
                            (or (null backend-id) (equal (cdr key) backend-id)))
                   (setf aggregate (%usage-add aggregate usage))))
               (%ledger-agent-usage ledger)))
    (%usage-with-standard-zeros aggregate)))

(defun execution-usage-ledger-remaining (ledger backend-id &optional resource)
  "Return remaining backend budget for RESOURCE, or a plist of limited resources.

NIL is returned when unbounded. A limited exhausted resource returns 0."
  (check-type ledger execution-usage-ledger)
  (with-lock ((%ledger-lock ledger))
    (let* ((limits (%ledger-effective-limits ledger backend-id))
           (used (%ledger-effective-used-locked ledger backend-id)))
      (if resource
          (let ((limit (getf limits resource)))
            (and limit (max 0 (- limit (getf used resource 0)))))
          (let ((result '()))
            (loop for (key value) on limits by #'cddr
                  do (setf (getf result key)
                           (max 0 (- value (getf used key 0)))))
            result)))))

(defun execution-usage-ledger-exhausted-p (ledger backend-id &optional resource)
  "Return true when BACKEND-ID reached a backend budget resource limit."
  (check-type ledger execution-usage-ledger)
  (with-lock ((%ledger-lock ledger))
    (let* ((limits (%ledger-effective-limits ledger backend-id))
           (used (%ledger-effective-used-locked ledger backend-id)))
      (if resource
          (let ((limit (getf limits resource)))
            (and limit (>= (getf used resource 0) limit)))
          (loop for (key value) on limits by #'cddr
                thereis (>= (getf used key 0) value))))))

(defun %ledger-effective-used-locked (ledger backend-id)
  (%usage-add (gethash backend-id (%ledger-backend-usage ledger))
              (gethash backend-id (%ledger-reserved ledger))))

(defun %ledger-remove-reservation-locked (ledger reservation)
  (let* ((id (execution-reservation-id reservation))
         (backend-id (execution-reservation-backend-id reservation))
         (usage (execution-reservation-usage reservation)))
    (when (gethash id (%ledger-reservations ledger))
      (remhash id (%ledger-reservations ledger))
      (setf (%ledger-reservation-order ledger)
            (remove id (%ledger-reservation-order ledger) :test #'equal))
      (let ((remaining (%usage-subtract
                        (or (gethash backend-id (%ledger-reserved ledger)) nil)
                        usage)))
        (if (some (lambda (key) (plusp (getf remaining key 0)))
                  (%usage-key-order remaining nil))
            (setf (gethash backend-id (%ledger-reserved ledger)) remaining)
            (remhash backend-id (%ledger-reserved ledger))))
      (setf (%execution-reservation-active-p reservation) nil)
      t)))

(defun %ledger-record-apply-locked (ledger backend-id normalized
                                    principal-id agent-id execution-id now)
  (let ((updated (%usage-add (gethash backend-id (%ledger-backend-usage ledger))
                             normalized)))
    (unless (nth-value 1 (gethash backend-id (%ledger-backend-usage ledger)))
      (setf (%ledger-backend-order ledger)
            (append (%ledger-backend-order ledger) (list backend-id))))
    (setf (gethash backend-id (%ledger-backend-usage ledger)) updated)
    (when principal-id
      (let ((key (cons principal-id backend-id)))
        (setf (gethash key (%ledger-principal-usage ledger))
              (%usage-add (gethash key (%ledger-principal-usage ledger)) normalized))))
    (when agent-id
      (let ((key (cons agent-id backend-id)))
        (setf (gethash key (%ledger-agent-usage ledger))
              (%usage-add (gethash key (%ledger-agent-usage ledger)) normalized))))
    (let ((sequence (%ledger-next-sequence ledger)))
      (setf (%ledger-next-sequence ledger) (1+ sequence))
      (setf (%ledger-records ledger)
            (append (%ledger-records ledger)
                    (list (list :sequence sequence
                                :backend-id backend-id
                                :principal-id principal-id
                                :agent-id agent-id
                                :execution-id execution-id
                                :usage (copy-list normalized)
                                :recorded-at now))))
      (let ((max-records (execution-usage-ledger-max-records ledger)))
        (when (> (length (%ledger-records ledger)) max-records)
          (setf (%ledger-records ledger)
                (last (%ledger-records ledger) max-records))))
      (values updated sequence))))

(defun %ledger-check-additional (ledger backend-id used additional)
  (let ((limits (%ledger-effective-limits ledger backend-id)))
    (dolist (resource (%usage-key-order additional limits))
      (let ((limit (getf limits resource)))
        (when limit
          (let ((current (getf used resource 0))
                (amount (getf additional resource 0)))
            (when (> (+ current amount) limit)
              (error 'execution-budget-exceeded
                     :backend-id backend-id
                     :resource resource
                     :limit limit
                     :used current
                     :requested amount
                     :reason (format nil "Backend ~S resource ~S budget exceeded."
                                     backend-id resource)))))))))

(defun execution-usage-ledger-check (ledger backend-id &key usage (enforce t))
  "Check whether adding USAGE to BACKEND-ID would exceed its budget.

Returns true when allowed; signals EXECUTION-BUDGET-EXCEEDED when ENFORCE is true."
  (check-type ledger execution-usage-ledger)
  (let ((normalized (%usage-normalize usage "Execution usage check")))
    (with-lock ((%ledger-lock ledger))
      (let ((used (%ledger-effective-used-locked ledger backend-id)))
        (when enforce
          (%ledger-check-additional ledger backend-id used normalized))))
    t))

(defun execution-usage-ledger-reserve (ledger backend-id &key (usage '(:executions 1))
                                                          principal-id agent-id
                                                          (enforce t))
  "Reserve backend capacity for USAGE before execution and return a reservation.

Pending reservations count against backend budgets until committed via
EXECUTION-USAGE-LEDGER-COMMIT or released via EXECUTION-USAGE-LEDGER-RELEASE."
  (check-type ledger execution-usage-ledger)
  (let ((normalized (%usage-normalize usage "Execution reservation usage"))
        (reservation nil))
    (with-lock ((%ledger-lock ledger))
      (let ((effective (%ledger-effective-used-locked ledger backend-id)))
        (when enforce
          (%ledger-check-additional ledger backend-id effective normalized)))
      (let ((id (format nil "reservation-~D" (%ledger-next-reservation ledger))))
        (setf (%ledger-next-reservation ledger) (1+ (%ledger-next-reservation ledger))
              reservation (make-instance 'execution-reservation
                                         :id id
                                         :backend-id backend-id
                                         :usage normalized
                                         :principal-id principal-id
                                         :agent-id agent-id))
        (setf (gethash backend-id (%ledger-reserved ledger))
              (%usage-add (gethash backend-id (%ledger-reserved ledger)) normalized))
        (setf (gethash id (%ledger-reservations ledger)) reservation)
        (setf (%ledger-reservation-order ledger)
              (append (%ledger-reservation-order ledger) (list id)))))
    reservation))

(defun execution-usage-ledger-commit (ledger reservation &key usage execution-id
                                                            (enforce t)
                                                            (now (platform-universal-time)))
  "Commit RESERVATION with actual USAGE, enforcing backend budgets atomically.

When USAGE is NIL the reserved usage is committed. Returns the updated backend
usage plist and new record sequence. Signals EXECUTION-BUDGET-EXCEEDED without
recording when actual usage would exceed a backend limit."
  (check-type ledger execution-usage-ledger)
  (check-type reservation execution-reservation)
  (with-lock ((%ledger-lock ledger))
    (unless (gethash (execution-reservation-id reservation) (%ledger-reservations ledger))
      (%ledger-invalid 'invalid-execution-usage
                       "Execution reservation is not active."))
    (let* ((reserved-usage (execution-reservation-usage reservation))
           (backend-id (execution-reservation-backend-id reservation))
           (actual (%usage-normalize (or usage reserved-usage) "Execution usage")))
      (unless (loop for (key nil) on actual by #'cddr thereis (eq key :executions))
        (let ((reserved-executions (getf reserved-usage :executions 0)))
          (when (plusp reserved-executions)
            (setf (getf actual :executions) reserved-executions))))
      (%ledger-remove-reservation-locked ledger reservation)
      (let ((effective (%ledger-effective-used-locked ledger backend-id)))
        (when enforce
          (%ledger-check-additional ledger backend-id effective actual))
        (%ledger-record-apply-locked
         ledger backend-id actual
         (execution-reservation-principal-id reservation)
         (execution-reservation-agent-id reservation)
         execution-id now)))))

(defun execution-usage-ledger-release (ledger reservation)
  "Release a pending RESERVATION without recording usage. Returns true when released."
  (check-type ledger execution-usage-ledger)
  (check-type reservation execution-reservation)
  (with-lock ((%ledger-lock ledger))
    (and (%ledger-remove-reservation-locked ledger reservation) t)))

(defun execution-usage-ledger-reserved-usage (ledger backend-id)
  "Return pending reserved usage for BACKEND-ID."
  (check-type ledger execution-usage-ledger)
  (with-lock ((%ledger-lock ledger))
    (%usage-with-standard-zeros (gethash backend-id (%ledger-reserved ledger)))))

(defun execution-usage-ledger-reservations (ledger &key backend-id)
  "Return active reservation summary plists for LEDGER."
  (check-type ledger execution-usage-ledger)
  (with-lock ((%ledger-lock ledger))
    (let (result)
      (dolist (id (%ledger-reservation-order ledger))
        (let ((reservation (gethash id (%ledger-reservations ledger))))
          (when (and reservation
                     (or (null backend-id)
                         (equal backend-id (execution-reservation-backend-id reservation))))
            (setf result
                  (append result
                          (list (list :id (execution-reservation-id reservation)
                                      :backend-id (execution-reservation-backend-id reservation)
                                      :usage (execution-reservation-usage reservation)
                                      :principal-id (execution-reservation-principal-id reservation)
                                      :agent-id (execution-reservation-agent-id reservation))))))))
      result)))

(defun execution-usage-ledger-record (ledger backend-id usage
                                      &key principal-id agent-id execution-id
                                        (count-execution t) (enforce t)
                                        (now (platform-universal-time)))
  "Record execution USAGE for BACKEND-ID, enforcing backend budgets atomically.

When COUNT-EXECUTION is true (default) one :EXECUTIONS is added to USAGE.
Returns the updated cumulative backend usage plist."
  (check-type ledger execution-usage-ledger)
  (let ((normalized (%usage-normalize usage "Execution usage")))
    (when count-execution
      (setf (getf normalized :executions) (1+ (getf normalized :executions 0))))
    (with-lock ((%ledger-lock ledger))
      (let ((effective (%ledger-effective-used-locked ledger backend-id)))
        (when enforce
          (%ledger-check-additional ledger backend-id effective normalized))
        (%ledger-record-apply-locked ledger backend-id normalized
                                     principal-id agent-id execution-id now)))))

(defun execution-usage-ledger-records (ledger &key since backend-id principal-id agent-id)
  "Return ledger execution records, optionally filtered.

SINCE is an exclusive lower bound on record sequence (records with sequence >
SINCE are returned)."
  (check-type ledger execution-usage-ledger)
  (let (result)
    (with-lock ((%ledger-lock ledger))
      (dolist (record (%ledger-records ledger))
        (when (and (or (null since) (> (getf record :sequence) since))
                   (or (null backend-id)
                       (equal backend-id (getf record :backend-id)))
                   (or (null principal-id)
                       (equal principal-id (getf record :principal-id)))
                   (or (null agent-id)
                       (equal agent-id (getf record :agent-id))))
          (setf result (append result (list (copy-tree record)))))))
    result))

(defun execution-usage-ledger-snapshot (ledger)
  "Return a portable deterministic snapshot plist of LEDGER."
  (check-type ledger execution-usage-ledger)
  (with-lock ((%ledger-lock ledger))
    (let ((backends nil)
          (principals nil)
          (agents nil)
          (reserved '()))
      (dolist (id (%ledger-backend-order ledger))
        (let ((effective (%ledger-effective-used-locked ledger id)))
          (setf backends
                (append backends
                        (list (list :backend-id id
                                    :usage (%usage-with-standard-zeros
                                            (gethash id (%ledger-backend-usage ledger)))
                                    :reserved (%usage-with-standard-zeros
                                               (gethash id (%ledger-reserved ledger)))
                                    :remaining
                                    (let ((result '()))
                                      (loop for (key value) on (%ledger-effective-limits ledger id)
                                            by #'cddr
                                            do (setf (getf result key)
                                                     (max 0 (- value
                                                               (getf effective key 0)))))
                                      result)))))))
      (dolist (id (%ledger-reservation-order ledger))
        (let ((reservation (gethash id (%ledger-reservations ledger))))
          (when reservation
            (setf reserved
                  (append reserved
                          (list (list :id id
                                      :backend-id (execution-reservation-backend-id reservation)
                                      :usage (execution-reservation-usage reservation))))))))
      (maphash (lambda (key usage)
                 (setf principals
                       (append principals
                               (list (list :principal-id (car key)
                                           :backend-id (cdr key)
                                           :usage (%usage-with-standard-zeros usage))))))
               (%ledger-principal-usage ledger))
      (maphash (lambda (key usage)
                 (setf agents
                       (append agents
                               (list (list :agent-id (car key)
                                           :backend-id (cdr key)
                                           :usage (%usage-with-standard-zeros usage))))))
               (%ledger-agent-usage ledger))
      (list :limits (copy-tree (%execution-usage-ledger-limits ledger))
            :default-limits (copy-tree (%execution-usage-ledger-default-limits ledger))
            :max-records (execution-usage-ledger-max-records ledger)
            :backends backends
            :principals principals
            :agents agents
            :reserved reserved
            :record-count (length (%ledger-records ledger))
            :records (copy-tree (%ledger-records ledger))))))

(defun execution-usage-ledger-data (ledger)
  "Return a safe portable representation of LEDGER for persistence."
  (execution-usage-ledger-snapshot ledger))

(defun execution-usage-ledger-from-data (data)
  "Restore an EXECUTION-USAGE-LEDGER from DATA produced by EXECUTION-USAGE-LEDGER-DATA."
  (unless (or (null data) (%proper-plist-p data))
    (%ledger-invalid 'invalid-execution-backend
                     "Execution ledger data must be NIL or a property list."))
  (let ((ledger (make-execution-usage-ledger
                 :limits (getf data :limits)
                 :default-limits (getf data :default-limits)
                 :max-records (or (getf data :max-records)
                                  1000))))
    (with-lock ((%ledger-lock ledger))
      (dolist (entry (getf data :backends))
        (let ((id (getf entry :backend-id))
              (usage (%usage-normalize (getf entry :usage) "Ledger backend usage")))
          (setf (gethash id (%ledger-backend-usage ledger)) usage)
          (unless (member id (%ledger-backend-order ledger) :test #'equal)
            (setf (%ledger-backend-order ledger)
                  (append (%ledger-backend-order ledger) (list id)))))))
    (dolist (entry (getf data :principals))
      (with-lock ((%ledger-lock ledger))
        (setf (gethash (cons (getf entry :principal-id) (getf entry :backend-id))
                       (%ledger-principal-usage ledger))
              (%usage-normalize (getf entry :usage) "Ledger principal usage"))))
    (dolist (entry (getf data :agents))
      (with-lock ((%ledger-lock ledger))
        (setf (gethash (cons (getf entry :agent-id) (getf entry :backend-id))
                       (%ledger-agent-usage ledger))
              (%usage-normalize (getf entry :usage) "Ledger agent usage"))))
    (let ((records (mapcar (lambda (record)
                             (let ((copy (copy-tree record)))
                               (setf (getf copy :usage)
                                     (%usage-normalize (getf copy :usage)
                                                       "Ledger record usage"))
                               copy))
                           (getf data :records))))
      (with-lock ((%ledger-lock ledger))
        (setf (%ledger-records ledger) records
              (%ledger-next-sequence ledger)
              (1+ (loop for record in records
                        maximize (or (getf record :sequence) 0) into max-seq
                        finally (return max-seq))))))
    ledger))

(defun execution-usage-ledger-reset (ledger)
  "Clear usage, records, and sequence counters while preserving limits."
  (check-type ledger execution-usage-ledger)
  (with-lock ((%ledger-lock ledger))
    (maphash (lambda (id reservation)
               (declare (ignore id))
               (setf (%execution-reservation-active-p reservation) nil))
             (%ledger-reservations ledger))
    (clrhash (%ledger-backend-usage ledger))
    (clrhash (%ledger-principal-usage ledger))
    (clrhash (%ledger-agent-usage ledger))
    (clrhash (%ledger-reserved ledger))
    (clrhash (%ledger-reservations ledger))
    (setf (%ledger-backend-order ledger) nil
          (%ledger-reservation-order ledger) nil
          (%ledger-next-reservation ledger) 1
          (%ledger-records ledger) nil
          (%ledger-next-sequence ledger) 1))
  ledger)

(defun %usage-source (value description)
  (when value
    (%usage-normalize value description)))

(defun execution-result-usage (result &key (include-execution t))
  "Extract normalized resource usage from RESULT.

Sources in precedence order: RESULT's RESOURCE-USAGE slot, metadata
`:EXECUTION-USAGE`, `:RESOURCE-USAGE`, `:USAGE`, and `:COORDINATION-USAGE`.
Missing duration and output size are derived from the result when available.
When INCLUDE-EXECUTION is true (default), `:EXECUTIONS 1` is added if absent."
  (check-type result execution-result)
  (let* ((metadata (execution-result-metadata result))
         (sources
           (list (execution-result-resource-usage result)
                 (and metadata (getf metadata :execution-usage))
                 (and metadata (getf metadata :resource-usage))
                 (and metadata (getf metadata :usage))
                 (and metadata (getf metadata :coordination-usage))))
         (merged '())
         (seen '()))
    (dolist (source sources)
      (let ((normalized (%usage-source source "Execution result usage")))
        (loop for (key value) on normalized by #'cddr
              do (unless (member key seen :test #'eq)
                   (setf seen (append seen (list key))
                         (getf merged key) value)))))
    (let ((duration (execution-result-duration result)))
      (when (and duration (not (member :wall-clock-time seen :test #'eq)))
        (setf (getf merged :wall-clock-time) duration
              seen (append seen '(:wall-clock-time)))))
    (let ((stdout (or (execution-result-stdout result) ""))
          (stderr (or (execution-result-stderr result) "")))
      (let ((bytes (+ (length stdout) (length stderr))))
        (when (and (plusp bytes)
                   (not (member :output-bytes seen :test #'eq)))
          (setf (getf merged :output-bytes) bytes
                seen (append seen '(:output-bytes))))))
    (if include-execution
        (unless (member :executions seen :test #'eq)
          (setf (getf merged :executions) 1))
        (setf merged (let ((copy '()))
                       (loop for (key value) on merged by #'cddr
                             unless (eq key :executions)
                               do (setf (getf copy key) value))
                       copy)))
    (%usage-normalize merged "Execution result usage")))
