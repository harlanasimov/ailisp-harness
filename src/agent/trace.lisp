(in-package #:lisp-harness.agent)

(defclass <agent-step> ()
  ((index :initarg :index
          :initform 0
          :accessor agent-step-index)
   (turn :initarg :turn
         :reader agent-step-turn)
   (kind :initarg :kind
         :reader agent-step-kind)
   (status :initarg :status
           :initform :ok
           :reader agent-step-status)
   (condition :initarg :condition
              :initform nil
              :reader agent-step-condition))
  (:documentation "Base class for structured agent execution steps."))

(defmethod initialize-instance :after ((step <agent-step>) &key)
  (let ((turn (agent-step-turn step))
        (kind (agent-step-kind step))
        (status (agent-step-status step))
        (condition (agent-step-condition step)))
    (unless (and (integerp turn) (plusp turn))
      (error 'invalid-agent-configuration
             :reason (format nil "Step turn must be a positive integer, got ~S." turn)))
    (unless (and kind (symbolp kind))
      (error 'invalid-agent-configuration
             :reason (format nil "Step kind must be a non-nil symbol, got ~S." kind)))
    (unless (member status '(:ok :error) :test #'eq)
      (error 'invalid-agent-configuration
             :reason (format nil "Step status must be :OK or :ERROR, got ~S." status)))
    (unless (or (null condition) (typep condition 'error))
      (error 'invalid-agent-configuration
             :reason (format nil "Step condition must be NIL or an error condition, got ~S."
                             condition)))))

(defclass <model-step> (<agent-step>)
  ((request :initarg :request
            :initform nil
            :reader model-step-request)
   (response :initarg :response
             :initform nil
             :reader model-step-response))
  (:documentation "Trace step for one model completion call."))

(defun make-model-step (&key turn request response (status :ok) condition)
  "Create a <MODEL-STEP> with kind :MODEL-CALL."
  (check-type status (member :ok :error))
  (unless (or (null response) (typep response '<completion-response>))
    (error 'invalid-agent-configuration
           :reason (format nil "Model step response must be NIL or a <COMPLETION-RESPONSE>, got ~S."
                           response)))
  (make-instance '<model-step>
                 :kind :model-call
                 :turn turn
                 :request request
                 :response response
                 :status status
                 :condition condition))

(defclass <tool-step> (<agent-step>)
  ((tool-call :initarg :tool-call
              :reader tool-step-tool-call)
   (arguments :initarg :arguments
              :initform nil
              :reader tool-step-arguments)
   (result :initarg :result
           :initform nil
           :reader tool-step-result))
  (:documentation "Trace step for one tool invocation and its observation."))

(defun make-tool-step (&key turn tool-call arguments result (status :ok) condition)
  "Create a <TOOL-STEP> with kind :TOOL-CALL."
  (check-type status (member :ok :error))
  (check-type tool-call <tool-call>)
  (unless (or (null result) (stringp result))
    (error 'invalid-agent-configuration
           :reason (format nil "Tool step result must be NIL or a string, got ~S." result)))
  (make-instance '<tool-step>
                 :kind :tool-call
                 :turn turn
                 :tool-call tool-call
                 :arguments arguments
                 :result result
                 :status status
                 :condition condition))

(defclass <agent-trace> ()
  ((steps :initform (make-array 0 :adjustable t :fill-pointer 0)
          :reader %agent-trace-steps))
  (:documentation "Chronological structured trace of agent model and tool steps."))

(defun make-agent-trace ()
  "Create an empty <AGENT-TRACE>."
  (make-instance '<agent-trace>))

(defun agent-trace-add-step (trace step)
  "Append STEP to TRACE, assign its 1-based INDEX, and return STEP."
  (check-type trace <agent-trace>)
  (check-type step <agent-step>)
  (setf (agent-step-index step) (1+ (length (%agent-trace-steps trace))))
  (vector-push-extend step (%agent-trace-steps trace))
  step)

(defun agent-trace-steps (trace)
  "Return TRACE's steps in chronological order as a fresh list."
  (check-type trace <agent-trace>)
  (coerce (%agent-trace-steps trace) 'list))

(defun agent-trace-length (trace)
  "Return the number of steps in TRACE."
  (check-type trace <agent-trace>)
  (length (%agent-trace-steps trace)))

(defun agent-trace-clear (trace)
  "Remove all steps from TRACE and return TRACE."
  (check-type trace <agent-trace>)
  (setf (fill-pointer (%agent-trace-steps trace)) 0)
  trace)
