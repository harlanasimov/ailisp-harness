(defpackage #:ailh-conformance-sample
  (:use #:cl)
  (:import-from #:ailh-event-registry
                #:make-event-registry
                #:register-event-type
                #:register-event-handler
                #:encode-event-envelope
                #:decode-event-envelope
                #:call-event-handler)
  (:import-from #:ailh-definition-registry
                #:make-definition-descriptor
                #:definition-descriptor-of
                #:definition-descriptor-status
                #:definition-descriptor-with-status
                #:make-definition-registry
                #:definition-registry-register)
  (:import-from #:ailh-agent-protocol
                #:agent-run-state
                #:agent-runtime-transition-state
                #:agent-runtime-query-events
                #:agent-runtime-filter-events
                #:agent-runtime-tool-definition
                #:agent-runtime-tool-definitions
                #:agent-runtime-dispatch-tool
                #:agent-runtime-observe-lifecycle
                #:agent-runtime-run
                #:agent-runtime-event-type
                #:agent-runtime-event-sequence
                #:context-controller
                #:agent-context-prepare-request)
  (:import-from #:ailh-ir
                #:make-tool-definition
                #:tool-definition-id
                #:make-tool-call
                #:tool-call-name)
  (:documentation "Sample module fixture using the shared event, definition, and runtime protocol contracts end-to-end.")
  (:export
   #:sample-module-definition
   #:make-sample-module-definition
   #:sample-module-definition-id
   #:sample-module-definition-version
   #:sample-module-definition-description
   #:sample-module-definition-metadata
   #:sample-module-definition-status
   #:activate-sample-module-definition
   #:sample-module-event
   #:make-sample-module-event
   #:sample-module-event-name
   #:sample-module-event-count
   #:sample-module-event-normalized-p
   #:sample-module-event-sequence
   #:make-sample-module-event-registry
   #:sample-module-context-controller
   #:make-sample-module-context-controller
   #:sample-module-context-controller-prepare-count
   #:sample-module-runtime
   #:make-sample-module-runtime
   #:sample-module-runtime-state
   #:sample-module-runtime-events
   #:sample-module-runtime-tools
   #:sample-module-runtime-dispatches
   #:sample-module-runtime-observations
   #:sample-module-runtime-controller
   #:run-sample-module))

(in-package #:ailh-conformance-sample)

;;; Definition contract fixture

(defclass sample-module-definition ()
  ((id :initarg :id
       :reader sample-module-definition-id)
   (version :initarg :version
            :initform "0.1.0"
            :reader sample-module-definition-version)
   (description :initarg :description
                :initform ""
                :reader sample-module-definition-description)
   (metadata :initarg :metadata
             :initform nil
             :reader sample-module-definition-metadata)
   (status :initarg :status
           :initform :draft
           :reader sample-module-definition-status))
  (:documentation "Domain definition fixture that adapts to the shared definition descriptor."))

(defun make-sample-module-definition (&key id (version "0.1.0")
                                           (description "") metadata
                                           (status :draft))
  "Create a SAMPLE-MODULE-DEFINITION."
  (make-instance 'sample-module-definition
                 :id id
                 :version version
                 :description description
                 :metadata metadata
                 :status status))

(defmethod definition-descriptor-of ((definition sample-module-definition))
  (make-definition-descriptor
   :id (sample-module-definition-id definition)
   :kind :sample-module
   :version (sample-module-definition-version definition)
   :schema :sample-module-v1
   :source :conformance-sample
   :owner :conformance-sample
   :status (sample-module-definition-status definition)
   :metadata (sample-module-definition-metadata definition)
   :content (list :description (sample-module-definition-description definition))))

(defun activate-sample-module-definition (definition)
  "Return DEFINITION's descriptor advanced through the shared lifecycle to :ACTIVE."
  (let ((descriptor (definition-descriptor-of definition)))
    (if (eq :active (definition-descriptor-status descriptor))
        descriptor
        (reduce #'definition-descriptor-with-status
                '(:expanded :validated :compiled :registered :active)
                :initial-value descriptor))))

;;; Event codec and handler fixture

(defclass sample-module-event ()
  ((name :initarg :name
         :reader sample-module-event-name)
   (count :initarg :count
          :initform 0
          :reader sample-module-event-count)
   (normalized-p :initarg :normalized-p
                 :initform nil
                 :reader sample-module-event-normalized-p)
   (sequence :initarg :sequence
             :initform 0
             :reader sample-module-event-sequence))
  (:documentation "Versioned sample event fixture registered through the shared event registry."))

(defun make-sample-module-event (&key name (count 0) (normalized-p nil) (sequence 0))
  "Create a SAMPLE-MODULE-EVENT."
  (make-instance 'sample-module-event
                 :name name
                 :count count
                 :normalized-p normalized-p
                 :sequence sequence))

(defmethod agent-runtime-event-type ((event sample-module-event))
  (declare (ignore event))
  :sample-module-event)

(defmethod agent-runtime-event-sequence ((event sample-module-event))
  (sample-module-event-sequence event))

(defun %encode-sample-module-event (event)
  (list :sample-module-event
        :name (sample-module-event-name event)
        :count (sample-module-event-count event)
        :normalized-p (sample-module-event-normalized-p event)))

(defun %decode-sample-module-event (payload sequence turn step)
  (declare (ignore turn step))
  (unless (and (consp payload)
               (eq (first payload) :sample-module-event))
    (error "Invalid sample module event payload: ~S" payload))
  (let ((plist (rest payload)))
    (make-sample-module-event
     :name (getf plist :name)
     :count (getf plist :count 0)
     :normalized-p (getf plist :normalized-p nil)
     :sequence (or sequence 0))))

(defun %upcast-sample-module-event-v1 (payload)
  (let ((plist (rest payload)))
    (list :sample-module-event
          :name (getf plist :name)
          :count (getf plist :count 0)
          :normalized-p t)))

(defun make-sample-module-event-registry ()
  "Create an isolated event registry with the sample event codec, upcaster, and projection."
  (let ((registry (make-event-registry)))
    (register-event-type
     registry
     :type :sample-module-event
     :version 2
     :class-name 'sample-module-event
     :encoder #'%encode-sample-module-event
     :decoder #'%decode-sample-module-event
     :metadata '(:owner :conformance-sample :schema :sample-module-event-v2)
     :upcasters (list (cons 1 #'%upcast-sample-module-event-v1)))
    (register-event-handler
     registry :projection :sample-module-event
     (lambda (event)
       (list :sample-module-event
             :name (sample-module-event-name event)
             :count (sample-module-event-count event)
             :normalized-p (sample-module-event-normalized-p event)))
     :name :sample-module-projection
     :priority 1
     :metadata '(:owner :conformance-sample))
    registry))

;;; Runtime protocol fixture

(defclass sample-module-context-controller (context-controller)
  ((prepare-count :initform 0
                  :accessor sample-module-context-controller-prepare-count))
  (:documentation "Sample context controller specializing an agent runtime context hook."))

(defun make-sample-module-context-controller ()
  "Create a SAMPLE-MODULE-CONTEXT-CONTROLLER."
  (make-instance 'sample-module-context-controller))

(defmethod agent-context-prepare-request
    ((controller sample-module-context-controller) state request)
  (declare (ignore state))
  (incf (sample-module-context-controller-prepare-count controller))
  request)

(defclass sample-module-runtime ()
  ((state :initarg :state
          :reader sample-module-runtime-state)
   (events :initarg :events
           :initform nil
           :accessor sample-module-runtime-events)
   (tools :initarg :tools
          :initform nil
          :accessor sample-module-runtime-tools)
   (dispatches :initform nil
               :accessor sample-module-runtime-dispatches)
   (observations :initform nil
                 :accessor sample-module-runtime-observations)
   (controller :initarg :controller
               :reader sample-module-runtime-controller))
  (:documentation "Sample runtime implementing the provider/session-independent agent runtime protocol."))

(defun make-sample-module-runtime (&key state events tools controller)
  "Create a SAMPLE-MODULE-RUNTIME with default state and context controller."
  (make-instance 'sample-module-runtime
                 :state (or state (make-instance 'agent-run-state))
                 :events events
                 :tools tools
                 :controller (or controller
                                 (make-sample-module-context-controller))))

(defmethod agent-runtime-query-events ((runtime sample-module-runtime)
                                        &key type after-sequence limit)
  (agent-runtime-filter-events (sample-module-runtime-events runtime)
                               :type type
                               :after-sequence after-sequence
                               :limit limit))

(defmethod agent-runtime-tool-definition ((runtime sample-module-runtime) tool-id)
  (find tool-id (sample-module-runtime-tools runtime)
        :key #'tool-definition-id :test #'eq))

(defmethod agent-runtime-tool-definitions ((runtime sample-module-runtime))
  (copy-list (sample-module-runtime-tools runtime)))

(defmethod agent-runtime-dispatch-tool ((runtime sample-module-runtime) tool-call
                                        &key state definition observer)
  (declare (ignore state observer))
  (push (list :tool-call tool-call
              :definition-id (and definition (tool-definition-id definition)))
        (sample-module-runtime-dispatches runtime))
  (list :sample-module-tool-result (tool-call-name tool-call)))

(defmethod agent-runtime-observe-lifecycle ((runtime sample-module-runtime)
                                            kind info &key state)
  (declare (ignore state))
  (push (list kind (copy-list info))
        (sample-module-runtime-observations runtime))
  info)

(defmethod agent-runtime-run ((runtime sample-module-runtime)
                              &key max-turns hooks cancellation-token
                                   initial-turn)
  (declare (ignore max-turns hooks cancellation-token))
  (let* ((state (sample-module-runtime-state runtime))
         (turn (or initial-turn 1))
         (definition (first (sample-module-runtime-tools runtime))))
    (agent-runtime-transition-state state :turn-start :turn turn)
    (agent-runtime-transition-state state :model-step :step 1 :kind :model)
    (when definition
      (agent-runtime-dispatch-tool
       runtime
       (make-tool-call :id "sample-tool-call"
                       :name (tool-definition-id definition)
                       :arguments (list :text "sample"))
       :state state
       :definition definition))
    (agent-runtime-transition-state state :turn-end :stop-reason :completed)
    (agent-runtime-transition-state state :completed :stop-reason :completed)
    (agent-runtime-observe-lifecycle runtime :turn-stopping
                                    (list :stop-reason :completed)
                                    :state state)
    :sample-module-run-complete))

;;; End-to-end sample module flow

(defun run-sample-module (&key (id :sample-module) (version "1.0.0")
                               (description "Sample conformance module."))
  "Run the sample module across definition, event codec, and runtime contracts.

Returns a plist of the created contracts, decoded event, projection, and run
result for end-to-end conformance inspection."
  (let* ((definition (make-sample-module-definition
                      :id id
                      :version version
                      :description description
                      :metadata (list :owner :conformance-sample)))
         (definition-registry (make-definition-registry))
         (descriptor (definition-registry-register
                      definition-registry
                      (activate-sample-module-definition definition)))
         (event-registry (make-sample-module-event-registry))
         (event (make-sample-module-event
                 :name "sample-module-started"
                 :count 1
                 :normalized-p t
                 :sequence 1))
         (envelope (encode-event-envelope
                    event-registry :sample-module-event event
                    :id "sample-event-1"
                    :metadata '(:source :conformance-sample)
                    :correlation-id "sample-correlation"
                    :causation-id "sample-causation"
                    :occurred-at 1.0))
         (decoded (decode-event-envelope event-registry envelope :sequence 1))
         (projection (call-event-handler
                      event-registry :projection :sample-module-event
                      (list decoded)
                      :name :sample-module-projection))
         (tool (make-tool-definition
                :id :sample-echo
                :description "Echo sample tool."))
         (runtime (make-sample-module-runtime
                   :events (list decoded)
                   :tools (list tool)))
         (run-result (agent-runtime-run runtime)))
    (list :definition definition
          :descriptor descriptor
          :definition-registry definition-registry
          :event event
          :event-registry event-registry
          :envelope envelope
          :decoded-event decoded
          :projection projection
          :runtime runtime
          :run-result run-result)))
