(in-package #:lisp-harness.session)

(defconstant +compaction-state-metadata-key+ :compaction-state
  "Metadata key holding an optional compaction state plist.")

(defun %tool-usage-entry (table tool-id)
  (or (gethash tool-id table)
      (let ((entry (list :tool-id tool-id
                         :calls 0
                         :results 0
                         :ok 0
                         :error 0
                         :denied 0
                         :cancelled 0
                         :unknown 0)))
        (setf (gethash tool-id table) entry)
        entry)))

(defun session-log-tool-usage (log)
  "Project tool call/result usage counts from LOG deterministically."
  (check-type log <session-log>)
  (let ((table (make-hash-table :test #'eq))
        (order '())
        (total-calls 0)
        (total-results 0))
    (dolist (event (session-log-events log))
      (cond
        ((typep event '<tool-call-event>)
         (let* ((call (tool-call-event-tool-call event))
                (tool-id (tool-call-name call))
                (entry (%tool-usage-entry table tool-id)))
           (unless (member tool-id order :test #'eq)
             (setf order (append order (list tool-id))))
           (incf (getf entry :calls))
           (incf total-calls)))
        ((typep event '<tool-result-event>)
         (let* ((tool-id (tool-result-event-tool-name event))
                (entry (%tool-usage-entry table tool-id))
                (outcome (tool-result-event-outcome event))
                (status (tool-result-event-status event)))
           (unless (member tool-id order :test #'eq)
             (setf order (append order (list tool-id))))
           (incf (getf entry :results))
           (incf total-results)
           (cond
             ((and (eq status :ok) (eq outcome :completed))
              (incf (getf entry :ok)))
             ((eq outcome :denied)
              (incf (getf entry :denied)))
             ((eq outcome :cancelled)
              (incf (getf entry :cancelled)))
             ((eq outcome :unknown)
              (incf (getf entry :unknown)))
             (t
              (incf (getf entry :error))))))))
    (let ((by-tool
            (mapcar
             (lambda (tool-id)
               (let* ((entry (gethash tool-id table))
                      (unresolved (max 0 (- (getf entry :calls)
                                            (getf entry :results)))))
                 (append (copy-list entry)
                         (list :unresolved unresolved))))
             order)))
      (list :total-calls total-calls
            :total-results total-results
            :unresolved (max 0 (- total-calls total-results))
            :by-tool by-tool))))

(defun session-log-token-usage (log)
  "Project token usage totals from successful assistant attempt responses in LOG."
  (check-type log <session-log>)
  (let ((prompt 0)
        (completion 0)
        (total 0)
        (with-usage 0)
        (without-usage 0))
    (dolist (event (session-log-events log))
      (when (and (typep event '<assistant-attempt-end-event>)
                 (eq (assistant-attempt-end-event-status event) :ok))
        (let* ((response (assistant-attempt-end-event-response event))
               (usage (and response (completion-response-usage response))))
          (if usage
              (progn
                (incf with-usage)
                (let ((p (token-usage-prompt-tokens usage))
                      (c (token-usage-completion-tokens usage))
                      (tokens (token-usage-total-tokens usage)))
                  (when p (incf prompt (or p 0)))
                  (when c (incf completion (or c 0)))
                  (incf total (or tokens
                                  (and p c (+ p c))
                                  0))))
              (incf without-usage)))))
    (list :prompt-tokens prompt
          :completion-tokens completion
          :total-tokens total
          :responses-with-usage with-usage
          :responses-without-usage without-usage)))

(defun %compaction-event-summary-content (event)
  (let ((summary (compaction-event-summary event)))
    (and summary (message-content summary))))

(defun %compaction-event-detail (event)
  (list :strategy (compaction-event-strategy event)
        :reason (compaction-event-reason event)
        :start-sequence (compaction-event-start-sequence event)
        :end-sequence (compaction-event-end-sequence event)
        :summary (%compaction-event-summary-content event)
        :pruned-sequences (copy-list (compaction-event-pruned-sequences event))
        :artifact-references (copy-list (compaction-event-artifact-references event))
        :metadata (copy-list (compaction-event-metadata event))))

(defun session-log-compaction-state (log &key metadata)
  "Project compaction state from LOG and optional session METADATA.

When METADATA contains :COMPACTION-STATE, that explicit state plist is
preserved for compatibility with external writers. Otherwise state is derived
from <COMPACTION-EVENT> records in LOG: the last summary message, compaction
count, total pruned tool-result count, and per-event details."
  (check-type log <session-log>)
  (let ((state (and metadata (getf metadata +compaction-state-metadata-key+))))
    (unless (or (null state) (and (%proper-list-p state) (evenp (length state))))
      (error 'invalid-session
             :reason "Compaction state metadata must be a property list."))
    (if state
        (list :active-summary (getf state :active-summary)
              :compaction-count (or (getf state :compaction-count) 0)
              :pruned-tool-results (or (getf state :pruned-tool-results) 0)
              :details (copy-list state))
        (let ((events '()))
          (dolist (event (session-log-events log))
            (when (typep event '<compaction-event>)
              (setf events (append events (list event)))))
          (let* ((last-event (and events (car (last events))))
                 (pruned-count
                   (reduce #'+ events
                           :key (lambda (event)
                                  (length (compaction-event-pruned-sequences event)))
                           :initial-value 0)))
            (list :active-summary
                  (and last-event (%compaction-event-summary-content last-event))
                  :compaction-count (length events)
                  :pruned-tool-results pruned-count
                  :details (mapcar #'%compaction-event-detail events)))))))

(defun project-session-log (log &key metadata)
  "Return deterministic projections for LOG and optional METADATA."
  (check-type log <session-log>)
  (let* ((messages (session-log-model-messages log))
         (trace (session-log-project-trace log))
         (steps (agent-trace-steps trace)))
    (list :message-count (length messages)
          :messages messages
          :trace-length (length steps)
          :trace steps
          :tool-usage (session-log-tool-usage log)
          :token-usage (session-log-token-usage log)
          :compaction-state (session-log-compaction-state log :metadata metadata))))

(defun project-session-handle (handle &key (include-messages t) (include-trace t))
  "Return projections for HANDLE, optionally omitting heavy message/trace lists."
  (check-type handle <session-handle>)
  (%check-handle-open handle)
  (let* ((log (session-handle-log handle))
         (projection (project-session-log
                      log :metadata (session-handle-metadata handle))))
    (unless include-messages
      (remf projection :messages))
    (unless include-trace
      (remf projection :trace))
    projection))

(defun session-handle-projection (handle &key (include-messages t) (include-trace t))
  "Return projections for HANDLE; alias for PROJECT-SESSION-HANDLE."
  (project-session-handle handle
                          :include-messages include-messages
                          :include-trace include-trace))
