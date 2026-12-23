(in-package #:ailh-tests)

(in-suite :ailh-session-m9)

(defun m9-read-file-string (pathname)
  (with-open-file (stream pathname :direction :input :external-format :utf-8)
    (let ((contents (make-string (file-length stream))))
      (let ((count (read-sequence contents stream)))
        (subseq contents 0 count)))))

(defun m9-append-file-string (pathname text)
  (with-open-file (stream pathname
                          :direction :output
                          :if-exists :append
                          :if-does-not-exist :create
                          :external-format :utf-8)
    (write-string text stream))
  pathname)

(defun m9-file-bytes (pathname)
  (with-open-file (stream pathname :direction :input
                          :element-type '(unsigned-byte 8))
    (let ((contents (make-array (file-length stream)
                                :element-type '(unsigned-byte 8))))
      (let ((count (read-sequence contents stream)))
        (subseq contents 0 count)))))

(defclass m9-checkpoint-probe-provider (llm-provider)
  ((inner :initarg :inner :reader m9-probe-inner)
   (events :initarg :events :reader m9-probe-events)
   (backend :initarg :backend :reader m9-probe-backend)
   (handle :initarg :handle :reader m9-probe-handle)))

(defmethod provider-complete ((provider m9-checkpoint-probe-provider) request)
  (let ((handle (m9-probe-handle provider)))
    (vector-push-extend
     (list :provider
           (session-backend-sync-count (m9-probe-backend provider))
           (session-handle-flushed-sequence handle)
           (session-log-length (session-handle-log handle)))
     (m9-probe-events provider)))
  (provider-complete (m9-probe-inner provider) request))

(defun m9-sample-events ()
  (let* ((definition (event-test-echo-definition))
         (call (make-tool-call :id "c1" :name :echo :arguments (list :text "needle")))
         (failure-call (make-tool-call :id "c2" :name :explode :arguments (list :value 1)))
         (usage (make-token-usage :prompt-tokens 10 :completion-tokens 5))
         (response
           (make-completion-response
            :message (make-assistant-message "used tools")
            :model "test-model"
            :usage usage))
         (condition (make-condition 'simple-error :format-control "boom")))
    (list
     (make-turn-start-event :turn 1)
     (make-message-event :message (make-user-message "find needle")
                         :delivery :normal :turn 1)
     (make-step-start-event :turn 1 :step 1 :kind :model
                            :request (make-completion-request
                                      :model "test-model"
                                      :messages (list (make-user-message "find needle"))
                                      :tools (list definition)))
     (make-tool-schema-snapshot-event :turn 1 :step 1
                                      :definitions (list definition))
     (make-assistant-attempt-start-event :turn 1 :step 1 :attempt 1)
     (make-assistant-attempt-end-event :turn 1 :step 1 :attempt 1
                                       :status :ok :response response)
     (make-message-event :message (make-assistant-message "used tools")
                         :delivery :normal :turn 1 :step 1)
     (make-step-end-event :turn 1 :step 1 :kind :model :status :ok)
     (make-step-start-event :turn 1 :step 2 :kind :tool)
     (make-tool-call-event :turn 1 :step 2 :tool-call call)
     (make-tool-intent-event :turn 1 :step 2 :tool-call-id "c1" :tool-id :echo
                             :arguments (list :text "needle"))
     (make-tool-result-event :turn 1 :step 2 :tool-call-id "c1" :tool-name :echo
                             :observation "echo:needle" :status :ok
                             :outcome :completed)
     (make-step-end-event :turn 1 :step 2 :kind :tool :status :ok)
     (make-step-start-event :turn 1 :step 3 :kind :tool)
     (make-tool-call-event :turn 1 :step 3 :tool-call failure-call)
     (make-tool-intent-event :turn 1 :step 3 :tool-call-id "c2" :tool-id :explode
                             :arguments (list :value 1))
     (make-tool-result-event :turn 1 :step 3 :tool-call-id "c2" :tool-name :explode
                             :observation "Tool error: boom" :status :error
                             :outcome :error :condition condition)
     (make-step-end-event :turn 1 :step 3 :kind :tool :status :error
                          :condition condition)
     (make-turn-end-event :turn 1 :status :ok :stop-reason :completed))))

(defun m9-run-tool-agent (&key (provider-id :fake))
  (let* ((definition (event-test-echo-definition))
         (provider
           (make-fake-provider
            :id provider-id
            :responses (list (list :tool-calls
                                   (list (list :id "c1" :name :echo
                                               :arguments (list :text "hi"))))
                             "done")))
         (context (event-test-provider-context provider))
         (agent (make-agent :context context
                            :provider-id provider-id
                            :model "test-model"
                            :system-prompt "sys"
                            :tool-registry (make-tool-registry
                                            :definitions (list definition))
                            :tool-executor (event-test-echo-executor))))
    (conversation-append-message (agent-conversation agent)
                                 (make-user-message "go"))
    agent))

(test memory-handle-lifecycle-writer-lock-and-batching
  (let* ((backend (make-memory-session-backend))
         (handle (open-session-handle
                  backend "mem-1" :mode :write
                  :metadata (list :project :alpha)
                  :max-pending-events 2 :auto-flush t)))
    (is (session-handle-writable-p handle))
    (is (string= "mem-1" (session-handle-id handle)))
    (is (equal '(:project :alpha) (session-handle-metadata handle)))
    (is (= 0 (session-handle-pending-count handle)))
    (signals session-write-locked
      (open-session-handle backend "mem-1" :mode :write))
    (let ((reader (open-session-handle backend "mem-1" :mode :read)))
      (is (not (session-handle-writable-p reader)))
      (is (= 0 (session-log-length (session-handle-log reader))))
      (signals session-not-writable
        (session-handle-append-event reader (make-turn-start-event :turn 1)))
      (is (eq reader (session-handle-close reader))))
    (let ((e1 (make-turn-start-event :turn 1))
          (e2 (make-message-event :message (make-user-message "hi")
                                  :delivery :normal :turn 1))
          (e3 (make-turn-end-event :turn 1 :stop-reason :completed)))
      (is (eq e1 (session-handle-append-event handle e1)))
      (is (= 1 (session-handle-pending-count handle)))
      (is (= 0 (session-handle-flush-count handle)))
      (session-handle-append-event handle e2)
      (is (= 1 (session-handle-flush-count handle)))
      (is (= 2 (session-handle-flushed-sequence handle)))
      (is (= 0 (session-handle-pending-count handle)))
      (session-handle-append-event handle e3)
      (session-handle-flush handle)
      (is (= 2 (session-handle-flush-count handle)))
      (is (= 3 (session-handle-flushed-sequence handle)))
      (is (= 2 (session-backend-append-count backend)))
      (is (= 2 (session-backend-sync-count backend)))
      (let ((reader (open-session-handle backend "mem-1" :mode :read)))
        (is (= 3 (session-log-length (session-handle-log reader))))
        (is (eq e2 (session-handle-read-event-at reader 2)))
        (is (null (session-handle-read-event-at reader 99)))
        (is (equal (list e2 e3)
                   (session-handle-read-events reader :from 2 :to 3)))
        (is (equal (list e2 e3)
                   (session-handle-read-events reader :after 1 :limit 2)))
        (signals invalid-session-query
          (session-handle-read-events reader :from 3 :after 1))
        (signals invalid-session-query
          (session-handle-read-event-at reader 0))
        (session-handle-close reader)))
    (is (eq handle (session-handle-close handle)))
    (is (session-handle-closed-p handle))
    (is (eq handle (session-handle-close handle)))
    (signals session-handle-closed
      (session-handle-append-event handle (make-turn-start-event :turn 1)))
    (let ((second (open-session-handle backend "mem-1" :mode :write)))
      (is (= 3 (session-log-length (session-handle-log second))))
      (is (equal '(:project :alpha)
                 (session-handle-metadata second)))
      (session-handle-close second))))

(test file-backend-torn-tail-truncation-and-crash-recovery
  (session-with-temp-dir (directory)
    (let* ((backend (make-file-session-backend :directory directory))
           (handle (open-session-handle backend "crash-1" :mode :write
                                        :metadata (list :note "crash"))))
      (let* ((call (make-tool-call :id "c1" :name :echo
                                   :arguments (list :text "hi")))
             (events
               (list
                (make-turn-start-event :turn 1)
                (make-message-event :message (make-user-message "go")
                                    :delivery :normal :turn 1)
                (make-step-start-event :turn 1 :step 1 :kind :model
                                       :request (make-completion-request
                                                 :model "m"
                                                 :messages (list (make-user-message "go"))))
                (make-step-start-event :turn 1 :step 2 :kind :tool)
                (make-tool-call-event :turn 1 :step 2 :tool-call call)
                (make-tool-intent-event :turn 1 :step 2 :tool-call-id "c1"
                                        :tool-id :echo
                                        :arguments (list :text "hi")))))
        (session-handle-append-events handle events)
        (session-handle-flush handle))
      (session-handle-close handle)
      (let ((journal (merge-pathnames "crash-1/journal.sexp" directory)))
        (is (probe-file journal))
        (m9-append-file-string journal "GARBAGE-TORN-TAIL\n")
        (let ((sync-before (session-backend-sync-count backend))
              (reopened (open-session-handle backend "crash-1" :mode :write
                                             :recover t)))
          (is (session-handle-torn-tail-p reopened))
          (is (session-handle-recovered-p reopened))
          (is (> (session-backend-sync-count backend) sync-before))
          (let* ((events (session-log-events (session-handle-log reopened)))
                 (unknown-result
                   (find-if (lambda (event)
                              (and (typep event 'tool-result-event)
                                   (eq :unknown (tool-result-event-status event))))
                            events))
                 (closers (remove-if-not (lambda (event)
                                           (typep event 'closer-event))
                                         events)))
            (is (typep unknown-result 'tool-result-event))
            (is (eq :unknown (tool-result-event-outcome unknown-result)))
            (is (search "unknown"
                        (string-downcase
                         (tool-result-event-observation unknown-result))))
            (is (some (lambda (event)
                        (eq :tool (closer-event-target event)))
                      closers))
            (is (some (lambda (event)
                        (eq :step (closer-event-target event)))
                      closers))
            (is (some (lambda (event)
                        (eq :turn (closer-event-target event)))
                      closers))
            (is (null (search "GARBAGE-TORN-TAIL" (m9-read-file-string journal))))
            (is (eq reopened (session-handle-close reopened)))))))
    (let* ((backend (make-file-session-backend :directory directory))
           (handle (open-session-handle backend "torn-only" :mode :write
                                        :metadata (list :note "torn"))))
      (session-handle-append-event handle (make-turn-start-event :turn 1))
      (session-handle-append-event handle
                                   (make-turn-end-event :turn 1
                                                        :stop-reason :completed))
      (session-handle-flush handle)
      (session-handle-close handle)
      (let ((journal (merge-pathnames "torn-only/journal.sexp" directory)))
        (m9-append-file-string journal "GARBAGE-TORN-TAIL\n"))
      (let ((reopened (open-session-handle backend "torn-only" :mode :write
                                           :recover nil)))
        (is (session-handle-torn-tail-p reopened))
        (is (not (session-handle-recovered-p reopened)))
        (is (= 2 (session-log-length (session-handle-log reopened))))
        (is (null (search "GARBAGE-TORN-TAIL"
                          (m9-read-file-string
                           (merge-pathnames "torn-only/journal.sexp" directory)))))
        (session-handle-close reopened)))))

(test file-backend-materialization-and-immutable-generations
  (session-with-temp-dir (directory)
    (let* ((backend (make-file-session-backend :directory directory))
           (handle (open-session-handle backend "gen-1" :mode :write
                                        :metadata (list :version 1)))
           (gen1-path (merge-pathnames "gen-1/gen1.sexp" directory)))
      (is (probe-file gen1-path))
      (let ((gen1-before (m9-file-bytes gen1-path)))
        (session-handle-append-event handle (make-turn-start-event :turn 1))
        (session-handle-append-event
         handle
         (make-message-event :message (make-user-message "one")
                             :delivery :normal :turn 1))
        (session-handle-flush handle)
        (is (equalp gen1-before (m9-file-bytes gen1-path)))
        (is (probe-file (merge-pathnames "gen-1/journal.sexp" directory)))
        (session-handle-materialize handle :metadata (list :version 2))
        (is (= 2 (session-handle-generation handle)))
        (is (equal '(:version 2) (session-handle-metadata handle)))
        (let ((gen2-path (merge-pathnames "gen-1/gen2.sexp" directory)))
          (is (probe-file gen2-path))
          (is (equalp gen1-before (m9-file-bytes gen1-path)))
          (let ((gen2-before (m9-file-bytes gen2-path)))
            (session-handle-append-event
             handle
             (make-turn-end-event :turn 1 :stop-reason :completed))
            (session-handle-flush handle)
            (is (equalp gen2-before (m9-file-bytes gen2-path)))
            (session-handle-close handle)
            (let ((reader (open-session-handle backend "gen-1" :mode :read)))
              (is (= 3 (session-log-length (session-handle-log reader))))
              (is (= 2 (session-handle-generation reader)))
              (is (equal '(:version 2) (session-handle-metadata reader)))
              (session-handle-close reader)))))
      (is (null (directory (merge-pathnames "gen-1/.*.tmp" directory)))))))

(test checkpoint-ordering-before-model-and-tool-side-effect
  (session-with-temp-dir (directory)
    (let* ((backend (make-file-session-backend :directory directory))
           (handle (open-session-handle backend "checkpoint-1" :mode :write
                                        :metadata (list :kind :checkpoint)))
           (order (make-array 0 :adjustable t :fill-pointer 0))
           (definition (event-test-echo-definition))
           (checkpoint-function
             (lambda (info)
               (vector-push-extend
                (list :checkpoint (getf info :reason)
                      (session-backend-sync-count backend))
                order)
               (session-handle-checkpoint handle (getf info :reason) :info info)
               (vector-push-extend
                (list :after-checkpoint (getf info :reason)
                      (session-handle-flushed-sequence handle)
                      (session-log-length (session-handle-log handle)))
                order)))
           (handler
             (lambda (arguments execution-context)
               (declare (ignore execution-context))
               (let* ((log (session-handle-log handle))
                      (events (session-log-events log))
                      (intent-p (some (lambda (event)
                                        (typep event 'tool-intent-event))
                                      events)))
                 (vector-push-extend
                  (list :handler
                        (session-backend-sync-count backend)
                        (session-handle-flushed-sequence handle)
                        (session-log-length log)
                        intent-p)
                  order))
               (format nil "echo:~A" (getf arguments :text))))
           (executor
             (make-tool-executor
              :handlers (list :echo handler)
              :permissions (list (make-tool-permission :tool-id :echo))))
           (inner
             (make-fake-provider
              :id :fake
              :responses (list (list :tool-calls
                                     (list (list :id "c1" :name :echo
                                                 :arguments (list :text "hi"))))
                               "done")))
           (provider
             (make-instance 'm9-checkpoint-probe-provider
                            :id :fake
                            :inner inner
                            :events order
                            :backend backend
                            :handle handle))
           (context (event-test-provider-context provider))
           (agent (make-agent
                   :context context
                   :provider-id :fake
                   :model "test-model"
                   :conversation (make-conversation
                                  :system-prompt "sys"
                                  :messages (list (make-user-message "go")))
                   :event-log (session-handle-log handle)
                   :checkpoint-function checkpoint-function
                   :tool-registry (make-tool-registry
                                   :definitions (list definition))
                   :tool-executor executor))
           (result (run-agent agent))
           (ordered (coerce order 'list)))
      (is (eq :completed (agent-run-result-stop-reason result)))
      (labels ((first-index (predicate)
                 (position-if predicate ordered))
               (checkpoint-index (reason)
                 (first-index
                  (lambda (entry)
                    (and (eq :checkpoint (first entry))
                         (eq reason (second entry))))))
               (after-index (reason)
                 (first-index
                  (lambda (entry)
                    (and (eq :after-checkpoint (first entry))
                         (eq reason (second entry)))))))
        (let ((model-checkpoint (checkpoint-index :model-request))
              (model-flushed (after-index :model-request))
              (provider-call (first-index (lambda (entry) (eq :provider (first entry)))))
              (tool-checkpoint (checkpoint-index :tool-side-effect))
              (tool-flushed (after-index :tool-side-effect))
              (handler-call (first-index (lambda (entry) (eq :handler (first entry))))))
          (is (< model-checkpoint model-flushed provider-call))
          (is (< provider-call tool-checkpoint tool-flushed handler-call))
          (let* ((provider-entry (nth provider-call ordered))
                 (handler-entry (nth handler-call ordered))
                 (model-entry (nth model-flushed ordered))
                 (tool-entry (nth tool-flushed ordered)))
            (is (> (third model-entry) 0))
            (is (= (third model-entry) (fourth model-entry)))
            (is (= (third provider-entry) (fourth provider-entry)))
            (is (> (third handler-entry) 0))
            (is (= (third handler-entry) (fourth handler-entry)))
            (is (eq t (fifth handler-entry)))
            (is (> (third tool-entry) 0))
            (is (= (third tool-entry) (fourth tool-entry))))))
      (is (>= (session-handle-checkpoint-count handle) 3))
      (is (eq handle (session-handle-close handle)))
      (let ((reader (open-session-handle backend "checkpoint-1" :mode :read)))
        (is (= (length (session-log-events (session-handle-log reader)))
               (length (session-log-events (session-handle-log handle)))))
        (is (some (lambda (event) (typep event 'tool-intent-event))
                  (session-log-events (session-handle-log reader))))
        (session-handle-close reader)))))

(test migration-snapshot-to-generation-and-legacy-file-import
  (let* ((agent (m9-run-tool-agent)))
    (run-agent agent)
    (let* ((session (session-from-agent "legacy-v1" agent
                                        :metadata (list :kind :legacy)))
           (v1-form (encode-session-snapshot session))
           (v2-form (migrate-session-data v1-form))
           (generation (decode-session-generation v2-form))
           (log (session-generation-log generation))
           (messages (session-log-model-messages log))
           (steps (agent-trace-steps (session-log-project-trace log))))
      (is (and (eq :ailisp-harness-session (first v1-form))
               (eql 1 (getf (rest v1-form) :version))))
      (is (eql 2 (getf (rest v2-form) :version)))
      (is (string= "legacy-v1" (session-generation-id generation)))
      (is (equal '(:kind :legacy) (session-generation-metadata generation)))
      (is (= (session-message-count session) (length messages)))
      (is (equal (mapcar #'message-role (session-messages session))
                 (mapcar #'message-role messages)))
      (is (equal (mapcar #'message-content (session-messages session))
                 (mapcar #'message-content messages)))
      (is (= (session-step-count session) (length steps)))
      (is (equal (mapcar #'agent-step-kind (session-steps session))
                 (mapcar #'agent-step-kind steps)))
      (is (equal (mapcar #'agent-step-status (session-steps session))
                 (mapcar #'agent-step-status steps)))
      (is (equal (mapcar #'agent-step-turn (session-steps session))
                 (mapcar #'agent-step-turn steps)))
      (is (equal (mapcar #'tool-step-result
                         (remove-if-not (lambda (step) (typep step 'tool-step))
                                        (session-steps session)))
                 (mapcar #'tool-step-result
                         (remove-if-not (lambda (step) (typep step 'tool-step))
                                        steps))))
      (is (equal v2-form (migrate-session-data v2-form)))
      (signals unsupported-session-version
        (migrate-session-data v1-form :target-version 3))
      (signals invalid-session-migration
        (migrate-session-data '(:ailisp-harness-session :version 0)))))
  (session-with-temp-dir (directory)
    (let* ((agent (m9-run-tool-agent))
           (session (progn (run-agent agent)
                           (session-from-agent "legacy-file" agent
                                               :metadata (list :kind :legacy)))))
      ;; Write an explicit legacy v1 snapshot file to verify compatibility.
      (with-open-file (stream (merge-pathnames "legacy-file.sexp" directory)
                              :direction :output
                              :if-exists :supersede
                              :if-does-not-exist :create
                              :external-format :utf-8)
        (let ((*print-readably* t))
          (prin1 (encode-session-snapshot session) stream)
          (terpri stream)))
      (is (probe-file (merge-pathnames "legacy-file.sexp" directory)))
      ;; Compatibility file stores can load legacy snapshot files directly.
      (let* ((compat-store (make-file-session-store :directory directory))
             (loaded (session-store-load compat-store "legacy-file")))
        (is (string= "legacy-file" (session-id loaded)))
        (is (equal (mapcar #'message-content (session-messages session))
                   (mapcar #'message-content (session-messages loaded))))
        ;; Saving replaces the legacy snapshot with generation storage.
        (session-store-save compat-store loaded)
        (is (not (probe-file (merge-pathnames "legacy-file.sexp" directory))))
        (is (probe-file (merge-pathnames "legacy-file/gen1.sexp" directory))))
      ;; File backends still import legacy snapshots on write open.
      (let* ((backend (make-file-session-backend :directory directory))
             (handle (open-session-handle backend "legacy-file" :mode :write)))
        (is (>= (session-handle-generation handle) 1))
        (let* ((log (session-handle-log handle))
               (messages (session-log-model-messages log)))
          (is (= (session-message-count session) (length messages)))
          (is (equal (mapcar #'message-content (session-messages session))
                     (mapcar #'message-content messages)))
          (is (member "legacy-file" (session-backend-ids backend)
                      :test #'string=)))
        (session-handle-close handle))
      (let ((handle (open-session-handle
                     (make-file-session-backend :directory directory)
                     "legacy-file" :mode :read)))
        (is (= (session-message-count session)
               (length (session-log-model-messages (session-handle-log handle)))))
        (session-handle-close handle)))
    (let* ((backend (make-memory-session-backend))
           (agent (m9-run-tool-agent)))
      (run-agent agent)
      (let ((session (session-from-agent "imported" agent)))
        (is (string= "imported"
                     (session-backend-import-session backend session)))
        (signals session-already-exists
          (session-backend-import-session backend session))
        (is (string= "imported"
                     (session-backend-import-session backend session
                                                     :overwrite t)))
        (let ((handle (open-session-handle backend "imported" :mode :read)))
          (is (= (session-message-count session)
                 (length (session-log-model-messages
                          (session-handle-log handle)))))
          (is (= (session-step-count session)
                 (length (agent-trace-steps
                          (session-log-project-trace
                           (session-handle-log handle))))))
          (session-handle-close handle))))))

(test projections-tool-token-compaction
  (let* ((log (make-session-log :events (m9-sample-events)))
         (tool-usage (session-log-tool-usage log))
         (by-tool (getf tool-usage :by-tool))
         (echo (find :echo by-tool :key (lambda (entry) (getf entry :tool-id))))
         (explode (find :explode by-tool :key (lambda (entry) (getf entry :tool-id))))
         (token-usage (session-log-token-usage log))
         (compaction-metadata
           (list +compaction-state-metadata-key+
                 (list :compaction-count 2
                       :pruned-tool-results 1
                       :active-summary "summary")))
         (projection (project-session-log log :metadata compaction-metadata)))
    (is (eq log (session-log-validate log)))
    (is (= 2 (getf tool-usage :total-calls)))
    (is (= 2 (getf tool-usage :total-results)))
    (is (= 0 (getf tool-usage :unresolved)))
    (is (= 1 (getf echo :calls)))
    (is (= 1 (getf echo :ok)))
    (is (= 1 (getf explode :calls)))
    (is (= 1 (getf explode :error)))
    (is (equal 10 (getf token-usage :prompt-tokens)))
    (is (equal 5 (getf token-usage :completion-tokens)))
    (is (equal 15 (getf token-usage :total-tokens)))
    (is (= 1 (getf token-usage :responses-with-usage)))
    (is (= 0 (getf token-usage :responses-without-usage)))
    (let ((default-state (session-log-compaction-state log)))
      (is (null (getf default-state :active-summary)))
      (is (= 0 (getf default-state :compaction-count)))
      (is (= 0 (getf default-state :pruned-tool-results))))
    (let ((state (getf projection :compaction-state)))
      (is (string= "summary" (getf state :active-summary)))
      (is (= 2 (getf state :compaction-count)))
      (is (= 1 (getf state :pruned-tool-results))))
    (is (= 4 (getf projection :message-count)))
    (is (= 3 (getf projection :trace-length)))
    (is (equal '(:user :assistant :tool :tool)
               (mapcar #'message-role (getf projection :messages))))
    (is (equal '(:model-call :tool-call :tool-call)
               (mapcar #'agent-step-kind (getf projection :trace)))))
  (let* ((backend (make-memory-session-backend))
         (handle (open-session-handle
                  backend "projection-1" :mode :write
                  :metadata (list +compaction-state-metadata-key+
                                  (list :compaction-count 1)))))
    (session-handle-append-events handle (m9-sample-events))
    (session-handle-flush handle)
    (let ((projection (project-session-handle handle))
          (lean (project-session-handle handle
                                        :include-messages nil
                                        :include-trace nil)))
      (is (= 2 (getf (getf projection :tool-usage) :total-calls)))
      (is (= 15 (getf (getf projection :token-usage) :total-tokens)))
      (is (= 1 (getf (getf projection :compaction-state) :compaction-count)))
      (is (null (getf lean :messages)))
      (is (null (getf lean :trace)))
      (is (= 4 (getf lean :message-count))))
    (session-handle-close handle)))

(test session-query-search-and-fork-balancing
  (session-with-temp-dir (directory)
    (let ((backend (make-file-session-backend :directory directory)))
      (let ((handle (open-session-handle
                     backend "sess-a" :mode :write
                     :metadata (list :project :alpha :kind :test))))
        (session-handle-append-events handle (m9-sample-events))
        (session-handle-flush handle)
        (session-handle-close handle))
      (let ((handle (open-session-handle
                     backend "sess-b" :mode :write
                     :metadata (list :project :beta :kind :test))))
        (session-handle-append-event
         handle
         (make-message-event :message (make-user-message "beta needle")
                             :delivery :normal))
        (session-handle-flush handle)
        (session-handle-close handle))
      (let* ((alpha (session-backend-query backend
                                           :metadata (list :project :alpha)))
             (exact (session-backend-query backend :id "sess-b"))
             (limited (session-backend-query backend :limit 1))
             (none (session-backend-query backend
                                          :metadata (list :project :missing))))
        (is (= 1 (length alpha)))
        (is (string= "sess-a" (getf (first alpha) :id)))
        (is (equal '(:project :alpha :kind :test)
                   (getf (first alpha) :metadata)))
        (is (= 1 (length exact)))
        (is (string= "sess-b" (getf (first exact) :id)))
        (is (= 1 (length limited)))
        (is (string= "sess-a" (getf (first limited) :id)))
        (is (null none))
        (signals invalid-session-query
          (session-backend-query backend :limit -1)))
      (let ((reader (open-session-handle backend "sess-a" :mode :read)))
        (let ((matches (session-handle-search reader "needle"))
              (insensitive (session-handle-search reader "NEEDLE"))
              (case-sensitive (session-handle-search reader "NEEDLE"
                                                     :case-sensitive t))
              (limited (session-handle-search reader "needle" :limit 1)))
          (is (> (length matches) 0))
          (is (= (length matches) (length insensitive)))
          (is (some (lambda (match) (eq :message (getf match :type))) matches))
          (is (some (lambda (match) (eq :tool-result (getf match :type))) matches))
          (is (null case-sensitive))
          (is (= 1 (length limited)))
          (is (equal (getf (first limited) :sequence)
                     (getf (first matches) :sequence))))
        (let ((slice (session-handle-read-events reader :from 2 :to 4))
              (tail (session-handle-read-events reader :after 4 :limit 2)))
          (is (equal '(2 3 4)
                     (mapcar #'session-event-sequence slice)))
          (is (equal '(5 6)
                     (mapcar #'session-event-sequence tail)))
          (is (typep (session-handle-read-event-at reader 1)
                     'turn-start-event)))
        (session-handle-close reader))
      (let ((source (open-session-handle
                     backend "fork-src" :mode :write
                     :metadata (list :project :alpha)
                     :recover nil)))
        (let ((call (make-tool-call :id "c1" :name :echo
                                    :arguments (list :text "source"))))
          (session-handle-append-events
           source
           (list (make-turn-start-event :turn 1)
                 (make-message-event :message (make-user-message "source")
                                     :delivery :normal :turn 1)
                 (make-step-start-event :turn 1 :step 1 :kind :tool)
                 (make-tool-call-event :turn 1 :step 1 :tool-call call))))
        (session-handle-flush source)
        (session-handle-close source))
      (let ((forked (session-fork backend "fork-src" "fork-dst"
                                  :cut-sequence 4
                                  :metadata (list :note "child"))))
        (is (session-handle-writable-p forked))
        (is (equal (list :note "child"
                         :forked-from "fork-src"
                         :fork-sequence 4)
                   (session-handle-metadata forked)))
        (is (equal (list :forked-from "fork-src" :fork-sequence 4)
                   (session-lineage forked)))
        (let* ((events (session-log-events (session-handle-log forked)))
               (unknown (find-if (lambda (event)
                                   (and (typep event 'tool-result-event)
                                        (eq :unknown
                                            (tool-result-event-status event))))
                                 events)))
          (is (typep unknown 'tool-result-event))
          (is (= 1 (count-if (lambda (event)
                               (typep event 'step-start-event))
                             events)))
          (is (= 1 (count-if (lambda (event)
                               (typep event 'step-end-event))
                             events)))
          (is (= 1 (count-if (lambda (event)
                               (typep event 'turn-start-event))
                             events)))
          (is (= 1 (count-if (lambda (event)
                               (typep event 'turn-end-event))
                             events)))
          (is (some (lambda (event)
                      (and (typep event 'closer-event)
                           (eq :turn (closer-event-target event))))
                    events))
          (is (eq (session-handle-log forked)
                    (session-log-validate (session-handle-log forked))))
        (session-handle-close forked)))
      (let ((source (open-session-handle backend "fork-src" :mode :read))
            (forked (open-session-handle backend "fork-dst" :mode :read)))
        (is (= 4 (session-log-length (session-handle-log source))))
        (is (null (some (lambda (event)
                          (typep event 'tool-result-event))
                        (session-log-events (session-handle-log source)))))
        (is (> (session-log-length (session-handle-log forked)) 4))
        (is (equal (list :forked-from "fork-src" :fork-sequence 4)
                   (session-lineage forked)))
        (session-handle-close source)
        (session-handle-close forked))
      (let ((lineage-query
              (session-backend-query backend
                                     :metadata (list :forked-from "fork-src"))))
        (is (= 1 (length lineage-query)))
        (is (string= "fork-dst" (getf (first lineage-query) :id))))
      (signals session-already-exists
        (session-fork backend "fork-src" "fork-dst" :cut-sequence 1))
      (signals invalid-session-query
        (session-fork backend "fork-src" "fork-src" :cut-sequence 1))
      (signals invalid-session-query
        (session-fork backend "fork-src" "fork-bad" :cut-sequence 99)))))

(test session-fixture-record-replay-refresh-and-recorded-provider
  (session-with-temp-dir (directory)
    (let* ((definition (event-test-echo-definition))
           (inner (make-fake-provider
                   :id :fake
                   :responses (list (list :tool-calls
                                          (list (list :id "c1" :name :echo
                                                      :arguments (list :text "hi"))))
                                    "done")))
           (recorder (make-recording-provider :inner inner))
           (context (event-test-provider-context recorder))
           (agent (make-agent
                   :context context
                   :provider-id :fake
                   :model "test-model"
                   :system-prompt "sys"
                   :tool-registry (make-tool-registry
                                   :definitions (list definition))
                   :tool-executor (event-test-echo-executor))))
      (conversation-append-message (agent-conversation agent)
                                   (make-user-message "go"))
      (is (eq :completed (agent-run-result-stop-reason (run-agent agent))))
      (is (= 2 (length (recording-provider-calls recorder))))
      (let* ((fixture
               (capture-agent-session-fixture
                "fixture-1" agent
                :metadata (list :note "fixture")
                :provider-fixture (recording-provider-fixture recorder)))
             (path-a (merge-pathnames "fixture-a.sexp" directory))
             (path-b (merge-pathnames "fixture-b.sexp" directory)))
        (save-session-fixture path-a fixture)
        (let ((bytes-before (m9-file-bytes path-a)))
          (let ((loaded (load-session-fixture path-a))
                (refreshed (refresh-session-fixture path-a)))
            (is (string= "fixture-1" (session-fixture-id loaded)))
            (is (equal '(:note "fixture") (session-fixture-metadata loaded)))
            (is (= (session-log-length (agent-event-log agent))
                   (session-log-length (session-fixture-log loaded))))
            (is (eq :recorded-provider
                    (first (session-fixture-provider-fixture loaded))))
            (is (= (length (recording-provider-calls recorder))
                   (length (getf (rest (session-fixture-provider-fixture loaded))
                                 :calls))))
            (is (equal (encode-session-fixture fixture)
                       (encode-session-fixture loaded)))
            (is (equal (encode-session-fixture fixture)
                       (encode-session-fixture refreshed)))
            (is (equalp bytes-before (m9-file-bytes path-a)))
            (save-session-fixture path-b loaded)
            (is (equalp bytes-before (m9-file-bytes path-b))))
          (let* ((loaded (load-session-fixture path-a))
                 (replay (session-fixture-replay loaded))
                 (replay-conversation (session-log-replay-conversation replay))
                 (replay-trace (session-log-replay-trace replay)))
            (is (equal (mapcar #'message-role
                               (conversation-messages (agent-conversation agent)))
                       (mapcar #'message-role
                               (conversation-messages replay-conversation))))
            (is (equal (mapcar #'message-content
                               (conversation-messages (agent-conversation agent)))
                       (mapcar #'message-content
                               (conversation-messages replay-conversation))))
            (is (equal (mapcar #'agent-step-kind
                               (agent-trace-steps (agent-trace agent)))
                       (mapcar #'agent-step-kind
                               (agent-trace-steps replay-trace))))
            (let* ((replay-provider
                     (make-fixture-replay-provider loaded :id :fake))
                   (replay-context (event-test-provider-context replay-provider))
                   (replay-agent
                     (make-agent
                      :context replay-context
                      :provider-id :fake
                      :model "test-model"
                      :system-prompt "sys"
                      :tool-registry (make-tool-registry
                                      :definitions (list definition))
                      :tool-executor (event-test-echo-executor))))
              (conversation-append-message (agent-conversation replay-agent)
                                           (make-user-message "go"))
              (is (= 2 (replay-provider-remaining replay-provider)))
              (let ((result (run-agent replay-agent)))
                (is (eq :completed (agent-run-result-stop-reason result)))
                (is (string= "done"
                             (message-content
                              (agent-run-result-final-message result)))))
              (is (= 0 (replay-provider-remaining replay-provider)))
              (is (equal (mapcar #'message-role
                                 (conversation-messages
                                  (agent-conversation agent)))
                         (mapcar #'message-role
                                 (conversation-messages
                                  (agent-conversation replay-agent)))))
              (is (equal (mapcar #'message-content
                                 (conversation-messages
                                  (agent-conversation agent)))
                         (mapcar #'message-content
                                 (conversation-messages
                                  (agent-conversation replay-agent)))))
              (is (equal (mapcar #'agent-step-kind
                                 (agent-trace-steps (agent-trace agent)))
                         (mapcar #'agent-step-kind
                                 (agent-trace-steps
                                  (agent-trace replay-agent)))))))
          (signals invalid-session-fixture
            (decode-session-fixture
             '(:ailisp-harness-session-fixture :version 99)))
          (signals invalid-session-fixture
            (load-session-fixture
             (merge-pathnames "missing-fixture.sexp" directory)))))))
  (let* ((inner (make-fake-provider
                 :id :fake
                 :responses (list (list :kind :transient :message "again")
                                  "ok")))
         (recorder (make-recording-provider :inner inner))
         (request (make-test-request)))
    (signals provider-transient-error (provider-complete recorder request))
    (let ((response (provider-complete recorder request)))
      (is (string= "ok"
                   (message-content (completion-response-message response)))))
    (let ((replay (make-replay-provider
                   :id :fake :fixture (recording-provider-fixture recorder))))
      (signals provider-transient-error (provider-complete replay request))
      (let ((response (provider-complete replay request)))
        (is (string= "ok"
                     (message-content (completion-response-message response)))))
      (signals recorded-replay-exhausted (provider-complete replay request))
      (replay-provider-rewind replay)
      (is (= 2 (replay-provider-remaining replay)))
      (signals recorded-replay-mismatch
        (provider-complete
         replay
         (make-completion-request :model "other"
                                  :messages (list (make-user-message "go")))))))
  (let* ((inner (make-fake-provider :id :fake
                                    :stream-responses (list "streamed")))
         (recorder (make-recording-provider :inner inner))
         (request (make-test-request)))
    (multiple-value-bind (text finish-reason)
        (collect-llm-stream (provider-stream recorder request))
      (is (string= "streamed" text))
      (is (eq :stop finish-reason)))
    (let* ((fixture (recording-provider-fixture recorder))
           (replay (make-replay-provider :id :fake :fixture fixture)))
      (multiple-value-bind (text finish-reason usage events)
          (collect-llm-stream (provider-stream replay request))
        (declare (ignore usage))
        (is (string= "streamed" text))
        (is (eq :stop finish-reason))
        (is (= 2 (length events)))))))
