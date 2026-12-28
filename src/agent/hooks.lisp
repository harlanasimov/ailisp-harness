(in-package #:ailh-agent-runtime)

(defun %normalize-agent-hook (name function)
  (cond
    ((null function) nil)
    ((functionp function) function)
    ((and (symbolp function) (fboundp function))
     (symbol-function function))
    (t
     (error 'invalid-agent-hook
            :reason (format nil "~A hook must be NIL, a function, or an fbound symbol, got ~S."
                            name function)))))

(defclass agent-hook-set ()
  ((pre-step :initarg :pre-step
             :initform nil
             :reader agent-hooks-pre-step)
   (prepare-request :initarg :prepare-request
                    :initform nil
                    :reader agent-hooks-prepare-request)
   (request-error :initarg :request-error
                  :initform nil
                  :reader agent-hooks-request-error)
   (assistant-stream :initarg :assistant-stream
                     :initform nil
                     :reader agent-hooks-assistant-stream)
   (tool-event :initarg :tool-event
               :initform nil
               :reader agent-hooks-tool-event)
   (turn-stopping :initarg :turn-stopping
                  :initform nil
                  :reader agent-hooks-turn-stopping))
  (:documentation "Observation and preparation hooks around agent state transitions.

All hook functions accept one event info property list. PREPARE-REQUEST may
return a replacement COMPLETION-REQUEST; returning NIL keeps the current
request. Other hook return values are ignored."))

(defun make-agent-hooks (&key pre-step prepare-request request-error
                              assistant-stream tool-event turn-stopping)
  "Create an AGENT-HOOK-SET object from optional function designators."
  (make-instance 'agent-hook-set
                 :pre-step (%normalize-agent-hook "Pre-step" pre-step)
                 :prepare-request (%normalize-agent-hook "Prepare-request" prepare-request)
                 :request-error (%normalize-agent-hook "Request-error" request-error)
                 :assistant-stream (%normalize-agent-hook "Assistant-stream" assistant-stream)
                 :tool-event (%normalize-agent-hook "Tool-event" tool-event)
                 :turn-stopping (%normalize-agent-hook "Turn-stopping" turn-stopping)))

(defun %agent-hook-function (hooks name)
  (ecase name
    (:pre-step (agent-hooks-pre-step hooks))
    (:prepare-request (agent-hooks-prepare-request hooks))
    (:request-error (agent-hooks-request-error hooks))
    (:assistant-stream (agent-hooks-assistant-stream hooks))
    (:tool-event (agent-hooks-tool-event hooks))
    (:turn-stopping (agent-hooks-turn-stopping hooks))))

(defun %call-agent-hook (hooks name info)
  (when hooks
    (check-type hooks agent-hook-set)
    (let ((function (%agent-hook-function hooks name)))
      (when function
        (funcall function info)))))
