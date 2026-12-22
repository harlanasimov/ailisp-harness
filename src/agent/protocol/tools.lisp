(in-package #:ailh-agent-protocol)

;;; Tool dispatch protocol

(defgeneric agent-runtime-tool-definition (runtime tool-id)
  (:documentation "Return RUNTIME's tool definition for TOOL-ID, or NIL."))

(defgeneric agent-runtime-tool-definitions (runtime)
  (:documentation "Return RUNTIME's available tool definitions in deterministic order."))

(defgeneric agent-runtime-dispatch-tool (runtime tool-call &key state definition observer)
  (:documentation "Dispatch TOOL-CALL through RUNTIME's guarded tool pipeline.

Implementations must preserve permission, approval, sandbox, audit, and output
bounds. DEFINITION may carry a pre-resolved tool definition; OBSERVER receives
pipeline observation plists when supported. Returns the tool observation or
signals a structured tool condition."))
