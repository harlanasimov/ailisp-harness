(in-package #:mini-harness)

(defun install-demo-tool (harness)
  "Register the :MINI-HARNESS/ECHO tool definition, handler, and permission.

Custom tools extend the composed core tool registry and guarded executor
without touching core plugin code."
  (check-type harness mini-harness)
  (let ((registry (mini-harness-service harness :tool-registry))
        (executor (mini-harness-service harness :tool-executor))
        (definition
          (make-tool-definition
           :id +demo-tool-id+
           :description "Echo text through the core guarded tool pipeline."
           :parameters (list (make-tool-parameter
                              :name :text
                              :type 'string
                              :description "Text to echo."
                              :required-p t)))))
    (tool-registry-register registry definition)
    (tool-executor-register
     executor +demo-tool-id+
     (lambda (arguments execution-context)
       (declare (ignore execution-context))
       (let ((text (getf arguments :text)))
         (unless (stringp text)
           (error 'mini-harness-error
                  :reason (format nil "Tool ~S requires string :TEXT, got ~S."
                                  +demo-tool-id+ text)))
         (format nil "ECHO[~A]" (string-upcase text)))))
    (tool-executor-register-permission
     executor
     (make-tool-permission :tool-id +demo-tool-id+ :risk-level :low))
    +demo-tool-id+))

(defun install-offline-provider (harness)
  "Register an offline scripted provider into the core provider registry.

The provider requests :MINI-HARNESS/ECHO first and then returns a final answer,
exercising the core agent loop, model gateway, and guarded tool pipeline
without network access or credentials."
  (check-type harness mini-harness)
  (let ((registry (mini-harness-service harness :provider-registry))
        (provider
          (make-fake-provider
           :id +offline-provider-id+
           :responses
           (list
            (list :tool-calls
                  (list (list :id "call-1"
                              :name +demo-tool-id+
                              :arguments (list :text "hello mini harness"))))
            "Mini-harness final answer."))))
    (provider-registry-register registry provider)
    provider))
