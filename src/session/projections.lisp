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

(defclass <tool-usage-projection> ()
  ((table :initform (make-hash-table :test #'eq) :reader %tool-usage-table)
   (order :initform '() :accessor %tool-usage-order)
   (total-calls :initform 0 :accessor %tool-usage-total-calls)
   (total-results :initform 0 :accessor %tool-usage-total-results)))

(defun %tool-usage-projection-state ()
  (make-instance '<tool-usage-projection>))

(defun %project-tool-call-usage (event state)
  (let* ((call (tool-call-event-tool-call event))
         (tool-id (tool-call-name call))
         (entry (%tool-usage-entry (%tool-usage-table state) tool-id)))
    (unless (member tool-id (%tool-usage-order state) :test #'eq)
      (setf (%tool-usage-order state)
            (append (%tool-usage-order state) (list tool-id))))
    (incf (getf entry :calls))
    (incf (%tool-usage-total-calls state))))

(defun %project-tool-result-usage (event state)
  (let* ((tool-id (tool-result-event-tool-name event))
         (entry (%tool-usage-entry (%tool-usage-table state) tool-id))
         (outcome (tool-result-event-outcome event))
         (status (tool-result-event-status event)))
    (unless (member tool-id (%tool-usage-order state) :test #'eq)
      (setf (%tool-usage-order state)
            (append (%tool-usage-order state) (list tool-id))))
    (incf (getf entry :results))
    (incf (%tool-usage-total-results state))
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
       (incf (getf entry :error))))))

(defun %finish-tool-usage-projection (state)
  (let ((by-tool
          (mapcar
           (lambda (tool-id)
             (let* ((entry (gethash tool-id (%tool-usage-table state)))
                    (unresolved (max 0 (- (getf entry :calls)
                                          (getf entry :results)))))
               (append (copy-list entry)
                       (list :unresolved unresolved))))
           (%tool-usage-order state))))
    (list :total-calls (%tool-usage-total-calls state)
          :total-results (%tool-usage-total-results state)
          :unresolved (max 0 (- (%tool-usage-total-calls state)
                                (%tool-usage-total-results state)))
          :by-tool by-tool)))

(defclass <token-usage-projection> ()
  ((prompt :initform 0 :accessor %token-usage-prompt)
   (completion :initform 0 :accessor %token-usage-completion)
   (total :initform 0 :accessor %token-usage-total)
   (with-usage :initform 0 :accessor %token-usage-with-usage)
   (without-usage :initform 0 :accessor %token-usage-without-usage)))

(defun %token-usage-projection-state ()
  (make-instance '<token-usage-projection>))

(defun %project-token-usage (event state)
  (when (eq (assistant-attempt-end-event-status event) :ok)
    (let* ((response (assistant-attempt-end-event-response event))
           (usage (and response (completion-response-usage response))))
      (if usage
          (progn
            (incf (%token-usage-with-usage state))
            (let ((prompt (token-usage-prompt-tokens usage))
                  (completion (token-usage-completion-tokens usage))
                  (tokens (token-usage-total-tokens usage)))
              (when prompt (incf (%token-usage-prompt state) (or prompt 0)))
              (when completion (incf (%token-usage-completion state) (or completion 0)))
              (incf (%token-usage-total state)
                    (or tokens
                        (and prompt completion (+ prompt completion))
                        0))))
          (incf (%token-usage-without-usage state))))))

(defun %finish-token-usage-projection (state)
  (list :prompt-tokens (%token-usage-prompt state)
        :completion-tokens (%token-usage-completion state)
        :total-tokens (%token-usage-total state)
        :responses-with-usage (%token-usage-with-usage state)
        :responses-without-usage (%token-usage-without-usage state)))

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

(defclass <compaction-projection> ()
  ((events :initform '() :accessor %compaction-projection-events)))

(defun %compaction-projection-state ()
  (make-instance '<compaction-projection>))

(defun %project-compaction (event state)
  (setf (%compaction-projection-events state)
        (append (%compaction-projection-events state) (list event))))

(defun %finish-compaction-projection (state)
  (let* ((events (%compaction-projection-events state))
         (last-event (and events (car (last events))))
         (pruned-count
           (reduce #'+ events
                   :key (lambda (event)
                          (length (compaction-event-pruned-sequences event)))
                   :initial-value 0)))
    (list :active-summary
          (and last-event (%compaction-event-summary-content last-event))
          :compaction-count (length events)
          :pruned-tool-results pruned-count
          :details (mapcar #'%compaction-event-detail events))))

(defun %project-log-events (registry projection events state)
  (dolist (event events state)
    (dispatch-event-handlers registry
                             :projection
                             (session-event-type event)
                             (list event state)
                             :name projection)))

(defun session-log-tool-usage (log &optional (registry (current-event-registry)))
  "Project tool call/result usage counts from LOG deterministically."
  (check-type log <session-log>)
  (let ((state (%tool-usage-projection-state)))
    (%project-log-events registry :tool-usage (session-log-events log) state)
    (%finish-tool-usage-projection state)))

(defun session-log-token-usage (log &optional (registry (current-event-registry)))
  "Project token usage totals from successful assistant attempt responses in LOG."
  (check-type log <session-log>)
  (let ((state (%token-usage-projection-state)))
    (%project-log-events registry :token-usage (session-log-events log) state)
    (%finish-token-usage-projection state)))

(defun session-log-compaction-state (log &key metadata
                                          (registry (current-event-registry)))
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
        (let ((projection-state (%compaction-projection-state)))
          (%project-log-events registry :compaction-state (session-log-events log)
                               projection-state)
          (%finish-compaction-projection projection-state)))))

(defun %register-builtin-session-projections (&optional (registry (current-event-registry)))
  (register-event-handler registry :projection :tool-call
                          #'%project-tool-call-usage
                          :name :tool-usage)
  (register-event-handler registry :projection :tool-result
                          #'%project-tool-result-usage
                          :name :tool-usage)
  (register-event-handler registry :projection :assistant-attempt-end
                          #'%project-token-usage
                          :name :token-usage)
  (register-event-handler registry :projection :compaction
                          #'%project-compaction
                          :name :compaction-state)
  registry)

(%register-builtin-session-projections)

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
