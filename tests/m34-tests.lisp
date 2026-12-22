(in-package #:lisp-harness.tests)

(in-suite :lisp-harness.m34)

(defvar *m34-middleware-events* '())

(defun m34-provider-context (responses)
  (let* ((provider (make-fake-provider :id :fake :responses responses))
         (context (make-context)))
    (install-provider-registry
     context (make-provider-registry :providers (list provider)))
    (values context provider)))

(defun m34-agent-builder (provider-context)
  (lambda (info)
    (let* ((definition (getf info :definition))
           (messages (getf info :messages))
           (prompt (getf info :prompt))
           (model-policy (agent-definition-model-policy definition))
           (system-message
             (make-message :system
                           (or (agent-definition-instructions definition)
                               "You are a test agent.")))
           (raw-messages
             (or messages
                 (when prompt
                   (list (make-message :user prompt)))))
           (has-system (find-if (lambda (message)
                                  (eq (message-role message) :system))
                                raw-messages))
           (seed-messages (if has-system
                              raw-messages
                              (cons system-message raw-messages)))
           (conversation (make-conversation :messages seed-messages))
           (log (or (getf info :event-log)
                    (let ((event-log (make-session-log)))
                      (dolist (message seed-messages)
                        (session-log-append
                         event-log
                         (make-message-event :message message :delivery :normal)))
                      event-log))))
      (apply #'make-agent
             (append
              (list :context provider-context
                    :provider-id (or (getf model-policy :provider-id) :fake)
                    :model (or (getf model-policy :model) "fake-model")
                    :conversation conversation
                    :event-log log
                    :max-turns (or (getf info :max-turns) 8)
                    :pause-check (getf info :pause-check)
                    :checkpoint-function (getf info :checkpoint-function))
              (when (getf info :hooks)
                (list :hooks (getf info :hooks))))))))

(test m34-agent-definition-registry-middleware-and-scheduler
  ;; Immutable versioned definition model and validation.
  (let* ((definition
           (make-agent-definition
            :id :researcher
            :name "Researcher"
            :version "1.0.0"
            :description "Research agent"
            :instructions "Research carefully."
            :model-policy (list :provider-id :fake :model "fake-model" :max-turns 4)
            :tools '(:read :grep)
            :skills '(:analysis)
            :capabilities '(:research :files)
            :supported-tasks '(:summarize :investigate)
            :context-policy (list :max-tokens 4096)
            :metadata (list :owner "tests")))
         (hash (agent-definition-content-hash definition)))
    (is (eq :researcher (agent-definition-id definition)))
    (is (string= "Researcher" (agent-definition-name definition)))
    (is (string= "1.0.0" (agent-definition-version definition)))
    (is (not (null hash)))
    (is (agent-definition-valid-p definition))
    (let* ((data (agent-definition-data definition))
           (restored (agent-definition-from-data data)))
      (is (string= hash (agent-definition-content-hash restored)))
      (is (equal (agent-definition-capabilities definition)
                 (agent-definition-capabilities restored)))
      (is (agent-definition-valid-p restored)))
    (signals invalid-agent-definition
      (make-agent-definition :id nil :name "Bad"))
    (signals invalid-agent-definition
      (make-agent-definition :id :bad :name ""))
    (signals invalid-agent-definition
      (make-agent-definition :id :bad :name "Bad" :version "not-a-version"))
    (signals invalid-agent-definition
      (make-agent-definition :id :bad :name "Bad" :instructions 42))
    (signals invalid-agent-definition
      (make-agent-definition :id :bad :name "Bad" :tools 42)))
  (let* ((registry (make-agent-registry))
         (v1 (make-agent-definition :id :researcher :name "Researcher"
                                    :version "1.0.0" :instructions "v1"
                                    :capabilities '(:research)
                                    :supported-tasks '(:investigate)))
         (v2 (make-agent-definition :id :researcher :name "Researcher"
                                    :version "1.2.0" :instructions "v2"
                                    :capabilities '(:research :analysis)
                                    :supported-tasks '(:investigate :summarize)))
         (conflict (make-agent-definition :id :researcher :name "Researcher"
                                          :version "1.0.0" :instructions "changed")))
    (is (eq v1 (register-agent-definition registry v1)))
    (is (eq v1 (register-agent-definition registry v1)))
    (signals agent-definition-conflict (register-agent-definition registry conflict))
    (is (eq v2 (register-agent-definition registry v2)))
    (is (eq v2 (find-agent-definition registry :researcher)))
    (is (eq v1 (find-agent-definition registry :researcher :version "1.0.0")))
    (is (eq v2 (find-agent-definition registry :researcher :version "1.2.0")))
    (is (= 2 (length (list-agent-definitions registry :id :researcher))))
    (let ((discovered (discover-agents registry :capabilities '(:analysis)
                                                 :task-type :summarize)))
      (is (= 1 (length discovered)))
      (is (member :summarize
                  (agent-definition-supported-tasks (first discovered)))))
    (is (equal '(:researcher)
               (mapcar #'agent-definition-id
                       (discover-agents registry :capabilities '(:research)))))
    (is (null (discover-agents registry :task-type :missing)))
    (is (equal '("1.0.0")
               (unregister-agent-definition registry :researcher
                                            :version "1.0.0")))
    (is (eq v2 (find-agent-definition registry :researcher))))
  ;; Middleware deterministic ordering and scheduler seam.
  (let* ((events '())
         (middlewares
          (list
           (make-agent-middleware
            :name :outer :order 20
            :function (lambda (context next)
                        (declare (ignore context))
                        (push :outer-before events)
                        (multiple-value-prog1 (funcall next)
                          (push :outer-after events))))
           (make-agent-middleware
            :name :inner :order 10
            :function (lambda (context next)
                        (declare (ignore context))
                        (push :inner-before events)
                        (multiple-value-prog1 (funcall next)
                          (push :inner-after events)))))))
    (is (equal '(10 20)
               (mapcar #'agent-middleware-order
                       (sort-agent-middleware middlewares))))
    (is (eq :result
            (run-agent-middleware-chain
             middlewares (list :phase :run)
             (lambda ()
               (push :core events)
               :result))))
    (is (equal '(:inner-before :outer-before :core :outer-after :inner-after)
               (reverse events)))
    (signals invalid-agent-middleware
      (make-agent-middleware :name :bad :function 42))
    (signals invalid-agent-middleware
      (make-agent-middleware :name nil :function #'identity)))
  (let* ((scheduler (make-synchronous-agent-scheduler))
         (result (run-with-agent-scheduler scheduler :key (lambda () :done))))
    (is (eq :done result)))
  ;; Definition snapshots and manager persistence.
  (let* ((definition-store (make-memory-definition-snapshot-store))
         (state-repository (make-memory-state-repository))
         (checkpoint-store (make-memory-checkpoint-store))
         (event-store (make-memory-event-store))
         (manager (make-agent-manager
                   :definition-store definition-store
                   :state-repository state-repository
                   :checkpoint-store checkpoint-store
                   :event-store event-store
                   :runtime-id "m34-manager"))
         (definition (make-agent-definition
                      :id :worker :name "Worker" :version "0.2.0"
                      :instructions "Do work."
                      :model-policy (list :provider-id :fake :model "fake-model"
                                          :max-turns 3)
                      :capabilities '(:work)))
         (instance nil))
    (is (eq definition (register-managed-agent-definition manager definition)))
    (is (eq definition (register-managed-agent-definition manager definition)))
    (signals agent-definition-conflict
      (register-managed-agent-definition
       manager
       (make-agent-definition :id :worker :name "Worker" :version "0.2.0"
                              :instructions "Different.")))
    (let ((snapshot-id (agent-definition-snapshot-for manager definition)))
      (is (not (null snapshot-id)))
      (let* ((reopened (make-agent-manager
                        :definition-store definition-store
                        :state-repository state-repository
                        :checkpoint-store checkpoint-store))
             (restored (restore-agent-definition reopened snapshot-id)))
        (is (string= (agent-definition-content-hash definition)
                     (agent-definition-content-hash restored)))
        (is (eq restored (find-managed-agent-definition reopened :worker)))))
    (setf instance (create-agent-instance manager :worker :id "worker-1"
                                                       :session-id "session-1"))
    (is (eq :created (agent-instance-state instance)))
    (signals invalid-agent-state-transition
      (transition-agent instance :running))
    (is (eq instance (initialize-agent-instance manager instance)))
    (is (eq :ready (agent-instance-state instance)))
    (is (eq instance (transition-agent instance :running :reason :test)))
    (is (eq :running (agent-instance-state instance)))
    (is (eq instance (transition-agent instance :stopping :reason :test)))
    (is (eq instance (transition-agent instance :stopped :reason :test)))
    (is (eq :stopped (agent-instance-state instance)))
    (is (eq instance (transition-agent instance :disposed :reason :test)))
    (is (eq :disposed (agent-instance-state instance)))
    (is (not (null (getf (agent-manager-report manager) :definitions))))
    (is (= 1 (length (list-agent-instances (agent-manager-registry manager)))))))

(defclass <m34-recording-scheduler> (<agent-scheduler>)
  ((scheduled :initform '() :accessor m34-recording-scheduler-scheduled)
   (awaited :initform '() :accessor m34-recording-scheduler-awaited)))

(defmethod schedule-agent-task ((scheduler <m34-recording-scheduler>) key function)
  (push key (m34-recording-scheduler-scheduled scheduler))
  (list :key key :function function))

(defmethod await-agent-task ((scheduler <m34-recording-scheduler>) handle)
  (push (getf handle :key) (m34-recording-scheduler-awaited scheduler))
  (funcall (getf handle :function)))

(defmethod cancel-agent-task ((scheduler <m34-recording-scheduler>) handle)
  (declare (ignore scheduler handle))
  nil)

(test m34-agent-run-middleware-pause-resume-and-persistence-recovery
  ;; Completed run through middleware ordering and custom scheduler seam.
  (multiple-value-bind (provider-context provider)
      (m34-provider-context (list "middleware done"))
    (declare (ignore provider))
    (let* ((event-store (make-memory-event-store))
           (manager (make-agent-manager
                     :event-store event-store
                     :runtime-id "m34-runner"
                     :agent-builder (m34-agent-builder provider-context)
                     :middleware
                     (list
                      (make-agent-middleware
                       :name :outer :order 20
                       :function (lambda (context next)
                                   (declare (ignore context))
                                   (push :outer-before *m34-middleware-events*)
                                   (multiple-value-prog1 (funcall next)
                                     (push :outer-after *m34-middleware-events*))))
                      (make-agent-middleware
                       :name :inner :order 10
                       :function (lambda (context next)
                                   (declare (ignore context))
                                   (push :inner-before *m34-middleware-events*)
                                   (multiple-value-prog1 (funcall next)
                                     (push :inner-after *m34-middleware-events*))))))))
      (let ((*m34-middleware-events* '()))
        (register-managed-agent-definition
         manager
         (make-agent-definition
          :id :runner :name "Runner" :version "1.0.0"
          :instructions "Run."
          :model-policy (list :provider-id :fake :model "fake-model" :max-turns 3)))
        (let* ((instance (initialize-agent-instance
                          manager
                          (create-agent-instance manager :runner :id "runner-instance")))
               (run (create-agent-run manager instance :run-id "run-1")))
          (is (eq :queued (agent-run-status run)))
          (is (eq run (run-agent-run manager run :prompt "hello" :middleware nil)))
          (is (eq :completed (agent-run-status run)))
          (is (eq :completed (agent-run-last-stop-reason run)))
          (is (eq :stopped (agent-instance-state instance)))
          (is (string= "middleware done"
                       (message-content
                        (agent-run-result-final-message
                         (agent-run-last-result run)))))
          (is (equal '(:inner-before :outer-before :outer-after :inner-after)
                     (reverse *m34-middleware-events*)))
          (is (not (null (agent-run-checkpoint-id run))))
          (is (>= (get-event-position event-store :agent-run "run-1") 3))
          (let ((types (mapcar #'lisp-harness.persistence:persistent-event-event-type
                               (query-events event-store :aggregate-id "run-1"))))
            (is (member :run-queued types))
            (is (member :run-started types))
            (is (member :run-completed types)))
          (let ((scheduler (make-instance '<m34-recording-scheduler>))
                (scheduled-manager nil)
                (scheduled-run nil))
            (declare (ignore scheduled-run))
            ;; Custom scheduler records scheduling/awaiting for a second run.
            (multiple-value-bind (ctx2 provider2)
                (m34-provider-context (list "scheduled done"))
              (declare (ignore provider2))
              (setf scheduled-manager
                    (make-agent-manager
                     :scheduler scheduler
                     :runtime-id "m34-scheduler"
                     :agent-builder (m34-agent-builder ctx2)))
              (register-managed-agent-definition
               scheduled-manager
               (make-agent-definition
                :id :scheduled :name "Scheduled" :version "1.0.0"
                :instructions "Run scheduled."
                :model-policy (list :provider-id :fake :model "fake-model")))
              (let* ((inst (initialize-agent-instance
                            scheduled-manager
                            (create-agent-instance scheduled-manager :scheduled
                                                   :id "scheduled-instance")))
                     (srun (create-agent-run scheduled-manager inst :run-id "scheduled-run")))
                (run-agent-run scheduled-manager srun :prompt "go")
                (is (eq :completed (agent-run-status srun)))
                (is (equal '("scheduled-run")
                           (m34-recording-scheduler-scheduled scheduler)))
                (is (equal '("scheduled-run")
                           (m34-recording-scheduler-awaited scheduler))))))))
    ;; Paused run in manager 1, recovered and resumed through a fresh manager 2.
    (multiple-value-bind (provider-context provider)
        (m34-provider-context
         (list (list :content ""
                     :finish-reason :tool-calls
                     :tool-calls (list (list :id "call-1"
                                             :name :missing_tool
                                             :arguments nil)))
               "resumed final"))
      (declare (ignore provider))
      (let* ((definition-store (make-memory-definition-snapshot-store))
             (state-repository (make-memory-state-repository))
             (checkpoint-store (make-memory-checkpoint-store))
             (event-store (make-memory-event-store))
             (manager (make-agent-manager
                       :definition-store definition-store
                       :state-repository state-repository
                       :checkpoint-store checkpoint-store
                       :event-store event-store
                       :runtime-id "m34-pause"
                       :agent-builder (m34-agent-builder provider-context))))
        (register-managed-agent-definition
         manager
         (make-agent-definition
          :id :pause-agent :name "Pause Agent" :version "1.0.0"
          :instructions "Pause and resume."
          :model-policy (list :provider-id :fake :model "fake-model" :max-turns 3)))
        (let* ((instance (initialize-agent-instance
                          manager
                          (create-agent-instance manager :pause-agent
                                                                :id "pause-instance")))
               (run (create-agent-run manager instance :run-id "pause-run"
                                                         :max-turns 3))
               (pause-hook (lambda (info)
                             (when (eq (getf info :kind) :model)
                               (pause-agent-run manager run :reason "hook pause"))))
               (hooks (make-agent-hooks :pre-step pause-hook)))
          (run-agent-run manager run :prompt "start" :hooks hooks)
          (is (eq :paused (agent-run-status run)))
          (is (eq :paused (agent-run-last-stop-reason run)))
          (is (eq :paused (agent-instance-state instance)))
          (is (= 2 (agent-run-next-turn run)))
          (is (= 2 (agent-run-remaining-turns run)))
          (let ((checkpoint (load-checkpoint checkpoint-store
                                             (agent-run-checkpoint-id run))))
            (is (not (null checkpoint)))
            (is (= 2 (getf (checkpoint-payload checkpoint) :next-turn)))
            (is (not (null (getf (checkpoint-payload checkpoint) :messages)))))
          ;; New manager shares persistent stores and recovers the paused run.
          (let ((second-manager (make-agent-manager
                                 :definition-store definition-store
                                 :state-repository state-repository
                                 :checkpoint-store checkpoint-store
                                 :event-store event-store
                                 :runtime-id "m34-pause-recovered"
                                 :agent-builder (m34-agent-builder provider-context))))
            (is (null (find-agent-run (agent-manager-registry second-manager)
                                      "pause-run")))
            (let ((recovery (recover-managed-agent-run second-manager "pause-run")))
              (is (getf recovery :restored-p))
              (is (eq :paused (agent-run-status (getf recovery :run))))
              (is (eq :paused (agent-instance-state (getf recovery :instance))))
              (is (= 2 (getf (getf recovery :payload) :next-turn)))
              (let ((recovered-run (getf recovery :run)))
                (resume-agent-run second-manager recovered-run)
                (is (eq :completed (agent-run-status recovered-run)))
                (is (eq :completed (agent-run-last-stop-reason recovered-run)))
                (is (string= "resumed final"
                             (message-content
                              (agent-run-result-final-message
                               (agent-run-last-result recovered-run)))))
                (is (= 3 (agent-run-next-turn recovered-run)))
                (let ((event-types
                        (mapcar #'lisp-harness.persistence:persistent-event-event-type
                                (query-events event-store :aggregate-id "pause-run"))))
                  (is (member :run-paused event-types))
                  (is (member :run-recovered event-types))
                  (is (member :run-resumed event-types))
                  (is (member :run-completed event-types)))
                ;; Terminal runs are not converted back into paused recovery state.
                (let ((again (recover-managed-agent-run second-manager "pause-run")))
                  (is (null (getf again :restored-p)))
                  (is (eq :completed (getf again :status)))
                  (is (eq :completed (agent-run-status recovered-run))))))))))))
  )

(defclass <m34-lifecycle-plugin> (<plugin>)
  ((events :initform '() :accessor m34-lifecycle-plugin-events)
   (health :initarg :health :initform :healthy
           :accessor m34-lifecycle-plugin-health)
   (fail-migration-p :initarg :fail-migration-p :initform nil
                     :reader m34-lifecycle-plugin-fail-migration-p)
   (contract-version :initarg :contract-version :initform "2.0"
                     :reader m34-lifecycle-plugin-contract-version)))

(defun make-m34-lifecycle-plugin (id &key (version "0.1.0")
                                           runtime-min-version runtime-max-version
                                           depends-on (health :healthy)
                                           fail-migration-p
                                           (contract-version "2.0"))
  (make-instance '<m34-lifecycle-plugin>
                 :id id
                 :name (format nil "M34 lifecycle ~A" id)
                 :version version
                 :depends-on depends-on
                 :runtime-min-version runtime-min-version
                 :runtime-max-version runtime-max-version
                 :manifest-version 1
                 :health health
                 :fail-migration-p fail-migration-p
                 :contract-version contract-version))

(defmethod plugin-resolve ((plugin <m34-lifecycle-plugin>) resolver)
  (declare (ignore resolver))
  (push :resolve (m34-lifecycle-plugin-events plugin))
  t)

(defmethod plugin-install-resources ((plugin <m34-lifecycle-plugin>) context)
  (declare (ignore context))
  (push :install (m34-lifecycle-plugin-events plugin))
  plugin)

(defmethod plugin-initialize ((plugin <m34-lifecycle-plugin>) context)
  (declare (ignore context))
  (push :initialize (m34-lifecycle-plugin-events plugin))
  plugin)

(defmethod plugin-start ((plugin <m34-lifecycle-plugin>) context)
  (push :start (m34-lifecycle-plugin-events plugin))
  (plugin-provide-service :m34-service
                          :contract-version (m34-lifecycle-plugin-contract-version plugin)
                          :value (list :plugin (plugin-id plugin)))
  plugin)

(defmethod plugin-stop ((plugin <m34-lifecycle-plugin>) context)
  (declare (ignore context))
  (push :stop (m34-lifecycle-plugin-events plugin))
  plugin)

(defmethod plugin-dispose ((plugin <m34-lifecycle-plugin>) context)
  (declare (ignore context))
  (push :dispose (m34-lifecycle-plugin-events plugin))
  plugin)

(defmethod plugin-health ((plugin <m34-lifecycle-plugin>) context)
  (declare (ignore context))
  (push :health (m34-lifecycle-plugin-events plugin))
  (m34-lifecycle-plugin-health plugin))

(defmethod plugin-migrate ((plugin <m34-lifecycle-plugin>) from-version context)
  (declare (ignore context))
  (push (list :migrate from-version) (m34-lifecycle-plugin-events plugin))
  (when (m34-lifecycle-plugin-fail-migration-p plugin)
    (error "migration failed"))
  t)

(defmethod plugin-upgrade-instance ((plugin <m34-lifecycle-plugin>) from-version context)
  (push (list :upgrade from-version) (m34-lifecycle-plugin-events plugin))
  (plugin-migrate plugin from-version context)
  plugin)

(test m34-plugin-manifest-schema-compatibility-and-lifecycle
  ;; Manifest schema validation, compatibility, and bundle reports.
  (session-with-temp-dir (directory)
    (let* ((bundle-dir (merge-pathnames "manifest-bundle/" directory))
           (manifest (merge-pathnames "plugin.sexp" bundle-dir)))
      (ensure-directories-exist bundle-dir)
      (m24-write-file
       manifest
       "(:id :m34-manifest :system \"lisp-harness-plugin-example\" :factory \"LISP-HARNESS.PLUGIN.EXAMPLE:MAKE-EXAMPLE-PLUGIN\" :description \"M34 manifest\" :version \"1.2.0\" :runtime-min-version \"0.1.0\" :runtime-max-version \"9.0.0\" :manifest-version 1 :depends-on (:core) :optional-dependencies (:extra) :version-requirements ((:id :core :min-version \"0.1.0\" :max-version \"2.0.0\")) :service-contracts ((:id :agent-lifecycle :version \"1.0\")))")
      (let ((descriptor (load-plugin-descriptor manifest)))
        (is (eq :m34-manifest (plugin-descriptor-id descriptor)))
        (is (string= "1.2.0" (plugin-descriptor-version descriptor)))
        (is (string= "0.1.0" (plugin-descriptor-runtime-min-version descriptor)))
        (is (string= "9.0.0" (plugin-descriptor-runtime-max-version descriptor)))
        (is (= 1 (plugin-descriptor-manifest-version descriptor)))
        (is (equal '(:core) (plugin-descriptor-depends-on descriptor)))
        (is (equal '(:extra) (plugin-descriptor-optional-dependencies descriptor)))
        (is (= 1 (length (plugin-descriptor-version-requirements descriptor))))
        (is (equal '((:id :agent-lifecycle :version "1.0"))
                   (plugin-descriptor-service-contracts descriptor)))
        (let ((report (plugin-descriptor-compatibility-report descriptor)))
          (is (getf report :ok))
          (is (null (getf report :issues))))
        (let ((bundle (plugin-bundle-report descriptor)))
          (is (getf bundle :ok))
          (is (getf bundle :manifest-present-p)))
        (is (eq descriptor (validate-plugin-bundle descriptor)))
        (is (getf (validate-plugin-descriptor-compatibility descriptor) :ok)))
      ;; Incompatible runtime bounds and manifest versions.
      (let ((too-new (make-plugin-descriptor
                      :id :too-new :system "s" :factory "f"
                      :runtime-min-version "9.0.0" :source manifest)))
        (is (not (getf (plugin-descriptor-compatibility-report too-new) :ok)))
        (signals plugin-compatibility-error
          (validate-plugin-descriptor-compatibility too-new)))
      (let ((too-old (make-plugin-descriptor
                      :id :too-old :system "s" :factory "f"
                      :runtime-max-version "0.0.1" :source manifest)))
        (signals plugin-compatibility-error
          (validate-plugin-descriptor-compatibility too-old)))
      (let ((future (make-plugin-descriptor
                     :id :future :system "s" :factory "f"
                     :manifest-version 99 :source manifest)))
        (is (not (getf (plugin-descriptor-compatibility-report future) :ok)))
        (signals plugin-compatibility-error
          (validate-plugin-descriptor-compatibility future)))
      (let ((missing-bundle (make-plugin-descriptor
                             :id :missing-bundle :system "s" :factory "f"
                             :source (merge-pathnames "missing/plugin.sexp"
                                                      directory))))
        (is (not (getf (plugin-bundle-report missing-bundle) :ok)))
        (signals plugin-compatibility-error
          (validate-plugin-bundle missing-bundle)))
      ;; Malformed manifests are rejected with INVALID-PLUGIN-DESCRIPTOR.
      (flet ((bad-manifest (content)
               (let ((path (merge-pathnames "bad.sexp" directory)))
                 (m24-write-file path content)
                 (signals invalid-plugin-descriptor
                   (load-plugin-descriptor path)))))
        (bad-manifest "(:id :x :system \"s\" :factory \"f\" :version \"x.y\")")
        (bad-manifest "(:id :x :system \"s\" :factory \"f\" :runtime-min-version \"2.0.0\" :runtime-max-version \"1.0.0\")")
        (bad-manifest "(:id :x :system \"s\" :factory \"f\" :depends-on 42)")
        (bad-manifest "(:id :x :system \"s\" :factory \"f\" :depends-on (:core) :version-requirements ((:id :other :min-version \"1.0.0\")))")
        (bad-manifest "(:id :x :system \"s\" :factory \"f\" :version-requirements ((:id :core :min-version \"2.0.0\" :max-version \"1.0.0\")) :depends-on (:core))")
        (bad-manifest "(:id :x :system \"s\" :factory \"f\" :service-contracts ((:id :svc)))")
        (bad-manifest "(:id :x :system \"s\" :factory \"f\" :service-contracts ((:id :svc :version 1)))")
        (bad-manifest "(:id :x :system \"s\" :factory \"f\" :manifest-version 0)")
        (bad-manifest "(:id :x :system \"s\" :factory \"f\" :unknown-key t)"))
      ;; Catalog load rejects an incompatible descriptor before loading.
      (let* ((descriptor (make-plugin-descriptor
                          :id :incompatible-load
                          :system "lisp-harness-plugin-example"
                          :factory "LISP-HARNESS.PLUGIN.EXAMPLE:MAKE-EXAMPLE-PLUGIN"
                          :runtime-min-version "9.0.0"))
             (catalog (make-plugin-catalog :descriptors (list descriptor))))
        (signals plugin-compatibility-error
          (catalog-load-plugin catalog :incompatible-load)))))
  ;; Explicit plugin lifecycle operations.
  (let* ((kernel (make-kernel))
         (plugin (make-m34-lifecycle-plugin :m34-lifecycle :version "0.1.0"))
         (plan nil))
    (setf plan (kernel-resolve-plugin kernel plugin))
    (is (getf plan :ok))
    (is (eq :new (plugin-status plugin)))
    (is (equal '(:resolve) (m34-lifecycle-plugin-events plugin)))
    (is (eq plugin (kernel-install-plugin kernel plugin)))
    (is (eq :registered (plugin-status plugin)))
    (is (member :install (m34-lifecycle-plugin-events plugin)))
    (is (eq kernel (kernel-start kernel)))
    (is (eq :started (plugin-status plugin)))
    (let ((service (service-registry-find (kernel-service-registry kernel)
                                          :m34-service)))
      (is (not (null service)))
      (is (string= "2.0" (service-definition-contract-version service)))
      (is (equal (list :plugin :m34-lifecycle)
                 (service-definition-value service))))
    (let ((health (kernel-health-check kernel :m34-lifecycle)))
      (is (getf health :ok))
      (is (eq :healthy (getf (first (getf health :plugins)) :health))))
    (setf (m34-lifecycle-plugin-health plugin) :degraded)
    (let ((health (kernel-health-check kernel)))
      (is (not (getf health :ok)))
      (is (eq :degraded (getf (first (getf health :plugins)) :health))))
    ;; Dependency protection prevents disposing a required plugin early.
    (let ((dependent (make-m34-lifecycle-plugin :m34-dependent
                                               :depends-on '(:m34-lifecycle))))
      (kernel-install-plugin kernel dependent)
      (signals plugin-has-dependents
        (kernel-dispose-plugin kernel :m34-lifecycle))
      (kernel-unload-plugin kernel :m34-dependent))
    (is (eq plugin (kernel-dispose-plugin kernel :m34-lifecycle)))
    (is (eq :disposed (plugin-status plugin)))
    (is (null (kernel-find-plugin kernel :m34-lifecycle)))
    (is (member :stop (m34-lifecycle-plugin-events plugin)))
    (is (member :dispose (m34-lifecycle-plugin-events plugin)))
    (is (null (service-registry-find (kernel-service-registry kernel)
                                     :m34-service))))
  ;; Kernel health isolates plugin errors and runtime incompatibility.
  (let* ((kernel (make-kernel))
         (bad (make-m34-lifecycle-plugin :m34-bad :health :unhealthy)))
    (kernel-install-plugin kernel bad)
    (kernel-start kernel)
    (is (not (getf (kernel-health-check kernel :m34-bad) :ok)))
    (let ((incompatible (make-m34-lifecycle-plugin :m34-incompatible
                                                  :runtime-min-version "9.0.0")))
      (signals plugin-compatibility-error
        (kernel-resolve-plugin kernel incompatible))
      (signals plugin-compatibility-error
        (kernel-install-plugin kernel incompatible))
      (is (eq :failed (plugin-status incompatible)))))
  ;; Upgrade with migration and transactional replacement.
  (let* ((kernel (make-kernel))
         (old (make-m34-lifecycle-plugin :m34-upgrade :version "0.1.0"))
         (new (make-m34-lifecycle-plugin :m34-upgrade :version "0.2.0"))
         (downgrade (make-m34-lifecycle-plugin :m34-upgrade :version "0.0.5"))
         (broken (make-m34-lifecycle-plugin :m34-upgrade :version "0.3.0"
                                           :fail-migration-p t)))
    (kernel-install-plugin kernel old)
    (kernel-start kernel)
    (is (eq :started (plugin-status old)))
    (signals plugin-upgrade-error
      (kernel-upgrade-plugin kernel :m34-upgrade downgrade))
    (signals plugin-upgrade-error
      (kernel-upgrade-plugin kernel :m34-upgrade broken))
    (is (eq old (kernel-find-plugin kernel :m34-upgrade)))
    (is (eq :started (plugin-status old)))
    (is (eq new (kernel-upgrade-plugin kernel :m34-upgrade new
                                                        :from-version "0.1.0")))
    (is (eq new (kernel-find-plugin kernel :m34-upgrade)))
    (is (eq :started (plugin-status new)))
    (is (eq :unregistered (plugin-status old)))
    (is (member '(:upgrade "0.1.0") (m34-lifecycle-plugin-events new) :test #'equal))
    (is (member '(:migrate "0.1.0") (m34-lifecycle-plugin-events new) :test #'equal))
    (is (null (find :failed (kernel-plugins kernel))))))

(test m34-runtime-capability-provider-registration-and-runtime-wiring
  ;; Capability registry direct semantics and version checks.
  (let* ((registry (make-runtime-capability-registry))
         (custom-gateway nil))
    (is (null (runtime-capability-ids registry)))
    (let ((definition
            (runtime-capability-register
             registry :model-gateway
             :contract-version "1.2"
             :owner :tests
             :metadata (list :purpose :test)
             :factory (lambda (context)
                        (declare (ignore context))
                        (setf custom-gateway
                              (make-model-gateway :name "custom-gateway"
                                                  :context (make-context)))))))
      (is (eq :model-gateway (runtime-capability-id definition)))
      (is (string= "1.2" (runtime-capability-contract-version definition)))
      (is (equal '(:model-gateway) (runtime-capability-ids registry)))
      (signals invalid-runtime-config
        (runtime-capability-register
         registry :model-gateway :factory #'identity))
      (is (eq (runtime-capability-resolve registry :model-gateway
                                                       :require-version "1.0")
              custom-gateway))
      (is (eq :model-gateway (runtime-capability-id
                              (runtime-capability-find registry :model-gateway))))
      (signals invalid-runtime-config
        (runtime-capability-resolve registry :model-gateway
                                                :require-version "2.0"))
      (let ((replacement (runtime-capability-register
                          registry :model-gateway :replace t
                          :contract-version "2.0"
                          :factory (lambda (context)
                                     (declare (ignore context))
                                     :replacement-gateway))))
        (is (eq replacement (runtime-capability-find registry :model-gateway)))
        (is (eq :replacement-gateway
                (runtime-capability-resolve registry :model-gateway
                                                       :require-version "2.0")))
        (is (eq replacement (runtime-capability-unregister registry :model-gateway)))
        (is (null (runtime-capability-unregister registry :model-gateway))))
      (signals invalid-runtime-config
        (runtime-capability-register registry :bad :factory 42))
      (signals invalid-runtime-config
        (runtime-capability-register registry :bad :value 1 :factory #'identity))
      (signals invalid-runtime-config
        (runtime-capability-resolve registry :model-gateway))))
  ;; A kernel plugin registers a runtime capability provider through context.
  (let* ((provider-context (m34-provider-context (list "ok")))
         (context provider-context)
         (registry (make-runtime-capability-registry))
         (config (make-runtime-config
                  :id "m34-capabilities"
                  :disabled-bundles '(:builtin-tools :workspace-instructions
                                      :orchestration :mcp :lsp)
                  :context-window 8192)))
    (install-runtime-capability-registry context registry)
    (is (eq registry (context-runtime-capability-registry context)))
    (let* ((plugin
             (make-runtime-capability-plugin
              :id :gateway-plugin
              :capability-id :model-gateway
              :factory (lambda (build-context)
                         (make-model-gateway
                          :name "plugin-gateway"
                          :context (getf build-context :context)))))
           (kernel (make-kernel :context context)))
      (is (eq plugin (kernel-install-plugin kernel plugin)))
      (is (eq kernel (kernel-start kernel)))
      (is (eq plugin (kernel-find-plugin kernel :gateway-plugin)))
      (is (not (null (runtime-capability-find registry :model-gateway))))
      (is (getf (kernel-health-check kernel :gateway-plugin) :ok))
      (let ((runtime (make-runtime :context context :config config
                                                   :capability-registry registry)))
        (unwind-protect
             (progn
               (is (string= "plugin-gateway"
                            (model-gateway-name (runtime-model-gateway runtime))))
               (is (not (null (runtime-agent-manager runtime))))
               (is (eq registry (runtime-capability-registry runtime)))
               (is (member :tool-registry (runtime-capability-ids registry)))
               (is (member :agent-manager (runtime-capability-ids registry)))
               (is (member :model-gateway (runtime-capability-ids registry)))
               (let ((effective (runtime-effective-config runtime)))
                 (is (member :model-gateway (getf effective :capabilities)))
                 (is (not (null (getf effective :agent-manager)))))
               (let ((diagnostics (runtime-diagnostics runtime)))
                 (is (getf diagnostics :ok))))
          (runtime-close runtime)))
      (is (eq plugin (kernel-dispose-plugin kernel :gateway-plugin)))
      (is (null (runtime-capability-find registry :model-gateway)))
      (is (null (kernel-find-plugin kernel :gateway-plugin)))))
  ;; Management store upgrade and descriptor metadata in WHY.
  (session-with-temp-dir (directory)
    (let* ((store (make-plugin-store :directory (merge-pathnames "store/" directory)))
           (v1-dir (merge-pathnames "v1/" directory))
           (v2-dir (merge-pathnames "v2/" directory)))
      (ensure-directories-exist v1-dir)
      (ensure-directories-exist v2-dir)
      (m24-write-file
       (merge-pathnames "plugin.sexp" v1-dir)
       "(:id :m34-store :system \"lisp-harness-plugin-example\" :factory \"LISP-HARNESS.PLUGIN.EXAMPLE:MAKE-EXAMPLE-PLUGIN\" :description \"Store plugin\" :version \"0.1.0\")")
      (m24-write-file
       (merge-pathnames "plugin.sexp" v2-dir)
       "(:id :m34-store :system \"lisp-harness-plugin-example\" :factory \"LISP-HARNESS.PLUGIN.EXAMPLE:MAKE-EXAMPLE-PLUGIN\" :description \"Store plugin\" :version \"0.2.0\")")
      (let ((descriptor (plugin-install store v1-dir)))
        (is (string= "0.1.0" (plugin-descriptor-version descriptor)))
        (let ((why (plugin-why store :m34-store)))
          (is (string= "0.1.0" (getf why :descriptor-version)))
          (is (getf (getf why :compatibility) :ok))
          (is (getf (getf why :bundle) :ok))))
      (let ((result (plugin-store-upgrade store :m34-store v2-dir)))
        (is (getf result :upgraded-p))
        (is (string= "0.1.0" (getf result :from-version)))
        (is (string= "0.2.0" (getf result :to-version)))
        (is (string= "0.2.0"
                     (plugin-descriptor-version
                      (plugin-store-find-descriptor store :m34-store)))))
      (signals plugin-store-error
        (plugin-store-upgrade store :m34-store v1-dir)))))
