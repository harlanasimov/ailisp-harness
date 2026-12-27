(in-package #:ailh-agent-protocol)

;;; RFC-0007 canonical Run value model and Agent Loop service contract

(defparameter +run-states+
  '(:created :queued :starting :running :waiting :finalizing
    :completed :failed :cancelled :timed-out)
  "Canonical RFC-0007 Run lifecycle states.")

(defparameter +run-terminal-states+
  '(:completed :failed :cancelled :timed-out)
  "Canonical terminal Run states; terminal Runs are immutable.")

(defparameter +run-state-transitions+
  '((:created :queued :cancelled)
    (:queued :starting :cancelled)
    (:starting :running :failed :cancelled :timed-out)
    (:running :waiting :finalizing :failed :cancelled :timed-out)
    (:waiting :running :finalizing :failed :cancelled :timed-out)
    (:finalizing :completed :failed :cancelled :timed-out))
  "Allowed Run state transitions from RFC-0007 section 6.1.")

(defun run-state-p (state)
  "Return true when STATE is a canonical Run state."
  (and (member state +run-states+ :test #'eq) t))

(defun run-terminal-state-p (state)
  "Return true when STATE is a terminal Run state."
  (and (member state +run-terminal-states+ :test #'eq) t))

(defun run-transition-allowed-p (from to)
  "Return true when FROM may transition to TO."
  (and (not (run-terminal-state-p from))
       (member to (cdr (assoc from +run-state-transitions+ :test #'eq)) :test #'eq)
       t))

(defclass run-limits ()
  ((max-steps :initarg :max-steps :initform nil :reader run-limits-max-steps)
   (max-model-invocations :initarg :max-model-invocations :initform nil
                          :reader run-limits-max-model-invocations)
   (max-tool-invocations :initarg :max-tool-invocations :initform nil
                         :reader run-limits-max-tool-invocations)
   (max-tokens :initarg :max-tokens :initform nil :reader run-limits-max-tokens)
   (max-cost :initarg :max-cost :initform nil :reader run-limits-max-cost)
   (max-output-bytes :initarg :max-output-bytes :initform nil
                     :reader run-limits-max-output-bytes)
   (max-child-runs :initarg :max-child-runs :initform nil
                   :reader run-limits-max-child-runs)
   (timeout :initarg :timeout :initform nil :reader run-limits-timeout)
   (deadline :initarg :deadline :initform nil :reader run-limits-deadline)
   (policy :initarg :policy :initform nil :reader run-limits-policy))
  (:documentation "Immutable effective execution limits for a Run."))

(defun make-run-limits (&key max-steps max-model-invocations max-tool-invocations
                          max-tokens max-cost max-output-bytes max-child-runs
                          timeout deadline policy)
  "Create and validate a RUN-LIMITS value object."
  (dolist (entry (list (cons :max-steps max-steps)
                       (cons :max-model-invocations max-model-invocations)
                       (cons :max-tool-invocations max-tool-invocations)
                       (cons :max-tokens max-tokens)
                       (cons :max-output-bytes max-output-bytes)
                       (cons :max-child-runs max-child-runs)))
    (when (and (cdr entry)
               (not (and (integerp (cdr entry)) (not (minusp (cdr entry))))))
      (error 'run-error
             :reason (format nil "Run limit ~S must be NIL or a non-negative integer, got ~S."
                             (car entry) (cdr entry)))))
  (when (and max-cost (not (and (realp max-cost) (not (minusp max-cost)))))
    (error 'run-error
           :reason (format nil "Run max-cost must be NIL or a non-negative real, got ~S."
                           max-cost)))
  (when (and timeout (not (and (realp timeout) (plusp timeout))))
    (error 'run-error
           :reason (format nil "Run timeout must be NIL or a positive real, got ~S."
                           timeout)))
  (make-instance 'run-limits
                 :max-steps max-steps
                 :max-model-invocations max-model-invocations
                 :max-tool-invocations max-tool-invocations
                 :max-tokens max-tokens
                 :max-cost max-cost
                 :max-output-bytes max-output-bytes
                 :max-child-runs max-child-runs
                 :timeout timeout
                 :deadline deadline
                 :policy policy))

(defun run-limits-data (limits)
  "Return LIMITS as a serializable plist."
  (when limits
    (list :max-steps (run-limits-max-steps limits)
          :max-model-invocations (run-limits-max-model-invocations limits)
          :max-tool-invocations (run-limits-max-tool-invocations limits)
          :max-tokens (run-limits-max-tokens limits)
          :max-cost (run-limits-max-cost limits)
          :max-output-bytes (run-limits-max-output-bytes limits)
          :max-child-runs (run-limits-max-child-runs limits)
          :timeout (run-limits-timeout limits)
          :deadline (run-limits-deadline limits)
          :policy (run-limits-policy limits))))

(defun merge-run-limits (&rest limit-values)
  "Merge RUN-LIMITS or plist values, keeping the most restrictive bound for each field."
  (let ((merged (list)))
    (flet ((normalize (value)
             (cond
               ((null value) nil)
               ((typep value 'run-limits) (run-limits-data value))
               ((listp value) value)
               (t (error 'run-error
                         :reason (format nil "Invalid run limits value ~S." value)))))
           (more-restrictive (left right)
             (cond
               ((null left) right)
               ((null right) left)
               ((and (realp left) (realp right)) (min left right))
               (t left))))
      (dolist (value limit-values)
        (let ((data (normalize value)))
          (loop for (key val) on data by #'cddr
                when val
                  do (setf (getf merged key)
                           (more-restrictive (getf merged key) val)))))
      (apply #'make-run-limits
             (loop for (key val) on merged by #'cddr
                   append (list key val))))))

(defclass run-counters ()
  ((turns :initarg :turns :initform 0 :accessor run-counters-turns)
   (steps :initarg :steps :initform 0 :accessor run-counters-steps)
   (model-invocations :initarg :model-invocations :initform 0
                      :accessor run-counters-model-invocations)
   (tool-invocations :initarg :tool-invocations :initform 0
                     :accessor run-counters-tool-invocations)
   (tokens :initarg :tokens :initform 0 :accessor run-counters-tokens)
   (cost :initarg :cost :initform 0 :accessor run-counters-cost)
   (output-bytes :initarg :output-bytes :initform 0
                 :accessor run-counters-output-bytes)
   (child-runs :initarg :child-runs :initform 0
               :accessor run-counters-child-runs))
  (:documentation "Mutable Run usage counters owned by the Run Manager."))

(defun make-run-counters (&key (turns 0) (steps 0) (model-invocations 0)
                            (tool-invocations 0) (tokens 0) (cost 0)
                            (output-bytes 0) (child-runs 0))
  "Create a RUN-COUNTERS value object."
  (make-instance 'run-counters
                 :turns turns :steps steps
                 :model-invocations model-invocations
                 :tool-invocations tool-invocations
                 :tokens tokens :cost cost
                 :output-bytes output-bytes :child-runs child-runs))

(defun run-counters-data (counters)
  "Return COUNTERS as a serializable plist."
  (when counters
    (list :turns (run-counters-turns counters)
          :steps (run-counters-steps counters)
          :model-invocations (run-counters-model-invocations counters)
          :tool-invocations (run-counters-tool-invocations counters)
          :tokens (run-counters-tokens counters)
          :cost (run-counters-cost counters)
          :output-bytes (run-counters-output-bytes counters)
          :child-runs (run-counters-child-runs counters))))

(defun run-counters-increment (counters field &optional (delta 1))
  "Increment COUNTERS FIELD by DELTA and return the new value."
  (ecase field
    ((:turns :turn)
     (incf (run-counters-turns counters) delta))
    ((:steps :step)
     (incf (run-counters-steps counters) delta))
    ((:model-invocations :model)
     (incf (run-counters-model-invocations counters) delta))
    ((:tool-invocations :tool)
     (incf (run-counters-tool-invocations counters) delta))
    (:tokens
     (incf (run-counters-tokens counters) delta))
    (:cost
     (incf (run-counters-cost counters) delta))
    (:output-bytes
     (incf (run-counters-output-bytes counters) delta))
    (:child-runs
     (incf (run-counters-child-runs counters) delta))))

(defclass run-result ()
  ((run-id :initarg :run-id :initform nil :reader run-result-run-id)
   (outcome :initarg :outcome :initform :completed :reader run-result-outcome)
   (value :initarg :value :initform nil :reader run-result-value)
   (reason :initarg :reason :initform nil :reader run-result-reason)
   (error :initarg :error :initform nil :reader run-result-error)
   (metadata :initarg :metadata :initform nil :reader run-result-metadata)
   (created-at :initarg :created-at :initform nil :reader run-result-created-at))
  (:documentation "Immutable terminal outcome of a Run."))

(defun make-run-result (&key run-id (outcome :completed) value reason error metadata created-at)
  "Create a frozen RUN-RESULT for a terminal outcome."
  (unless (run-terminal-state-p outcome)
    (error 'run-error
           :run-id run-id
           :reason (format nil "Run outcome must be a terminal Run state, got ~S."
                           outcome)))
  (make-instance 'run-result :run-id run-id :outcome outcome :value value
                             :reason reason :error error :metadata metadata
                             :created-at created-at))

(defun run-result-data (result)
  "Return RESULT as a serializable plist."
  (when result
    (list :run-id (run-result-run-id result)
          :outcome (run-result-outcome result)
          :value (run-result-value result)
          :reason (run-result-reason result)
          :error (run-result-error result)
          :metadata (run-result-metadata result)
          :created-at (run-result-created-at result))))

(defclass run-step-record ()
  ((step-id :initarg :step-id :initform nil :reader run-step-record-step-id)
   (sequence :initarg :sequence :initform 0 :reader run-step-record-sequence)
   (kind :initarg :kind :initform nil :reader run-step-record-kind)
   (status :initarg :status :initform :started :reader run-step-record-status)
   (started-at :initarg :started-at :initform nil :reader run-step-record-started-at)
   (completed-at :initarg :completed-at :initform nil :reader run-step-record-completed-at)
   (usage :initarg :usage :initform nil :reader run-step-record-usage)
   (metadata :initarg :metadata :initform nil :reader run-step-record-metadata))
  (:documentation "Traceable record of one Agent Loop execution step."))

(defclass run ()
  ((id :initarg :id :initform nil :reader run-id)
   (agent-id :initarg :agent-id :initform nil :reader run-agent-id)
   (definition-id :initarg :definition-id :initform nil :reader run-definition-id)
   (definition-version :initarg :definition-version :initform nil
                       :reader run-definition-version)
   (definition-snapshot :initarg :definition-snapshot :initform nil
                        :reader run-definition-snapshot)
   (state :initarg :state :initform :created :accessor run-state)
   (state-history :initarg :state-history :initform (list :created)
                  :accessor run-state-history)
   (version :initarg :version :initform 0 :accessor run-version)
   (context :initarg :context :initform nil :reader run-context)
   (scope :initarg :scope :initform nil :reader run-scope)
   (cancellation-token :initarg :cancellation-token :initform nil
                       :reader run-cancellation-token)
   (limits :initarg :limits :initform nil :reader run-limits)
   (counters :initarg :counters :initform nil :reader run-counters)
   (wait-reason :initarg :wait-reason :initform nil :accessor run-wait-reason)
   (requested-outcome :initarg :requested-outcome :initform nil
                      :accessor run-requested-outcome)
   (result :initarg :result :initform nil :accessor run-result)
   (failure :initarg :failure :initform nil :accessor run-failure)
   (request :initarg :request :initform nil :reader run-request)
   (metadata :initarg :metadata :initform nil :reader run-metadata)
   (parent-run-id :initarg :parent-run-id :initform nil :reader run-parent-run-id)
   (child-run-ids :initarg :child-run-ids :initform nil :accessor run-child-run-ids)
   (session-id :initarg :session-id :initform nil :reader run-session-id)
   (task-id :initarg :task-id :initform nil :reader run-task-id)
   (created-at :initarg :created-at :initform nil :reader run-created-at)
   (started-at :initarg :started-at :initform nil :accessor run-started-at)
   (ended-at :initarg :ended-at :initform nil :accessor run-ended-at)
   (runtime-id :initarg :runtime-id :initform nil :reader run-runtime-id)
   (steps :initarg :steps :initform nil :accessor run-steps)
   (loop-state :initarg :loop-state :initform nil :accessor run-loop-state))
  (:documentation "Canonical RFC-0007 Run aggregate. Run state must only be
mutated through Run Manager operations."))

(defun make-run (&key id agent-id definition-id definition-version
                    definition-snapshot context scope cancellation-token limits
                    (counters (make-run-counters)) request metadata parent-run-id
                    child-run-ids session-id task-id created-at runtime-id
                    (state :created))
  "Create a new canonical RUN in the initial :CREATED state."
  (unless (and id agent-id)
    (error 'run-error
           :run-id id
           :reason "Run requires a non-nil ID and AGENT-ID."))
  (unless (run-state-p state)
    (error 'run-error
           :run-id id
           :reason (format nil "Invalid Run state ~S." state)))
  (make-instance 'run
                 :id id :agent-id agent-id
                 :definition-id (or definition-id agent-id)
                 :definition-version definition-version
                 :definition-snapshot definition-snapshot
                 :state state
                 :state-history (list state)
                 :version 0
                 :context context :scope scope
                 :cancellation-token cancellation-token
                 :limits limits :counters counters
                 :request request :metadata metadata
                 :parent-run-id parent-run-id :child-run-ids child-run-ids
                 :session-id session-id :task-id task-id
                 :created-at created-at :runtime-id runtime-id))

(defun transition-run-state (run new-state &key reason)
  "Validate and apply a canonical Run state transition to RUN.

Returns RUN. Signals INVALID-RUN-TRANSITION for illegal transitions and
RUN-ALREADY-FINALIZED when a terminal Run would change state."
  (let ((old-state (run-state run)))
    (when (run-terminal-state-p old-state)
      (error 'invalid-run-transition
             :run-id (run-id run)
             :from old-state :to new-state
             :reason (or reason "terminal Runs are immutable")))
    (unless (run-transition-allowed-p old-state new-state)
      (error 'invalid-run-transition
             :run-id (run-id run)
             :from old-state :to new-state
             :reason (or reason "transition is not allowed")))
    (setf (slot-value run 'state) new-state
          (slot-value run 'state-history)
          (append (run-state-history run) (list new-state))
          (slot-value run 'version) (1+ (run-version run)))
    (when (eq new-state :waiting)
      (setf (slot-value run 'wait-reason) reason))
    (when (eq new-state :running)
      (setf (slot-value run 'wait-reason) nil))
    run))

(defun run-step-record-data (record)
  "Return STEP RECORD as a serializable plist."
  (list :step-id (run-step-record-step-id record)
        :sequence (run-step-record-sequence record)
        :kind (run-step-record-kind record)
        :status (run-step-record-status record)
        :started-at (run-step-record-started-at record)
        :completed-at (run-step-record-completed-at record)
        :usage (run-step-record-usage record)
        :metadata (run-step-record-metadata record)))

;;; Agent Loop service contract (RFC-0007 section 8)

(defgeneric agent-loop-initialize (loop run)
  (:documentation "Initialize LOOP for RUN without mutating Run state.

Returns an implementation-specific loop state value or RUN."))

(defgeneric agent-loop-step (loop run)
  (:documentation "Execute one bounded step of LOOP for RUN.

Returns a step result value that is reported back to the Run Manager through
the continuation decision. Implementations must not mutate RUN state."))

(defgeneric agent-loop-continue-p (loop run step result)
  (:documentation "Return LOOP's continuation decision for RUN after STEP.

The result is a generalized boolean or one of the decision keywords
:CONTINUE, :COMPLETED, :WAITING, :HANDOFF, :FAILED, :CANCELLED, :TIMED-OUT."))

(defgeneric agent-loop-cancel (loop run condition)
  (:documentation "Notify LOOP that RUN has been cancelled with CONDITION.

Implementations should cooperate with cancellation and release loop resources."))

(defgeneric agent-loop-finalize (loop run outcome result)
  (:documentation "Finalize LOOP resources for RUN with terminal OUTCOME and RESULT."))

(defmethod agent-loop-initialize ((loop t) run)
  (declare (ignore loop))
  run)

(defmethod agent-loop-step ((loop t) run)
  (declare (ignore loop run))
  nil)

(defmethod agent-loop-continue-p ((loop t) run step result)
  (declare (ignore loop run step))
  (cond
    ((null result) nil)
    ((keywordp result) result)
    ((and (consp result) (getf result :outcome))
     (getf result :outcome))
    (t :continue)))

(defmethod agent-loop-cancel ((loop t) run condition)
  (declare (ignore loop run condition))
  nil)

(defmethod agent-loop-finalize ((loop t) run outcome result)
  (declare (ignore loop run outcome result))
  nil)
