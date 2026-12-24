(in-package #:ailh-agent)

;;; Agent loop protocol and core plugin

(defparameter +agent-loop-service-contract-version+ "1.0"
  "Contract version for the :AGENT-LOOP service.")

(defconstant +agent-loop-context-key+ :ailh-agent/agent-loop
  "Context key under which the core agent loop plugin installs its loop service.")

(defclass agent-loop ()
  ()
  (:documentation "Protocol object for an agent turn/tool loop implementation.

The default implementation delegates runtime construction to MAKE-AGENT and run
entry to the stable AGENT-RUNTIME-RUN protocol generic. Alternate plugins can
subclass AGENT-LOOP to mount a mock or specialized loop without changing
consumers of AILH-AGENT-PROTOCOL."))

(defclass default-agent-loop (agent-loop)
  ((default-max-turns :initarg :default-max-turns
                      :initform nil
                      :reader default-agent-loop-max-turns))
  (:documentation "Default core agent loop implementation."))

(defun make-default-agent-loop (&key default-max-turns)
  "Create the default AGENT-LOOP implementation."
  (when (and default-max-turns
             (not (and (integerp default-max-turns)
                       (plusp default-max-turns))))
    (error 'invalid-agent-configuration
           :reason (format nil "Agent loop default max turns must be NIL or a positive integer, got ~S."
                           default-max-turns)))
  (make-instance 'default-agent-loop :default-max-turns default-max-turns))

(defgeneric agent-loop-build-runtime (loop &rest arguments)
  (:documentation "Build an agent-protocol runtime from keyword ARGUMENTS for LOOP.

The default implementation applies MAKE-AGENT. Alternate loops may return any
object implementing the stable AILH-AGENT-PROTOCOL generic functions."))

(defmethod agent-loop-build-runtime ((loop default-agent-loop) &rest arguments)
  (declare (ignore loop))
  (apply #'make-agent arguments))

(defgeneric agent-loop-run (loop runtime
                                 &key max-turns hooks cancellation-token initial-turn)
  (:documentation "Execute RUNTIME through LOOP.

The default implementation calls AGENT-RUNTIME-RUN, preserving the stable agent
runtime protocol for all protocol-conforming runtimes."))

(defmethod agent-loop-run ((loop default-agent-loop) runtime
                           &key max-turns hooks cancellation-token
                             (initial-turn 1))
  (agent-runtime-run runtime
                     :max-turns (or max-turns
                                    (default-agent-loop-max-turns loop))
                     :hooks hooks
                     :cancellation-token cancellation-token
                     :initial-turn initial-turn))

(defclass agent-loop-core-plugin (plugin)
  ((loop :initarg :loop :initform nil
         :accessor agent-loop-plugin-loop)
   (created-p :initform nil
              :accessor %agent-loop-plugin-created-p))
  (:documentation "Core plugin providing the :AGENT-LOOP service.

The plugin reuses a supplied or context-installed AGENT-LOOP, installs the
compatibility context binding with scope-owned cleanup, publishes the service,
and validates loop configuration. Replacing this plugin swaps loop behavior for
all service-driven consumers."))

(defmethod plugin-config-spec ((plugin agent-loop-core-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :default-max-turns
                          :type '(or null (integer 1))
                          :default nil)))

(defun make-agent-loop-core-plugin
    (&key (id :core/agent-loop) (version +ailisp-harness-version+)
          loop
          (default-max-turns nil default-max-turns-supplied-p))
  "Create the built-in core agent loop plugin."
  (when (and loop (not (typep loop 'agent-loop)))
    (error 'invalid-agent-configuration
           :reason (format nil "Agent loop plugin requires an AGENT-LOOP, got ~S."
                           loop)))
  (make-instance 'agent-loop-core-plugin
                 :id id
                 :name "Core agent loop plugin"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :loop loop
                 :config (when default-max-turns-supplied-p
                           (list :default-max-turns default-max-turns))
                 :service-contracts
                 (list (list :id :agent-loop
                             :version
                             +agent-loop-service-contract-version+))))

(defun %agent-loop-plugin-install-context-binding (context loop)
  (let ((previous (context-get context +agent-loop-context-key+ nil))
        (previous-present-p (context-has-p context +agent-loop-context-key+)))
    (plugin-register-effect
     (lambda ()
       (if previous-present-p
           (context-set context +agent-loop-context-key+ previous)
           (when (eq (context-get context +agent-loop-context-key+ nil) loop)
             (context-remove context +agent-loop-context-key+))))
     :description "restore agent loop context binding")
    (context-set context +agent-loop-context-key+ loop)))

(defmethod plugin-initialize ((plugin agent-loop-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-start ((plugin agent-loop-core-plugin) context)
  (let* ((supplied (agent-loop-plugin-loop plugin))
         (existing (context-get context +agent-loop-context-key+ nil))
         (loop
           (or supplied
               (cond
                 ((null existing)
                  (make-default-agent-loop
                   :default-max-turns
                   (plugin-config-value plugin :default-max-turns)))
                 ((typep existing 'agent-loop) existing)
                 (t
                  (error 'invalid-agent-configuration
                         :reason
                         (format nil "Context agent loop must be an AGENT-LOOP, got ~S."
                                 existing)))))))
    (unless (typep loop 'agent-loop)
      (error 'invalid-agent-configuration
             :reason (format nil "Agent loop plugin requires an AGENT-LOOP, got ~S."
                             loop)))
    (setf (agent-loop-plugin-loop plugin) loop
          (%agent-loop-plugin-created-p plugin) (null existing))
    (%agent-loop-plugin-install-context-binding context loop)
    (plugin-provide-service :agent-loop
                            :value loop
                            :scope :singleton
                            :contract-version
                            +agent-loop-service-contract-version+)
    (diagnostics-emit context :info
                      (format nil "Agent loop core plugin ~S started."
                              (plugin-id plugin))
                      :data (list :plugin-id (plugin-id plugin)
                                  :service-id :agent-loop
                                  :loop-type (type-of loop)
                                  :default-max-turns
                                  (and (typep loop 'default-agent-loop)
                                       (default-agent-loop-max-turns loop))))
    plugin))

(defmethod plugin-stop ((plugin agent-loop-core-plugin) context)
  (let ((loop (agent-loop-plugin-loop plugin)))
    (when loop
      (when (eq (context-get context +agent-loop-context-key+ nil) loop)
        (context-remove context +agent-loop-context-key+))
      (diagnostics-emit context :info
                        (format nil "Agent loop core plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :agent-loop)))
    (setf (agent-loop-plugin-loop plugin) nil
          (%agent-loop-plugin-created-p plugin) nil)
    plugin))

(defmethod plugin-dispose ((plugin agent-loop-core-plugin) context)
  (declare (ignore context))
  (setf (agent-loop-plugin-loop plugin) nil
        (%agent-loop-plugin-created-p plugin) nil)
  plugin)

(defmethod plugin-health ((plugin agent-loop-core-plugin) context)
  (let ((loop (agent-loop-plugin-loop plugin)))
    (if (and loop
             (typep loop 'agent-loop)
             (context-has-p context +agent-loop-context-key+)
             (eq (context-get context +agent-loop-context-key+ nil) loop))
        :healthy
        :degraded)))
