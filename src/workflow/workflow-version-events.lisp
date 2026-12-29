(in-package #:ailh-workflow)

;;; Versioned workflow DAG execution, retries, compensation, and durable waits

(defclass workflow-activity-result ()
  ((activity :initarg :activity :initform nil
             :reader workflow-activity-result-activity)
   (activity-id :initarg :activity-id
                :reader workflow-activity-result-activity-id)
   (index :initarg :index :initform 0
          :reader workflow-activity-result-index)
   (kind :initarg :kind :initform :agent
         :reader workflow-activity-result-kind)
   (status :initarg :status :reader workflow-activity-result-status)
   (attempts :initarg :attempts :initform 0
             :reader workflow-activity-result-attempts)
   (prompt :initarg :prompt :initform nil
           :reader workflow-activity-result-prompt)
   (output :initarg :output :initform nil
           :reader workflow-activity-result-output)
   (structured-output :initarg :structured-output :initform nil
                      :reader workflow-activity-result-structured-output)
   (condition :initarg :condition :initform nil
              :reader workflow-activity-result-condition)
   (condition-text :initarg :condition-text :initform nil
                   :reader workflow-activity-result-condition-text)
   (agent-run-result :initarg :agent-run-result :initform nil
                     :reader workflow-activity-result-agent-run-result)
   (waiting-kind :initarg :waiting-kind :initform nil
                 :reader workflow-activity-result-waiting-kind)
   (waiting-for :initarg :waiting-for :initform nil
                :reader workflow-activity-result-waiting-for))
  (:documentation "Result of one versioned workflow activity execution."))

(defclass workflow-version-run-result ()
  ((workflow-id :initarg :workflow-id
                :reader workflow-version-run-result-workflow-id)
   (version :initarg :version
            :reader workflow-version-run-result-version)
   (definition-hash :initarg :definition-hash
                    :reader workflow-version-run-result-definition-hash)
   (run-id :initarg :run-id
           :reader workflow-version-run-result-run-id)
   (stop-reason :initarg :stop-reason
                :reader workflow-version-run-result-stop-reason)
   (activity-results :initarg :activity-results :initform nil
                     :reader workflow-version-run-result-activity-results)
   (final-output :initarg :final-output :initform nil
                 :reader workflow-version-run-result-final-output)
   (outputs :initarg :outputs :initform nil
            :reader workflow-version-run-result-outputs)
   (structured-outputs :initarg :structured-outputs :initform nil
                       :reader workflow-version-run-result-structured-outputs)
   (condition :initarg :condition :initform nil
              :reader workflow-version-run-result-condition)
   (waiting-kind :initarg :waiting-kind :initform nil
                 :reader workflow-version-run-result-waiting-kind)
   (waiting-for :initarg :waiting-for :initform nil
                :reader workflow-version-run-result-waiting-for)
   (resume-at :initarg :resume-at :initform nil
              :reader workflow-version-run-result-resume-at)
   (compensation-results :initarg :compensation-results :initform nil
                         :reader workflow-version-run-result-compensation-results))
  (:documentation "Result of RUN-WORKFLOW-VERSION or RESUME-WORKFLOW-VERSION."))

(defun %wv-append (event-log data)
  (when event-log
    (%append-extension event-log :workflow-version data
                       :source "workflow-version"
                       :flush t))
  data)

(defun %wv-safe-event-value (value)
  (if (%safe-data-p value)
      (%copy-data value)
      (format nil "~A" value)))

(defun workflow-version-extension-events (target &key run-id)
  "Return durable workflow-version extension events, optionally by RUN-ID."
  (let ((events (%extension-events target :kind :workflow-version)))
    (if run-id
        (remove-if-not (lambda (event)
                         (equal run-id (getf (%copy-extension-data event) :run-id)))
                       events)
        events)))

(defun %wv-approval-decisions (target run-id)
  (let ((decisions '()))
    (dolist (event (workflow-version-extension-events target :run-id run-id))
      (let ((data (%copy-extension-data event)))
        (when (eq (getf data :action) :approval-decided)
          (let* ((activity-id (getf data :activity-id))
                 (entry (assoc activity-id decisions :test #'equal)))
            (if entry
                (setf (cdr entry)
                      (list :approved-p (and (getf data :approved-p) t)
                            :reason (getf data :reason)
                            :correlation-id (getf data :correlation-id)
                            :action-hash (getf data :action-hash)
                            :definition-version (getf data :definition-version)
                            :resource (getf data :resource)
                            :principal (getf data :principal)
                            :decided-by (getf data :decided-by)))
                (push (cons activity-id
                            (list :approved-p (and (getf data :approved-p) t)
                                  :reason (getf data :reason)
                                  :correlation-id (getf data :correlation-id)
                                  :action-hash (getf data :action-hash)
                                  :definition-version (getf data :definition-version)
                                  :resource (getf data :resource)
                                  :principal (getf data :principal)
                                  :decided-by (getf data :decided-by)))
                      decisions))))))
    decisions))

(defun %wv-signal-values (target run-id)
  (let ((signals '()))
    (dolist (event (workflow-version-extension-events target :run-id run-id))
      (let ((data (%copy-extension-data event)))
        (when (eq (getf data :action) :signal-delivered)
          (let* ((signal-id (getf data :signal-id))
                 (entry (assoc signal-id signals :test #'equal)))
            (if entry
                (setf (cdr entry) (%copy-data (getf data :payload)))
                (push (cons signal-id (%copy-data (getf data :payload)))
                      signals))))))
    signals))

(defun workflow-version-approval-decision (target run-id activity-id)
  "Return the latest durable approval decision for ACTIVITY-ID, or NIL."
  (let ((entry (assoc activity-id (%wv-approval-decisions target run-id)
                      :test #'equal)))
    (and entry (copy-list (cdr entry)))))

(defun workflow-version-signal-payload (target run-id signal-id)
  "Return the latest durable signal payload for SIGNAL-ID, or NIL."
  (let ((entry (assoc signal-id (%wv-signal-values target run-id)
                      :test #'equal)))
    (and entry (%copy-data (cdr entry)))))

(defun workflow-version-decide (target run-id activity-id approved-p
                                &key reason correlation-id action-hash
                                  definition-version resource principal
                                  decided-by credential expires-at)
  "Append a durable approval decision for RUN-ID/ACTIVITY-ID."
  (unless (or (typep target 'session-log) (typep target 'session-handle))
    (error 'invalid-orchestration-target
           :reason (format nil "Expected a SESSION-LOG or SESSION-HANDLE, got ~S."
                           target)))
  (unless (%orchestration-non-empty-string-p run-id)
    (error 'invalid-workflow-execution
           :reason "Workflow-version decision requires a non-empty run id."))
  (unless activity-id
    (error 'invalid-workflow-execution
           :reason "Workflow-version decision requires an activity id."))
  (when (and reason (not (stringp reason)))
    (error 'invalid-workflow-execution
           :reason (format nil "Workflow-version decision reason must be a string, got ~S."
                           reason)))
  (when (and correlation-id
             (not (%orchestration-non-empty-string-p correlation-id)))
    (error 'invalid-workflow-execution
           :reason "Workflow-version decision correlation-id must be NIL or a non-empty string."))
  (when (and expires-at (not (and (realp expires-at) (>= expires-at 0))))
    (error 'invalid-workflow-execution
           :reason "Workflow-version decision expires-at must be NIL or a non-negative real."))
  (%wv-append target
              (list :action :approval-decided
                    :run-id run-id
                    :workflow-id nil
                    :activity-id activity-id
                    :approved-p (and approved-p t)
                    :reason reason
                    :correlation-id
                    (or correlation-id
                        (format nil "workflow-decision-~A-~A"
                                run-id activity-id))
                    :action-hash action-hash
                    :definition-version definition-version
                    :resource resource
                    :principal (or principal decided-by)
                    :decided-by decided-by
                    :credential credential
                    :expires-at expires-at)))

(defun workflow-version-signal (target run-id signal-id payload
                                &key source idempotency-key)
  "Append a durable signal delivery for RUN-ID/SIGNAL-ID with safe PAYLOAD."
  (unless (or (typep target 'session-log) (typep target 'session-handle))
    (error 'invalid-orchestration-target
           :reason (format nil "Expected a SESSION-LOG or SESSION-HANDLE, got ~S."
                           target)))
  (unless (%orchestration-non-empty-string-p run-id)
    (error 'invalid-workflow-execution
           :reason "Workflow-version signal requires a non-empty run id."))
  (unless (and signal-id (symbolp signal-id))
    (error 'invalid-workflow-execution
           :reason (format nil "Workflow-version signal id must be a non-NIL symbol, got ~S."
                           signal-id)))
  (unless (%safe-data-p payload)
    (error 'invalid-workflow-execution
           :reason "Workflow-version signal payload must contain only safe Lisp data."))
  (when (and idempotency-key
             (not (or (%orchestration-non-empty-string-p idempotency-key)
                      (and idempotency-key (symbolp idempotency-key)))))
    (error 'invalid-workflow-execution
           :reason "Workflow-version signal idempotency-key must be NIL, a symbol, or non-empty string."))
  (when idempotency-key
    (dolist (event (workflow-version-extension-events target :run-id run-id))
      (let ((data (%copy-extension-data event)))
        (when (and (eq (getf data :action) :signal-delivered)
                   (eq (getf data :signal-id) signal-id)
                   (equal (getf data :idempotency-key) idempotency-key))
          (return-from workflow-version-signal (getf data :payload))))))
  (%wv-append target
              (list :action :signal-delivered
                    :run-id run-id
                    :signal-id signal-id
                    :source source
                    :idempotency-key idempotency-key
                    :received-at (platform-monotonic-seconds)
                    :payload (%copy-data payload))))

;;; Projection

(defun %wv-project-states (target)
  (let ((states (make-hash-table :test #'equal))
        (order '()))
    (dolist (event (%extension-events target :kind :workflow-version))
      (let* ((data (%copy-extension-data event))
             (run-id (getf data :run-id))
             (action (getf data :action)))
        (when run-id
          (cond
            ((eq action :run-started)
             (unless (nth-value 1 (gethash run-id states))
               (setf order (append order (list run-id))))
             (setf (gethash run-id states)
                   (list :run-id run-id
                         :workflow-id (getf data :workflow-id)
                         :version (getf data :version)
                         :definition-hash (getf data :definition-hash)
                         :input (getf data :input "")
                         :status :running
                         :stop-reason nil
                         :final-output ""
                         :condition-text nil
                         :activity-results '()
                         :compensations '()
                         :waiting-kind nil
                         :waiting-for nil
                         :resume-at nil)))
            ((nth-value 1 (gethash run-id states))
             (let ((state (gethash run-id states)))
               (cond
                 ((eq action :run-resumed)
                  (setf (getf state :status) :running
                        (getf state :stop-reason) nil
                        (getf state :condition-text) nil
                        (getf state :waiting-kind) nil
                        (getf state :waiting-for) nil
                        (getf state :resume-at) nil)
                  (when (getf data :version)
                    (setf (getf state :version) (getf data :version)))
                  (when (getf data :definition-hash)
                    (setf (getf state :definition-hash) (getf data :definition-hash)))
                  (setf (gethash run-id states) state))
                 ((eq action :activity-finished)
                  (let* ((result
                           (list :activity-id (getf data :activity-id)
                                 :index (getf data :index)
                                 :kind (getf data :kind)
                                 :status (getf data :status)
                                 :attempts (getf data :attempts 1)
                                 :prompt (getf data :prompt)
                                 :output (getf data :output)
                                 :structured-output (getf data :structured-output)
                                 :condition-text (getf data :condition-text)
                                 :waiting-kind nil
                                 :waiting-for nil))
                         (activity-id (getf result :activity-id))
                         (existing
                           (find activity-id (getf state :activity-results)
                                 :key (lambda (item) (getf item :activity-id))
                                 :test #'equal)))
                    (if existing
                        (setf (getf state :activity-results)
                              (mapcar (lambda (item)
                                        (if (equal activity-id (getf item :activity-id))
                                            result item))
                                      (getf state :activity-results)))
                        (setf (getf state :activity-results)
                              (append (getf state :activity-results) (list result))))
                    (when (eq (getf result :status) :completed)
                      (setf (getf state :final-output)
                            (or (getf result :output) "")))
                    (setf (gethash run-id states) state)))
                 ((eq action :activity-waiting)
                  (let* ((result
                           (list :activity-id (getf data :activity-id)
                                 :index (getf data :index)
                                 :kind (getf data :kind)
                                 :status :waiting
                                 :attempts (getf data :attempts 1)
                                 :prompt (getf data :prompt)
                                 :output nil
                                 :structured-output nil
                                 :condition-text (getf data :condition-text)
                                 :waiting-kind (getf data :waiting-kind)
                                 :waiting-for (getf data :waiting-for)
                                 :resume-at (getf data :resume-at)))
                         (activity-id (getf result :activity-id))
                         (existing
                           (find activity-id (getf state :activity-results)
                                 :key (lambda (item) (getf item :activity-id))
                                 :test #'equal)))
                    (if existing
                        (setf (getf state :activity-results)
                              (mapcar (lambda (item)
                                        (if (equal activity-id (getf item :activity-id))
                                            result item))
                                      (getf state :activity-results)))
                        (setf (getf state :activity-results)
                              (append (getf state :activity-results) (list result))))
                    (setf (gethash run-id states) state)))
                 ((eq action :compensation-finished)
                  (setf (getf state :compensations)
                        (append (getf state :compensations)
                                (list (list :activity-id (getf data :activity-id)
                                            :status (getf data :status)
                                            :output (getf data :output)
                                            :condition-text
                                            (getf data :condition-text)))))
                  (setf (gethash run-id states) state))
                 ((eq action :run-waiting)
                  (setf (getf state :status) :waiting
                        (getf state :stop-reason) :waiting
                        (getf state :waiting-kind) (getf data :waiting-kind)
                        (getf state :waiting-for) (getf data :waiting-for)
                        (getf state :resume-at) (getf data :resume-at)
                        (getf state :condition-text) (getf data :condition-text)
                        (gethash run-id states) state))
                 ((eq action :run-finished)
                  (setf (getf state :status) (getf data :status)
                        (getf state :stop-reason) (getf data :stop-reason)
                        (getf state :final-output) (or (getf data :final-output) "")
                        (getf state :condition-text) (getf data :condition-text))
                  (when (getf data :waiting-kind)
                    (setf (getf state :waiting-kind) (getf data :waiting-kind)
                          (getf state :waiting-for) (getf data :waiting-for)
                          (getf state :resume-at) (getf data :resume-at)))
                  (setf (gethash run-id states) state)))))))))
    (mapcar (lambda (run-id)
              (let* ((state (gethash run-id states))
                     (results (sort (copy-tree (getf state :activity-results))
                                    #'< :key (lambda (item) (getf item :index 0))))
                     (outputs
                       (loop for result in results
                             when (eq (getf result :status) :completed)
                               collect (cons (getf result :activity-id)
                                             (or (getf result :output) ""))))
                     (structured
                       (loop for result in results
                             when (and (eq (getf result :status) :completed)
                                       (getf result :structured-output))
                               collect (cons (getf result :activity-id)
                                             (getf result :structured-output)))))
                (list :run-id (getf state :run-id)
                      :workflow-id (getf state :workflow-id)
                      :version (getf state :version)
                      :definition-hash (getf state :definition-hash)
                      :input (getf state :input "")
                      :status (getf state :status)
                      :stop-reason (getf state :stop-reason)
                      :final-output (getf state :final-output "")
                      :condition-text (getf state :condition-text)
                      :activity-results results
                      :outputs outputs
                      :structured-outputs structured
                      :compensations (copy-tree (getf state :compensations))
                      :waiting-kind (getf state :waiting-kind)
                      :waiting-for (getf state :waiting-for)
                      :resume-at (getf state :resume-at))))
            order)))

(defun project-workflow-version-runs (target)
  "Return projected durable versioned workflow run state plists from TARGET."
  (%wv-project-states target))

(defun project-workflow-version-run (target run-id)
  "Return the projected state for RUN-ID, or NIL."
  (find run-id (project-workflow-version-runs target)
        :key (lambda (state) (getf state :run-id))
        :test #'equal))

