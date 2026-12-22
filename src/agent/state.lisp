(in-package #:lisp-harness.agent)

(defclass <agent-run-state> ()
  ((agent :initarg :agent
          :reader agent-run-state-agent)
   (max-turns :initarg :max-turns
              :reader agent-run-state-max-turns)
   (hooks :initarg :hooks
          :reader agent-run-state-hooks)
   (cancellation-token :initarg :cancellation-token
                       :reader agent-run-state-cancellation-token)
   (turn-limit :initarg :turn-limit
               :initform 1
               :reader agent-run-state-turn-limit)
   (phase :initform :idle
          :accessor agent-run-state-phase)
   (current-turn :initform 0
                 :accessor agent-run-state-current-turn)
   (current-step :initform 0
                 :accessor agent-run-state-current-step)
   (current-kind :initform nil
                 :accessor agent-run-state-current-kind)
   (turns :initform 0
          :accessor agent-run-state-turns)
   (last-response :initform nil
                  :accessor agent-run-state-last-response)
   (last-assistant-message :initform nil
                           :accessor agent-run-state-last-assistant-message)
   (stop-reason :initform nil
                :accessor agent-run-state-stop-reason)
   (condition :initform nil
              :accessor agent-run-state-condition)
   (telemetry-context :initarg :telemetry-context
                      :initform nil
                      :accessor agent-run-state-telemetry-context))
  (:documentation "Explicit phase state for one RUN-AGENT invocation.

Phases progress through :IDLE, :TURN-START, :MODEL-STEP, :TOOL-STEP,
:TURN-END, and terminal :COMPLETED, :MAX-TURNS, :CANCELLED, or :ERROR."))

(defun make-agent-run-state (&key agent max-turns hooks cancellation-token
                                    (initial-turn 1))
  "Create an <AGENT-RUN-STATE>."
  (check-type agent <agent>)
  (check-type hooks <agent-hooks>)
  (check-type cancellation-token <cancellation-token>)
  (unless (and (integerp max-turns) (plusp max-turns))
    (error 'invalid-agent-configuration
           :reason (format nil "Max turns must be a positive integer, got ~S." max-turns)))
  (unless (and (integerp initial-turn) (plusp initial-turn))
    (error 'invalid-agent-configuration
           :reason (format nil "Initial turn must be a positive integer, got ~S."
                           initial-turn)))
  (make-instance '<agent-run-state>
                 :agent agent
                 :max-turns max-turns
                 :turn-limit (+ initial-turn max-turns -1)
                 :hooks hooks
                 :cancellation-token cancellation-token))

(defun %transition-run-state (state phase &key turn step kind stop-reason condition)
  "Move STATE to PHASE, updating optional turn/step context, and return STATE."
  (check-type state <agent-run-state>)
  (unless (member phase
                  '(:idle :turn-start :model-step :tool-step :turn-end
                    :paused :completed :max-turns :cancelled :error)
                  :test #'eq)
    (error 'invalid-agent-configuration
           :reason (format nil "Invalid agent run phase ~S." phase)))
  (setf (agent-run-state-phase state) phase)
  (when turn (setf (agent-run-state-current-turn state) turn))
  (when step (setf (agent-run-state-current-step state) step))
  (when kind (setf (agent-run-state-current-kind state) kind))
  (when stop-reason (setf (agent-run-state-stop-reason state) stop-reason))
  (when condition (setf (agent-run-state-condition state) condition))
  state)

(defun %run-state-hook-info (state &rest entries)
  (append (list :phase (agent-run-state-phase state)
                :turn (agent-run-state-current-turn state)
                :step (agent-run-state-current-step state)
                :kind (agent-run-state-current-kind state))
          entries))
