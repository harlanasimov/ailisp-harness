(in-package #:mini-agent)

(defclass mini-agent-tool ()
  ((id :initarg :id
       :reader mini-agent-tool-id)
   (definition :initarg :definition
               :reader mini-agent-tool-definition)
   (handler :initarg :handler
            :reader mini-agent-tool-handler))
  (:documentation "A model-facing TOOL-DEFINITION plus local handler function.

DEFINITION is an AILH-IR TOOL-DEFINITION sent to the model; HANDLER receives
the tool call argument plist and returns the observation."))

(defun make-mini-agent-tool (&key id definition handler)
  "Create a MINI-AGENT-TOOL with matching ID, IR DEFINITION, and HANDLER."
  (check-type id (and symbol (not null)))
  (check-type definition tool-definition)
  (unless (functionp handler)
    (error 'mini-agent-error
           :reason (format nil "Tool handler for ~S must be a function, got ~S."
                           id handler)))
  (unless (eq id (tool-definition-id definition))
    (error 'mini-agent-error
           :reason (format nil "Tool id ~S does not match definition id ~S."
                           id (tool-definition-id definition))))
  (make-instance 'mini-agent-tool
                 :id id
                 :definition definition
                 :handler handler))

(defun make-echo-tool ()
  "Return the example :MINI-AGENT/ECHO tool definition and handler."
  (make-mini-agent-tool
   :id :mini-agent/echo
   :definition
   (make-tool-definition
    :id :mini-agent/echo
    :description "Uppercase the given text and wrap it in ECHO[...]."
    :parameters (list (make-tool-parameter
                       :name :text
                       :type 'string
                       :description "Text to uppercase."
                       :required-p t)))
   :handler
   (lambda (arguments)
     (let ((text (getf arguments :text)))
       (unless (stringp text)
         (error 'mini-agent-error
                :reason (format nil "Tool :MINI-AGENT/ECHO requires string :TEXT, got ~S."
                                text)))
       (format nil "ECHO[~A]" (string-upcase text))))))
