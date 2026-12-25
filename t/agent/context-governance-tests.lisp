(in-package #:ailh-tests)

(in-suite :ailh-context-governance)

(defun context-test-write-text (path text)
  (ensure-directories-exist path)
  (with-open-file (stream path
                          :direction :output
                          :if-exists :supersede
                          :if-does-not-exist :create
                          :external-format :utf-8)
    (write-string text stream))
  path)

(defun context-test-rich-log ()
  (let ((log (make-session-log)))
    (flet ((add (event)
             (session-log-append log event)))
      (let ((call (make-tool-call :id "c1" :name :echo
                                  :arguments (list :text "old"))))
        (add (make-turn-start-event :turn 1))
        (add (make-message-event :message (make-user-message "old question one")
                                 :delivery :normal :turn 1))
        (add (make-message-event
              :message (make-assistant-message "" :tool-calls (list call))
              :delivery :normal :turn 1 :step 1))
        (add (make-step-start-event :turn 1 :step 2 :kind :tool))
        (add (make-tool-call-event :turn 1 :step 2 :tool-call call))
        (add (make-tool-result-event
              :turn 1 :step 2 :tool-call-id "c1" :tool-name :echo
              :observation "old tool observation" :status :ok :outcome :completed))
        (add (make-message-event :message (make-assistant-message "old answer one")
                                 :delivery :normal :turn 1 :step 2))
        (add (make-step-end-event :turn 1 :step 2 :kind :tool :status :ok))
        (add (make-turn-end-event :turn 1 :status :ok :stop-reason :continue)))
      (add (make-turn-start-event :turn 2))
      (add (make-message-event :message (make-user-message "middle question")
                               :delivery :normal :turn 2))
      (add (make-message-event :message (make-assistant-message "middle answer")
                               :delivery :normal :turn 2 :step 1))
      (add (make-turn-end-event :turn 2 :status :ok :stop-reason :continue))
      (add (make-turn-start-event :turn 3))
      (add (make-message-event :message (make-user-message "recent question")
                               :delivery :normal :turn 3))
      (add (make-message-event :message (make-assistant-message "recent answer")
                               :delivery :normal :turn 3 :step 1))
      (add (make-turn-end-event :turn 3 :status :ok :stop-reason :completed)))
    log))

(defun context-test-long-log ()
  (let ((log (make-session-log)))
    (flet ((add (event) (session-log-append log event)))
      (loop for turn from 1 to 4
            do (add (make-turn-start-event :turn turn))
               (add (make-message-event
                     :message (make-user-message
                               (format nil "turn ~D question ~A" turn
                                       (make-string 240 :initial-element #\a)))
                     :delivery :normal :turn turn))
               (add (make-message-event
                     :message (make-assistant-message
                               (format nil "turn ~D answer ~A" turn
                                       (make-string 240 :initial-element #\b)))
                     :delivery :normal :turn turn :step 1))
               (add (make-turn-end-event :turn turn :status :ok
                                         :stop-reason :continue))))
    log))

(defun context-test-provider-context (provider)
  (let ((context (make-context)))
    (install-provider-registry
     context
     (make-provider-registry :providers (list provider)))
    (install-default-model-gateway context)
    context))

(defun context-test-echo-definition ()
  (make-tool-definition
   :id :echo
   :description "Echo text."
   :parameters (list (make-tool-parameter :name :text
                                          :type 'string
                                          :required-p t))))

(test prompt-section-registry-and-cache-safe-snapshots
  (let* ((context (make-context))
         (registry
           (make-prompt-section-registry
            :sections
            (list
             (make-prompt-section :name :base :content "base instructions")
             (make-prompt-section
              :name :dynamic
              :content (lambda (ctx)
                         (format nil "state=~A"
                                 (context-get ctx :state :off))))))))
    (context-set context :state "on")
    (is (eq registry (install-prompt-registry context registry)))
    (is (eq registry (context-prompt-registry context)))
    (let* ((snapshot (assemble-prompt registry context))
           (text (prompt-snapshot-text snapshot))
           (digest (prompt-snapshot-digest snapshot))
           (message (prompt-snapshot-message snapshot)))
      (is (search "base instructions" text))
      (is (search "state=on" text))
      (is (= 2 (length (prompt-snapshot-sections snapshot))))
      (is (= 0 (length (prompt-snapshot-notices snapshot))))
      (is (string= digest (prompt-snapshot-digest (render-prompt-snapshot registry context))))
      (is (eq :system (message-role message)))
      (is (string= text (message-content message)))
      (is (eq :developer (message-role (prompt-snapshot-message snapshot :role :developer))))
      (context-set context :state "off")
      (is (not (string= digest
                        (prompt-snapshot-digest (render-prompt-snapshot registry context)))))
      (prompt-registry-replace
       registry
       (make-prompt-section :name :base :content "base instructions v2")
       :reason "edited")
      (prompt-registry-retire registry :dynamic :reason "removed")
      (let ((after (render-prompt-snapshot registry context)))
        (is (search "base instructions v2" (prompt-snapshot-text after)))
        (is (null (search "state=" (prompt-snapshot-text after))))
        (is (= 2 (length (prompt-snapshot-notices after))))
        (is (equal '(:replaced :retired)
                   (mapcar (lambda (notice) (getf notice :action))
                           (prompt-snapshot-notices after))))
        (is (null (prompt-registry-find registry :dynamic)))
        (is (eq registry (prompt-registry-clear-notices registry)))
        (is (= 0 (length (prompt-registry-notices registry))))
        (let ((sections (prompt-snapshot-sections snapshot)))
          (setf (getf (first sections) :text) "mutated")
          (is (not (equal sections (prompt-snapshot-sections snapshot)))))))
    (signals duplicate-prompt-section
      (prompt-registry-register registry
                                (make-prompt-section :name :base :content "duplicate")))
    (signals unknown-prompt-section
      (prompt-registry-replace registry
                               (make-prompt-section :name :missing :content "x")))
    (signals unknown-prompt-section
      (prompt-registry-retire registry :missing))
    (signals invalid-prompt-section
      (make-prompt-section :name nil :content "x"))
    (signals invalid-prompt-section
      (make-prompt-section :name :bad :content 42)))
  (let ((empty (render-prompt-snapshot (make-prompt-section-registry))))
    (is (string= "" (prompt-snapshot-text empty)))
    (is (null (prompt-snapshot-message empty)))))

(test workspace-instruction-chain-budgets-and-refresh
  (session-with-temp-dir (directory)
    (let ((root-file (merge-pathnames "AGENTS.md" directory))
          (nested-dir (merge-pathnames "sub/" directory))
          (nested-file (merge-pathnames "sub/AGENTS.md" directory)))
      (context-test-write-text root-file "root rules")
      (context-test-write-text nested-file "sub rules")
      (let* ((chain (load-workspace-instruction-chain
                     directory
                     :directory nested-dir
                     :filenames '("AGENTS.md" "AGENTS.txt")
                     :max-file-bytes 1024
                     :max-total-bytes 4096))
             (instructions (workspace-instruction-chain-instructions chain)))
        (is (= 2 (length instructions)))
        (is (string= "AGENTS.md" (workspace-instruction-name (first instructions))))
        (is (string= "root rules" (workspace-instruction-content (first instructions))))
        (is (string= "sub rules" (workspace-instruction-content (second instructions))))
        (is (not (workspace-instruction-chain-truncated-p chain)))
        (let* ((log (make-session-log))
               (events (record-instruction-chain log chain))
               (messages (session-log-model-messages log)))
          (is (= 2 (length events)))
          (is (= 2 (length messages)))
          (is (every (lambda (message) (eq :developer (message-role message))) messages))
          (is (search "root rules" (message-content (first messages))))
          (is (search "sub rules" (message-content (second messages))))
          (is (search (workspace-instruction-path (first instructions))
                      (message-content (first messages))))))
      (let* ((truncated (load-workspace-instruction-chain
                         directory
                         :directory nested-dir
                         :max-file-bytes 5
                         :max-total-bytes 7))
             (instructions (workspace-instruction-chain-instructions truncated)))
        (is (workspace-instruction-chain-truncated-p truncated))
        (is (<= (length instructions) 2))
        (is (workspace-instruction-truncated-p (first instructions)))
        (is (<= (workspace-instruction-size (first instructions)) 5)))
      (let* ((loader (make-workspace-instruction-loader
                      :root directory
                      :directory nested-dir
                      :max-file-bytes 1024
                      :max-total-bytes 4096))
             (log (make-session-log)))
        (multiple-value-bind (initial changed-p) (refresh-workspace-instructions loader)
          (is (eq t changed-p))
          (is (string= "sub rules"
                       (workspace-instruction-content
                        (second (workspace-instruction-chain-instructions initial))))))
        (let ((events (sync-workspace-instructions loader log)))
          (is (= 2 (length events)))
          (is (= 2 (length (session-log-model-messages log)))))
        (context-test-write-text nested-file "sub rules v2")
        (multiple-value-bind (refreshed changed-p) (refresh-workspace-instructions loader)
          (is (eq t changed-p))
          (is (string= "sub rules v2"
                       (workspace-instruction-content
                        (second (workspace-instruction-chain-instructions refreshed))))))
        (let* ((events (sync-workspace-instructions loader log))
               (messages (session-log-model-messages log)))
          (is (= 1 (length events)))
          (is (= 1 (length (instruction-event-supersedes (first events)))))
          (is (= 2 (length messages)))
          (is (search "root rules" (message-content (first messages))))
          (is (search "sub rules v2" (message-content (second messages))))
          (is (= 1 (count-if (lambda (event)
                               (and (typep event 'instruction-event)
                                    (instruction-event-supersedes event)))
                             (session-log-events log)))))
        (delete-file nested-file)
        (let* ((events (sync-workspace-instructions loader log))
               (messages (session-log-model-messages log)))
          (is (= 1 (length events)))
          (is (search "no longer present"
                      (message-content (second messages)))))))
    (signals invalid-workspace-instructions
      (load-workspace-instruction-chain directory :filenames '("../AGENTS.md")))
    (signals invalid-workspace-instructions
      (load-workspace-instruction-chain directory :max-file-bytes 0))))

(test token-meter-budgets-pressure-and-anchors
  (let* ((budget (make-context-budget
                  :name :small
                  :context-window 100
                  :output-reserve 10
                  :pressure-threshold 0.5
                  :critical-threshold 0.8))
         (meter (make-token-meter :model "small-model" :budget budget
                                  :chars-per-token 4 :message-overhead 4))
         (short-request
           (make-completion-request
            :model "small-model"
            :messages (list (make-user-message "short"))
            :max-tokens 20))
         (long-request
           (make-completion-request
            :model "small-model"
            :messages (list (make-user-message (make-string 400 :initial-element #\a)))
            :max-tokens 20)))
    (is (> (estimate-message-tokens meter (make-user-message "hello world")) 0))
    (is (> (estimate-request-tokens meter short-request) 0))
    (is (> (estimate-request-tokens meter long-request)
           (estimate-request-tokens meter short-request)))
    (let ((pressure (token-meter-pressure meter short-request))
          (critical (token-meter-pressure meter long-request)))
      (is (member (getf pressure :level) '(:normal :elevated :critical)))
      (is (= 80 (getf pressure :available-tokens)))
      (is (eq :critical (getf critical :level)))
      (is (>= (getf critical :ratio) 0.8d0)))
    (let* ((base (estimate-request-tokens meter short-request))
           (anchor (token-meter-record-usage
                    meter short-request
                    (make-token-usage :prompt-tokens (* 2 base)
                                      :completion-tokens 3))))
      (is (not (null anchor)))
      (is (>= (getf anchor :ratio) 1.0d0))
      (is (>= (estimate-request-tokens meter short-request) base))
      (is (> (estimate-request-tokens meter short-request) base))
      (is (= 1 (length (token-meter-anchors meter))))
      (is (eq meter (token-meter-reset-anchors meter)))
      (is (= 0 (length (token-meter-anchors meter)))))
    (let ((exact-meter
            (make-token-meter
             :model "exact"
             :budget budget
             :estimator (lambda (meter text)
                          (declare (ignore meter))
                          (length text)))))
      (is (= (length "abcd") (estimate-text-tokens exact-meter "abcd"))))
    (let* ((default (make-context-budget :name :default :context-window 1000))
           (special (make-context-budget :name :special :context-window 500))
           (registry (make-context-budget-registry
                      :default-budget default
                      :budgets (list (cons "special-model" special)))))
      (is (eq special (context-budget-for-model registry "special-model")))
      (is (eq default (context-budget-for-model registry "other-model")))
      (is (= 1 (length (context-budget-entries registry))))
      (context-budget-register registry "other-model" special)
      (is (eq special (context-budget-for-model registry "other-model")))
      (let ((resolved-meter
              (make-token-meter-for-model registry "special-model")))
        (is (eq special (token-meter-budget resolved-meter))))))
  (signals invalid-context-budget (make-context-budget :context-window 0))
  (signals invalid-context-budget
    (make-context-budget :context-window 10 :output-reserve 10))
  (signals invalid-context-budget
    (make-context-budget :pressure-threshold 0.9 :critical-threshold 0.5))
  (signals invalid-token-meter (make-token-meter :model "" :budget (make-context-budget))))

(test artifacts-content-store-spill-and-persistence
  (let* ((store (make-memory-content-store))
         (artifact (content-store-attach store "hello artifact"
                                         :kind :session-reference
                                         :metadata (list :note "attached")))
         (reference (artifact-reference artifact)))
    (is (stringp (artifact-id artifact)))
    (is (string= (format nil "artifact://~A" (artifact-id artifact))
                 (artifact-locator artifact)))
    (is (string= "hello artifact" (content-store-get store artifact)))
    (is (string= "hello artifact"
                 (content-store-get store (artifact-locator artifact))))
    (is (content-store-exists-p store artifact))
    (is (eq artifact (content-store-put store "hello artifact" :kind :other)))
    (is (equal "attached" (getf (artifact-metadata artifact) :note)))
    (is (eq :session-reference (getf reference :kind)))
    (is (content-store-delete store artifact))
    (is (not (content-store-exists-p store artifact)))
    (signals artifact-not-found (content-store-get store artifact)))
  (let* ((policy (make-spill-policy :max-inline-bytes 20 :preview-bytes 8))
         (store (make-memory-content-store))
         (large (make-string 100 :initial-element #\x)))
    (multiple-value-bind (artifact observation)
        (spill-tool-output store large :policy policy :tool-id :echo :tool-call-id "c1")
      (is (typep artifact 'artifact))
      (is (search "artifact://" observation))
      (is (search "CONTENT-STORE-GET" observation))
      (is (string= large (content-store-get store artifact)))
      (is (string= large (content-store-get store (artifact-locator artifact)))))
    (multiple-value-bind (artifact observation)
        (spill-content store "small" :policy policy)
      (is (null artifact))
      (is (string= "small" observation)))
    (multiple-value-bind (artifact observation)
        (spill-content store large
                       :policy (make-spill-policy :enabled-p nil))
      (is (null artifact))
      (is (string= large observation))))
  (session-with-temp-dir (directory)
    (let* ((content-directory (merge-pathnames "artifacts/" directory))
           (store (make-file-content-store :directory content-directory))
           (artifact (content-store-put store "persisted content"
                                        :kind :tool-output
                                        :metadata (list :source :test)))
           (locator (artifact-locator artifact)))
      (is (string= "persisted content" (content-store-get store locator)))
      (let ((reopened (make-file-content-store :directory content-directory)))
        (is (content-store-exists-p reopened locator))
        (is (string= "persisted content" (content-store-get reopened locator)))
        (is (content-store-delete reopened artifact))
        (is (not (content-store-exists-p reopened locator)))
        (signals artifact-not-found
          (content-store-get reopened locator)))))
  (signals invalid-content-store
    (content-store-put (make-memory-content-store) 42)))

(test compaction-region-pruning-replay-and-determinism
  (let* ((log (context-test-rich-log))
         (events-before (session-log-events log))
         (turn1-end (find-if (lambda (event)
                               (and (typep event 'turn-end-event)
                                    (= 1 (session-event-turn event))))
                             events-before))
         (end-sequence (session-event-sequence turn1-end)))
    (is (= 8 (length (session-log-model-messages log))))
    (let* ((result (compact-region log 1 end-sequence
                                  :reason "test region"
                                  :strategy :manual
                                  :policy (make-compaction-policy)))
           (messages (session-log-model-messages log))
           (compaction-event (compaction-result-event result)))
      (is (compaction-result-compacted-p result))
      (is (eq :manual (compaction-result-strategy result)))
      (is (string= "test region" (compaction-result-reason result)))
      (is (typep compaction-event 'compaction-event))
      (is (string= "[Compacted context]"
                   (subseq (message-content (compaction-result-summary result))
                           0 (length "[Compacted context]"))))
      (is (> (session-log-length log) (length events-before)))
      (is (= (length events-before)
             (count-if (lambda (event)
                         (not (typep event 'compaction-event)))
                       (session-log-events log))))
      (is (some (lambda (event)
                  (and (typep event 'message-event)
                       (string= "old question one"
                                (message-content (message-event-message event)))))
                (session-log-events log)))
      (is (eq :system (message-role (first messages))))
      (is (search "old question one" (message-content (first messages))))
      (is (equal '("middle question" "middle answer"
                   "recent question" "recent answer")
                 (mapcar #'message-content (rest messages))))
      (let ((state (session-log-compaction-state log)))
        (is (= 1 (getf state :compaction-count)))
        (is (= 0 (getf state :pruned-tool-results)))
        (is (search "old question one" (getf state :active-summary))))
      (let* ((decoded (decode-session-log (encode-session-log log)))
             (decoded-messages (session-log-model-messages decoded)))
        (is (= (session-log-length log) (session-log-length decoded)))
        (is (equal (mapcar #'message-content messages)
                   (mapcar #'message-content decoded-messages))))
      (let* ((second-log (context-test-rich-log))
             (second-result (compact-region second-log 1 end-sequence
                                            :reason "test region"
                                            :strategy :manual
                                            :policy (make-compaction-policy))))
        (is (compaction-result-compacted-p second-result))
        (is (equal (encode-session-log log)
                   (encode-session-log second-log))))))
  ;; Tool-result pruning preserves originals and uses artifact locators.
  (let* ((log (make-session-log))
         (big (make-string 80 :initial-element #\z)))
    (flet ((add (event) (session-log-append log event)))
      (add (make-turn-start-event :turn 1))
      (add (make-tool-result-event :turn 1 :step 1 :tool-call-id "c1"
                                   :tool-name :echo :observation "one"
                                   :status :ok :outcome :completed))
      (add (make-tool-result-event :turn 1 :step 2 :tool-call-id "c2"
                                   :tool-name :echo :observation "two"
                                   :status :ok :outcome :completed))
      (add (make-tool-result-event :turn 1 :step 3 :tool-call-id "c3"
                                   :tool-name :echo :observation "three"
                                   :status :ok :outcome :completed))
      (add (make-turn-end-event :turn 1 :status :ok :stop-reason :completed)))
    (let* ((store (make-memory-content-store))
           (artifact (content-store-put store big :kind :tool-output))
           (artifact-event (artifact-to-event artifact :source-sequence 2 :turn 1 :step 1)))
      (session-log-append log artifact-event)
      (let* ((result (prune-tool-results log
                                         :policy (make-compaction-policy
                                                  :keep-recent-tool-results 1)
                                         :reason "prune old tool output"))
             (messages (session-log-model-messages log))
             (placeholder (first messages)))
        (is (compaction-result-compacted-p result))
        (is (eq :prune (compaction-result-strategy result)))
        (is (equal '(2 3) (compaction-result-pruned-sequences result)))
        (is (typep placeholder 'message))
        (is (eq :tool (message-role placeholder)))
        (is (string= "c1" (message-tool-call-id placeholder)))
        (is (search "pruned to save context" (message-content placeholder)))
        (is (search (artifact-locator artifact) (message-content placeholder)))
        (is (string= "three" (message-content (third messages))))
        (is (some (lambda (event)
                    (and (typep event 'tool-result-event)
                         (string= "one" (tool-result-event-observation event))))
                  (session-log-events log)))
        (let ((state (session-log-compaction-state log)))
          (is (= 1 (getf state :compaction-count)))
          (is (= 2 (getf state :pruned-tool-results))))
        (signals invalid-session-log
          (session-log-append log
                              (make-compaction-event
                               :strategy :prune :reason "bad"
                               :pruned-sequences (list 1))))
        (signals invalid-session-event
          (make-compaction-event
           :strategy :prune :reason "bad duplicate"
           :pruned-sequences '(1 1)))))))

(test compact-if-needed-under-token-pressure
  (let* ((log (context-test-long-log))
         (budget (make-context-budget
                  :context-window 1000
                  :output-reserve 0
                  :pressure-threshold 0.2
                  :critical-threshold 0.8))
         (meter (make-token-meter :model "small" :budget budget))
         (request (make-completion-request
                   :model "small"
                   :messages (session-log-model-messages log)))
         (before (token-meter-pressure meter request))
         (policy (make-compaction-policy
                  :keep-recent-turns 1
                  :prune-tool-results-p t)))
    (is (not (eq :normal (getf before :level))))
    (let* ((result (compact-if-needed log meter request
                                      :policy policy :reason "pressure test"))
           (after-request (request-with-log-messages request log))
           (after (token-meter-pressure meter after-request))
           (messages (completion-request-messages after-request)))
      (is (compaction-result-compacted-p result))
      (is (< (or (compaction-result-tokens-after result) 999999)
             (compaction-result-tokens-before result)))
      (is (search "[Compacted context]" (message-content (first messages))))
      (is (< (length messages) (length (completion-request-messages request))))
      (is (>= (getf after :ratio) 0.0d0))
      (is (member (compaction-result-strategy result) '(:region :prune)))
      (is (>= (getf (session-log-compaction-state log) :compaction-count) 1))
      (let ((second (compact-if-needed log meter after-request :policy policy)))
        (is (not (compaction-result-compacted-p second)))
        (is (= (length messages)
               (length (completion-request-messages after-request)))))))
  (let* ((log (make-session-log))
         (budget (make-context-budget :context-window 10000))
         (meter (make-token-meter :model "large" :budget budget))
         (request (make-completion-request
                   :model "large"
                   :messages (list (make-user-message "short")))))
    (let ((result (compact-if-needed log meter request)))
      (is (not (compaction-result-compacted-p result)))
      (is (= 0 (session-log-length log))))))

(test context-overflow-classification-and-governor-recovery
  (is (context-overflow-condition-p
       (make-provider-error :context-overflow :fake :message "too long")))
  (is (context-overflow-condition-p (map-provider-status :fake 413)))
  (is (context-overflow-condition-p
       (make-provider-error :invalid-request :fake
                            :message "Maximum context length exceeded")))
  (is (eq :provider-context-overflow
          (context-overflow-kind
           (make-provider-error :context-overflow :fake))))
  (is (eq :status-413
          (context-overflow-kind (map-provider-status :fake 413))))
  (is (eq :message-pattern
          (context-overflow-kind
           (make-provider-error :invalid-request :fake
                                :message "context_length_exceeded"))))
  (is (not (context-overflow-condition-p
            (make-provider-error :timeout :fake :message "timed out"))))
  (is (null (context-overflow-kind (make-condition 'simple-error))))
  ;; Reuse the rich log directly as the agent's durable history.
  (let* ((history (context-test-rich-log))
           (messages (session-log-model-messages history))
           (provider (make-fake-provider
                      :id :fake
                      :responses (list (list :kind :context-overflow
                                             :message "context length exceeded")
                                       "recovered")))
           (context (context-test-provider-context provider))
           (budget (make-context-budget
                    :context-window 100000
                    :output-reserve 0
                    :pressure-threshold 0.95
                    :critical-threshold 0.99))
           (meter (make-token-meter :model "test-model" :budget budget))
           (governor (make-standalone-context-governor
                      :token-meter meter
                      :compaction-policy (make-compaction-policy
                                          :keep-recent-turns 1
                                          :keep-recent-tool-results 1)))
           (conversation (make-conversation :messages messages))
           (agent (make-standalone-agent
                   :context context
                   :provider-id :fake
                   :model "test-model"
                   :conversation conversation
                   :event-log history
                   :context-controller governor
                   :max-context-recoveries 1
                   :max-turns 2))
           (result (run-agent agent)))
      (is (eq :completed (agent-run-result-stop-reason result)))
      (is (= 2 (length (fake-provider-calls provider))))
      (let* ((calls (fake-provider-calls provider))
             (second-request (getf (second calls) :request))
             (second-messages (completion-request-messages second-request))
             (compaction-events
               (remove-if-not (lambda (event)
                                (typep event 'compaction-event))
                              (session-log-events history)))
             (retry-events
               (remove-if-not (lambda (event)
                                (typep event 'retry-event))
                              (session-log-events history))))
        (is (string= "[Compacted context]"
                     (subseq (message-content (first second-messages))
                             0 (length "[Compacted context]"))))
        (is (= 1 (length compaction-events)))
        (is (eq :overflow (compaction-event-strategy (first compaction-events))))
        (is (some (lambda (event) (zerop (retry-event-delay event))) retry-events))
        (is (string= "recovered"
                     (message-content
                      (agent-run-result-final-message result)))))))

(test context-governor-manual-compaction-uses-valid-log-boundaries
  (let* ((history (context-test-rich-log))
         (provider (make-fake-provider :id :fake :responses nil))
         (context (context-test-provider-context provider))
         (meter (make-token-meter
                 :model "test-model"
                 :budget (make-context-budget :context-window 100000)))
         (governor (make-standalone-context-governor
                    :token-meter meter
                    :compaction-policy (make-compaction-policy
                                        :keep-recent-turns 0
                                        :keep-recent-events 1)))
         (agent (make-standalone-agent
                 :context context
                 :provider-id :fake
                 :model "test-model"
                 :conversation (make-conversation :messages '())
                 :event-log history
                 :context-controller governor)))
    (let ((result (agent-compact-context governor agent :reason "manual")))
      (is (getf result :compacted-p))
      (is (string= "manual" (getf result :reason)))
      (is (typep (find-if (lambda (event)
                            (typep event 'compaction-event))
                          (session-log-events history))
                 'compaction-event))
      (is (eq :compaction (agent-runtime-event-type
                           (car (last (session-log-events history)))))))))

(test tool-output-spill-and-artifact-persistence-across-agent
  (session-with-temp-dir (directory)
    (let* ((store-dir (merge-pathnames "content/" directory))
           (content-store (make-file-content-store :directory store-dir))
           (backend (make-file-session-backend :directory directory))
           (definition (context-test-echo-definition))
           (large-output (make-string 120 :initial-element #\q))
           (provider (make-fake-provider
                      :id :fake
                      :responses (list (list :tool-calls
                                             (list (list :id "c1" :name :echo
                                                         :arguments (list :text "hi"))))
                                       "done")))
           (context (context-test-provider-context provider))
           (meter (make-token-meter
                   :model "test-model"
                   :budget (make-context-budget :context-window 100000)))
           (governor (make-standalone-context-governor
                      :token-meter meter
                      :spill-policy (make-spill-policy
                                     :max-inline-bytes 30
                                     :preview-bytes 8)
                      :content-store content-store))
           (executor
             (make-standalone-tool-executor
              :handlers (list :echo
                              (lambda (arguments execution-context)
                                (declare (ignore arguments execution-context))
                                large-output))
              :permissions (list (make-tool-permission :tool-id :echo))))
           (agent (make-standalone-agent
                   :context context
                   :provider-id :fake
                   :model "test-model"
                   :conversation (make-conversation
                                  :system-prompt "sys"
                                  :messages (list (make-user-message "go")))
                   :tool-registry (make-tool-registry :definitions (list definition))
                   :tool-executor executor
                   :context-controller governor)))
      (is (eq :completed (agent-run-result-stop-reason (run-agent agent))))
      (let* ((events (session-log-events (agent-event-log agent)))
             (tool-result (find-if (lambda (event)
                                     (typep event 'tool-result-event))
                                   events))
             (artifact-event (find-if (lambda (event)
                                        (typep event 'artifact-event))
                                      events))
             (observation (tool-result-event-observation tool-result)))
        (is (typep tool-result 'tool-result-event))
        (is (typep artifact-event 'artifact-event))
        (is (search "artifact://" observation))
        (is (= (session-event-sequence tool-result)
               (artifact-event-source-sequence artifact-event)))
        (is (equal (artifact-event-artifact-id artifact-event)
                   (artifact-id (content-store-put content-store large-output))))
        (is (string= large-output
                     (content-store-get content-store
                                        (artifact-event-locator artifact-event))))
        (let ((handle (open-session-handle backend "spilled-1" :mode :write)))
          (session-handle-append-events handle events)
          (session-handle-flush handle)
          (session-handle-close handle))
        (let ((reader (open-session-handle backend "spilled-1" :mode :read)))
          (let* ((replayed-events (session-log-events (session-handle-log reader)))
                 (replayed-artifact
                   (find-if (lambda (event)
                              (typep event 'artifact-event))
                            replayed-events))
                 (replayed-messages (session-log-model-messages
                                     (session-handle-log reader))))
            (is (typep replayed-artifact 'artifact-event))
            (is (string= (artifact-event-locator artifact-event)
                         (artifact-event-locator replayed-artifact)))
            (is (some (lambda (message)
                        (and (eq :tool (message-role message))
                             (search (artifact-event-locator artifact-event)
                                     (message-content message))))
                      replayed-messages))
            (session-handle-close reader)))
        (let ((reopened-store (make-file-content-store :directory store-dir)))
          (is (string= large-output
                       (content-store-get
                        reopened-store
                        (artifact-event-locator artifact-event)))))))))

(test context-event-log-protocol-delegates-to-session-log
  (let* ((log (make-session-log))
         (message (make-user-message "hello"))
         (event (make-message-event :message message :turn 1 :step 1)))
    (is (typep log 'agent-runtime-log))
    (is (eq event (agent-runtime-log-append log event)))
    (is (= 1 (agent-runtime-log-length log)))
    (is (not (agent-runtime-log-frozen-p log)))
    (is (equal (list event) (agent-runtime-log-events log)))
    (is (equal (list message) (agent-runtime-log-model-messages log)))
    (is (= 1 (agent-runtime-event-sequence event)))
    (is (eq message (agent-runtime-event-message event)))))
