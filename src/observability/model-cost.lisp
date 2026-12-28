(in-package #:ailh-observability)

;;; Model lifecycle event usage/cost extraction and aggregation

(defparameter +model-lifecycle-event-types+
  '(:model/request-started :model/request-completed :model/request-failed
    :model/stream-started :model/stream-completed :model/stream-cancelled))

(defparameter +model-terminal-event-types+
  '(:model/request-completed :model/request-failed
    :model/stream-completed :model/stream-cancelled))

(defun %model-event-plist-p (value)
  (and (%observability-proper-list-p value)
       (evenp (length value))
       (or (null value)
           (loop for (key nil) on value by #'cddr
                 always (keywordp key)))))

(defun %model-event-usage-value (usage key)
  (let ((value (and (%model-event-plist-p usage) (getf usage key))))
    (and (realp value) value)))

(defun %model-event-cost-source (cost usage-source)
  (let ((source (and (%model-event-plist-p cost) (getf cost :source))))
    (cond
      ((member source +cost-calculation-sources+ :test #'eq) source)
      ((and cost (getf cost :available-p)
            (eq usage-source :provider))
       :pricing-table)
      (t :estimated))))

(defun %model-event-cost-metadata (event-type payload)
  (list :event-type event-type
        :request-id (getf payload :request-id)
        :operation (getf payload :operation)
        :status (getf payload :status)
        :provider-id (getf payload :provider-id)
        :model (getf payload :model)
        :finish-reason (getf payload :finish-reason)
        :usage-source (getf payload :usage-source)
        :estimated-p (not (null (getf payload :uncertain-execution-p)))
        :trace-id (getf payload :trace-id)
        :correlation-id (getf payload :correlation-id)
        :agent-id (getf payload :agent-id)
        :run-id (getf payload :run-id)
        :session-id (getf payload :session-id)))

(defun %model-event-make-cost-record (event-type payload cost-type quantity amount
                                                         currency source run-id)
  (make-cost-record
   :run-id (or run-id (getf payload :run-id) (getf payload :request-id))
   :operation-id (getf payload :request-id)
   :cost-type cost-type
   :provider (getf payload :provider-id)
   :quantity quantity
   :unit "tokens"
   :amount amount
   :currency currency
   :calculation-source source
   :metadata (%model-event-cost-metadata event-type payload)))

(defun model-event-cost-records (event-type payload &key run-id)
  "Return COST-RECORDs derived from a model lifecycle EVENT-TYPE/PAYLOAD.

Only terminal model events with usage or cost data produce records. Input and
output tokens become :MODEL-INPUT and :MODEL-OUTPUT records; unavailable costs
keep NIL amounts and are marked :ESTIMATED rather than presented as invoices."
  (unless (member event-type +model-lifecycle-event-types+ :test #'eq)
    (error 'observability-error
           :reason (format nil "Unknown model lifecycle event type ~S." event-type)))
  (unless (%model-event-plist-p payload)
    (error 'observability-error
           :reason (format nil "Model event payload must be a property list, got ~S."
                           payload)))
  (unless (member event-type +model-terminal-event-types+ :test #'eq)
    (return-from model-event-cost-records nil))
  (let* ((usage (getf payload :usage))
         (cost (getf payload :cost))
         (prompt (or (%model-event-usage-value usage :prompt-tokens) 0))
         (completion (or (%model-event-usage-value usage :completion-tokens) 0))
         (usage-source (getf payload :usage-source))
         (available-p (and (%model-event-plist-p cost)
                           (getf cost :available-p)))
         (source (%model-event-cost-source cost usage-source))
         (currency (and available-p (getf cost :currency)))
         (input-cost (and available-p (getf cost :input-cost)))
         (output-cost (and available-p (getf cost :output-cost)))
         (effective-run-id (or run-id (getf payload :run-id)
                               (getf payload :request-id)))
         (records '()))
    (when (plusp prompt)
      (push (%model-event-make-cost-record
             event-type payload :model-input prompt input-cost
             currency source effective-run-id)
            records))
    (when (plusp completion)
      (push (%model-event-make-cost-record
             event-type payload :model-output completion output-cost
             currency source effective-run-id)
            records))
    (nreverse records)))

(defun %model-event-entry (entry)
  (cond
    ((and (consp entry)
          (= (length entry) 2)
          (keywordp (first entry))
          (member (first entry) +model-lifecycle-event-types+ :test #'eq))
     (values (first entry) (second entry)))
    ((and (%model-event-plist-p entry)
          (member (getf entry :event-type)
                  +model-lifecycle-event-types+ :test #'eq)
          (getf entry :payload))
     (values (getf entry :event-type) (getf entry :payload)))
    (t
     (error 'observability-error
            :reason (format nil "Invalid model event entry ~S." entry)))))

(defun %model-event-add-usage (totals usage)
  (when usage
    (dolist (key '(:prompt-tokens :completion-tokens :total-tokens
                   :cached-input-tokens :reasoning-tokens
                   :audio-input-tokens :audio-output-tokens
                   :image-input-tokens))
      (let ((value (getf usage key)))
        (when (realp value)
          (setf (getf totals key) (+ (or (getf totals key) 0) value))))))
  totals)

(defun aggregate-model-event-usage-cost (entries &key run-id)
  "Aggregate usage, latency, and cost data from model lifecycle ENTRIES.

ENTRIES is a list of (EVENT-TYPE PAYLOAD) lists or plists containing
:EVENT-TYPE and :PAYLOAD. When RUN-ID is supplied only entries whose payload
:run-id matches RUN-ID are counted. Returns deterministic totals including
cumulative token usage, usage-source counts, per-request accounting entries,
cost records, and cost amount/type aggregation."
  (unless (%observability-proper-list-p entries)
    (error 'observability-error
           :reason (format nil "Model event entries must be a proper list, got ~S."
                           entries)))
  (let ((event-count 0)
        (terminal-count 0)
        (completed-count 0)
        (failed-count 0)
        (cancelled-count 0)
        (usage-totals '())
        (usage-sources (make-hash-table :test #'eq))
        (requests '())
        (records '())
        (latency-seconds 0.0)
        (max-latency-seconds nil)
        (estimated-p nil))
    (dolist (entry entries)
      (multiple-value-bind (event-type payload) (%model-event-entry entry)
        (unless (%model-event-plist-p payload)
          (error 'observability-error
                 :reason (format nil "Model event payload must be a property list, got ~S."
                                 payload)))
        (let ((entry-run-id (getf payload :run-id)))
          (when (or (null run-id)
                    (equal run-id entry-run-id)
                    (and (null entry-run-id)
                         (equal run-id (getf payload :request-id))))
            (incf event-count)
            (when (member event-type +model-terminal-event-types+ :test #'eq)
              (incf terminal-count)
              (let ((status (getf payload :status)))
                (cond
                  ((eq status :completed) (incf completed-count))
                  ((eq status :cancelled) (incf cancelled-count))
                  (t (incf failed-count))))
              (let ((usage (getf payload :usage))
                    (duration (getf payload :duration-seconds))
                    (cost (getf payload :cost)))
                (when (or (eq (getf payload :usage-source) :estimated)
                          (and usage (getf usage :estimated-p))
                          (and cost (getf cost :estimated-p)))
                  (setf estimated-p t))
                (when duration
                  (incf latency-seconds (max 0 duration))
                  (setf max-latency-seconds
                        (if max-latency-seconds
                            (max max-latency-seconds duration)
                            duration)))
                (setf usage-totals (%model-event-add-usage usage-totals usage))
                (let ((source (or (getf payload :usage-source) :unavailable)))
                  (setf (gethash source usage-sources)
                        (1+ (gethash source usage-sources 0))))
                (push (list :event-type event-type
                            :request-id (getf payload :request-id)
                            :operation (getf payload :operation)
                            :status (getf payload :status)
                            :provider-id (getf payload :provider-id)
                            :model (getf payload :model)
                            :finish-reason (getf payload :finish-reason)
                            :usage (copy-tree usage)
                            :usage-source (getf payload :usage-source)
                            :cost (copy-tree cost)
                            :duration-seconds duration
                            :error-category (getf payload :error-category)
                            :error-code (getf payload :error-code))
                      requests)
                (dolist (record (model-event-cost-records event-type payload
                                                          :run-id run-id))
                  (push record records))))))))
    (setf records (nreverse records)
          requests (nreverse requests))
    (list :run-id run-id
          :event-count event-count
          :terminal-event-count terminal-count
          :completed-count completed-count
          :failed-count failed-count
          :cancelled-count cancelled-count
          :usage (list :prompt-tokens (or (getf usage-totals :prompt-tokens) 0)
                       :completion-tokens (or (getf usage-totals :completion-tokens) 0)
                       :total-tokens (or (getf usage-totals :total-tokens) 0)
                       :cached-input-tokens
                       (or (getf usage-totals :cached-input-tokens) 0)
                       :reasoning-tokens
                       (or (getf usage-totals :reasoning-tokens) 0)
                       :audio-input-tokens
                       (or (getf usage-totals :audio-input-tokens) 0)
                       :audio-output-tokens
                       (or (getf usage-totals :audio-output-tokens) 0)
                       :image-input-tokens
                       (or (getf usage-totals :image-input-tokens) 0)
                       :estimated-p (not (null estimated-p)))
          :usage-source-counts
          (sort (loop for source being the hash-keys of usage-sources
                        using (hash-value count)
                      collect (cons source count))
                #'string< :key (lambda (entry) (symbol-name (car entry))))
          :latency-seconds latency-seconds
          :max-latency-seconds max-latency-seconds
          :requests requests
          :cost-records records
          :cost (aggregate-cost-records records :run-id run-id))))
