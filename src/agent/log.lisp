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

(defun session-log-append (log event)
  "Append EVENT to LOG, assign its 1-based sequence, and return EVENT."
  (check-type log <session-log>)
  (unless (typep event '<session-event>)
    (%invalid-log (format nil "Only <SESSION-EVENT> instances may be appended, got ~S."
                          event)))
  (when (%session-log-frozen-p log)
    (error 'session-log-frozen :operation "append"))
  (let* ((expected (1+ (length (%session-log-events log))))
         (sequence (session-event-sequence event)))
    (unless (or (zerop sequence) (= sequence expected))
      (%invalid-log
       (format nil "Event sequence ~S does not match expected sequence ~D."
               sequence expected)))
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

(defun session-log-model-messages (log)
  "Derive the chronological model-visible <MESSAGE> history from LOG.

Message events contribute their message. Tool result events contribute a :tool
observation message. Assistant attempts, retries, stream chunks, permissions,
approvals, interruptions, and closers never contribute messages directly."
  (check-type log <session-log>)
  (let ((messages '()))
    (dolist (event (session-log-events log) (nreverse messages))
      (cond
        ((typep event '<message-event>)
         (push (message-event-message event) messages))
        ((typep event '<tool-result-event>)
         (push (make-tool-message (tool-result-event-observation event)
                                  :tool-call-id (tool-result-event-tool-call-id event)
                                  :tool-name (tool-result-event-tool-name event))
               messages))))))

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
