(in-package #:ailh-tests)

(in-suite :ailh-persistence-conformance)

(defun pconf-make-event (aggregate-type aggregate-id event-type &key payload
                                                                    idempotency-key metadata
                                                                    event-id)
  (make-persistent-event
   :event-id event-id
   :aggregate-type aggregate-type
   :aggregate-id aggregate-id
   :event-type event-type
   :payload payload
   :idempotency-key idempotency-key
   :metadata metadata))

(defun pconf-check-state-repository-contract (repository)
  (let* ((id "pconf-record-1")
         (record (make-persistent-record
                  :id id :kind :task
                  :payload (list :status :pending :title "first"))))
    (is (null (repository-get repository id)))
    (is (not (repository-exists-p repository id)))
    (repository-save repository record)
    (is (repository-exists-p repository id))
    (is (= 1 (entity-version (repository-get repository id))))
    (signals aggregate-version-mismatch
      (repository-save repository
                       (make-persistent-record :id id :kind :task
                                               :payload (list :status :failed))
                       :expected-version 99))
    (let ((updated (repository-save
                    repository
                    (make-persistent-record :id id :kind :task
                                            :payload (list :status :completed :title "done"))
                    :expected-version 1)))
      (is (= 2 (entity-version updated)))
      (is (eq :completed
              (getf (persistent-record-payload (repository-get repository id))
                    :status))))
    (repository-save
     repository
     (make-persistent-record :id "pconf-record-2" :kind :workflow
                             :payload (list :status :pending :title "second")))
    (is (= 2 (length (repository-list repository))))
    (is (= 1 (length (repository-list repository :filters '(:status :completed)))))
    (is (= 1 (length (repository-list repository :limit 1 :offset 1))))
    (is (eq :transaction-ok
            (call-with-transaction repository (lambda () :transaction-ok))))
    (is (repository-delete repository id :expected-version 2))
    (is (null (repository-get repository id)))
    (is (null (repository-delete repository id)))
    (is (repository-delete repository "pconf-record-2"))
    (repository-save
     repository
     (make-persistent-record :id "pconf-record-keep" :kind :task
                             :payload (list :status :pending :title "keep")))
    (is (= 1 (length (repository-list repository))))))

(defun pconf-check-event-store-contract (store)
  (let* ((aggregate-id "pconf-event-aggregate")
         (e1 (pconf-make-event :task aggregate-id :created
                               :event-id "pconf-event-1"
                               :payload (list :status :pending)
                               :idempotency-key "pconf-event-key-1"))
         (e2 (pconf-make-event :task aggregate-id :updated
                               :event-id "pconf-event-2"
                               :payload (list :status :completed)
                               :idempotency-key "pconf-event-key-2")))
    (is (= 0 (get-event-position store :task aggregate-id)))
    (append-event store e1 :expected-sequence 1)
    (is (= 1 (get-event-position store :task aggregate-id)))
    (is (= 1 (persistent-event-sequence
              (get-event store "pconf-event-1"))))
    (let ((duplicate-id (append-event
                         store
                         (pconf-make-event :task aggregate-id :created
                                           :event-id "pconf-event-1"))))
      (is (equal "pconf-event-1" (persistent-event-id duplicate-id))))
    (let ((duplicate-key (append-event
                          store
                          (pconf-make-event :task aggregate-id :created
                                            :idempotency-key "pconf-event-key-1"))))
      (is (equal "pconf-event-1" (persistent-event-id duplicate-key))))
    (signals event-sequence-conflict
      (append-event store e2 :expected-sequence 9))
    (append-event store e2 :expected-sequence 2)
    (is (= 2 (get-event-position store :task aggregate-id)))
    (is (= 2 (length (query-events store :aggregate-type :task
                                          :aggregate-id aggregate-id))))
    (is (= 1 (length (query-events store :aggregate-type :task
                                          :aggregate-id aggregate-id
                                          :event-type :updated))))
    (is (= 1 (length (query-events store :aggregate-id aggregate-id
                                          :after-sequence 1))))
    (is (= 1 (length (query-events store :idempotency-key "pconf-event-key-2"))))
    (is (= 2 (length (replay-events store aggregate-id :aggregate-type :task))))
    (is (= 1 (length (replay-events store aggregate-id :aggregate-type :task
                                                   :from-sequence 2))))
    (is (eq t (verify-event-chain store aggregate-id :aggregate-type :task)))
    (let ((other (pconf-make-event :workflow aggregate-id :started
                                   :event-id "pconf-event-other")))
      (append-event store other)
      (is (= 1 (persistent-event-sequence (get-event store "pconf-event-other")))))
    (is (null (get-event store "missing-pconf-event"))
        "Missing event lookup must return NIL.")))

(defun pconf-check-checkpoint-store-contract (store)
  (let* ((run-id "pconf-checkpoint-run")
         (payload (list :messages '((:role "user" :content "hi"))
                        :step 1))
         (cp1 (create-checkpoint
               store
               (list :run-id run-id :event-position 2 :payload payload)
               :reason "first"))
         (cp2 (create-checkpoint
               store
               (list :run-id run-id :event-position 4 :payload (list :step 2))
               :reason "second")))
    (is (equal "checkpoint-pconf-checkpoint-run-1" (checkpoint-id cp1)))
    (is (= 1 (checkpoint-sequence-no cp1)))
    (is (= 2 (checkpoint-sequence-no cp2)))
    (is (string= (persistence-digest payload) (checkpoint-payload-hash cp1)))
    (is (eq :active (checkpoint-status cp1)))
    (is (equal "pconf-checkpoint-run"
               (checkpoint-run-id (load-checkpoint store (checkpoint-id cp1)))))
    (is (equal (checkpoint-id cp2)
               (checkpoint-id (latest-checkpoint store run-id))))
    (is (= 2 (length (checkpoint-store-list store :run-id run-id))))
    (let ((restored (restore-checkpoint store (list :run-id run-id) cp1)))
      (is (equal "checkpoint-pconf-checkpoint-run-1" (getf restored :checkpoint-id)))
      (is (= 2 (getf restored :event-position)))
      (is (equal payload (getf restored :payload))))
    (let ((invalidated (invalidate-checkpoint store (checkpoint-id cp2) "stale")))
      (is (eq :invalidated (checkpoint-status invalidated)))
      (is (equal "stale" (checkpoint-invalidated-reason invalidated))))
    (is (equal (checkpoint-id cp1)
               (checkpoint-id (latest-checkpoint store run-id))))
    (signals checkpoint-invalid
      (validate-checkpoint store (load-checkpoint store (checkpoint-id cp2))))
    (signals checkpoint-invalid (load-checkpoint store "missing-pconf-checkpoint"))
    (let ((future (make-agent-checkpoint
                   :id "pconf-cp-future" :run-id "pconf-future-run"
                   :sequence-no 1 :schema-version 99
                   :payload (list :x 1)
                   :payload-hash (persistence-digest (list :x 1)))))
      (signals checkpoint-incompatible (validate-checkpoint store future)))
    (let ((corrupt (make-agent-checkpoint
                    :id "pconf-cp-corrupt" :run-id "pconf-corrupt-run"
                    :sequence-no 1 :payload (list :x 1)
                    :payload-hash "wrong")))
      (signals checkpoint-invalid (validate-checkpoint store corrupt)))))

(defun pconf-check-definition-snapshot-store-contract (store)
  (let* ((definition (list :definition-id "pconf-definition"
                           :definition-version "1"
                           :normalized-content (list :name "pconf" :value 1)))
         (snapshot (create-definition-snapshot store definition)))
    (is (not (null (snapshot-id snapshot))))
    (is (string= (persistence-digest (snapshot-normalized-content snapshot))
                 (snapshot-content-hash snapshot)))
    (is (equal (snapshot-id snapshot)
               (snapshot-id (create-definition-snapshot store definition))))
    (is (equal (snapshot-id snapshot)
               (snapshot-id (load-definition-snapshot store (snapshot-id snapshot)))))
    (is (equal (snapshot-id snapshot)
               (snapshot-id (find-definition-snapshot store "pconf-definition" "1"))))
    (is (null (find-definition-snapshot store "pconf-definition" "2")))
    (is (eq snapshot (verify-definition-snapshot store snapshot)))
    (signals definition-snapshot-conflict
      (create-definition-snapshot
       store
       (list :definition-id "pconf-definition"
             :definition-version "1"
             :normalized-content (list :name "pconf" :value 2))))
    (let ((child (create-definition-snapshot
                  store
                  (list :definition-id "pconf-child"
                        :definition-version "1"
                        :normalized-content (list :name "child")
                        :dependencies
                        (list (list :snapshot-id (snapshot-id snapshot)))))))
      (is (equal (list (list :snapshot-id (snapshot-id snapshot)))
                 (resolve-definition-dependencies store child))))
    (let ((missing-child (create-definition-snapshot
                          store
                          (list :definition-id "pconf-missing-child"
                                :definition-version "1"
                                :normalized-content (list :name "missing")
                                :dependencies
                                (list (list :snapshot-id "pconf-missing-snapshot"))))))
      (signals invalid-persistent-entity
        (resolve-definition-dependencies store missing-child)))
    (signals invalid-persistent-entity
      (verify-definition-snapshot
       store
       (make-definition-snapshot :definition-id "pconf-bad"
                                 :definition-version "1"
                                 :normalized-content (list :a 1)
                                 :content-hash "wrong")))))

(defun pconf-check-outbox-store-contract (store)
  (let* ((event1 (pconf-make-event :task "pconf-outbox-task" :created
                                   :event-id "pconf-outbox-event-1"))
         (event2 (pconf-make-event :task "pconf-outbox-task" :updated
                                   :event-id "pconf-outbox-event-2"))
         (record1 (enqueue-outbox store event1 "pconf-destination"))
         (record2 (enqueue-outbox store event2 "pconf-destination"))
         (duplicate (enqueue-outbox store event1 "pconf-destination"))
         (base-now (+ (persistence-now) 1000)))
    (is (equal "pconf-outbox-event-1" (outbox-record-event-id record1)))
    (is (equal "pconf-destination" (outbox-record-destination record1)))
    (is (eq :pending (outbox-record-status record1)))
    (is (equal (outbox-record-id record1) (outbox-record-id duplicate)))
    (is (= 2 (outbox-count store)))
    (is (= 2 (length (outbox-records store :destination "pconf-destination"))))
    (is (= 2 (length (outbox-pending store :now base-now))))
    (is (= 2 (length (outbox-pending store :now base-now
                                     :destination "pconf-destination"))))
    (is (null (outbox-pending store :now base-now
                              :destination "pconf-missing-destination")))
    (is (null (claim-outbox store "pconf-worker-missing" :now base-now
                            :destination "pconf-missing-destination")))
    (let ((claimed (claim-outbox store "pconf-worker" :now base-now
                                                         :lease-seconds 5)))
      (is (= 2 (length claimed)))
      (is (every (lambda (record)
                   (and (equal "pconf-worker" (outbox-record-locked-by record))
                        (= (+ base-now 5) (outbox-record-locked-until record))))
                 claimed)))
    (is (null (outbox-pending store :now (+ base-now 1))))
    (is (= 2 (length (outbox-pending store :now (+ base-now 6)))))
    (let ((failed (mark-outbox-failed store (outbox-record-id record1)
                                      :error "boom" :now (+ base-now 6)
                                      :backoff 10 :max-attempts 2)))
      (is (eq :pending (outbox-record-status failed)))
      (is (= 1 (outbox-record-attempts failed)))
      (is (= (+ base-now 16) (outbox-record-next-attempt-at failed)))
      (is (= 1 (length (outbox-pending store :now (+ base-now 7)))))
      (is (= 2 (length (outbox-pending store :now (+ base-now 17)))))
      (mark-outbox-failed store (outbox-record-id record1)
                          :error "again" :now (+ base-now 17)
                          :max-attempts 2)
      (is (eq :dead-letter
              (outbox-record-status
               (find (outbox-record-id record1)
                     (outbox-records store) :key #'outbox-record-id :test #'equal)))))
    (let ((published (mark-outbox-published store (outbox-record-id record2)
                                            :now (+ base-now 20))))
      (is (eq :published (outbox-record-status published)))
      (is (= (+ base-now 20) (outbox-record-published-at published))))
    (is (= 1 (length (outbox-records store :status :published))))
    (is (= 1 (length (outbox-records store :status :dead-letter))))
    (signals outbox-error (mark-outbox-published store "missing-pconf-outbox"))))

(defun pconf-check-inbox-store-contract (store)
  (let ((calls 0))
    (let ((process (lambda (record)
                     (declare (ignore record))
                     (incf calls)
                     :processed)))
    (multiple-value-bind (record created-p)
        (inbox-receive store "pconf-consumer" "pconf-inbox-event")
      (is (not (null created-p)))
      (is (eq :received (inbox-record-status record))))
    (multiple-value-bind (record created-p)
        (inbox-receive store "pconf-consumer" "pconf-inbox-event")
      (is (null created-p))
      (is (eq :received (inbox-record-status record))))
    (is (null (find-inbox-record store "pconf-consumer" "pconf-missing")))
    (is (equal :processed
               (inbox-process-once store "pconf-consumer" "pconf-inbox-event" process)))
    (is (= 1 calls))
    (multiple-value-bind (result processed-p record)
        (inbox-process-once store "pconf-consumer" "pconf-inbox-event" process)
      (is (null result))
      (is (not processed-p))
      (is (eq :processed (inbox-record-status record))))
    (is (= 1 calls))
    (multiple-value-bind (record created-p)
        (inbox-receive store "pconf-consumer-2" "pconf-inbox-event")
      (is (not (null created-p)))
      (is (eq :received (inbox-record-status record))))
    (signals error
      (inbox-process-once store "pconf-consumer-2" "pconf-inbox-fail"
                          (lambda (record)
                            (declare (ignore record))
                            (error "pconf failure"))))
    (is (eq :failed (inbox-record-status
                     (find-inbox-record store "pconf-consumer-2" "pconf-inbox-fail"))))
    (is (equal :recovered
               (inbox-process-once store "pconf-consumer-2" "pconf-inbox-fail"
                                   (lambda (record)
                                     (declare (ignore record))
                                     :recovered))))
    (is (eq :processed (inbox-record-status
                        (find-inbox-record store "pconf-consumer-2" "pconf-inbox-fail"))))
    (is (= 1 (length (inbox-records store :consumer "pconf-consumer"
                                           :status :processed))))
    (inbox-mark-failed store "pconf-consumer" "pconf-inbox-event"
                       :error "manual failure" :now 10)
    (is (eq :failed (inbox-record-status
                     (find-inbox-record store "pconf-consumer" "pconf-inbox-event"))))
    (inbox-mark-processed store "pconf-consumer" "pconf-inbox-event" :now 11)
    (is (eq :processed (inbox-record-status
                        (find-inbox-record store "pconf-consumer" "pconf-inbox-event"))))
      (signals inbox-error
        (inbox-mark-processed store "pconf-consumer" "missing-inbox-event")))))

(defun pconf-check-idempotency-store-contract (store)
  (let ((calls 0))
    (is (null (idempotency-lookup store "pconf-scope" "pconf-key")))
    (multiple-value-bind (result record)
        (call-with-idempotency store "pconf-scope" "pconf-key" "hash-1"
                               (lambda (record)
                                 (declare (ignore record))
                                 (incf calls)
                                 (list :value 42))
                               :now 100)
      (is (equal (list :value 42) result))
      (is (eq :completed (idempotency-record-status record))))
    (is (= 1 calls))
    (multiple-value-bind (result record)
        (call-with-idempotency store "pconf-scope" "pconf-key" "hash-1"
                               (lambda (record)
                                 (declare (ignore record))
                                 (incf calls)
                                 :wrong)
                               :now 101)
      (is (equal (list :value 42) result))
      (is (eq :completed (idempotency-record-status record))))
    (is (= 1 calls))
    (signals idempotency-conflict
      (idempotency-begin store "pconf-scope" "pconf-key" "different-hash" :now 102))
    (let ((running (idempotency-begin store "pconf-scope" "pconf-running"
                                      "hash-2" :now 100 :expires-at 110)))
      (is (eq :running (idempotency-record-status running)))
      (multiple-value-bind (result record)
          (call-with-idempotency store "pconf-scope" "pconf-running" "hash-2"
                                 (lambda (record)
                                   (declare (ignore record))
                                   (error "must not run"))
                                 :now 101)
        (is (null result))
        (is (eq :running (idempotency-record-status record)))))
    (let ((unknown (idempotency-begin store "pconf-scope" "pconf-unknown"
                                      "hash-3" :status :unknown :now 100)))
      (is (eq :unknown (idempotency-record-status unknown)))
      (multiple-value-bind (result record)
          (call-with-idempotency store "pconf-scope" "pconf-unknown" "hash-3"
                                 (lambda (record)
                                   (declare (ignore record))
                                   (error "must not run"))
                                 :now 101)
        (is (null result))
        (is (eq :unknown (idempotency-record-status record)))))
    (multiple-value-bind (result record)
        (call-with-idempotency store "pconf-scope" "pconf-retry" "hash-4"
                               (lambda (record)
                                 (declare (ignore record))
                                 (incf calls)
                                 :first)
                               :now 200 :expires-at 210)
      (is (eq :first result))
      (is (eq :completed (idempotency-record-status record))))
    (multiple-value-bind (result record)
        (call-with-idempotency store "pconf-scope" "pconf-retry" "hash-4"
                               (lambda (record)
                                 (declare (ignore record))
                                 (incf calls)
                                 :second)
                               :now 220)
      (is (eq :second result))
      (is (eq :completed (idempotency-record-status record)))
      (is (>= (idempotency-record-created-at record) 220)))
    (handler-case
        (call-with-idempotency store "pconf-scope" "pconf-fail" "hash-5"
                               (lambda (record)
                                 (declare (ignore record))
                                 (error "pconf boom"))
                               :now 300)
      (error () nil))
    (is (eq :failed (idempotency-record-status
                     (idempotency-lookup store "pconf-scope" "pconf-fail"))))
    (multiple-value-bind (result record)
        (call-with-idempotency store "pconf-scope" "pconf-fail" "hash-5"
                               (lambda (record)
                                 (declare (ignore record))
                                 :recovered)
                               :now 301)
      (is (eq :recovered result))
      (is (eq :completed (idempotency-record-status record))))
    (is (= 0 (length (idempotency-records store :scope "other-scope"))))
    (is (= 3 (length (idempotency-records store :scope "pconf-scope"
                                                 :status :completed))))))

(defun pconf-check-runtime-lease-store-contract (store)
  (let* ((runtime-id "pconf-runtime")
         (lease1 (acquire-runtime-lease store runtime-id
                                        :owner "owner-a"
                                        :ttl 10
                                        :now 100)))
    (is (= 1 (runtime-lease-epoch lease1)))
    (is (eq :active (runtime-lease-status lease1)))
    (is (= 110 (runtime-lease-expires-at lease1)))
    (is (= 1 (runtime-lease-epoch (current-runtime-lease store runtime-id))))
    (is (runtime-lease-valid-p store runtime-id 1 :now 105))
    (is (not (runtime-lease-valid-p store runtime-id 1 :now 110)))
    (signals runtime-lease-conflict
      (acquire-runtime-lease store runtime-id :owner "owner-b" :now 109))
    (let ((renewed (renew-runtime-lease store runtime-id 1
                                        :ttl 20 :now 105)))
      (is (= 125 (runtime-lease-expires-at renewed)))
      (is (= 105 (runtime-lease-heartbeat-at renewed))))
    (signals runtime-lease-lost
      (renew-runtime-lease store runtime-id 2 :now 106))
    (signals invalid-persistence-config
      (acquire-runtime-lease store runtime-id :lease-seconds 10 :now 110))
    (signals error
      (apply #'renew-runtime-lease store runtime-id 1
             '(:lease-seconds 10 :now 106)))
    (let ((lease2 (acquire-runtime-lease store runtime-id
                                         :owner "owner-b"
                                         :ttl 10
                                         :now 125)))
      (is (= 2 (runtime-lease-epoch lease2)))
      (is (not (runtime-lease-valid-p store runtime-id 1 :now 126)))
      (is (runtime-lease-valid-p store runtime-id 2 :now 126))
      (signals runtime-lease-lost
        (renew-runtime-lease store runtime-id 1 :now 126))
      (let ((released (release-runtime-lease store runtime-id 2 :now 127)))
        (is (eq :released (runtime-lease-status released))))
      (signals runtime-lease-lost
        (release-runtime-lease store runtime-id 2 :now 128))
      (let ((lease3 (acquire-runtime-lease store runtime-id
                                           :owner "owner-c" :now 130)))
        (is (= 3 (runtime-lease-epoch lease3)))
        (is (equal "owner-c" (runtime-lease-owner lease3)))))))

(defun pconf-check-reconciliation-service-contract (service)
  (let* ((intent (record-side-effect-intent
                  service :id "pconf-effect-1"
                          :idempotency-key "pconf-effect-key-1"
                          :tool-call-id "pconf-call-1"
                          :session-id "pconf-session-1"
                          :evidence (list :status :unknown))))
    (is (equal "pconf-effect-1" (side-effect-record-id intent)))
    (is (equal "pconf-effect-1"
               (side-effect-record-id
                (record-side-effect-intent
                 service :id "pconf-effect-ignored"
                         :idempotency-key "pconf-effect-key-1"
                         :tool-call-id "pconf-call-1"))))
    (is (equal "pconf-effect-key-1"
               (side-effect-record-idempotency-key
                (find-side-effect-record service "pconf-effect-1"))))
    (is (equal "pconf-effect-1"
               (side-effect-record-id
                (find-side-effect-record service "pconf-effect-key-1"))))
    (is (= 1 (length (unresolved-side-effects service))))
    (is (eq :reconcile
            (reconciliation-decision service "pconf-effect-1"
                                     :evidence (list :status :unknown))))
    (multiple-value-bind (record decision)
        (reconcile-side-effect service "pconf-effect-1"
                               (list :status :completed :result (list :ok t)))
      (is (eq :resume decision))
      (is (eq :completed (side-effect-record-status record)))
      (is (equal (list :ok t) (side-effect-record-result record))))
    (is (null (unresolved-side-effects service)))
    (let* ((retry-intent (record-side-effect-intent
                          service :idempotency-key "pconf-effect-key-2"
                                  :tool-call-id "pconf-call-2"))
           (retry-record (reconcile-side-effect
                          service (side-effect-record-id retry-intent)
                          (list :status :not-executed))))
      (is (eq :retry-safe (side-effect-record-status retry-record))))
    (let* ((manual-intent (record-side-effect-intent
                           service :idempotency-key "pconf-effect-key-3"))
           (manual-record (reconcile-side-effect
                           service (side-effect-record-id manual-intent)
                           (list :status :manual))))
      (is (eq :manual (side-effect-record-status manual-record))))
    (signals invalid-persistent-entity
      (reconciliation-decision service "missing-pconf-effect"
                               :evidence (list :status :manual)))
    (signals invalid-persistent-entity
      (reconcile-side-effect service "pconf-effect-1" :not-a-plist))
    (is (= 3 (length (side-effect-records service))))))

(defun pconf-session-events ()
  (let ((call (make-tool-call :id "pconf-call-1" :name :echo
                              :arguments (list :text "hi"))))
    (list
     (make-turn-start-event :turn 1)
     (make-message-event :message (make-user-message "pconf prompt")
                         :delivery :normal :turn 1)
     (make-step-start-event :turn 1 :step 1 :kind :model)
     (make-step-end-event :turn 1 :step 1 :kind :model :status :ok)
     (make-step-start-event :turn 1 :step 2 :kind :tool)
     (make-tool-call-event :turn 1 :step 2 :tool-call call)
     (make-tool-result-event :turn 1 :step 2 :tool-call-id "pconf-call-1"
                             :tool-name :echo :observation "echo:hi"
                             :status :ok :outcome :completed)
     (make-step-end-event :turn 1 :step 2 :kind :tool :status :ok)
     (make-turn-end-event :turn 1 :status :ok :stop-reason :completed))))

(defun pconf-append-backend-events (backend session-id events &key metadata)
  (let ((handle (open-session-handle backend session-id :mode :write
                                     :metadata metadata :recover nil)))
    (unwind-protect
         (progn
           (session-handle-append-events handle events)
           (session-handle-flush handle))
      (session-handle-close handle))))

(defun pconf-check-session-replay-export-fork-contract (backend)
  (let ((events (pconf-session-events))
        (source-id "pconf-session-source"))
    (pconf-append-backend-events backend source-id events
                                 :metadata (list :title "pconf source" :note :keep))
    (labels ((open-source ()
               (open-session-handle backend source-id :mode :read :recover nil)))
      (let ((handle (open-source)))
        (unwind-protect
             (let* ((log (session-handle-log handle))
                    (replayed (replay-session-log log))
                    (export-data (session-handle-export-data handle))
                    (markdown (session-handle-export-markdown handle)))
               (is (= (length events) (session-log-length log)))
               (is (= 2 (conversation-length
                         (session-log-replay-conversation replayed))))
               (is (eq log (session-log-validate log)))
               (is (string= "pconf-session-source"
                            (getf export-data :id)))
               (is (= (length events) (getf export-data :event-count)))
               (is (search "pconf-session-source" markdown))
               (is (search "pconf source" markdown))
               (is (null (getf export-data :lineage))))
          (session-handle-close handle)))
      (let ((fork (session-fork backend source-id "pconf-session-fork"
                                :cut-sequence 2
                                :metadata (list :note "forked"))))
        (unwind-protect
             (progn
               (is (string= "pconf-session-fork" (session-handle-id fork)))
               (is (equal (list :forked-from source-id :fork-sequence 2)
                          (session-lineage fork)))
               (is (equal "forked" (getf (session-handle-metadata fork) :note))))
          (session-handle-close fork)))
      (let* ((source (open-source))
             (fork (open-session-handle backend "pconf-session-fork"
                                        :mode :read :recover nil)))
        (unwind-protect
             (progn
               (is (= (length events)
                      (session-log-length (session-handle-log source))))
               (is (equal (list :forked-from source-id :fork-sequence 2)
                          (session-lineage fork)))
               (is (>= (session-log-length (session-handle-log fork)) 2))
               (is (= 2 (getf (getf (session-handle-export-data fork) :lineage)
                               :fork-sequence)))
               (is (= (length events)
                      (session-log-length (session-handle-log source)))))
          (session-handle-close source)
          (session-handle-close fork)))
      (let ((full (session-fork backend source-id "pconf-session-fork-full")))
        (unwind-protect
             (progn
               (is (string= "pconf-session-fork-full" (session-handle-id full)))
               (is (equal (list :forked-from source-id
                                :fork-sequence (length events))
                          (session-lineage full))))
          (session-handle-close full)))
      (signals session-already-exists
        (session-fork backend source-id "pconf-session-fork"))
      (signals invalid-session-query
        (session-fork backend source-id source-id)))))

(defun pconf-check-checkpoint-storage-contract (store)
  (let* ((id "pconf-storage-checkpoint")
         (owner "pconf-storage-owner")
         (payload (list :messages '((:role "user" :content "hi")) :step 7))
         (checkpoint (make-agent-checkpoint
                      :id id :run-id owner :sequence-no 1
                      :payload payload)))
    (signals checkpoint-invalid
      (store-checkpoint-metadata store checkpoint))
    (let ((hash (store-checkpoint-payload store id payload)))
      (is (string= hash (checkpoint-payload-hash checkpoint)))
      (store-checkpoint-metadata store checkpoint)
      (is (null (checkpoint-payload checkpoint))
          "Stored metadata must not embed the payload copy.")
      (is (equal payload (load-checkpoint-payload store id)))
      (let ((metadata (load-checkpoint-metadata store id)))
        (is (string= hash (checkpoint-payload-hash metadata)))
        (is (equal owner (checkpoint-owner-id metadata)))
        (is (eq :agent-run (checkpoint-owner-type metadata)))
        (is (equal id (checkpoint-id (first (list-checkpoint-metadata store owner))))))
      (is (eq t (verify-checkpoint-integrity store id)))
      (is (= 1 (length (list-checkpoint-metadata store owner :limit 1))))
      (signals checkpoint-invalid
        (store-checkpoint-metadata
         store
         (make-agent-checkpoint
          :id "pconf-storage-mismatch" :run-id owner :sequence-no 2
          :payload (list :step 8))))
      (store-checkpoint-payload store "pconf-storage-mismatch" (list :step 8))
      (signals checkpoint-invalid
        (store-checkpoint-metadata
         store
         (make-agent-checkpoint
          :id "pconf-storage-mismatch" :run-id owner :sequence-no 2
          :payload-hash (persistence-digest (list :other))
          :payload (list :step 8))))
      (let ((invalidated (mark-checkpoint-invalid store id "corrupted")))
        (is (eq :invalidated (checkpoint-status invalidated)))
        (signals checkpoint-invalid (verify-checkpoint-integrity store id)))
      (let ((expired (make-agent-checkpoint
                      :id "pconf-storage-expired" :run-id owner :sequence-no 3
                      :payload (list :step 9))))
        (store-checkpoint-payload store (checkpoint-id expired)
                                  (checkpoint-payload expired))
        (store-checkpoint-metadata store expired))
      (is (>= (delete-expired-checkpoints
               store :before (+ (persistence-now) 3600))
              2))
      (signals checkpoint-invalid (load-checkpoint-metadata store id))
      (signals checkpoint-invalid (load-checkpoint-payload store id)))))

(defmethod upcast-event ((event-type (eql :pconf-upcast))
                         from-version to-version payload)
  (if (and (= from-version 1) (= to-version 2))
      (list :new (getf payload :old))
      (error 'event-schema-invalid
             :reason "Unsupported pconf upcast.")))

(test persistence-rfc0015-upcasting-and-recovery-primitives
  (let ((registry (make-persistence-codec-registry)))
    (with-persistence-codec-registry (registry)
      (register-persistence-event-codec
       registry :type :pconf-upcast :version 1
       :encoder #'identity :decoder (lambda (payload) (list :v1 payload)))
      (register-persistence-event-codec
       registry :type :pconf-upcast :version 2
       :encoder #'identity :decoder (lambda (payload) (list :v2 payload)))
      (register-persistence-event-codec
       registry :type :pconf-no-upcaster :version 1
       :encoder #'identity :decoder #'identity)
      (register-persistence-event-codec
       registry :type :pconf-no-upcaster :version 2
       :encoder #'identity :decoder #'identity)
      (is (equal '(:new 1)
                 (upcast-event-payload :pconf-upcast '(:old 1) 1 2)))
      (is (equal '(:old 1)
                 (upcast-event-payload :pconf-upcast '(:old 1) 1 1)))
      (multiple-value-bind (decoded target)
          (decode-persistent-event-payload :pconf-upcast '(:old 1)
                                           :schema-version 1 :target-version :latest
                                           :registry registry)
        (is (equal '(:v2 (:new 1)) decoded))
        (is (= 2 target)))
      (multiple-value-bind (decoded target)
          (decode-persistent-event-payload :pconf-upcast '(:old 5)
                                           :schema-version 1 :registry registry)
        (is (equal '(:v2 (:new 5)) decoded))
        (is (= 2 target)))
      (let ((event (persistent-event-from-data
                    (list :id "pconf-upcast-event" :aggregate-type :task
                          :aggregate-id "pconf-upcast-aggregate" :sequence 1
                          :event-type :pconf-upcast :schema-version 1
                          :payload '(:old 42))
                    :target-version :latest :registry registry)))
        (is (= 2 (persistent-event-schema-version event)))
        (is (equal '(:v2 (:new 42)) (persistent-event-payload event))))
      (signals event-schema-invalid
        (decode-persistent-event-payload :pconf-no-upcaster '(:x 1)
                                         :schema-version 1 :target-version :latest
                                         :registry registry))
      (signals event-schema-invalid
        (decode-persistent-event-payload :pconf-upcast '(:old 1)
                                         :schema-version 3 :target-version :latest
                                         :registry registry))
      (signals invalid-persistence-codec
        (decode-persistent-event-payload :pconf-unregistered '(:x 1)
                                         :registry registry))))
  (let* ((store (make-memory-event-store))
         (aggregate "pconf-range-aggregate"))
    (dolist (index '(1 2 3))
      (append-event
       store
       (make-persistent-event :event-id (format nil "pconf-range-~D" index)
                              :aggregate-type :task :aggregate-id aggregate
                              :event-type :created :payload (list :index index))))
    (is (= 3 (length (read-event-range store aggregate :aggregate-type :task))))
    (let ((range (read-event-range store aggregate :aggregate-type :task
                                               :from-sequence 2 :limit 1)))
      (is (= 1 (length range)))
      (is (= 2 (persistent-event-sequence (first range)))))
    (is (= 1 (length (replay-events store aggregate :aggregate-type :task
                                                    :from-sequence 3))))
    (append-event
     store
     (make-persistent-event :event-id "pconf-range-linked"
                            :aggregate-type :task :aggregate-id "pconf-linked-aggregate"
                            :event-type :created :payload (list :linked t)
                            :run-id "pconf-run-ref" :task-id "pconf-task-ref"))
    (is (= 1 (length (query-events store :run-id "pconf-run-ref"))))
    (is (= 1 (length (query-events store :task-id "pconf-task-ref"))))
    (is (= 1 (length (read-event-range store "pconf-linked-aggregate"
                                       :aggregate-type :task)))))
  (let* ((repository (make-memory-state-repository))
         (running (make-persistent-record
                   :id "pconf-candidate-running" :kind :task
                   :payload (list :status :running :owner "runtime-a")))
         (completed (make-persistent-record
                     :id "pconf-candidate-completed" :kind :task
                     :payload (list :status :completed :owner "runtime-a")))
         (workflow (make-persistent-record
                    :id "pconf-candidate-workflow" :kind :workflow
                    :payload (list :status :queued :runtime-id "runtime-b"))))
    (repository-save repository running)
    (repository-save repository completed)
    (repository-save repository workflow)
    (let ((candidates (find-incomplete-executions repository)))
      (is (= 2 (length candidates)))
      (is (null (find "pconf-candidate-completed" candidates
                      :key #'entity-id :test #'equal))))
    (is (= 1 (length (find-incomplete-executions repository :kind :workflow))))
    (is (= 1 (length (find-incomplete-executions repository :owner "runtime-a"))))
    (is (= 1 (length (find-incomplete-executions repository :limit 1)))))
  (let ((service (make-reconciliation-service)))
    (let ((record (record-reconciliation-required
                   service "pconf-unknown-execution"
                   (list :reason :timeout :execution-id "pconf-unknown-execution"))))
      (is (eq :indeterminate (side-effect-record-status record)))
      (is (side-effect-record-reconciliation-required-p record))
      (is (equal :timeout (getf (side-effect-record-evidence record) :reason)))
      (is (= 1 (length (unresolved-side-effects service))))
      (is (eq record (record-reconciliation-required
                      service "pconf-unknown-execution" (list :reason :still-unknown)))
          "Reconciliation-required recording must be idempotent by execution id.")))
  (let ((store (make-memory-runtime-lease-store)))
    (let ((lease (acquire-runtime-lease store "pconf-lease-runtime"
                                        1 :ttl 10 :now 0)))
      (is (= 1 (runtime-lease-epoch lease)))
      (is (= 10 (runtime-lease-expires-at lease)))
      (signals runtime-lease-conflict
        (acquire-runtime-lease store "pconf-lease-runtime"
                               :epoch 2 :ttl 10 :now 5))
      (let ((renewed (renew-runtime-lease store "pconf-lease-runtime" 1
                                          :ttl 5 :now 5)))
        (is (= 10 (runtime-lease-expires-at renewed))))
      (release-runtime-lease store "pconf-lease-runtime" 1 :now 6)
      (signals runtime-lease-conflict
        (acquire-runtime-lease store "pconf-lease-runtime"
                               :epoch 1 :ttl 10 :now 7))
      (is (= 2 (runtime-lease-epoch
                (acquire-runtime-lease store "pconf-lease-runtime"
                                       :epoch 2 :ttl 10 :now 7))))))
  (let ((registry (make-schema-migration-registry)))
    (let ((m1 (make-schema-migration
               :version "001-initial"
               :checksum (schema-migration-checksum-for "001-initial")
               :up (lambda () :applied-1)))
          (m2 (make-schema-migration
               :version "002-more"
               :checksum (schema-migration-checksum-for "002-more")
               :up (lambda () :applied-2))))
      (is (eq m1 (register-schema-migration registry m1)))
      (is (eq m2 (register-schema-migration registry m2)))
      (signals invalid-persistence-migration
        (register-schema-migration registry
                                   (make-schema-migration
                                    :version "001-initial"
                                    :checksum (schema-migration-checksum-for "nope")
                                    :up (lambda () :nope))))
      (is (eq m1 (find-schema-migration registry "001-initial")))
      (is (equal (list "001-initial" "002-more")
                 (mapcar #'schema-migration-version
                         (list-schema-migrations registry))))
      (is (equal (list "002-more")
                 (mapcar #'schema-migration-version
                         (pending-schema-migrations registry '("001-initial")))))
      (is (eq t (verify-applied-schema-migrations
                 registry
                 (list (list :version "001-initial"
                             :checksum (schema-migration-checksum-for "001-initial"))))))
      (signals invalid-persistence-migration
        (verify-applied-schema-migrations
         registry
         (list (list :version "001-initial" :checksum "changed"))))
      (signals invalid-persistence-migration
        (verify-applied-schema-migrations
         registry
         (list (list :version "999-missing" :checksum "unknown")))))))

(test persistence-conformance-memory-backends
  (pconf-check-state-repository-contract (make-memory-state-repository))
  (pconf-check-event-store-contract (make-memory-event-store))
  (pconf-check-checkpoint-store-contract (make-memory-checkpoint-store))
  (pconf-check-checkpoint-storage-contract (make-memory-checkpoint-store))
  (pconf-check-definition-snapshot-store-contract
   (make-memory-definition-snapshot-store))
  (pconf-check-outbox-store-contract (make-memory-outbox-store))
  (pconf-check-inbox-store-contract (make-memory-inbox-store))
  (pconf-check-idempotency-store-contract (make-memory-idempotency-store))
  (pconf-check-runtime-lease-store-contract (make-memory-runtime-lease-store))
  (pconf-check-reconciliation-service-contract (make-reconciliation-service))
  (pconf-check-session-replay-export-fork-contract (make-memory-session-backend)))

(test persistence-conformance-file-backends
  (session-with-temp-dir (directory)
    (let ((state-dir (merge-pathnames "state/" directory))
          (checkpoint-dir (merge-pathnames "checkpoints/" directory))
          (definition-dir (merge-pathnames "definitions/" directory))
          (outbox-dir (merge-pathnames "outbox/" directory))
          (inbox-dir (merge-pathnames "inbox/" directory))
          (idempotency-dir (merge-pathnames "idempotency/" directory))
          (lease-dir (merge-pathnames "leases/" directory))
          (reconciliation-dir (merge-pathnames "reconciliation/" directory))
          (session-dir (merge-pathnames "sessions/" directory)))
      (pconf-check-state-repository-contract
       (make-file-state-repository :directory state-dir))
      (let ((reopened (make-file-state-repository :directory state-dir)))
        (is (= 1 (length (repository-list reopened))))
        (is (repository-exists-p reopened "pconf-record-keep")))
      (pconf-check-checkpoint-store-contract
       (make-file-checkpoint-store :directory checkpoint-dir))
      (let ((reopened (make-file-checkpoint-store :directory checkpoint-dir)))
        (is (equal "checkpoint-pconf-checkpoint-run-1"
                   (checkpoint-id (latest-checkpoint reopened "pconf-checkpoint-run"))))
        (is (eq :invalidated
                (checkpoint-status
                 (load-checkpoint reopened "checkpoint-pconf-checkpoint-run-2")))))
      (pconf-check-checkpoint-storage-contract
       (make-file-checkpoint-store
        :directory (merge-pathnames "checkpoint-storage/" directory)))
      (pconf-check-definition-snapshot-store-contract
       (make-file-definition-snapshot-store :directory definition-dir))
      (let ((reopened (make-file-definition-snapshot-store :directory definition-dir)))
        (is (not (null (find-definition-snapshot reopened "pconf-definition" "1")))))
      (pconf-check-outbox-store-contract
       (make-file-outbox-store :directory outbox-dir))
      (let ((reopened (make-file-outbox-store :directory outbox-dir)))
        (is (= 2 (outbox-count reopened)))
        (is (= 1 (length (outbox-records reopened :status :published))))
        (is (= 1 (length (outbox-records reopened :status :dead-letter)))))
      (pconf-check-inbox-store-contract
       (make-file-inbox-store :directory inbox-dir))
      (let ((reopened (make-file-inbox-store :directory inbox-dir)))
        (is (eq :processed
                (inbox-record-status
                 (find-inbox-record reopened "pconf-consumer" "pconf-inbox-event"))))
        (is (eq :processed
                (inbox-record-status
                 (find-inbox-record reopened "pconf-consumer-2" "pconf-inbox-fail")))))
      (pconf-check-idempotency-store-contract
       (make-file-idempotency-store :directory idempotency-dir))
      (let ((reopened (make-file-idempotency-store :directory idempotency-dir)))
        (let ((record (idempotency-lookup reopened "pconf-scope" "pconf-key")))
          (is (not (null record)))
          (is (eq :completed (idempotency-record-status record)))
          (is (equal (list :value 42) (idempotency-record-result record)))))
      (pconf-check-runtime-lease-store-contract
       (make-file-runtime-lease-store :directory lease-dir))
      (let ((reopened (make-file-runtime-lease-store :directory lease-dir)))
        (let ((lease (current-runtime-lease reopened "pconf-runtime")))
          (is (not (null lease)))
          (is (= 3 (runtime-lease-epoch lease)))
          (is (equal "owner-c" (runtime-lease-owner lease)))))
      (pconf-check-reconciliation-service-contract
       (make-file-reconciliation-service :directory reconciliation-dir))
      (let ((reopened (make-file-reconciliation-service :directory reconciliation-dir)))
        (is (= 3 (length (side-effect-records reopened))))
        (is (eq :completed
                (side-effect-record-status
                 (find-side-effect-record reopened "pconf-effect-1")))))
      (pconf-check-session-replay-export-fork-contract
       (make-file-session-backend :directory session-dir))
      (let ((reopened (make-file-session-backend :directory session-dir)))
        (let ((source (open-session-handle reopened "pconf-session-source"
                                           :mode :read :recover nil))
              (fork (open-session-handle reopened "pconf-session-fork"
                                         :mode :read :recover nil)))
          (unwind-protect
               (progn
                 (is (= (length (pconf-session-events))
                        (session-log-length (session-handle-log source))))
                 (is (equal (list :forked-from "pconf-session-source"
                                  :fork-sequence 2)
                            (session-lineage fork))))
            (session-handle-close source)
            (session-handle-close fork)))))))

(defun pconf-recovery-stores (&key (session-backend (make-memory-session-backend))
                                    (event-store (make-memory-event-store))
                                    (checkpoint-store (make-memory-checkpoint-store))
                                    (definition-store (make-memory-definition-snapshot-store))
                                    (state-repository (make-memory-state-repository))
                                    (outbox (make-memory-outbox-store))
                                    (inbox (make-memory-inbox-store))
                                    (idempotency-store (make-memory-idempotency-store))
                                    (runtime-lease-store (make-memory-runtime-lease-store))
                                    (reconciliation-service (make-reconciliation-service)))
  (list :session-backend session-backend
        :event-store event-store
        :checkpoint-store checkpoint-store
        :definition-store definition-store
        :state-repository state-repository
        :outbox outbox
        :inbox inbox
        :idempotency-store idempotency-store
        :runtime-lease-store runtime-lease-store
        :reconciliation-service reconciliation-service))

(defun pconf-run-recovery-scenario (stores &key reopen)
  (let* ((backend (getf stores :session-backend))
         (event-store (getf stores :event-store))
         (checkpoint-store (getf stores :checkpoint-store))
         (definition-store (getf stores :definition-store))
         (state-repository (getf stores :state-repository))
         (outbox (getf stores :outbox))
         (inbox (getf stores :inbox))
         (idempotency (getf stores :idempotency-store))
         (lease-store (getf stores :runtime-lease-store))
         (reconciliation (getf stores :reconciliation-service)))
    (create-definition-snapshot
     definition-store
     (list :id "pconf-recovery-definition-snapshot"
           :definition-id "pconf-recovery-agent"
           :definition-version "1"
           :normalized-content (list :model "pconf-model")))
    (create-checkpoint
     checkpoint-store
     (list :run-id "pconf-recovery-run"
           :event-position 3
           :definition-snapshot-id "pconf-recovery-definition-snapshot"
           :payload (list :step 1 :messages '()))
     :reason "before-crash")
    (pconf-append-backend-events
     backend "pconf-recovery-run"
     (list
      (make-turn-start-event :turn 1)
      (make-step-start-event :turn 1 :step 1 :kind :model)
      (make-tool-intent-event :turn 1 :step 1 :tool-call-id "pconf-recovery-call"
                              :tool-id :bash :arguments nil
                              :side-effect-p t)))
    (persist-state
     state-repository
     (make-persistent-record
      :id "pconf-recovery-task" :kind :task
      :payload (list :status :running :title "recover me")))
    (let* ((event (pconf-make-event :task "pconf-recovery-outbox"
                                    :created
                                    :event-id "pconf-recovery-outbox-event"
                                    :payload (list :status :pending)))
           (outbox-record (enqueue-outbox outbox event "pconf-recovery-dest")))
      (declare (ignore outbox-record))
      (multiple-value-bind (value record)
          (call-with-idempotency
           idempotency "recovery" "pconf-recovery-idempotency" "hash"
           (lambda (record)
             (declare (ignore record))
             :recorded)
           :now 10)
        (declare (ignore record))
        (is (eq :recorded value))))
    (multiple-value-bind (record created-p)
        (inbox-receive inbox "pconf-recovery-consumer" "pconf-recovery-event")
      (declare (ignore record))
      (is (not (null created-p))))
    (let ((manager (make-recovery-manager
                    :runtime-id "pconf-recovery-runtime"
                    :session-backend backend
                    :event-store event-store
                    :state-repository state-repository
                    :checkpoint-store checkpoint-store
                    :definition-store definition-store
                    :reconciliation-service reconciliation
                    :runtime-lease-store lease-store
                    :lease-seconds 30)))
      (initialize-recovery-manager manager :now 100)
      (is (= 1 (recovery-runtime-epoch manager)))
      (let ((runs (scan-incomplete-runs manager))
            (tasks (scan-incomplete-tasks manager)))
        (is (= 1 (length runs)))
        (is (equal "pconf-recovery-run" (recovery-candidate-id (first runs))))
        (is (eq :reconcile (recovery-candidate-decision (first runs))))
        (is (= 1 (length tasks)))
        (is (equal "pconf-recovery-task" (recovery-candidate-id (first tasks)))))
      (let* ((run (first (scan-incomplete-runs manager)))
             (checkpoint (select-recovery-checkpoint manager run)))
        (is (not (null checkpoint)))
        (is (equal "checkpoint-pconf-recovery-run-1" (checkpoint-id checkpoint))))
      (let ((report (run-recovery-cycle manager :now 100)))
        (is (eq :completed (getf report :status)))
        (is (= 2 (getf report :candidates)))
        (is (= 2 (getf report :attempts))))
      (let ((effects (unresolved-side-effects reconciliation)))
        (is (= 1 (length effects)))
        (is (equal "pconf-recovery-call"
                   (side-effect-record-tool-call-id (first effects)))))
      (let ((reader (open-session-handle backend "pconf-recovery-run"
                                         :mode :read :recover nil)))
        (unwind-protect
             (let* ((events (session-log-events (session-handle-log reader)))
                    (unknown (find-if
                              (lambda (event)
                                (and (typep event 'tool-result-event)
                                     (equal "pconf-recovery-call"
                                            (tool-result-event-tool-call-id event))))
                              events)))
               (is (not (null unknown)))
               (is (eq :unknown (tool-result-event-outcome unknown))))
          (session-handle-close reader)))
      (signals runtime-lease-lost
        (run-recovery-cycle manager :now 200))
      (let* ((next-stores (if reopen
                              (funcall reopen)
                              stores))
             (next (make-recovery-manager
                    :runtime-id "pconf-recovery-runtime"
                    :session-backend (getf next-stores :session-backend)
                    :event-store (getf next-stores :event-store)
                    :state-repository (getf next-stores :state-repository)
                    :checkpoint-store (getf next-stores :checkpoint-store)
                    :definition-store (getf next-stores :definition-store)
                    :reconciliation-service (getf next-stores :reconciliation-service)
                    :runtime-lease-store (getf next-stores :runtime-lease-store)
                    :lease-seconds 30)))
        (initialize-recovery-manager next :now 200)
        (is (= 2 (recovery-runtime-epoch next)))
        (is (not (runtime-lease-valid-p
                  (getf next-stores :runtime-lease-store)
                  "pconf-recovery-runtime" 1 :now 201)))
        (let ((report (run-recovery-cycle next :now 201)))
          (is (eq :completed (getf report :status)))
          (is (null (find :agent-run (getf report :results)
                          :key #'recovery-result-kind :test #'eq))))
        (let ((effects (unresolved-side-effects
                        (getf next-stores :reconciliation-service))))
          (is (= 1 (length effects)))
          (is (eq :retry-safe
                  (side-effect-record-status
                   (reconcile-side-effect
                    (getf next-stores :reconciliation-service)
                    (side-effect-record-id (first effects))
                    (list :status :not-executed))))))))))

(test persistence-conformance-recovery-memory-backends
  (let ((platform (make-fake-platform :now 0.0d0 :universal-time 1000)))
    (with-platform (platform)
      (pconf-run-recovery-scenario (pconf-recovery-stores)))))

(test persistence-conformance-recovery-file-backends
  (let ((platform (make-fake-platform :now 0.0d0 :universal-time 1000)))
    (with-platform (platform)
      (session-with-temp-dir (directory)
        (let* ((session-dir (merge-pathnames "sessions/" directory))
               (checkpoint-dir (merge-pathnames "checkpoints/" directory))
               (definition-dir (merge-pathnames "definitions/" directory))
               (state-dir (merge-pathnames "state/" directory))
               (outbox-dir (merge-pathnames "outbox/" directory))
               (inbox-dir (merge-pathnames "inbox/" directory))
               (idempotency-dir (merge-pathnames "idempotency/" directory))
               (lease-dir (merge-pathnames "leases/" directory))
               (reconciliation-dir (merge-pathnames "reconciliation/" directory))
               (build-stores
                 (lambda ()
                   (let* ((backend (make-file-session-backend :directory session-dir))
                          (event-store (make-session-event-store :backend backend)))
                     (pconf-recovery-stores
                      :session-backend backend
                      :event-store event-store
                      :checkpoint-store (make-file-checkpoint-store :directory checkpoint-dir)
                      :definition-store (make-file-definition-snapshot-store :directory definition-dir)
                      :state-repository (make-file-state-repository :directory state-dir)
                      :outbox (make-file-outbox-store :directory outbox-dir)
                      :inbox (make-file-inbox-store :directory inbox-dir)
                      :idempotency-store (make-file-idempotency-store :directory idempotency-dir)
                      :runtime-lease-store (make-file-runtime-lease-store :directory lease-dir)
                      :reconciliation-service (make-file-reconciliation-service
                                               :directory reconciliation-dir))))))
          (pconf-run-recovery-scenario (funcall build-stores)
                                       :reopen build-stores)
          (let ((stores (funcall build-stores)))
            (is (= 1 (outbox-count (getf stores :outbox))))
            (is (eq :pending
                    (outbox-record-status
                     (first (outbox-records (getf stores :outbox))))))
            (is (eq :received
                    (inbox-record-status
                     (find-inbox-record (getf stores :inbox)
                                        "pconf-recovery-consumer"
                                        "pconf-recovery-event"))))
            (is (eq :completed
                    (idempotency-record-status
                     (idempotency-lookup (getf stores :idempotency-store)
                                         "recovery"
                                         "pconf-recovery-idempotency"))))
            (let ((lease (current-runtime-lease (getf stores :runtime-lease-store)
                                                "pconf-recovery-runtime")))
              (is (not (null lease)))
              (is (= 2 (runtime-lease-epoch lease))))))))))
