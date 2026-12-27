(in-package #:mini-harness)

(defconstant +demo-tool-id+ :mini-harness/echo
  "Demo tool registered in the core tool registry and guarded executor.")

(defconstant +offline-provider-id+ :mini-harness/offline
  "Deterministic offline provider registered in the core provider registry.")

(defparameter +mini-harness-default-bundles+
  '(:core-base
    :core-context
    :core-storage
    :core-tools
    :core-integrations
    :core-execution
    :core-model
    :core-observability
    :core-skills
    :core-orchestration
    :core-providers)
  "Core plugin bundles loaded by default.

Select a subset to shrink the harness; missing required services fail closed
during plugin activation.")

(defclass mini-harness ()
  ((host :initarg :host
         :reader mini-harness-host)
   (kernel :initarg :kernel
           :reader mini-harness-kernel)
   (context :initarg :context
            :reader mini-harness-context)
   (bundles :initarg :bundles
            :reader mini-harness-bundles))
  (:documentation "A bootstrap host, kernel, context, and selected core bundles.

The host owns the capability-free Kernel and plugin catalog; the selected core
plugins provide all AILisp Harness capabilities through kernel services."))

(defun make-mini-harness (&key (bundles +mini-harness-default-bundles+))
  "Create a MINI-HARNESS with a fresh bootstrap host and BUNDLES selection."
  (let ((host (make-bootstrap-host)))
    (make-instance 'mini-harness
                   :host host
                   :kernel (bootstrap-host-kernel host)
                   :context (bootstrap-host-context host)
                   :bundles (copy-list bundles))))

(defun start-mini-harness (harness)
  "Load HARNESS's core plugin bundles and start the bootstrap host."
  (check-type harness mini-harness)
  (bootstrap-load-core-plugin-bundles
   (mini-harness-host harness)
   :bundles (mini-harness-bundles harness))
  (bootstrap-start (mini-harness-host harness))
  harness)

(defun shutdown-mini-harness (harness)
  "Shut down HARNESS's bootstrap host and Kernel."
  (check-type harness mini-harness)
  (bootstrap-shutdown (mini-harness-host harness)))

(defun mini-harness-service-p (harness service-id)
  "Return true when core SERVICE-ID is available in HARNESS's context."
  (check-type harness mini-harness)
  (check-type service-id (and symbol (not null)))
  (nth-value 1 (context-resolve-service (mini-harness-context harness)
                                        service-id)))

(defun mini-harness-service (harness service-id)
  "Resolve core SERVICE-ID from HARNESS's kernel context, or signal an error."
  (check-type harness mini-harness)
  (check-type service-id (and symbol (not null)))
  (multiple-value-bind (value found-p)
      (context-resolve-service (mini-harness-context harness) service-id)
    (unless found-p
      (error 'mini-harness-error
             :reason (format nil "Core service ~S is not available." service-id)))
    value))

(defun mini-harness-run-agent (harness prompt
                                       &key
                                         (provider-id +offline-provider-id+)
                                         (model "mini-harness-model")
                                         (system-prompt "You are a mini-harness agent.")
                                         (max-turns 4))
  "Run an agent on PROMPT using the resolved core :AGENT-LOOP service.

Resolves :AGENT-LOOP, :TOOL-REGISTRY, and :TOOL-EXECUTOR from HARNESS's kernel
context and returns the AGENT-RUN-RESULT."
  (check-type harness mini-harness)
  (unless (stringp prompt)
    (error 'mini-harness-error
           :reason (format nil "Prompt must be a string, got ~S." prompt)))
  (let* ((loop (mini-harness-service harness :agent-loop))
         (registry (mini-harness-service harness :tool-registry))
         (executor (mini-harness-service harness :tool-executor))
         (agent (agent-loop-build-runtime
                 loop
                 :context (mini-harness-context harness)
                 :provider-id provider-id
                 :model model
                 :system-prompt system-prompt
                 :tool-registry registry
                 :tool-executor executor
                 :max-turns max-turns)))
    (agent-loop-run loop agent :max-turns max-turns)))
