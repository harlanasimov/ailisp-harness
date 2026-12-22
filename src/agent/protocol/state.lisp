(in-package #:ailh-agent-protocol)

;;; Run state and transition protocol

(defparameter +agent-runtime-run-phases+
  '(:idle :turn-start :model-step :tool-step :turn-end
    :paused :completed :max-turns :cancelled :error))

(defparameter +agent-runtime-terminal-phases+
  '(:paused :completed :max-turns :cancelled :error))

(defparameter +agent-runtime-transitions+
  '((:idle :turn-start :paused :cancelled :error)
    (:turn-start :model-step :tool-step :turn-end :paused :cancelled :error)
    (:model-step :tool-step :turn-end :paused :cancelled :error)
    (:tool-step :turn-end :paused :cancelled :error)
    (:turn-end :turn-start :completed :max-turns :paused :cancelled :error)
    (:paused)
    (:completed)
    (:max-turns)
    (:cancelled)
    (:error)))

(defun agent-runtime-run-phases ()
  "Return the canonical agent runtime phase keywords in lifecycle order."
  (copy-list +agent-runtime-run-phases+))

(defun agent-runtime-terminal-phase-p (phase)
  "Return true when PHASE is a terminal run phase."
  (member phase +agent-runtime-terminal-phases+ :test #'eq))

(defun agent-runtime-active-phase-p (phase)
  "Return true when PHASE is a known non-terminal run phase."
  (and (member phase +agent-runtime-run-phases+ :test #'eq)
       (not (agent-runtime-terminal-phase-p phase))))

(defun agent-runtime-transition-allowed-p (from-phase to-phase)
  "Return true when a run may move from FROM-PHASE to TO-PHASE."
  (and (member from-phase +agent-runtime-run-phases+ :test #'eq)
       (member to-phase +agent-runtime-run-phases+ :test #'eq)
       (or (eq from-phase to-phase)
           (let ((allowed (cdr (assoc from-phase +agent-runtime-transitions+
                                      :test #'eq))))
             (member to-phase allowed :test #'eq)))))

(defclass agent-run-state ()
  ((agent :initarg :agent
          :initform nil
          :reader agent-run-state-agent)
   (max-turns :initarg :max-turns
              :initform 8
              :reader agent-run-state-max-turns)
   (hooks :initarg :hooks
          :initform nil
          :reader agent-run-state-hooks)
   (cancellation-token :initarg :cancellation-token
                       :initform nil
                       :reader agent-run-state-cancellation-token)
   (turn-limit :initarg :turn-limit
               :initform 1
               :reader agent-run-state-turn-limit)
   (phase :initarg :phase
          :initform :idle
          :accessor agent-run-state-phase)
   (current-turn :initarg :current-turn
                 :initform 0
                 :accessor agent-run-state-current-turn)
   (current-step :initarg :current-step
                 :initform 0
                 :accessor agent-run-state-current-step)
   (current-kind :initarg :current-kind
                 :initform nil
                 :accessor agent-run-state-current-kind)
   (turns :initarg :turns
          :initform 0
          :accessor agent-run-state-turns)
   (last-response :initarg :last-response
                  :initform nil
                  :accessor agent-run-state-last-response)
   (last-assistant-message :initarg :last-assistant-message
                           :initform nil
                           :accessor agent-run-state-last-assistant-message)
   (stop-reason :initarg :stop-reason
                :initform nil
                :accessor agent-run-state-stop-reason)
   (condition :initarg :condition
              :initform nil
              :accessor agent-run-state-condition)
   (telemetry-context :initarg :telemetry-context
                      :initform nil
                      :accessor agent-run-state-telemetry-context))
  (:documentation "Protocol run state exchanged between the agent loop and hooks.

Phases progress through :IDLE, :TURN-START, :MODEL-STEP, :TOOL-STEP,
:TURN-END, and terminal :PAUSED, :COMPLETED, :MAX-TURNS, :CANCELLED, or
:ERROR. Runtime-specific slots such as AGENT, HOOKS, and
CANCELLATION-TOKEN stay opaque to the protocol."))

(defmethod initialize-instance :after ((state agent-run-state) &key)
  (let ((phase (agent-run-state-phase state))
        (turn (agent-run-state-current-turn state))
        (step (agent-run-state-current-step state))
        (turns (agent-run-state-turns state)))
    (unless (member phase +agent-runtime-run-phases+ :test #'eq)
      (error 'invalid-agent-runtime-transition
             :from nil
             :to phase
             :reason (format nil "Unknown agent run phase ~S." phase)))
    (unless (and (integerp turn) (>= turn 0))
      (%invalid-runtime "Run current-turn must be a non-negative integer, got ~S." turn))
    (unless (and (integerp step) (>= step 0))
      (%invalid-runtime "Run current-step must be a non-negative integer, got ~S." step))
    (unless (and (integerp turns) (>= turns 0))
      (%invalid-runtime "Run turns must be a non-negative integer, got ~S." turns))))

(defgeneric agent-runtime-valid-transition-p (state target-phase)
  (:documentation "Return true when STATE may transition to TARGET-PHASE."))

(defmethod agent-runtime-valid-transition-p ((state agent-run-state) target-phase)
  (agent-runtime-transition-allowed-p (agent-run-state-phase state) target-phase))

(defgeneric agent-runtime-transition-state (state phase &key turn step kind
                                                     stop-reason condition)
  (:documentation "Transition STATE to PHASE, updating optional run coordinates.

Signals INVALID-AGENT-RUNTIME-TRANSITION when PHASE is unknown or the
transition from STATE's current phase is not allowed."))

(defmethod agent-runtime-transition-state ((state agent-run-state) phase
                                           &key turn step kind stop-reason condition)
  (let ((current (agent-run-state-phase state)))
    (unless (member phase +agent-runtime-run-phases+ :test #'eq)
      (error 'invalid-agent-runtime-transition
             :from current
             :to phase
             :reason (format nil "Unknown agent run phase ~S." phase)))
    (unless (agent-runtime-valid-transition-p state phase)
      (error 'invalid-agent-runtime-transition
             :from current
             :to phase
             :reason (format nil "Transition ~S -> ~S is not allowed."
                             current phase)))
    (setf (agent-run-state-phase state) phase)
    (when turn (setf (agent-run-state-current-turn state) turn))
    (when step (setf (agent-run-state-current-step state) step))
    (when kind (setf (agent-run-state-current-kind state) kind))
    (when stop-reason (setf (agent-run-state-stop-reason state) stop-reason))
    (when condition (setf (agent-run-state-condition state) condition))
    state))
