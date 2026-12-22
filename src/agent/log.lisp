(in-package #:lisp-harness.agent)

(defun %invalid-log (reason)
  (error 'invalid-session-log :reason reason))

(defclass <session-log> ()
  ((events :initform (make-array 0 :adjustable t :fill-pointer 0)
           :reader %session-log-events)
   (frozen-p :initform nil
             :accessor %session-log-frozen-p))
  (:documentation "Append-only ordered log of <SESSION-EVENT> records.

Events receive contiguous 1-based sequence numbers when appended. Freezing a
log validates it and prevents further mutation."))

(defun make-session-log (&key events (frozen nil))
  "Create a <SESSION-LOG>, optionally appending EVENTS in order.

When FROZEN is true the populated log is validated and frozen."
  (check-type events list)
  (unless (member frozen '(t nil))
    (%invalid-log (format nil "Frozen flag must be T or NIL, got ~S." frozen)))
  (let ((log (make-instance '<session-log>)))
    (dolist (event events log)
      (session-log-append log event))
    (when frozen
      (session-log-freeze log))
    log))

(defun session-log-length (log)
  "Return the number of events in LOG."
  (check-type log <session-log>)
  (length (%session-log-events log)))

(defun session-log-events (log)
  "Return LOG's events in chronological order as a fresh list."
  (check-type log <session-log>)
  (coerce (%session-log-events log) 'list))

(defun session-log-last-event (log)
  "Return the most recently appended event in LOG, or NIL."
  (check-type log <session-log>)
  (let ((events (%session-log-events log)))
    (when (plusp (length events))
      (aref events (1- (length events))))))

(defun session-log-frozen-p (log)
  "Return true when LOG is frozen."
  (check-type log <session-log>)
  (%session-log-frozen-p log))

(defun %event-at-sequence (events sequence)
  (when (and (integerp sequence) (<= 1 sequence (length events)))
    (aref events (1- sequence))))

(defun %validate-compaction-append (events event)
  (let ((start (compaction-event-start-sequence event))
        (end (compaction-event-end-sequence event))
        (pruned (compaction-event-pruned-sequences event))
        (total (length events)))
    (when (and start end)
      (unless (<= end total)
        (%invalid-log
         (format nil "Compaction range ~D..~D references sequences beyond log length ~D."
                 start end total)))
      (loop for existing across events
            when (and (typep existing '<compaction-event>)
                      (compaction-event-start-sequence existing)
                      (not (or (< end (compaction-event-start-sequence existing))
                               (> start (compaction-event-end-sequence existing)))))
              do (%invalid-log "Compaction ranges must not overlap.")))
    (dolist (sequence pruned)
      (let ((referenced (%event-at-sequence events sequence)))
        (unless (typep referenced '<tool-result-event>)
          (%invalid-log
           (format nil "Compaction pruned sequence ~D must reference a tool result event." sequence)))))))

(defun %validate-instruction-append (events event)
  (dolist (sequence (instruction-event-supersedes event))
    (let ((referenced (%event-at-sequence events sequence)))
      (unless (typep referenced '<instruction-event>)
        (%invalid-log
         (format nil "Instruction supersedes sequence ~D must reference an instruction event."
                 sequence))))))

(defun %validate-before-append (events event)
  (cond
    ((typep event '<compaction-event>)
     (%validate-compaction-append events event))
    ((typep event '<instruction-event>)
     (%validate-instruction-append events event)))
  event)

(defun %stamp-event-telemetry (event)
  "Attach the current telemetry correlation fields to EVENT when unset."
  (let ((context (current-telemetry-context)))
    (when context
      (unless (session-event-trace-id event)
        (setf (session-event-trace-id event)
              (telemetry-context-trace-id context)))
      (unless (session-event-span-id event)
        (setf (session-event-span-id event)
              (telemetry-context-span-id context)))
      (unless (session-event-correlation-id event)
        (setf (session-event-correlation-id event)
              (telemetry-context-correlation-id context)))))
  event)

(defun session-log-append (log event)
  "Append EVENT to LOG, assign its 1-based sequence, and return EVENT."
  (check-type log <session-log>)
  (unless (typep event '<session-event>)
    (%invalid-log (format nil "Only <SESSION-EVENT> instances may be appended, got ~S."
                          event)))
  (when (%session-log-frozen-p log)
    (error 'session-log-frozen :operation "append"))
  (let* ((existing (%session-log-events log))
         (expected (1+ (length existing)))
         (sequence (session-event-sequence event)))
    (unless (or (zerop sequence) (= sequence expected))
      (%invalid-log
       (format nil "Event sequence ~S does not match expected sequence ~D."
               sequence expected)))
    (%validate-before-append existing event)
    (%stamp-event-telemetry event)
    (setf (session-event-sequence event) expected)
    (vector-push-extend event (%session-log-events log))
    event))

(defun session-log-append-many (log events)
  "Append EVENTS to LOG in order and return LOG."
  (check-type log <session-log>)
  (check-type events list)
  (dolist (event events log)
    (session-log-append log event)))

(defun session-log-validate (log)
  "Validate LOG's event sequence and return LOG.

Signals INVALID-SESSION-LOG on structural problems."
  (check-type log <session-log>)
  (let ((events (%session-log-events log)))
    (loop for index from 0 below (length events)
          for event = (aref events index)
          for expected = (1+ index)
          do (unless (typep event '<session-event>)
               (%invalid-log (format nil "Entry ~D is not a <SESSION-EVENT>." expected)))
             (unless (= (session-event-sequence event) expected)
               (%invalid-log
                (format nil "Event at position ~D has sequence ~S."
                        expected (session-event-sequence event))))
             (unless (keywordp (session-event-type event))
               (%invalid-log
                (format nil "Event ~D has invalid type ~S."
                        expected (session-event-type event))))))
  log)

(defun session-log-freeze (log)
  "Validate LOG, mark it frozen, and return LOG."
  (check-type log <session-log>)
  (session-log-validate log)
  (setf (%session-log-frozen-p log) t)
  log)

(defun %pruned-tool-result-observation (event artifact)
  (let ((sequence (session-event-sequence event)))
    (if artifact
        (format nil
                "[Tool result pruned to save context; original observation retained at session event ~D. Artifact ~A (~D units, ~A) locator ~A. Retrieve the artifact content by locator.]"
                sequence
                (artifact-event-artifact-id artifact)
                (artifact-event-size artifact)
                (artifact-event-media-type artifact)
                (artifact-event-locator artifact))
        (format nil
                "[Tool result pruned to save context; original observation retained at session event ~D.]"
                sequence))))

(defclass <model-message-projection> ()
  ((superseded :initform '() :accessor %model-projection-superseded)
   (pruned :initform '() :accessor %model-projection-pruned)
   (regions :initform (make-hash-table :test #'eql)
            :reader %model-projection-regions)
   (artifacts :initform (make-hash-table :test #'eql)
              :reader %model-projection-artifacts)
   (messages :initform '() :accessor %model-projection-messages)
   (skip-until :initform 0 :accessor %model-projection-skip-until)))

(defun %model-message-projection-state ()
  (make-instance '<model-message-projection>))

(defun %project-instruction-index (event state)
  (setf (%model-projection-superseded state)
        (append (%model-projection-superseded state)
                (instruction-event-supersedes event))))

(defun %project-compaction-index (event state)
  (setf (%model-projection-pruned state)
        (append (%model-projection-pruned state)
                (compaction-event-pruned-sequences event)))
  (when (compaction-event-start-sequence event)
    (setf (gethash (compaction-event-start-sequence event)
                   (%model-projection-regions state))
          event)))

(defun %project-artifact-index (event state)
  (when (artifact-event-source-sequence event)
    (setf (gethash (artifact-event-source-sequence event)
                   (%model-projection-artifacts state))
          event)))

(defun %project-model-instruction (event state)
  (declare (ignore state))
  (instruction-event-message event))

(defun %project-model-message (event state)
  (declare (ignore state))
  (message-event-message event))

(defun %project-model-tool-result (event state)
  (let ((sequence (session-event-sequence event)))
    (make-tool-message
     (if (member sequence (%model-projection-pruned state) :test #'=)
         (%pruned-tool-result-observation
          event (gethash sequence (%model-projection-artifacts state)))
         (tool-result-event-observation event))
     :tool-call-id (tool-result-event-tool-call-id event)
     :tool-name (tool-result-event-tool-name event))))

(defun %project-model-noop (event state)
  (declare (ignore event state))
  nil)

(defun %register-model-message-projections (&optional (registry (current-event-registry)))
  (dolist (spec (list (list :instruction #'%project-instruction-index)
                      (list :compaction #'%project-compaction-index)
                      (list :artifact #'%project-artifact-index)))
    (register-event-handler registry :projection (first spec) (second spec)
                            :name :model-messages-index))
  (dolist (spec (list (list :message #'%project-model-message)
                      (list :instruction #'%project-model-instruction)
                      (list :tool-result #'%project-model-tool-result)
                      (list :compaction #'%project-model-noop)
                      (list :artifact #'%project-model-noop)))
    (register-event-handler registry :projection (first spec) (second spec)
                            :name :model-messages))
  registry)

(%register-model-message-projections)

(defun session-log-model-messages (log &optional (registry (current-event-registry)))
  "Derive the chronological model-visible <MESSAGE> history from LOG.

Message and instruction events contribute their message. Tool result events
contribute a :tool observation message. Compaction events are log-only: a
range compaction replaces its events with the recorded summary message at the
range start, and pruned tool-result sequences project bounded placeholder
observations while the original facts remain in the log. Artifact, attempt,
retry, stream, permission, approval, interruption, and closer events never
contribute messages directly."
  (check-type log <session-log>)
  (let* ((events (session-log-events log))
         (state (%model-message-projection-state)))
    (dolist (event events)
      (dispatch-event-handlers registry
                               :projection
                               (session-event-type event)
                               (list event state)
                               :name :model-messages-index))
    (dolist (event events (nreverse (%model-projection-messages state)))
      (let ((sequence (session-event-sequence event)))
        (cond
          ((member sequence (%model-projection-superseded state) :test #'=) nil)
          ((and (> (%model-projection-skip-until state) 0)
                (<= sequence (%model-projection-skip-until state)))
           nil)
          ((gethash sequence (%model-projection-regions state))
           (let* ((compaction (gethash sequence (%model-projection-regions state)))
                  (summary (compaction-event-summary compaction)))
             (when summary
               (push summary (%model-projection-messages state)))
             (setf (%model-projection-skip-until state)
                   (compaction-event-end-sequence compaction))))
          (t
           (let ((message
                   (call-event-handler registry
                                       :projection
                                       (session-event-type event)
                                       (list event state)
                                       :name :model-messages
                                       :default nil)))
             (when message
               (push message (%model-projection-messages state))))))))))

(defun session-log-conversation (log)
  "Return a fresh <CONVERSATION> containing LOG's derived model messages."
  (check-type log <session-log>)
  (make-conversation :messages (session-log-model-messages log)))

;;; Recovery helpers

(defun %remove-first-matching (predicate list)
  (let ((seen nil))
    (values
     (remove-if (lambda (item)
                  (if (and (not seen) (funcall predicate item))
                      (progn (setf seen t) t)
                      nil))
                list)
     seen)))

(defun %recover-open-tools (log reason)
  (let ((open-tools '())
        (closed-any nil))
    (dolist (event (session-log-events log))
      (cond
        ((typep event '<tool-call-event>)
         (let ((call (tool-call-event-tool-call event)))
           (setf open-tools
                 (append open-tools
                         (list (list :id (tool-call-id call)
                                     :name (tool-call-name call)
                                     :turn (session-event-turn event)
                                     :step (session-event-step event)))))))
        ((typep event '<tool-intent-event>)
         (let ((id (tool-intent-event-tool-call-id event)))
           (unless (find id open-tools :key (lambda (item) (getf item :id))
                         :test #'string=)
             (setf open-tools
                   (append open-tools
                           (list (list :id id
                                       :name (tool-intent-event-tool-id event)
                                       :turn (session-event-turn event)
                                       :step (session-event-step event))))))))
        ((typep event '<tool-result-event>)
         (multiple-value-bind (remaining removed-p)
             (%remove-first-matching
              (lambda (item)
                (string= (getf item :id)
                         (tool-result-event-tool-call-id event)))
              open-tools)
           (setf open-tools remaining)
           (when removed-p (setf closed-any t))))))
    (dolist (tool open-tools)
      (let ((turn (getf tool :turn))
            (step (getf tool :step))
            (id (getf tool :id))
            (name (getf tool :name)))
        (session-log-append
         log
         (make-tool-result-event
          :turn turn
          :step step
          :tool-call-id id
          :tool-name name
          :observation (format nil "Tool outcome unknown after interrupted run: ~A" reason)
          :status :unknown
          :outcome :unknown))
        (session-log-append
         log
         (make-closer-event
          :turn turn
          :step step
          :target :tool
          :status :unknown
          :reason reason))
        (setf closed-any t)))
    closed-any))

(defun %recover-open-steps (log reason)
  (let ((open-steps (make-hash-table :test #'equal))
        (open-order '())
        (closed-any nil))
    (dolist (event (session-log-events log))
      (let ((key (list (session-event-turn event)
                       (session-event-step event)
                       (cond ((typep event '<step-start-event>)
                              (step-start-event-kind event))
                             ((typep event '<step-end-event>)
                              (step-end-event-kind event))
                             (t nil)))))
        (when key
          (cond
            ((typep event '<step-start-event>)
             (unless (nth-value 1 (gethash key open-steps))
               (setf (gethash key open-steps) t
                     open-order (append open-order (list key)))))
            ((typep event '<step-end-event>)
             (remhash key open-steps)
             (setf open-order (remove key open-order :test #'equal)))))))
    (dolist (key open-order)
      (when (nth-value 1 (gethash key open-steps))
        (destructuring-bind (turn step kind) key
          (session-log-append
           log
           (make-step-end-event :turn turn :step step :kind kind :status :unknown))
          (session-log-append
           log
           (make-closer-event :turn turn :step step
                              :target :step :status :unknown :reason reason))
          (setf closed-any t))))
    closed-any))

(defun %recover-open-turns (log reason)
  (let ((open-turns (make-hash-table :test #'equal))
        (open-order '())
        (closed-any nil))
    (dolist (event (session-log-events log))
      (let ((turn (session-event-turn event)))
        (when (and turn (or (typep event '<turn-start-event>)
                            (typep event '<turn-end-event>)))
          (cond
            ((typep event '<turn-start-event>)
             (unless (nth-value 1 (gethash turn open-turns))
               (setf (gethash turn open-turns) t
                     open-order (append open-order (list turn)))))
            ((typep event '<turn-end-event>)
             (remhash turn open-turns)
             (setf open-order (remove turn open-order :test #'equal)))))))
    (dolist (turn open-order)
      (when (nth-value 1 (gethash turn open-turns))
        (session-log-append
         log
         (make-turn-end-event :turn turn :status :unknown :stop-reason :unknown))
        (session-log-append
         log
         (make-closer-event :turn turn :target :turn :status :unknown :reason reason))
        (setf closed-any t)))
    closed-any))

(defun session-log-recover (log &key (reason "Interrupted before completion."))
  "Close incomplete tools, steps, and turns in LOG with unknown outcomes.

Unmatched tool intents/calls receive synthetic :UNKNOWN <TOOL-RESULT-EVENT>s and
<CLOSER-EVENT>s rather than being re-executed. Returns LOG."
  (check-type log <session-log>)
  (unless (stringp reason)
    (%invalid-log (format nil "Recovery reason must be a string, got ~S." reason)))
  (when (%session-log-frozen-p log)
    (error 'session-log-frozen :operation "recover"))
  (%recover-open-tools log reason)
  (%recover-open-steps log reason)
  (%recover-open-turns log reason)
  log)
