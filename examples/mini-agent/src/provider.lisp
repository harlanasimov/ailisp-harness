(in-package #:mini-agent)

(defparameter +mini-agent-provider-id+ :mini-agent/demo
  "Provider id registered for the offline deterministic example provider.")

(defclass mini-provider (llm-provider)
  ()
  (:documentation "Deterministic offline provider implementing the AILH-LLM protocol.

It replaces a real model service with simple custom logic:
- a :USER message requests the local :MINI-AGENT/ECHO tool;
- a :TOOL observation message produces the final assistant answer.

To target a real model service, subclass LLM-PROVIDER and implement
PROVIDER-COMPLETE (and PROVIDER-STREAM) in the same way."))

(defun %last-message (request)
  (car (last (completion-request-messages request))))

(defmethod provider-complete ((provider mini-provider) request)
  (declare (ignore provider))
  (let* ((model (completion-request-model request))
         (message (%last-message request)))
    (case (message-role message)
      (:user
       (make-completion-response
        :model model
        :finish-reason :tool-calls
        :message
        (make-assistant-message
         ""
         :tool-calls
         (list (make-tool-call
                :id "call-1"
                :name :mini-agent/echo
                :arguments (list :text (message-content message)))))))
      (:tool
       (make-completion-response
        :model model
        :finish-reason :stop
        :message (make-assistant-message
                  (format nil "Final answer: ~A" (message-content message)))))
      (otherwise
       (make-completion-response
        :model model
        :finish-reason :stop
        :message (make-assistant-message "No user input."))))))
