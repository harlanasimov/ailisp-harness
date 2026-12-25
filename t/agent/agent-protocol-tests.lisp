(in-package #:ailh-tests)

(in-suite :ailh-agent-protocol)

(defclass agent-protocol-fake-event ()
  ((type :initarg :type
         :reader agent-protocol-fake-event-type)
   (sequence :initarg :sequence
             :reader agent-protocol-fake-event-sequence)))

(defmethod agent-runtime-event-type ((event agent-protocol-fake-event))
  (agent-protocol-fake-event-type event))

(defmethod agent-runtime-event-sequence ((event agent-protocol-fake-event))
  (agent-protocol-fake-event-sequence event))

(defclass agent-protocol-fake-context-controller (context-controller)
  ((prepare-count :initform 0
                  :accessor agent-protocol-controller-prepare-count)))

(defmethod agent-context-prepare-request
    ((controller agent-protocol-fake-context-controller) state request)
  (declare (ignore state))
  (incf (agent-protocol-controller-prepare-count controller))
  request)

(defclass agent-protocol-fake-runtime ()
  ((state :initarg :state
          :reader agent-protocol-fake-runtime-state)
   (events :initarg :events
           :initform nil
           :accessor agent-protocol-fake-runtime-events)
   (tools :initarg :tools
          :initform nil
          :reader agent-protocol-fake-runtime-tools)
   (dispatches :initform nil
               :accessor agent-protocol-fake-runtime-dispatches)
   (observations :initform nil
                 :accessor agent-protocol-fake-runtime-observations)
   (controller :initarg :controller
               :initform (make-instance 'agent-protocol-fake-context-controller)
               :reader agent-protocol-fake-runtime-controller)))

(defmethod agent-runtime-query-events
    ((runtime agent-protocol-fake-runtime) &key type after-sequence limit)
  (agent-runtime-filter-events (agent-protocol-fake-runtime-events runtime)
                               :type type
                               :after-sequence after-sequence
                               :limit limit))

(defmethod agent-runtime-tool-definition
    ((runtime agent-protocol-fake-runtime) tool-id)
  (find tool-id (agent-protocol-fake-runtime-tools runtime)
        :key #'tool-definition-id :test #'eq))

(defmethod agent-runtime-tool-definitions ((runtime agent-protocol-fake-runtime))
  (copy-list (agent-protocol-fake-runtime-tools runtime)))

(defmethod agent-runtime-dispatch-tool
    ((runtime agent-protocol-fake-runtime) tool-call &key state definition observer)
  (declare (ignore state observer))
  (push (list tool-call (and definition (tool-definition-id definition)))
        (agent-protocol-fake-runtime-dispatches runtime))
  (format nil "fake:~A" (tool-call-name tool-call)))

(defmethod agent-runtime-observe-lifecycle
    ((runtime agent-protocol-fake-runtime) kind info &key state)
  (declare (ignore state))
  (push (list kind (copy-list info))
        (agent-protocol-fake-runtime-observations runtime))
  info)

(defmethod agent-runtime-run
    ((runtime agent-protocol-fake-runtime) &key max-turns hooks cancellation-token
                                               initial-turn)
  (declare (ignore max-turns hooks cancellation-token initial-turn))
  (let ((state (agent-protocol-fake-runtime-state runtime)))
    (agent-runtime-transition-state state :turn-start :turn 1)
    (agent-runtime-transition-state state :model-step :step 1 :kind :model)
    (agent-runtime-transition-state state :turn-end :stop-reason :completed)
    (agent-runtime-transition-state state :completed :stop-reason :completed)
    (agent-runtime-observe-lifecycle runtime :turn-stopping
                                    (list :stop-reason :completed)
                                    :state state)
    :fake-run-result))

(test agent-runtime-run-state-transitions
  (let ((state (make-instance 'agent-run-state)))
    (is (eq :idle (agent-run-state-phase state)))
    (is (= 0 (agent-run-state-current-turn state)))
    (is (= 0 (agent-run-state-current-step state)))
    (is (= 0 (agent-run-state-turns state)))
    (is (equal '(:idle :turn-start :model-step :tool-step :turn-end
                 :paused :completed :max-turns :cancelled :error)
               (agent-runtime-run-phases)))
    (is (agent-runtime-terminal-phase-p :completed))
    (is (agent-runtime-terminal-phase-p :paused))
    (is (not (agent-runtime-terminal-phase-p :turn-start)))
    (is (agent-runtime-active-phase-p :turn-start))
    (is (not (agent-runtime-active-phase-p :completed)))
    (is (agent-runtime-transition-allowed-p :idle :turn-start))
    (is (not (agent-runtime-transition-allowed-p :idle :model-step)))
    (is (not (agent-runtime-transition-allowed-p :completed :turn-start)))
    (is (agent-runtime-valid-transition-p state :turn-start))
    (signals invalid-agent-runtime-transition
      (agent-runtime-transition-state state :model-step))
    (is (eq state (agent-runtime-transition-state state :turn-start :turn 1)))
    (is (eq :turn-start (agent-run-state-phase state)))
    (is (= 1 (agent-run-state-current-turn state)))
    (is (eq state (agent-runtime-transition-state state :model-step
                                                  :step 1 :kind :model)))
    (is (eq :model-step (agent-run-state-phase state)))
    (is (= 1 (agent-run-state-current-step state)))
    (is (eq :model (agent-run-state-current-kind state)))
    (is (eq state (agent-runtime-transition-state state :turn-end
                                                  :stop-reason :completed)))
    (is (eq state (agent-runtime-transition-state state :completed
                                                  :stop-reason :completed)))
    (is (agent-runtime-terminal-phase-p (agent-run-state-phase state)))
    (signals invalid-agent-runtime-transition
      (agent-runtime-transition-state state :turn-start))
    (signals invalid-agent-runtime-transition
      (agent-runtime-transition-state state :unknown))))

(test context-controller-protocol-defaults-and-specialization
  (let* ((controller (make-instance 'context-controller))
         (state (make-instance 'agent-run-state))
         (request (make-completion-request
                   :model "test-model"
                   :messages (list (make-user-message "hello")))))
    (is (eq request (agent-context-prepare-request controller state request)))
    (is (null (agent-context-recover-request controller state request nil)))
    (is (null (agent-context-observe-response controller state request nil)))
    (is (null (agent-context-report controller nil)))
    (is (null (agent-compact-context controller nil)))
    (let ((projected (agent-context-project-tool-output
                      controller state "call-1" :echo "observation")))
      (is (string= "observation" (getf projected :observation)))
      (is (null (getf projected :artifact))))
    (let ((specialized (make-instance 'agent-protocol-fake-context-controller)))
      (is (eq request
              (agent-context-prepare-request specialized state request)))
      (is (= 1 (agent-protocol-controller-prepare-count specialized))))))

(test fake-runtime-conforms-to-agent-runtime-protocol
  (let* ((event-1 (make-instance 'agent-protocol-fake-event
                                 :type :message :sequence 1))
         (event-2 (make-instance 'agent-protocol-fake-event
                                 :type :tool-result :sequence 2))
         (event-3 (make-instance 'agent-protocol-fake-event
                                 :type :message :sequence 3))
         (event-4 (make-instance 'agent-protocol-fake-event
                                 :type :turn-end :sequence 4))
         (definition (make-tool-definition :id :echo :description "Echo."))
         (state (make-instance 'agent-run-state))
         (runtime (make-instance 'agent-protocol-fake-runtime
                                 :state state
                                 :events (list event-1 event-2 event-3 event-4)
                                 :tools (list definition))))
    (is (eq definition (agent-runtime-tool-definition runtime :echo)))
    (is (equal (list definition) (agent-runtime-tool-definitions runtime)))
    (let ((result (agent-runtime-dispatch-tool
                   runtime
                   (make-tool-call :id "call-1" :name :echo
                                   :arguments (list :text "hi"))
                   :definition definition)))
      (is (string= "fake:ECHO" result))
      (is (= 1 (length (agent-protocol-fake-runtime-dispatches runtime)))))
    (is (equal (list event-1 event-2 event-3 event-4)
               (agent-runtime-query-events runtime)))
    (is (equal (list event-1 event-3)
               (agent-runtime-query-events runtime :type :message)))
    (is (equal (list event-3)
               (agent-runtime-query-events runtime
                                           :type :message
                                           :after-sequence 1
                                           :limit 1)))
    (is (equal (list event-2 event-3)
               (agent-runtime-query-events runtime
                                           :after-sequence 1
                                           :limit 2)))
    (is (eq event-4 (agent-runtime-latest-event runtime)))
    (is (eq event-3 (agent-runtime-latest-event runtime :type :message)))
    (is (eq :fake-run-result (agent-runtime-run runtime)))
    (is (eq :completed (agent-run-state-phase state)))
    (is (eq :completed (agent-run-state-stop-reason state)))
    (is (find :turn-stopping
              (agent-protocol-fake-runtime-observations runtime)
              :key #'first))))

(test real-agent-implements-agent-runtime-protocol
  (let* ((provider (make-fake-provider :id :fake :responses (list "protocol answer")))
         (context (make-provider-context provider))
         (observed '())
         (definition (make-tool-definition
                      :id :echo
                      :description "Echo text."
                      :parameters (list (make-tool-parameter
                                         :name :text :type 'string :required-p t))))
         (executor (make-standalone-tool-executor
                    :handlers (list :echo
                                    (lambda (arguments execution-context)
                                      (declare (ignore execution-context))
                                      (format nil "echo:~A" (getf arguments :text))))))
         (agent (make-standalone-agent
                 :context context
                 :provider-id :fake
                 :model "test-model"
                 :conversation (make-conversation
                                :messages (list (make-user-message "hello")))
                 :tool-registry (make-tool-registry :definitions (list definition))
                 :tool-executor executor
                 :hooks (make-agent-hooks
                         :pre-step (lambda (info)
                                     (push (list :pre-step info) observed))))))
    (is (eq definition (agent-runtime-tool-definition agent :echo)))
    (is (equal (list definition)
               (agent-runtime-tool-definitions agent)))
    (is (string= "echo:hi"
                 (agent-runtime-dispatch-tool
                  agent
                  (make-tool-call :id "call-1" :name :echo
                                  :arguments (list :text "hi"))
                  :definition definition)))
    (let ((result (agent-runtime-run agent)))
      (is (eq :completed (agent-run-result-stop-reason result))))
    (let* ((events (agent-runtime-query-events agent :type :message))
           (latest-turn-end (agent-runtime-latest-event agent :type :turn-end)))
      (is (plusp (length events)))
      (is (every (lambda (event)
                   (eq :message (agent-runtime-event-type event)))
                 events))
      (is (equal (mapcar #'agent-runtime-event-sequence events)
                 (sort (mapcar #'agent-runtime-event-sequence events) #'<)))
      (is (not (null latest-turn-end)))
      (is (eq :turn-end (agent-runtime-event-type latest-turn-end))))
    (let ((limited (agent-runtime-query-events agent
                                               :after-sequence 0
                                               :limit 2)))
      (is (= 2 (length limited)))
      (is (equal '(1 2)
                 (mapcar #'agent-runtime-event-sequence limited))))
    (is (find :pre-step observed :key #'first))))
