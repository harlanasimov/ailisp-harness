(in-package #:ailh-tests)

(in-suite :ailh-control)

(defun control-test-simple-agent (&key (id-marker nil))
  (declare (ignore id-marker))
  (make-standalone-agent :context (make-context)
              :provider-id :fake
              :model "test-model"))

(test control-plane-registries-and-default-plane
  (let* ((plane (make-control-plane))
         (kernel (make-kernel))
         (agent (control-test-simple-agent))
         (store (make-memory-session-backend)))
    (is (null (control-kernel-ids plane)))
    (is (null (control-agent-ids plane)))
    (is (null (control-store-ids plane)))
    (is (eq kernel (control-kernel-register plane :main kernel)))
    (is (eq agent (control-agent-register plane :main agent)))
    (is (eq store (control-store-register plane :main store)))
    (is (eq kernel (control-kernel-find plane :main)))
    (is (eq agent (control-agent-find plane :main)))
    (is (eq store (control-store-find plane :main)))
    (is (equal '(:main) (control-kernel-ids plane)))
    (is (equal '(:main) (control-agent-ids plane)))
    (is (equal '(:main) (control-store-ids plane)))
    (let ((ids (control-kernel-ids plane)))
      (setf (car ids) nil)
      (is (equal '(:main) (control-kernel-ids plane))))
    (handler-case
        (progn
          (control-kernel-register plane :main kernel)
          (fail "Expected DUPLICATE-CONTROL-ENTRY for kernel."))
      (duplicate-control-entry (condition)
        (is (eq :kernel (duplicate-control-entry-kind condition)))
        (is (eq :main (duplicate-control-entry-id condition)))))
    (handler-case
        (progn
          (control-agent-register plane :main agent)
          (fail "Expected DUPLICATE-CONTROL-ENTRY for agent."))
      (duplicate-control-entry (condition)
        (is (eq :agent (duplicate-control-entry-kind condition)))
        (is (eq :main (duplicate-control-entry-id condition)))))
    (handler-case
        (progn
          (control-store-register plane :main store)
          (fail "Expected DUPLICATE-CONTROL-ENTRY for store."))
      (duplicate-control-entry (condition)
        (is (eq :session-store (duplicate-control-entry-kind condition)))
        (is (eq :main (duplicate-control-entry-id condition)))))
    (signals invalid-control-id (control-kernel-register plane nil kernel))
    (signals invalid-control-id (control-agent-register plane "" agent))
    (signals error (control-store-register plane :x 42))
    (signals error (control-kernel-register plane :bad 42))
    (signals error (control-agent-register plane :bad 42))
    (signals error (control-store-register plane :bad 42))
    (is (control-kernel-remove plane :main))
    (is (not (control-kernel-remove plane :main)))
    (is (control-agent-remove plane :main))
    (is (not (control-agent-remove plane :main)))
    (is (control-store-remove plane :main))
    (is (not (control-store-remove plane :main)))
    (is (null (control-kernel-find plane :main)))
    (is (null (control-agent-find plane :main)))
    (is (null (control-store-find plane :main)))
    (signals unknown-control-entry
      (render-kernel plane :missing)))
  (let ((*control-plane* nil)
        (plane (make-control-plane)))
    (signals control-plane-missing (default-control-plane))
    (signals control-plane-missing (kernel-data))
    (is (eq plane (install-control-plane plane)))
    (is (eq plane (default-control-plane)))
    (is (eq plane *control-plane*))
    (signals error (install-control-plane 42))))

(test control-kernel-and-plugin-inspection
  (let* ((context (make-context))
         (kernel (make-kernel :context context))
         (beta (make-recording-plugin :beta :version "0.5.0"))
         (alpha (make-recording-plugin :alpha
                                       :version "1.0.0"
                                       :depends-on (list :beta)))
         (plane (make-control-plane)))
    (context-set context :demo-key 1)
    (kernel-register-plugin kernel alpha)
    (kernel-register-plugin kernel beta)
    (kernel-start kernel)
    (control-kernel-register plane :main kernel)
    (let* ((data (kernel-data plane :main))
           (plugins (getf data :plugins))
           (alpha-data (find :alpha plugins :key (lambda (plugin) (getf plugin :id)))))
      (is (eq :main (getf data :id)))
      (is (eq :running (getf data :state)))
      (is (equal '(:beta :alpha) (getf data :start-order)))
      (is (member :demo-key (getf data :context-keys)))
      (is (= 2 (length plugins)))
      (is (eq :alpha (getf alpha-data :id)))
      (is (equal '(:beta) (getf alpha-data :dependencies)))
      (is (string= "1.0.0" (getf alpha-data :version)))
      (is (eq :started (getf alpha-data :status)))
      (is (stringp (getf alpha-data :name)))
      (is (stringp (getf alpha-data :class-name)))
      (is (equal (getf data :plugins) (plugins-data plane :main)))
      (let ((returned (kernel-data plane nil)))
        (is (eq :main (getf returned :id))))
      (let ((returned (kernel-data plane "MAIN")))
        (is (eq :main (getf returned :id))))
      (handler-case
          (progn
            (kernel-data plane :missing)
            (fail "Expected UNKNOWN-CONTROL-ENTRY for kernel."))
        (unknown-control-entry (condition)
          (is (eq :kernel (unknown-control-entry-kind condition)))
          (is (eq :missing (unknown-control-entry-id condition)))))
      (let ((rendered (render-kernel plane :main))
            (plugin-text (render-plugins plane :main)))
        (is (search "Kernel :MAIN" rendered))
        (is (search "state: :RUNNING" rendered))
        (is (search "plugins (2)" rendered))
        (is (search ":ALPHA" rendered))
        (is (search "Plugins for kernel :MAIN (2)" plugin-text))
        (is (search "Plugin :ALPHA" plugin-text))
        (is (search "version: 1.0.0" plugin-text))
        (is (search "status: :STARTED" plugin-text))
        (is (search "dependencies: :BETA" plugin-text)))
      (let ((*control-plane* plane))
        (is (eq :main (getf (kernel-data) :id)))
        (is (search "Kernel :MAIN" (render-kernel)))))))

(test control-session-inspection
  (let* ((agent (session-test-ran-agent))
         (run-session (session-from-agent "run-1" agent
                                          :metadata (list :owner "team")))
         (second-session (make-session :id "run-2"
                                       :messages (list (make-user-message "two"))))
         (call (make-tool-call :id "c1" :name :boom))
         (error-session
           (make-session
            :id "error-session"
            :messages (list (make-user-message "fail"))
            :steps (list (make-model-step :turn 1)
                         (make-tool-step
                          :turn 1
                          :tool-call call
                          :result "Tool error: boom"
                          :status :error
                          :condition (make-condition 'simple-error
                                                     :format-control "boom")))))
         (store (make-memory-session-backend
                 :sessions (list run-session second-session error-session)))
         (plane (make-control-plane)))
    (control-store-register plane :main store)
    (let ((sessions (sessions-data plane)))
      (is (= 3 (length sessions)))
      (let ((summary (find "run-1" sessions
                           :key (lambda (item) (getf item :id))
                           :test #'string=)))
        (is (not (null summary)))
        (is (eq :main (getf summary :store-id)))
        (is (string= "run-1" (getf summary :id)))
        (is (equal '(:owner "team")
                   (session-test-metadata-without-plugin-composition
                    (getf summary :metadata))))
        (is (eq :legacy-unrecorded
                (getf (getf (getf summary :metadata)
                            +session-plugin-composition-metadata-key+)
                      :status)))
        (is (= 5 (getf summary :message-count)))
        (is (= 3 (getf summary :step-count)))
        (is (= 2 (getf summary :model-step-count)))
        (is (= 1 (getf summary :tool-step-count)))
        (is (= 0 (getf summary :error-step-count)))))
    (is (eq :main (getf (first (sessions-data plane "MAIN")) :store-id)))
    (let* ((data (session-data "run-1" plane))
           (messages (getf data :messages))
           (steps (getf data :steps)))
      (is (string= "run-1" (getf data :id)))
      (is (eq :main (getf data :store-id)))
      (is (equal '(:owner "team")
                 (session-test-metadata-without-plugin-composition
                  (getf data :metadata))))
      (is (= 5 (length messages)))
      (is (equal '(:system :user :assistant :tool :assistant)
                 (mapcar (lambda (message) (getf message :role)) messages)))
      (is (string= "go" (getf (second messages) :content)))
      (let ((call-data (first (getf (third messages) :tool-calls))))
        (is (string= "c1" (getf call-data :id)))
        (is (eq :echo (getf call-data :name)))
        (is (equal '(:text "hi") (getf call-data :arguments))))
      (is (string= "c1" (getf (fourth messages) :tool-call-id)))
      (is (eq :echo (getf (fourth messages) :tool-name)))
      (is (= 3 (length steps)))
      (let ((model-step (first steps))
            (tool-step (second steps))
            (second-model (third steps)))
        (is (eq :model-call (getf model-step :kind)))
        (is (eq :ok (getf model-step :status)))
        (is (null (getf model-step :condition)))
        (is (string= "test-model" (getf (getf model-step :request) :model)))
        (is (= 2 (getf (getf model-step :request) :message-count)))
        (is (equal '(:echo) (getf (getf model-step :request) :tool-ids)))
        (is (eq :assistant
                (getf (getf (getf model-step :response) :message) :role)))
        (is (string= ""
                     (getf (getf (getf model-step :response) :message) :content)))
        (is (eq :tool-call (getf tool-step :kind)))
        (is (eq :echo (getf tool-step :tool-name)))
        (is (string= "c1" (getf tool-step :tool-call-id)))
        (is (equal '(:text "hi") (getf tool-step :arguments)))
        (is (string= "echo:hi" (getf tool-step :result)))
        (is (string= "done"
                     (getf (getf (getf second-model :response) :message)
                           :content)))))
    (let* ((error-data (session-data "error-session" plane))
           (error-step (second (getf error-data :steps))))
      (is (= 1 (getf error-data :error-step-count)))
      (is (eq :error (getf error-step :status)))
      (is (search "boom" (getf error-step :condition)))
      (is (search "SIMPLE-ERROR" (getf error-step :condition-type))))
    (let ((rendered-list (render-sessions plane :main))
          (rendered-session (render-session "run-1" plane))
          (rendered-default (render-session nil plane))
          (rendered-error (render-session "error-session" plane)))
      (is (search "Sessions in store :MAIN (3)" rendered-list))
      (is (search "run-1" rendered-list))
      (is (search "error-session" rendered-list))
      (is (search "Session \"run-1\"" rendered-session))
      (is (search "Messages (5)" rendered-session))
      (is (search "Steps (3)" rendered-session))
      (is (search "echo:hi" rendered-session))
      (is (search "Session \"error-session\"" rendered-default))
      (is (search "condition=" rendered-error))
      (is (search "boom" rendered-error)))
    (handler-case
        (progn
          (session-data "missing" plane)
          (fail "Expected UNKNOWN-CONTROL-ENTRY for session."))
      (unknown-control-entry (condition)
        (is (eq :session (unknown-control-entry-kind condition)))
        (is (string= "missing" (unknown-control-entry-id condition)))))
    (handler-case
        (progn
          (sessions-data plane :missing-store)
          (fail "Expected UNKNOWN-CONTROL-ENTRY for store."))
      (unknown-control-entry (condition)
        (is (eq :session-store (unknown-control-entry-kind condition)))
        (is (eq :missing-store (unknown-control-entry-id condition)))))))

(test control-agent-trace-inspection
  (let* ((agent (session-test-ran-agent))
         (plane (make-control-plane)))
    (control-agent-register plane :main agent)
    (let* ((agents (agents-data plane))
           (summary (first agents)))
      (is (= 1 (length agents)))
      (is (eq :main (getf summary :id)))
      (is (eq :fake (getf summary :provider-id)))
      (is (string= "test-model" (getf summary :model)))
      (is (= 5 (getf summary :message-count)))
      (is (= 3 (getf summary :step-count)))
      (is (null (getf summary :running-p))))
    (let* ((data (agent-trace-data :main plane))
           (messages (getf data :messages))
           (steps (getf data :steps)))
      (is (eq :main (getf data :id)))
      (is (= 5 (length messages)))
      (is (equal '(:system :user :assistant :tool :assistant)
                 (mapcar (lambda (message) (getf message :role)) messages)))
      (is (= 3 (length steps)))
      (let ((model-step (first steps))
            (tool-step (second steps)))
        (is (eq :model-call (getf model-step :kind)))
        (is (equal '(:echo) (getf (getf model-step :request) :tool-ids)))
        (is (eq :tool-call (getf tool-step :kind)))
        (is (eq :echo (getf tool-step :tool-name)))
        (is (string= "echo:hi" (getf tool-step :result)))))
    (let ((default-data (agent-trace-data nil plane))
          (fallback-data (agent-trace-data "MAIN" plane))
          (rendered-agents (render-agents plane))
          (rendered-trace (render-agent-trace :main plane)))
      (is (eq :main (getf default-data :id)))
      (is (eq :main (getf fallback-data :id)))
      (is (search "Agents (1)" rendered-agents))
      (is (search "MAIN" rendered-agents))
      (is (search "steps=3" rendered-agents))
      (is (search "Agent :MAIN" rendered-trace))
      (is (search "Conversation (5)" rendered-trace))
      (is (search "Trace (3)" rendered-trace))
      (is (search "echo:hi" rendered-trace)))
    (handler-case
        (progn
          (agent-trace-data :missing plane)
          (fail "Expected UNKNOWN-CONTROL-ENTRY for agent."))
      (unknown-control-entry (condition)
        (is (eq :agent (unknown-control-entry-kind condition)))
        (is (eq :missing (unknown-control-entry-id condition)))))
    (let* ((error-agent (control-test-simple-agent))
           (call (make-tool-call :id "c1" :name :echo))
           (step (make-tool-step
                  :turn 1
                  :tool-call call
                  :result "Tool error: boom"
                  :status :error
                  :condition (make-condition 'simple-error :format-control "boom"))))
      (agent-trace-add-step (agent-trace error-agent) step)
      (control-agent-register plane :error-agent error-agent)
      (let* ((data (agent-trace-data :error-agent plane))
             (rendered (render-agent-trace :error-agent plane))
             (step-data (first (getf data :steps))))
        (is (eq :error (getf step-data :status)))
        (is (search "boom" (getf step-data :condition)))
        (is (search "SIMPLE-ERROR" (getf step-data :condition-type)))
        (is (search "condition=" rendered))
        (is (search "boom" rendered))))))

(test control-kernel-diagnostics-expose-service-graph-states-and-contributions
  (let* ((kernel (make-kernel))
         (tool (make-tool-definition :id :control-tool :description "control"))
         (provider (make-service-activation-plugin
                    :provider
                    :provided-services '((:id :control/service :value :ok))))
         (waiting (make-service-activation-plugin
                   :waiting
                   :required-service-injections '(:missing/service)))
         (contributor (make-kernel-v2-plugin
                       :contributor
                       :on-start
                       (lambda (plugin context)
                         (declare (ignore plugin context))
                         (plugin-contribute :tool :control-tool tool))))
         (plane (make-control-plane))
         (host (make-standalone-control-host :plane plane :auth-token "secret")))
    (control-kernel-register plane :main kernel)
    (kernel-register-plugin kernel provider)
    (kernel-register-plugin kernel waiting)
    (kernel-register-plugin kernel contributor)
    (kernel-start kernel)
    (let* ((data (kernel-data plane :main))
           (states (kernel-plugin-states-data plane :main))
           (graph (kernel-service-graph-data plane :main))
           (contributions (kernel-scoped-contributions-data plane :main))
           (diagnostics
             (ailh-control:control-host-diagnostics host :kernel-id :main))
           (issues (getf diagnostics :issues))
           (health (getf diagnostics :health))
           (waiting-issue
             (find-if (lambda (issue)
                        (and (eq :waiting (getf issue :plugin-id))
                             (eq :waiting-for-services (getf issue :issue))))
                      issues))
           (waiting-state (find :waiting states
                                :key (lambda (entry) (getf entry :id))))
           (contributor-scope (find :contributor contributions
                                    :key (lambda (entry)
                                           (getf entry :plugin-id)))))
      (is (equal states (getf data :plugin-states)))
      (is (eq :waiting (getf waiting-state :status)))
      (is (getf waiting-state :waiting-p))
      (is (find :missing/service (getf graph :services)
                :key (lambda (entry) (getf entry :id))))
      (is (equal graph (getf data :service-graph)))
      (is (equal contributions (getf data :scoped-contributions)))
      (is (find :control-tool
                (getf contributor-scope :contributions)
                :key (lambda (entry) (getf entry :id))))
      (is (not (getf health :ok)))
      (is (member :waiting (getf health :waiting-plugins)))
      (is (getf diagnostics :service-graph))
      (is (getf diagnostics :scoped-contributions))
      (is (not (null issues)))
      (is (not (null waiting-issue)))
      (is (not (null (getf waiting-issue :waiting-reasons))))
      (is (not (null (getf waiting-issue :service-providers))))
      (is (search "services (2)" (render-kernel plane :main)))
      (is (search "waiting reasons:" (render-plugins plane :main)))
      (let* ((graph-result
               (control-host-result
                (control-host-request host :inspect/kernel-service-graph)))
             (state-result
               (control-host-result
                (control-host-request host :inspect/kernel-plugin-states)))
             (contribution-result
               (control-host-result
                (control-host-request host :inspect/kernel-contributions))))
        (is (equal graph graph-result))
        (is (equal states state-result))
        (is (equal contributions contribution-result)))
      (let* ((report
               (control-host-result
                (control-host-request host :diagnostics/report)))
             (kernel-diagnostics (getf report :diagnostics)))
        (is (not (getf report :ok)))
        (is (getf report :health))
        (is (getf kernel-diagnostics :service-graph))
        (is (member :waiting
                    (getf (getf kernel-diagnostics :health)
                          :waiting-plugins)))))))

;;; bootstrap-host inspect/diagnostics surface

(test control-host-environment-inspect-and-diagnostics
  (let* ((plane (make-control-plane))
         (kernel (make-kernel))
         (environment
           (list :plugin-tree '(:rows ((:id :core/example :plugin :core/example)))
                 :service-providers
                 '((:plugin-id :core/example :status :started
                    :service-providers (:example-service)))
                 :waiting-reasons
                 '((:plugin-id :core/waiting :status :waiting
                    :waiting-reasons (:missing-service)))
                 :effective-config
                 '(:profile (:id "env-profile")
                   :runtime (:context (:context-window 4096)))
                 :health '(:ok t :bootstrap-state :started)
                 :diagnostics '(:ok t :state :started)))
         (host (make-standalone-control-host
                :plane plane
                :environment-provider (lambda () (copy-tree environment)))))
    (control-kernel-register plane :main kernel)
    (is (equal (getf environment :plugin-tree)
               (ailh-control:control-host-plugin-tree host)))
    (is (equal (getf environment :service-providers)
               (ailh-control:control-host-service-providers host)))
    (is (equal (getf environment :waiting-reasons)
               (ailh-control:control-host-waiting-reasons host)))
    (is (equal (getf environment :effective-config)
               (ailh-control:control-host-effective-config host)))
    (dolist (method '(:inspect/plugin-tree :inspect/service-providers
                      :inspect/waiting-reasons :inspect/effective-config
                      :inspect/health))
      (let ((response (ailh-control:control-host-request host method)))
        (is (getf response :ok) "inspect method ~S failed: ~S" method response)
        (is (not (null (getf response :result))))))
    (let* ((diagnostics (ailh-control:control-host-diagnostics host))
           (report (ailh-control:control-host-diagnostics-report host)))
      (is (equal (getf environment :plugin-tree)
                 (getf diagnostics :plugin-tree)))
      (is (equal (getf environment :service-providers)
                 (getf diagnostics :service-providers)))
      (is (equal (getf environment :waiting-reasons)
                 (getf diagnostics :waiting-reasons)))
      (is (equal (getf environment :effective-config)
                 (getf diagnostics :effective-config)))
      (is (equal (getf environment :health)
                 (getf diagnostics :bootstrap-health)))
      (is (equal (getf environment :diagnostics)
                 (getf diagnostics :bootstrap-diagnostics)))
      (is (equal (getf environment :plugin-tree)
                 (getf report :plugin-tree)))
      (is (equal (getf environment :health)
                 (getf report :bootstrap-health))))
    (let ((health (ailh-control:control-host-health host)))
      (is (getf health :ok))
      (is (equal (getf environment :health)
                 (getf health :bootstrap-health))))
    (signals invalid-control-request
      (make-standalone-control-host :environment-provider 42))))


(test control-plugin-composition-session-replay-fork-export
  (let* ((plane (make-control-plane))
         (composition (session-test-plugin-composition))
         (changed
           (session-test-plugin-composition
            :plugins '((:plugin-id :core/example
                        :version "0.3.2"
                        :status :started
                        :service-contracts
                        ((:service-id :example-service
                          :contract-version "1.0"))))
            :service-providers
            '((:service-id :example-service
               :plugin-id :core/example
               :contract-version "1.0"
               :protected-p nil))))
         (incompatible
           (session-test-plugin-composition :plugins nil :service-providers nil))
         (current (list composition))
         (host (make-standalone-control-host
                :plane plane
                :agent-factory (make-test-control-agent-factory)
                :environment-provider
                (lambda ()
                  (list :plugin-composition (copy-tree (car current)))))))
    (control-kernel-register plane :main (make-kernel))
    (is (equal composition (ailh-control:control-host-plugin-composition host)))
    (let ((response
            (ailh-control:control-host-request host :inspect/plugin-composition)))
      (is (getf response :ok))
      (is (equal composition (getf response :result))))
    (let ((capabilities (control-host-capabilities host)))
      (is (member :plugin-composition (getf capabilities :features)))
      (is (member :inspect/plugin-composition
                  (getf capabilities :query-methods))))
    (let ((diagnostics (ailh-control:control-host-diagnostics host)))
      (is (equal composition (getf diagnostics :plugin-composition))))
    (let ((summary
            (control-host-session-create host :id "composition-s1"
                                              :metadata (list :owner "team"))))
      (is (equal "team" (getf (getf summary :metadata) :owner)))
      (is (equal composition
                 (getf (getf summary :metadata)
                       +session-plugin-composition-metadata-key+))))
    (let* ((response
             (ailh-control:control-host-request
              host :session/replay :params (list :id "composition-s1")))
           (result (getf response :result)))
      (is (getf response :ok))
      (is (equal composition (getf result :plugin-composition)))
      (is (eq :compatible
              (getf (getf result :plugin-composition-report) :status))))
    (let* ((response
             (ailh-control:control-host-request
              host :session/export
              :params (list :id "composition-s1" :format :json)))
           (data (getf (getf response :result) :data)))
      (is (getf response :ok))
      (is (equal composition (getf data :plugin-composition)))
      (is (getf (getf data :plugin-composition-report) :compatible-p)))
    (let* ((response
             (ailh-control:control-host-request
              host :session/export
              :params (list :id "composition-s1" :format :markdown)))
           (markdown (getf (getf response :result) :markdown)))
      (is (getf response :ok))
      (is (search "Plugin composition:" markdown)))
    (let ((agent (control-host-create-agent
                  host :id :composition-agent :provider-id :fake :model "test-model"
                       :session-id "composition-agent-session")))
      (is (typep agent 'agent))
      (let ((metadata (getf (control-host-session-detail
                             host "composition-agent-session")
                            :metadata)))
        (is (equal composition
                   (getf metadata +session-plugin-composition-metadata-key+)))))
    (setf (car current) changed)
    (let* ((response
             (ailh-control:control-host-request
              host :session/fork
              :params (list :source-id "composition-s1" :new-id "composition-s2")))
           (result (getf response :result)))
      (is (getf response :ok))
      (is (equal changed
                 (getf (getf result :metadata)
                       +session-plugin-composition-metadata-key+)))
      (is (string= "composition-s1" (getf result :source-id))))
    (setf (car current) incompatible)
    (let* ((diagnostics (ailh-control:control-host-diagnostics host))
           (response
             (ailh-control:control-host-request
              host :session/replay :params (list :id "composition-s1")))
           (error (getf response :error))
           (details (getf error :details))
           (mismatches (getf details :mismatches)))
      (is (equal incompatible (getf diagnostics :plugin-composition)))
      (is (null (getf response :ok)))
      (is (eq :composition-incompatible (getf error :code)))
      (is (find :missing-plugin mismatches
                :key (lambda (mismatch) (getf mismatch :kind)))))
    (let ((response
            (ailh-control:control-host-request
             host :session/fork
             :params (list :source-id "composition-s1" :new-id "composition-s3"))))
      (is (null (getf response :ok)))
      (is (eq :composition-incompatible
              (getf (getf response :error) :code)))
      (is (not (session-backend-exists-p
                (control-host-session-backend host) "composition-s3"))))
    (let* ((response
             (ailh-control:control-host-request
              host :session/export
              :params (list :id "composition-s1" :format :json)))
           (data (getf (getf response :result) :data)))
      (is (getf response :ok))
      (is (not (getf (getf data :plugin-composition-report)
                     :compatible-p))))))

(test control-host-create-agent-requires-explicit-agent-factory
  (let ((host (make-standalone-control-host
               :session-backend (make-memory-session-backend))))
    (signals invalid-control-request
      (control-host-create-agent host
                                 :id :missing-factory
                                 :provider-id :fake
                                 :model "test-model"))))

(test control-host-orchestration-runtime-resolves-service-contract
  (let* ((context (make-context))
         (kernel (make-kernel :context context))
         (plane (make-control-plane))
         (manager-context (make-subagent-manager :max-active-subagents 4 :max-depth 2))
         (manager-service (make-subagent-manager :max-active-subagents 2 :max-depth 1))
         (runtime-context
           (make-orchestration-runtime :context context
                                       :subagent-manager manager-context))
         (runtime-service
           (make-orchestration-runtime :context context
                                       :subagent-manager manager-service))
         (host nil))
    (control-kernel-register plane :main kernel)
    (service-registry-register
     (kernel-service-registry kernel)
     :orchestration-runtime
     :value runtime-service
     :contract-version "1.0")
    (setf host (make-standalone-control-host
                :plane plane
                :context context
                :session-backend (make-memory-session-backend)))
    (let ((orchestration (control-host-orchestration host))
          (snapshot (control-host-snapshot host)))
      (is (= 2 (getf (getf (getf orchestration :runtime) :subagents)
                     :max-active)))
      (is (= 2 (getf (getf (getf snapshot :orchestration) :subagents)
                     :max-active))))
    ;; Kernel-bound service registries reject a duplicate runtime registration.
    (signals duplicate-service
      (install-orchestration-runtime context runtime-context))
    (let ((orchestration (control-host-orchestration host))
          (snapshot (control-host-snapshot host)))
      (is (= 2 (getf (getf (getf orchestration :runtime) :subagents)
                     :max-active)))
      (is (= 2 (getf (getf (getf snapshot :orchestration) :subagents)
                     :max-active))))
    ;; Without a host/kernel resolver, the host context service registry is consulted.
    (let* ((fallback-context (make-context))
           (fallback-host (make-standalone-control-host
                           :context fallback-context
                           :session-backend (make-memory-session-backend))))
      (install-orchestration-runtime fallback-context runtime-context)
      (is (= 4 (getf (getf (getf (control-host-orchestration fallback-host)
                                :runtime)
                          :subagents)
                     :max-active)))
      (is (= 4 (getf (getf (getf (control-host-snapshot fallback-host)
                                :orchestration)
                          :subagents)
                     :max-active))))
    ;; An explicit host service resolver is authoritative.
    (let ((resolver-host
            (make-standalone-control-host
             :context context
             :session-backend (make-memory-session-backend)
             :service-resolver
             (lambda (service-id &key contract-version)
               (declare (ignore contract-version))
               (when (eq service-id :orchestration-runtime)
                 runtime-context)))))
      (is (= 4 (getf (getf (getf (control-host-snapshot resolver-host)
                                :orchestration)
                          :subagents)
                     :max-active))))
    ;; A malformed service payload fails closed.
    (let* ((invalid-context (make-context))
           (invalid-kernel (make-kernel :context invalid-context))
           (invalid-plane (make-control-plane))
           (invalid-host nil))
      (control-kernel-register invalid-plane :main invalid-kernel)
      (service-registry-register
       (kernel-service-registry invalid-kernel)
       :orchestration-runtime
       :value 42
       :contract-version "1.0")
      (setf invalid-host (make-standalone-control-host
                          :plane invalid-plane
                          :context invalid-context
                          :session-backend (make-memory-session-backend)))
      (signals invalid-control-request (control-host-orchestration invalid-host))
      (signals invalid-control-request (control-host-snapshot invalid-host)))
    (signals invalid-control-request
      (make-standalone-control-host :service-resolver 42))))

(test control-host-requires-explicit-collaborators
  (signals invalid-control-request
    (make-control-host))
  (signals invalid-control-request
    (make-control-host
     :plane (make-control-plane)
     :context (make-context)))
  (signals invalid-control-request
    (make-control-host
     :plane (make-control-plane)
     :session-backend (make-memory-session-backend)))
  (signals invalid-control-request
    (make-control-host
     :session-backend (make-memory-session-backend)
     :context (make-context)))
  (let ((host (make-control-host
               :plane (make-control-plane)
               :session-backend (make-memory-session-backend)
               :context (make-context))))
    (is (typep host 'control-host))))
