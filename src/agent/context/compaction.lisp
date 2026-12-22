(in-package #:ailh-context)

(defclass compaction-policy ()
  ((keep-recent-turns :initarg :keep-recent-turns
                      :initform 1
                      :reader compaction-policy-keep-recent-turns)
   (keep-recent-events :initarg :keep-recent-events
                       :initform 4
                       :reader compaction-policy-keep-recent-events)
   (prune-tool-results-p :initarg :prune-tool-results-p
                         :initform t
                         :reader compaction-policy-prune-tool-results-p)
   (keep-recent-tool-results :initarg :keep-recent-tool-results
                             :initform 2
                             :reader compaction-policy-keep-recent-tool-results)
   (max-summary-chars :initarg :max-summary-chars
                      :initform 4000
                      :reader compaction-policy-max-summary-chars)
   (summary-prefix :initarg :summary-prefix
                   :initform "[Compacted context]"
                   :reader compaction-policy-summary-prefix)
   (summarizer :initarg :summarizer
               :initform nil
               :reader compaction-policy-summarizer))
  (:documentation "Policy for deterministic summary, tool pruning, and retention decisions."))

(defun %normalize-compaction-summarizer (summarizer)
  (cond
    ((null summarizer) nil)
    ((functionp summarizer) summarizer)
    ((and (symbolp summarizer) (fboundp summarizer)) (symbol-function summarizer))
    (t nil)))

(defun make-compaction-policy
    (&key (keep-recent-turns 1) (keep-recent-events 4)
          (prune-tool-results-p t) (keep-recent-tool-results 2)
          (max-summary-chars 4000)
          (summary-prefix "[Compacted context]") summarizer)
  "Create a validated COMPACTION-POLICY."
  (flet ((invalid (reason)
           (error 'invalid-compaction :reason reason)))
    (unless (and (integerp keep-recent-turns) (>= keep-recent-turns 0))
      (invalid (format nil "Keep recent turns must be a non-negative integer, got ~S."
                       keep-recent-turns)))
    (unless (and (integerp keep-recent-events) (>= keep-recent-events 0))
      (invalid (format nil "Keep recent events must be a non-negative integer, got ~S."
                       keep-recent-events)))
    (unless (member prune-tool-results-p '(t nil))
      (invalid (format nil "Prune tool results flag must be T or NIL, got ~S."
                       prune-tool-results-p)))
    (unless (and (integerp keep-recent-tool-results)
                 (>= keep-recent-tool-results 0))
      (invalid (format nil "Keep recent tool results must be a non-negative integer, got ~S."
                       keep-recent-tool-results)))
    (unless (and (integerp max-summary-chars) (plusp max-summary-chars))
      (invalid (format nil "Max summary chars must be a positive integer, got ~S."
                       max-summary-chars)))
    (unless (and (stringp summary-prefix) (plusp (length summary-prefix)))
      (invalid "Summary prefix must be a non-empty string."))
    (unless (or (null summarizer) (%normalize-compaction-summarizer summarizer))
      (invalid (format nil "Summarizer must be NIL, a function, or an fbound symbol, got ~S."
                       summarizer)))
    (make-instance 'compaction-policy
                   :keep-recent-turns keep-recent-turns
                   :keep-recent-events keep-recent-events
                   :prune-tool-results-p prune-tool-results-p
                   :keep-recent-tool-results keep-recent-tool-results
                   :max-summary-chars max-summary-chars
                   :summary-prefix summary-prefix
                   :summarizer (%normalize-compaction-summarizer summarizer))))

(defclass compaction-result ()
  ((compacted-p :initarg :compacted-p
                :initform nil
                :reader compaction-result-compacted-p)
   (strategy :initarg :strategy
             :initform nil
             :reader compaction-result-strategy)
   (reason :initarg :reason
           :initform nil
           :reader compaction-result-reason)
   (event :initarg :event
          :initform nil
          :reader compaction-result-event)
   (removed-sequences :initarg :removed-sequences
                      :initform nil
                      :reader %compaction-result-removed-sequences)
   (pruned-sequences :initarg :pruned-sequences
                     :initform nil
                     :reader %compaction-result-pruned-sequences)
   (summary :initarg :summary
            :initform nil
            :reader compaction-result-summary)
   (tokens-before :initarg :tokens-before
                  :initform nil
                  :reader compaction-result-tokens-before)
   (tokens-after :initarg :tokens-after
                 :initform nil
                 :reader compaction-result-tokens-after))
  (:documentation "Outcome of a compaction attempt, including log event and token estimates."))

(defun compaction-result-removed-sequences (result)
  "Return RESULT's removed sequences as a fresh list."
  (check-type result compaction-result)
  (copy-list (%compaction-result-removed-sequences result)))

(defun compaction-result-pruned-sequences (result)
  "Return RESULT's pruned sequences as a fresh list."
  (check-type result compaction-result)
  (copy-list (%compaction-result-pruned-sequences result)))

(defun %make-compaction-result (&key compacted-p strategy reason event
                                     removed-sequences pruned-sequences summary
                                     tokens-before tokens-after)
  (make-instance 'compaction-result
                 :compacted-p compacted-p
                 :strategy strategy
                 :reason reason
                 :event event
                 :removed-sequences (copy-list removed-sequences)
                 :pruned-sequences (copy-list pruned-sequences)
                 :summary summary
                 :tokens-before tokens-before
                 :tokens-after tokens-after))

(defun request-with-log-messages (request log)
  "Return a fresh COMPLETION-REQUEST with MODEL/TOOLS/OPTIONS from REQUEST
and messages projected from LOG."
  (check-type request completion-request)
  (check-type log agent-runtime-log)
  (make-completion-request
   :model (completion-request-model request)
   :messages (agent-runtime-log-model-messages log)
   :temperature (completion-request-temperature request)
   :max-tokens (completion-request-max-tokens request)
   :tools (copy-list (completion-request-tools request))))

(defun session-log-compaction-ranges (log)
  "Return compacted event ranges in LOG as plists (:START :END :EVENT)."
  (check-type log agent-runtime-log)
  (let ((ranges '()))
    (dolist (event (agent-runtime-log-events log))
      (when (and (eq :compaction (agent-runtime-event-type event))
                 (agent-runtime-event-compaction-start-sequence event))
        (setf ranges
              (append ranges
                      (list (list :start (agent-runtime-event-compaction-start-sequence event)
                                  :end (agent-runtime-event-compaction-end-sequence event)
                                  :event event))))))
    ranges))

(defun %sequence-covered-p (sequence ranges)
  (some (lambda (range)
          (and (<= (getf range :start) sequence)
               (<= sequence (getf range :end))))
        ranges))

(defun %truncate-summary-text (text max-chars)
  (if (<= (length text) max-chars)
      text
      (let ((suffix "... [summary truncated]"))
        (if (<= max-chars (length suffix))
            (subseq suffix 0 max-chars)
            (concatenate 'string
                         (subseq text 0 (- max-chars (length suffix)))
                         suffix)))))

(defun %summarize-event-line (event max-item-chars)
  (flet ((bounded (text)
           (if (<= (length text) max-item-chars)
               text
               (concatenate 'string
                            (subseq text 0 (min max-item-chars (length text)))
                            "..."))))
    (case (agent-runtime-event-type event)
      (:message
       (let ((message (agent-runtime-event-message event)))
         (format nil "- ~A: ~A"
                 (string-upcase (symbol-name (message-role message)))
                 (bounded (message-content message)))))
      (:instruction
       (format nil "- INSTRUCTIONS(~A): ~A"
               (agent-runtime-event-instruction-source event)
               (bounded (message-content
                         (agent-runtime-event-instruction-message event)))))
      (:tool-call
       (let ((call (agent-runtime-event-tool-call event)))
         (format nil "- TOOL CALL ~A(~A): ~A"
                 (tool-call-name call)
                 (tool-call-id call)
                 (bounded (%canonical-sexp-string (tool-call-arguments call))))))
      (:tool-result
       (format nil "- TOOL RESULT ~A [~A]: ~A"
               (agent-runtime-event-tool-name event)
               (agent-runtime-event-tool-status event)
               (bounded (agent-runtime-event-tool-observation event))))
      (:compaction
       (let ((summary (agent-runtime-event-compaction-summary event)))
         (when summary
           (format nil "- PREVIOUS SUMMARY: ~A"
                   (bounded (message-content summary))))))
      (otherwise nil))))

(defgeneric summarize-compaction-region (policy events &key reason)
  (:documentation "Return a deterministic summary string for EVENTS under POLICY.

Specialize this generic function (or supply a summarizer function in the policy)
to plug in custom compaction strategies without changing log/event semantics."))

(defmethod summarize-compaction-region ((policy compaction-policy) events &key reason)
  (declare (ignore reason))
  (let* ((summarizer (compaction-policy-summarizer policy))
         (max-summary (compaction-policy-max-summary-chars policy))
         (item-limit (max 32 (min 120 (floor max-summary 16)))))
    (if summarizer
        (let ((text (funcall summarizer policy events)))
          (unless (stringp text)
            (error 'invalid-compaction
                   :reason (format nil "Summarizer returned ~S, expected a string." text)))
          (%truncate-summary-text text max-summary))
        (let ((lines
                (remove nil
                        (mapcar (lambda (event)
                                  (%summarize-event-line event item-limit))
                                events))))
          (%truncate-summary-text
           (if lines
               (format nil "~A~%~{~A~^~%~}"
                       (compaction-policy-summary-prefix policy)
                       lines)
               (format nil "~A~%~A"
                       (compaction-policy-summary-prefix policy)
                       "(no model-visible facts in compacted region)"))
           max-summary)))))

(defun %event-range (log start-sequence end-sequence)
  (let* ((events (agent-runtime-log-events log))
         (total (length events)))
    (unless (and (integerp start-sequence) (plusp start-sequence)
                 (integerp end-sequence) (>= end-sequence start-sequence)
                 (<= end-sequence total))
      (error 'invalid-compaction
             :reason
             (format nil "Compaction range must satisfy 1 <= start <= end <= ~D, got ~S..~S."
                     total start-sequence end-sequence)))
    (subseq events (1- start-sequence) end-sequence)))

(defun compact-region (log start-sequence end-sequence &key
                                                     (reason "Compacted event region.")
                                                     (policy (make-compaction-policy))
                                                     summary-message
                                                     (strategy :region)
                                                     turn step)
  "Append a log-only COMPACTION-EVENT replacing START-SEQUENCE..END-SEQUENCE
with a summary message in derived model history. Original events remain intact."
  (check-type log agent-runtime-log)
  (check-type policy compaction-policy)
  (unless (member strategy '(:region :manual :overflow) :test #'eq)
    (error 'invalid-compaction
           :reason (format nil "Region compaction strategy must be :REGION, :MANUAL, or :OVERFLOW, got ~S."
                           strategy)))
  (let* ((events (%event-range log start-sequence end-sequence))
         (summary
           (or summary-message
               (make-system-message
                (summarize-compaction-region policy events :reason reason)))))
    (unless (typep summary 'message)
      (error 'invalid-compaction
             :reason (format nil "Summary message must be a MESSAGE, got ~S." summary)))
    (let ((event
            (agent-runtime-append-compaction-event
             log
             :strategy strategy
             :reason reason
             :start-sequence start-sequence
             :end-sequence end-sequence
             :summary summary
             :metadata (list :event-count (length events))
             :turn turn
             :step step)))
      (%make-compaction-result
       :compacted-p t
       :strategy strategy
       :reason reason
       :event event
       :removed-sequences (loop for sequence from start-sequence to end-sequence
                                collect sequence)
       :summary summary))))

(defun %pruned-sequences (log)
  (let ((pruned '()))
    (dolist (event (agent-runtime-log-events log))
      (when (eq :compaction (agent-runtime-event-type event))
        (setf pruned
              (append pruned
                      (agent-runtime-event-compaction-pruned-sequences event)))))
    pruned))

(defun prune-tool-results (log &key (reason "Pruned old tool results.")
                                (policy (make-compaction-policy))
                                keep-recent turn step)
  "Append a log-only pruning COMPACTION-EVENT for old tool-result observations.

Keeps the newest KEEP-RECENT tool results (default from POLICY) and prunes
older ones outside existing compaction ranges. Returns a COMPACTION-RESULT."
  (check-type log agent-runtime-log)
  (check-type policy compaction-policy)
  (let* ((keep (or keep-recent (compaction-policy-keep-recent-tool-results policy)))
         (ranges (session-log-compaction-ranges log))
         (already-pruned (%pruned-sequences log)))
    (unless (and (integerp keep) (>= keep 0))
      (error 'invalid-compaction
             :reason (format nil "Keep recent tool results must be a non-negative integer, got ~S."
                             keep)))
    (let ((candidates '()))
      (dolist (event (agent-runtime-log-events log))
        (when (and (eq :tool-result (agent-runtime-event-type event))
                   (not (%sequence-covered-p (agent-runtime-event-sequence event) ranges))
                   (not (member (agent-runtime-event-sequence event)
                                already-pruned :test #'=)))
          (setf candidates
                (append candidates
                        (list (agent-runtime-event-sequence event))))))
      (let* ((keep-count (min keep (length candidates)))
             (pruned (if (zerop keep-count)
                         candidates
                         (subseq candidates 0 (- (length candidates) keep-count)))))
        (if (null pruned)
            (%make-compaction-result :compacted-p nil :reason reason)
            (let ((event
                    (agent-runtime-append-compaction-event
                     log
                     :strategy :prune
                     :reason reason
                     :pruned-sequences pruned
                     :metadata (list :pruned-count (length pruned))
                     :turn turn
                     :step step)))
              (%make-compaction-result
               :compacted-p t
               :strategy :prune
               :reason reason
               :event event
               :removed-sequences pruned
               :pruned-sequences pruned)))))))

(defun %visible-model-event-p (event)
  (member (agent-runtime-event-type event)
          '(:message :instruction :tool-result)
          :test #'eq))

(defun %select-compaction-region (log policy)
  (let* ((events (agent-runtime-log-events log))
         (ranges (session-log-compaction-ranges log))
         (last-end (reduce #'max ranges
                           :key (lambda (range) (getf range :end))
                           :initial-value 0))
         (turn-ends
           (loop for event in events
                 for sequence = (agent-runtime-event-sequence event)
                 when (and (eq :turn-end (agent-runtime-event-type event))
                           (> sequence last-end)
                           (not (%sequence-covered-p sequence ranges)))
                   collect sequence))
         (recent-turns (compaction-policy-keep-recent-turns policy)))
    (if (> (length turn-ends) recent-turns)
        (let* ((index (- (length turn-ends) recent-turns 1))
               (end (nth index turn-ends))
               (start (1+ last-end)))
          (when (and (<= start end)
                     (some #'%visible-model-event-p
                           (remove-if-not (lambda (event)
                                            (let ((sequence (agent-runtime-event-sequence event)))
                                              (and (>= sequence start)
                                                   (<= sequence end))))
                                          events)))
            (values start end)))
        (let* ((visible
                 (loop for event in events
                       for sequence = (agent-runtime-event-sequence event)
                       when (and (%visible-model-event-p event)
                                 (> sequence last-end)
                                 (not (%sequence-covered-p sequence ranges)))
                         collect sequence))
               (recent-events (compaction-policy-keep-recent-events policy))
               (candidate-count (max 0 (- (length visible) recent-events))))
          (when (plusp candidate-count)
            (let ((candidate (subseq visible 0 candidate-count)))
              (values (first candidate) (car (last candidate)))))))))

(defun %token-count-after (meter request log)
  (when (and meter request)
    (handler-case
        (estimate-request-tokens meter (request-with-log-messages request log))
      (error () nil))))

(defun %token-count-before (meter request)
  (when (and meter request)
    (estimate-request-tokens meter request)))

(defun compact-now (log &key meter request
                             (policy (make-compaction-policy))
                             (reason "Compacted context.")
                             (strategy :region)
                             (prune-p t) turn step summary-message)
  "Force compaction of LOG by pruning old tool results and compacting an old region.

Original event-log facts are never removed. Returns a COMPACTION-RESULT."
  (check-type log agent-runtime-log)
  (check-type policy compaction-policy)
  (let* ((tokens-before (%token-count-before meter request))
         (prune-result
           (when (and prune-p (compaction-policy-prune-tool-results-p policy))
             (prune-tool-results log :reason reason :policy policy
                                 :turn turn :step step)))
         (range (multiple-value-list (%select-compaction-region log policy)))
         (region-result
           (when (and range (first range) (second range))
             (compact-region log (first range) (second range)
                             :reason reason
                             :policy policy
                             :summary-message summary-message
                             :strategy strategy
                             :turn turn
                             :step step)))
         (pruned (append (and prune-result
                              (%compaction-result-pruned-sequences prune-result))
                         (and region-result
                              (%compaction-result-pruned-sequences region-result))))
         (removed (append (and prune-result
                               (%compaction-result-removed-sequences prune-result))
                          (and region-result
                               (%compaction-result-removed-sequences region-result))))
         (compacted-p (or (and prune-result
                               (compaction-result-compacted-p prune-result))
                          (and region-result
                               (compaction-result-compacted-p region-result))))
         (event (or (and region-result (compaction-result-event region-result))
                    (and prune-result (compaction-result-event prune-result))))
         (summary (and region-result (compaction-result-summary region-result)))
         (tokens-after (%token-count-after meter request log)))
    (%make-compaction-result
     :compacted-p compacted-p
     :strategy (if region-result
                   (compaction-result-strategy region-result)
                   (and prune-result (compaction-result-strategy prune-result)))
     :reason reason
     :event event
     :removed-sequences removed
     :pruned-sequences pruned
     :summary summary
     :tokens-before tokens-before
     :tokens-after tokens-after)))

(defun compact-if-needed (log meter request &key
                                                 (policy (make-compaction-policy))
                                                 (reason "Token pressure.")
                                                 turn step)
  "Compact LOG only when METER reports pressure above the normal threshold.

Prunes old tool results first, then compacts an old region if pressure remains
elevated. Returns a COMPACTION-RESULT."
  (check-type log agent-runtime-log)
  (check-type meter token-meter)
  (check-type request completion-request)
  (check-type policy compaction-policy)
  (let* ((before-pressure (token-meter-pressure meter request))
         (tokens-before (getf before-pressure :estimated-tokens)))
    (if (eq (getf before-pressure :level) :normal)
        (%make-compaction-result
         :compacted-p nil
         :reason reason
         :tokens-before tokens-before
         :tokens-after tokens-before)
        (let* ((prune-result
                 (when (compaction-policy-prune-tool-results-p policy)
                   (prune-tool-results log :reason reason :policy policy
                                       :turn turn :step step)))
               (after-prune-request (request-with-log-messages request log))
               (after-prune-pressure (token-meter-pressure meter after-prune-request)))
          (if (and prune-result
                   (compaction-result-compacted-p prune-result)
                   (eq (getf after-prune-pressure :level) :normal))
              (%make-compaction-result
               :compacted-p t
               :strategy :prune
               :reason reason
               :event (compaction-result-event prune-result)
               :removed-sequences (%compaction-result-removed-sequences prune-result)
               :pruned-sequences (%compaction-result-pruned-sequences prune-result)
               :tokens-before tokens-before
               :tokens-after (getf after-prune-pressure :estimated-tokens))
              (let* ((region-result
                       (compact-now log
                                    :meter meter
                                    :request after-prune-request
                                    :policy policy
                                    :reason reason
                                    :strategy :region
                                    :prune-p nil
                                    :turn turn
                                    :step step))
                     (pruned (append
                              (and prune-result
                                   (compaction-result-compacted-p prune-result)
                                   (%compaction-result-pruned-sequences prune-result))
                              (%compaction-result-pruned-sequences region-result)))
                     (removed (append
                               (and prune-result
                                    (compaction-result-compacted-p prune-result)
                                    (%compaction-result-removed-sequences prune-result))
                               (%compaction-result-removed-sequences region-result)))
                     (final-compacted-p
                       (or (and prune-result
                                (compaction-result-compacted-p prune-result))
                           (compaction-result-compacted-p region-result))))
                (%make-compaction-result
                 :compacted-p final-compacted-p
                 :strategy (or (compaction-result-strategy region-result)
                               (and prune-result
                                    (compaction-result-compacted-p prune-result)
                                    :prune))
                 :reason reason
                 :event (or (compaction-result-event region-result)
                            (and prune-result
                                 (compaction-result-event prune-result)))
                 :removed-sequences removed
                 :pruned-sequences pruned
                 :summary (compaction-result-summary region-result)
                 :tokens-before tokens-before
                 :tokens-after (or (compaction-result-tokens-after region-result)
                                   (getf after-prune-pressure :estimated-tokens)))))))))
