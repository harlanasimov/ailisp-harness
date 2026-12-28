;;; Deterministic synthetic performance benchmark for AILisp Harness.
(require :asdf)
(let* ((root (uiop:pathname-parent-directory-pathname (uiop:pathname-directory-pathname *load-truename*))))
  (asdf:load-asd (merge-pathnames "ailh.asd" root))
  (asdf:load-system "ailh-boot")
  (asdf:load-system "ailh-control")
  (asdf:load-system "ailh-context")
  (asdf:load-system "ailh-observability")
  (asdf:load-system "ailh-services")
  (asdf:load-system "ailh-llm-providers"))

(defpackage #:ailh-benchmark
  (:use #:cl)
  (:import-from #:ailh-agent-runtime
                #:session-event-sequence #:make-message-event #:make-turn-start-event #:make-turn-end-event #:make-step-start-event
                #:make-step-end-event #:make-assistant-attempt-start-event #:make-assistant-attempt-end-event #:make-tool-call-event #:make-tool-intent-event
                #:make-tool-result-event #:make-session-log #:session-log-length #:session-log-events #:session-log-append
                #:agent #:agent-inject-message #:agent-run-result-final-message #:agent-run-result-stop-reason #:agent-run-result-turns
                #:run-agent)
  (:import-from #:ailh-boot
                #:bootstrap-plugin-tree-rows #:bootstrap-plugin-tree-find-row
                #:bootstrap-plugin-tree-active-rows
                #:bootstrap-plugin-tree-effective-plugin-rows
                #:make-bootstrap-host #:bootstrap-shutdown
                #:bootstrap-host-health #:bootstrap-host-plugin-composition
                #:make-composition-manager
                #:resolve-composition #:register-profile
                #:activate-composition #:composition-plugin-tree
                #:composition-manager-catalog #:composition-manager-core-catalog)
  (:import-from #:ailh-kernel
                #:+ailisp-harness-version+ #:context #:make-context
                #:context-execution-id
                #:make-service-registry #:service-registry-register
                #:service-registry-resolve #:service-registry-find
                #:scope-resource-dispose #:make-scope #:scope-service-registry
                #:scope-provide-service #:scope-dispose)
  (:import-from #:ailh-context
                #:make-prompt-section-registry #:make-prompt-section
                #:render-prompt-snapshot #:prompt-snapshot-text
                #:prompt-snapshot-digest)
  (:import-from #:ailh-llm
                #:message #:make-user-message #:make-assistant-message #:message-role #:message-content
                #:token-usage #:make-token-usage #:make-completion-request #:completion-request-model #:completion-request-messages
                #:make-completion-response #:llm-provider #:provider-id #:provider-complete #:make-provider-registry
                #:install-provider-registry #:context-provider-registry
                #:provider-registry-register #:provider-registry-missing)
  (:import-from #:ailh-json
                #:json-encode)
  (:import-from #:ailh-observability
                #:make-otlp-exporter #:otlp-trace-payload #:otlp-metrics-payload)
  (:import-from #:ailh-services
                #:load-profile #:profile-id
                #:make-headless-composition-manager
                #:load-headless-profile #:headless-profile-runtime
                #:headless-profile-context #:headless-profile-bootstrap-host
                #:runtime #:runtime-tool-registry #:runtime-closed-p
                #:runtime-create-agent #:runtime-close)
  (:import-from #:ailh-session
                #:session-id #:open-session-handle #:session-handle-log #:session-handle-append-events #:session-handle-flush
                #:session-handle-close #:make-file-session-backend #:session-log-tool-usage #:session-log-token-usage #:session-log-compaction-state
                #:project-session-log #:project-session-handle #:session-log-search #:make-session-fixture #:encode-session-fixture
                #:decode-session-fixture)
  (:import-from #:ailh-ir
                #:tool-call #:make-tool-call #:tool-call-id)
  (:import-from #:ailh-tools
                #:tool-registry-ids))

(in-package #:ailh-benchmark)

(defun argv-integers ()
  (handler-case
      (let ((values '()))
        (dolist (arg (uiop:command-line-arguments))
          (when (every #'digit-char-p arg)
            (push (parse-integer arg) values)))
        (nreverse values))
    (error () '())))

(defparameter *turns* (let ((args (argv-integers)))
                        (or (first args) 40)))
(defparameter *iterations* (let ((args (argv-integers)))
                            (or (second args) 2)))
(defparameter *workload-cycles* (max 10 *iterations*))

(defun ms-since (start)
  (/ (* 1000.0d0 (- (get-internal-real-time) start))
     internal-time-units-per-second))

(defun canonical-string (value)
  (with-standard-io-syntax
    (let ((*print-readably* t)
          (*print-pretty* nil)
          (*print-circle* nil)
          (*package* (find-package '#:keyword)))
      (prin1-to-string value))))

(defun fnv1a-64 (string)
  (let ((hash #xcbf29ce484222325)
        (prime #x100000001b3)
        (mask #xffffffffffffffff))
    (loop for char across string
          do (setf hash (logand mask (logxor hash (char-code char)))
                   hash (logand mask (* hash prime))))
    (format nil "~16,'0X" hash)))

(defun build-synthetic-log (turns)
  (let ((log (make-session-log)))
    (loop for turn from 1 to turns
          for call-id = (format nil "c-~D" turn)
          for text = (format nil "synthetic turn ~D prompt" turn)
          for call = (make-tool-call :id call-id :name :benchmark-echo
                                     :arguments (list :text text))
          for usage = (make-token-usage :prompt-tokens 16
                                        :completion-tokens (+ 4 (mod turn 7)))
          for response = (make-completion-response
                          :message (make-assistant-message "")
                          :model "benchmark-model"
                          :finish-reason :tool-calls
                          :usage usage)
          for request = (make-completion-request
                         :model "benchmark-model"
                         :messages (list (make-user-message text)))
          do (session-log-append log (make-turn-start-event :turn turn))
             (session-log-append log (make-message-event
                                      :message (make-user-message text)
                                      :delivery :normal :turn turn))
             (session-log-append log (make-step-start-event
                                      :turn turn :step 1 :kind :model
                                      :request request))
             (session-log-append log (make-assistant-attempt-start-event
                                      :turn turn :step 1 :attempt 1))
             (session-log-append log (make-assistant-attempt-end-event
                                      :turn turn :step 1 :attempt 1
                                      :status :ok :response response))
             (session-log-append log (make-message-event
                                      :message (make-assistant-message
                                                "" :tool-calls (list call))
                                      :delivery :normal :turn turn :step 1))
             (session-log-append log (make-step-end-event
                                      :turn turn :step 1 :kind :model :status :ok))
             (session-log-append log (make-step-start-event
                                      :turn turn :step 2 :kind :tool))
             (session-log-append log (make-tool-call-event
                                      :turn turn :step 2 :tool-call call))
             (session-log-append log (make-tool-intent-event
                                      :turn turn :step 2 :tool-call-id call-id
                                      :tool-id :benchmark-echo
                                      :arguments (list :text text)))
             (session-log-append log (make-tool-result-event
                                      :turn turn :step 2 :tool-call-id call-id
                                      :tool-name :benchmark-echo
                                      :observation (format nil "echo:~A" text)
                                      :status :ok :outcome :completed))
             (session-log-append log (make-step-end-event
                                      :turn turn :step 2 :kind :tool :status :ok))
             (session-log-append log (make-turn-end-event
                                      :turn turn :status :ok :stop-reason :completed)))
    log))

(defun projection-digest (log)
  (fnv1a-64
   (canonical-string
    (list :length (session-log-length log)
          :tool-usage (session-log-tool-usage log)
          :token-usage (session-log-token-usage log)
          :compaction-count (getf (session-log-compaction-state log) :compaction-count)
          :search-count (length (session-log-search log "synthetic turn"))))))

;;; Extended workloads: runtime assembly, agent loop, durable persistence, telemetry

(defclass benchmark-provider (llm-provider)
  ()
  (:documentation "Deterministic provider driving one read tool call then a final answer."))

(defmethod provider-complete ((provider benchmark-provider) request)
  (declare (ignore provider))
  (let* ((messages (completion-request-messages request))
         (last-message (car (last messages)))
         (model (completion-request-model request)))
    (if (and last-message (eq (message-role last-message) :tool))
        (make-completion-response
         :message (make-assistant-message "benchmark complete")
         :finish-reason :stop
         :model model)
        (make-completion-response
         :message (make-assistant-message
                   "" :tool-calls
                   (list (make-tool-call :id "benchmark-read"
                                         :name :read
                                         :arguments (list :path "bench.txt"))))
         :finish-reason :tool-calls
         :model model))))

(defun benchmark-profile-file (workspace &key (id "benchmark-runtime"))
  (let ((path (merge-pathnames (format nil "profile-~A.sexp" id) workspace)))
    (with-open-file (stream path
                            :direction :output
                            :if-exists :supersede
                            :if-does-not-exist :create
                            :external-format :utf-8)
      (with-standard-io-syntax
        (let ((*print-readably* t)
              (*print-pretty* nil)
              (*package* (find-package '#:keyword)))
          (prin1
           (list :id id
                 :configuration
                 (list :workspace-root (namestring workspace)
                       :workspace-directory (namestring workspace)
                       :session-directory nil
                       :sandbox-mode :workspace-write
                       :approval-policy :never
                       :allow-network-p t
                       :start-plugins t)
                 :bundles '(:core-base)
                 :plugins
                 (list
                  (list :id :core/builtin-tools
                        :plugin :core/builtin-tools
                        :config '(:auto-register-p t
                                  :web-config (:enabled t :search-backend :none)))
                  (list :id :core/context-budgets
                        :plugin :core/context-budgets
                        :config '(:context-window 8192
                                  :output-reserve 0
                                  :pressure-threshold 0.75
                                  :critical-threshold 0.9))))
           stream)
          (terpri stream))))
    path))

(defun benchmark-shutdown-profile (loaded)
  (when loaded
    (ignore-errors (runtime-close (headless-profile-runtime loaded)))
    (ignore-errors
      (bootstrap-shutdown (headless-profile-bootstrap-host loaded)))))

(defun write-benchmark-workspace (workspace)
  (ensure-directories-exist workspace)
  (let ((path (merge-pathnames "bench.txt" workspace)))
    (with-open-file (stream path
                            :direction :output
                            :if-exists :supersede
                            :if-does-not-exist :create
                            :external-format :utf-8)
      (write-string "benchmark payload" stream)))
  workspace)

(defun run-agent-loop-workload (workspace cycles)
  (let* ((provider (make-instance 'benchmark-provider :id :benchmark))
         (profile-path (benchmark-profile-file workspace :id "benchmark-agent"))
         (loaded (load-headless-profile profile-path))
         (context (headless-profile-context loaded))
         (runtime (headless-profile-runtime loaded))
         (results '()))
    (let ((registry
            (handler-case (context-provider-registry context)
              (provider-registry-missing ()
                (let ((registry (make-provider-registry)))
                  (install-provider-registry context registry)
                  registry)))))
      (provider-registry-register registry provider :replace t))
    (unwind-protect
         (let ((start (get-internal-real-time))
               (create-ms 0d0))
           (loop for index from 1 to cycles
                 do (let* ((log (make-session-log))
                           (create-start (get-internal-real-time))
                           (agent (runtime-create-agent
                                   runtime
                                   :context context
                                   :provider-id :benchmark
                                   :model "benchmark-model"
                                   :event-log log
                                   :system-prompt "Benchmark system prompt."
                                   :max-turns 4)))
                      (incf create-ms (ms-since create-start))
                      (agent-inject-message agent (format nil "benchmark prompt ~D" index))
                      (let* ((result (run-agent agent :max-turns 4))
                             (projection (project-session-log log))
                             (summary (list :turns (agent-run-result-turns result)
                                            :messages (getf projection :message-count)
                                            :stop-reason (agent-run-result-stop-reason result)
                                            :final (message-content
                                                    (agent-run-result-final-message result)))))
                        (unless (and (eq :completed (getf summary :stop-reason))
                                     (string= "benchmark complete" (getf summary :final))
                                     (plusp (or (getf summary :turns) 0))
                                     (plusp (or (getf summary :messages) 0)))
                          (error "Agent loop benchmark invariant failed: ~S" summary))
                        (push summary results))))
           (let* ((ms (ms-since start))
                  (ordered (nreverse results))
                  (digest (fnv1a-64 (canonical-string ordered))))
             (values ms digest (length ordered)
                     (getf (first ordered) :turns)
                     (getf (first ordered) :messages)
                     create-ms)))
      (benchmark-shutdown-profile loaded))))

(defun run-runtime-assembly-workload (workspace cycles)
  (let ((profile-path (benchmark-profile-file workspace :id "benchmark-assembly"))
        (tool-counts '()))
    (let ((start (get-internal-real-time)))
      (loop repeat cycles
            do (let* ((loaded (load-headless-profile profile-path))
                      (runtime (headless-profile-runtime loaded)))
                 (unwind-protect
                      (progn
                        (push (length (tool-registry-ids
                                       (runtime-tool-registry runtime)))
                              tool-counts)
                        (runtime-close runtime)
                        (runtime-close runtime)
                        (unless (runtime-closed-p runtime)
                          (error "Runtime close invariant failed.")))
                   (benchmark-shutdown-profile loaded))))
      (let* ((ms (ms-since start))
             (count (first tool-counts)))
        (unless (and (plusp count)
                     (every (lambda (value) (= value count)) tool-counts))
          (error "Runtime assembly tool count invariant failed: ~S" tool-counts))
        (values ms count (length tool-counts))))))

(defun run-persistence-workload (directory cycles)
  (ensure-directories-exist directory)
  (let ((backend (make-file-session-backend :directory directory))
        (message-counts '()))
    (let ((start (get-internal-real-time)))
      (loop for index from 1 to cycles
            for id = (format nil "bench-session-~D" index)
            for prompt = (format nil "benchmark prompt ~D" index)
            for answer = (format nil "benchmark answer ~D" index)
            do (let ((handle (open-session-handle
                              backend id :mode :write
                              :metadata (list :benchmark index))))
                 (unwind-protect
                      (progn
                        (session-handle-append-events
                         handle
                         (list
                          (make-turn-start-event :turn 1)
                          (make-message-event
                           :message (make-user-message prompt)
                           :delivery :normal :turn 1)
                          (make-message-event
                           :message (make-assistant-message answer)
                           :delivery :normal :turn 1)
                          (make-turn-end-event
                           :turn 1 :status :ok :stop-reason :completed)))
                        (session-handle-flush handle))
                   (session-handle-close handle)))
               (let ((reader (open-session-handle backend id :mode :read)))
                 (unwind-protect
                      (let* ((projection (project-session-handle
                                          reader :include-messages t
                                                 :include-trace nil))
                             (count (getf projection :message-count)))
                        (unless (and (= 4 (session-log-length
                                           (session-handle-log reader)))
                                     (= 2 count))
                          (error "Persistence benchmark invariant failed for ~A." id))
                        (push count message-counts))
                   (session-handle-close reader))))
      (let* ((ms (ms-since start))
             (digest (fnv1a-64
                      (canonical-string
                       (list :sessions cycles :messages message-counts)))))
        (values ms cycles (apply #'+ message-counts) digest)))))

(defun run-telemetry-workload (log cycles)
  (let* ((events (session-log-events log))
         (exporter (make-otlp-exporter
                    :endpoint "http://127.0.0.1:1/v1/logs"
                    :service-name "ailisp-harness-benchmark"
                    :timestamp-function
                    (lambda (event)
                      (+ 1000 (* 100 (session-event-sequence event))))))
         (trace-bytes 0)
         (metric-bytes 0)
         (last-trace-text "")
         (last-metric-text "")
         (start (get-internal-real-time)))
    (loop repeat cycles
          do (let* ((trace-text
                      (json-encode
                       (otlp-trace-payload exporter events
                                           :session-id "benchmark-session")))
                    (metric-text
                      (json-encode
                       (otlp-metrics-payload exporter events
                                             :session-id "benchmark-session"))))
               (setf trace-bytes (length trace-text)
                     metric-bytes (length metric-text)
                     last-trace-text trace-text
                     last-metric-text metric-text)))
    (let* ((ms (ms-since start))
           (repeat-trace
             (json-encode
              (otlp-trace-payload exporter events
                                  :session-id "benchmark-session")))
           (repeat-metric
             (json-encode
              (otlp-metrics-payload exporter events
                                    :session-id "benchmark-session")))
           (digest (fnv1a-64
                    (concatenate 'string last-trace-text last-metric-text))))
      (unless (and (string= last-trace-text repeat-trace)
                   (string= last-metric-text repeat-metric)
                   (plusp trace-bytes)
                   (plusp metric-bytes))
        (error "Telemetry payload determinism invariant failed."))
      (values ms digest trace-bytes metric-bytes))))

(defun benchmark-with-temp-dir (thunk)
  (let* ((base (uiop:temporary-directory))
         (raw (merge-pathnames
               (format nil "ailisp-harness-bench-~D-~D/"
                       (get-universal-time) (random 1000000))
               (uiop:ensure-directory-pathname base))))
    (ensure-directories-exist raw)
    (unwind-protect
         (funcall thunk (uiop:ensure-directory-pathname (truename raw)))
      (when (probe-file raw)
        (uiop:delete-directory-tree
         (uiop:ensure-directory-pathname (truename raw))
         :validate t :if-does-not-exist :ignore)))))

(defun %plist-without-key (plist key)
  (loop for (candidate value) on plist by #'cddr
        unless (eq candidate key)
          append (list candidate value)))

(defun run-plugin-tree-workload (directory cycles)
  (let ((lookup-count 0)
        (last-summary nil)
        (start (get-internal-real-time)))
    (dotimes (cycle cycles)
      (declare (ignore cycle))
      (let* ((manager (make-headless-composition-manager))
             (profile (load-profile (list :id "benchmark")
                                    :composition :headless
                                    :base-directory directory))
             (composition (resolve-composition manager profile :schema-domain :profile))
             (tree (composition-plugin-tree composition))
             (rows (bootstrap-plugin-tree-rows tree))
             (active (bootstrap-plugin-tree-active-rows tree))
             (effective (bootstrap-plugin-tree-effective-plugin-rows tree))
             (trusted (getf tree :trusted-plugins)))
        (unless (and (plusp (length rows))
                     (= (length rows) (length effective)))
          (error "Plugin-tree benchmark invariant failed: rows/effective mismatch."))
        (dolist (row rows)
          (let ((found (bootstrap-plugin-tree-find-row tree (getf row :id))))
            (unless (and found
                         (eq (getf found :plugin) (getf row :plugin)))
              (error "Plugin-tree benchmark find-row invariant failed for ~S."
                     (getf row :id)))
            (incf lookup-count)))
        (setf last-summary
              (list :rows (length rows)
                    :active (length active)
                    :trusted (length trusted)
                    :row-ids (mapcar (lambda (row)
                                       (symbol-name (getf row :id)))
                                     rows)
                    :plugin-ids (mapcar (lambda (row)
                                          (symbol-name (getf row :plugin)))
                                        rows)
                    :bindings (mapcar (lambda (binding)
                                        (list (symbol-name (getf binding :service))
                                              (symbol-name (getf binding :plugin-id))))
                                      (getf tree :service-bindings))))))
    (let* ((ms (ms-since start))
           (digest (fnv1a-64 (canonical-string last-summary))))
      (values ms cycles
              (getf last-summary :rows)
              (getf last-summary :active)
              lookup-count
              digest))))

(defun run-startup-workload (directory cycles)
  (let* ((manager (make-headless-composition-manager))
         (profile (load-profile (list :id "benchmark")
                                :composition :headless
                                :base-directory directory))
         (startup-summary nil))
    (register-profile manager profile)
    (flet ((one-cycle ()
             (let ((host (make-bootstrap-host
                          :composition-manager manager
                          :catalog (composition-manager-catalog manager)
                          :core-catalog (composition-manager-core-catalog manager))))
               (unwind-protect
                    (let* ((active (activate-composition
                                    manager (profile-id profile)
                                    :host host :start t))
                           (composition (bootstrap-host-plugin-composition host))
                           (health (bootstrap-host-health host))
                           (plugins (getf composition :plugins))
                           (providers (getf composition :service-providers)))
                      (unless (and active
                                   (getf health :ok)
                                   (plusp (length plugins))
                                   (plusp (length providers)))
                        (error "Startup benchmark invariant failed: health=~S" (getf health :ok)))
                      (list :plugins (length plugins)
                            :providers (length providers)
                            :plugin-ids (sort (mapcar (lambda (entry)
                                                       (symbol-name
                                                        (getf entry :plugin-id)))
                                                     plugins)
                                              #'string<)
                            :service-ids (sort (mapcar (lambda (entry)
                                                        (symbol-name
                                                         (getf entry :service-id)))
                                                      providers)
                                               #'string<)))
                 (bootstrap-shutdown host)))))
      ;; Warm up ASDF/plugin system loading before timing steady-state startup.
      (setf startup-summary (one-cycle))
      (let ((start (get-internal-real-time))
            (last-summary startup-summary))
        (dotimes (cycle cycles)
          (declare (ignore cycle))
          (setf last-summary (one-cycle))
          (unless (equal (list (getf last-summary :plugins)
                               (getf last-summary :providers))
                         (list (getf startup-summary :plugins)
                               (getf startup-summary :providers)))
            (error "Startup benchmark count invariant failed.")))
        (let* ((ms (ms-since start))
               (digest (fnv1a-64 (canonical-string last-summary))))
          (values ms cycles
                  (getf last-summary :plugins)
                  (getf last-summary :providers)
                  digest))))))

(defun run-service-lookup-workload (cycles)
  (let* ((root (make-service-registry))
         (root-scope (make-scope :name :benchmark-service-root
                                 :service-registry root))
         (child-scope (make-scope :parent root-scope
                                  :name :benchmark-service-child))
         (child (scope-service-registry child-scope))
         (service-ids (loop for index below 32
                            collect (intern (format nil "BENCH/SERVICE-~D" index)
                                            :keyword)))
         (first-id (first service-ids))
         (resources '())
         (first-resource nil)
         (factory-calls 0)
         (lookup-count 0)
         (result-values nil))
    (unwind-protect
         (progn
           (loop for id in service-ids
                 for value from 0
                 do (let ((resource (service-registry-register
                                     root id :value value)))
                      (push resource resources)
                      (when (eq id first-id)
                        (setf first-resource resource))))
           (push (service-registry-register
                  root :bench/singleton
                  :factory (lambda (deps context)
                             (declare (ignore deps context))
                             (incf factory-calls)
                             :singleton))
                 resources)
           (scope-provide-service child-scope first-id :value :override)
           (let ((start (get-internal-real-time)))
             (dotimes (cycle cycles)
               (declare (ignore cycle))
               (dotimes (repeat 10)
                 (declare (ignore repeat))
                 (loop for id in service-ids
                       for index from 0
                       do (let ((expected
                                  (if (eq id first-id) :override index))
                                (value (service-registry-resolve child id)))
                            (unless (eql expected value)
                              (error "Scoped service lookup invariant failed for ~S: ~S"
                                     id value))
                            (incf lookup-count)))
                 (let ((before factory-calls))
                   (unless (eq :singleton
                               (service-registry-resolve child :bench/singleton))
                     (error "Singleton service lookup invariant failed."))
                   (let ((after-first factory-calls))
                     (unless (<= after-first (1+ before))
                       (error "Singleton service factory resolved more than once."))
                     (unless (eq :singleton
                                 (service-registry-resolve child :bench/singleton))
                       (error "Singleton service lookup invariant failed."))
                     (unless (= factory-calls after-first)
                       (error "Singleton service cache did not reuse resolved value."))))))
             (let ((ms (ms-since start)))
               ;; Scope disposal removes the overlay cache and restores parent
               ;; lookup; parent replacement then remains visible through the
               ;; detached overlay (no stale effective-definition cache entry).
               (scope-dispose child-scope)
               (setf child-scope nil)
               (unless (eql 0 (service-registry-resolve child first-id))
                 (error "Service override disposal did not restore parent value."))
               (scope-resource-dispose first-resource)
               (setf first-resource nil)
               (push (service-registry-register
                      root first-id :value :replaced)
                     resources)
               (unless (eq :replaced (service-registry-resolve child first-id))
                 (error "Parent service replacement was not observed by scoped lookup."))
               (setf result-values
                     (list :cycles cycles
                           :lookups lookup-count
                           :factory-calls factory-calls
                           :restored 0
                           :replaced :replaced))
               (let* ((digest (fnv1a-64 (canonical-string result-values))))
                 (values ms cycles lookup-count digest)))))
      (when child-scope
        (ignore-errors (scope-dispose child-scope :signal-errors nil)))
      (when root-scope
        (ignore-errors (scope-dispose root-scope :signal-errors nil)))
      (dolist (resource resources)
        (ignore-errors (scope-resource-dispose resource))))))

(defun run-prompt-assembly-workload (cycles)
  (let* ((context (make-context :execution-id "stable"))
         (iterations (* cycles 20))
         (sections
           (append
            (loop for index below 24
                  for name = (intern (format nil "BENCH-PROMPT-~D" index)
                                     :keyword)
                  collect (make-prompt-section
                           :name name
                           :content (format nil "Prompt section ~D content." index)
                           :cacheable-p t))
            (list
             (make-prompt-section
              :name :bench-dynamic
              :cacheable-p nil
              :content (lambda (ctx)
                         (format nil "state=~A"
                                 (or (context-execution-id ctx) "unset")))))))
         (registry (make-prompt-section-registry :sections sections))
         (initial-digest nil)
         (last-digest nil)
         (text-bytes 0))
    (let ((start (get-internal-real-time)))
      (dotimes (index iterations)
        (let* ((snapshot (render-prompt-snapshot registry context))
               (digest (prompt-snapshot-digest snapshot)))
          (when (zerop index)
            (setf initial-digest digest))
          (setf last-digest digest
                text-bytes (length (prompt-snapshot-text snapshot)))))
      (let ((ms (ms-since start)))
        (unless (and (stringp initial-digest)
                     (string= initial-digest last-digest)
                     (plusp text-bytes))
          (error "Prompt assembly benchmark determinism invariant failed."))
        (values ms iterations last-digest text-bytes)))))

(defun run-core-benchmark ()
  (let* ((log (build-synthetic-log *turns*))
         (events (session-log-length log))
         (digest (projection-digest log))
         (projection-start (get-internal-real-time))
         (projection-count 0))
    (loop repeat *iterations*
          do (let ((projection (project-session-log log)))
               (incf projection-count (getf projection :message-count))))
    (let* ((projection-ms (ms-since projection-start))
           (tool-start (get-internal-real-time)))
      (loop repeat *iterations* do (session-log-tool-usage log))
      (let* ((tool-ms (ms-since tool-start))
             (token-start (get-internal-real-time)))
        (loop repeat *iterations* do (session-log-token-usage log))
        (let* ((token-ms (ms-since token-start))
               (search-start (get-internal-real-time))
               (matches (loop repeat *iterations*
                              sum (length (session-log-search log "synthetic turn")))))
          (let* ((search-ms (ms-since search-start))
                 (fixture-start (get-internal-real-time))
                 (fixture (make-session-fixture :id "benchmark-log" :log log))
                 (encoded (encode-session-fixture fixture))
                 (encoded-bytes (length (with-standard-io-syntax
                                          (prin1-to-string encoded)))))
            (loop repeat *iterations* do (decode-session-fixture encoded))
            (let ((fixture-ms (ms-since fixture-start)))
              (unless (string= digest (projection-digest (build-synthetic-log *turns*)))
                (format *error-output*
                        "Deterministic benchmark digest mismatch for ~D turns.~%" *turns*)
                (uiop:quit 1))
              (list :benchmark :ailh
                    :version ailh-kernel:+ailisp-harness-version+
                    :turns *turns*
                    :events events
                    :iterations *iterations*
                    :projection-iterations projection-count
                    :search-matches matches
                    :fixture-encoded-bytes encoded-bytes
                    :digest digest
                    :timings-ms (list :projection projection-ms
                                      :tool-usage tool-ms
                                      :token-usage token-ms
                                      :search search-ms
                                      :fixture fixture-ms)))))))))


(defun run-benchmark ()
  (let ((core (run-core-benchmark)))
    (benchmark-with-temp-dir
     (lambda (directory)
       (let* ((workspace (merge-pathnames "workspace/" directory))
              (session-directory (merge-pathnames "sessions/" directory))
              (synthetic-log (build-synthetic-log *turns*)))
         (write-benchmark-workspace workspace)
         (multiple-value-bind (plugin-tree-ms plugin-tree-cycles
                               plugin-tree-rows plugin-tree-active
                               plugin-tree-lookups plugin-tree-digest)
             (run-plugin-tree-workload directory *workload-cycles*)
           (multiple-value-bind (startup-ms startup-cycles startup-plugins
                                 startup-services startup-digest)
               (run-startup-workload directory *workload-cycles*)
             (multiple-value-bind (service-ms service-cycles service-lookups
                                   service-digest)
                 (run-service-lookup-workload *workload-cycles*)
               (multiple-value-bind (prompt-ms prompt-iterations prompt-digest
                                     prompt-text-bytes)
                   (run-prompt-assembly-workload *workload-cycles*)
                   (multiple-value-bind (agent-ms agent-digest agent-cycles
                                         agent-turns agent-messages agent-create-ms)
                       (run-agent-loop-workload workspace *workload-cycles*)
                     (multiple-value-bind (assembly-ms assembly-tools assembly-cycles)
                         (run-runtime-assembly-workload workspace *workload-cycles*)
                       (multiple-value-bind (persistence-ms persistence-cycles
                                             persistence-messages persistence-digest)
                           (run-persistence-workload session-directory
                                                     *workload-cycles*)
                         (multiple-value-bind (telemetry-ms telemetry-digest
                                               trace-bytes metric-bytes)
                             (run-telemetry-workload synthetic-log
                                                     *workload-cycles*)
                             (append
                              (%plist-without-key core :timings-ms)
                              (list :workload-cycles *workload-cycles*
                                    :plugin-tree-cycles plugin-tree-cycles
                                    :plugin-tree-rows plugin-tree-rows
                                    :plugin-tree-active-rows plugin-tree-active
                                    :plugin-tree-lookups plugin-tree-lookups
                                    :plugin-tree-digest plugin-tree-digest
                                    :startup-cycles startup-cycles
                                    :startup-plugins startup-plugins
                                    :startup-services startup-services
                                    :startup-digest startup-digest
                                    :service-lookup-cycles service-cycles
                                    :service-lookup-count service-lookups
                                    :service-lookup-digest service-digest
                                    :prompt-assembly-iterations prompt-iterations
                                    :prompt-assembly-text-bytes prompt-text-bytes
                                    :prompt-assembly-digest prompt-digest
                                    :agent-loop-cycles agent-cycles
                                    :agent-loop-turns agent-turns
                                    :agent-loop-messages agent-messages
                                    :agent-loop-digest agent-digest
                                    :runtime-assembly-cycles assembly-cycles
                                    :runtime-tool-count assembly-tools
                                    :persistence-cycles persistence-cycles
                                    :persistence-messages persistence-messages
                                    :persistence-digest persistence-digest
                                    :telemetry-trace-bytes trace-bytes
                                    :telemetry-metric-bytes metric-bytes
                                    :telemetry-digest telemetry-digest
                                    :timings-ms
                                    (append (getf core :timings-ms)
                                            (list :plugin-tree plugin-tree-ms
                                                  :startup startup-ms
                                                  :service-lookup service-ms
                                                  :prompt-assembly prompt-ms
                                                  :agent-loop agent-ms
                                                  :agent-create agent-create-ms
                                                  :agent-run (max 0d0 (- agent-ms agent-create-ms))
                                                  :runtime-assembly assembly-ms
                                                  :persistence persistence-ms
                                                  :telemetry telemetry-ms)))))))))))))))))

(format t "~S~%" (run-benchmark))
(finish-output)
