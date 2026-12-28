(in-package #:ailh-tests)

(in-suite :ailh-m33)

(defun m33-make-event (aggregate-type aggregate-id event-type &key payload
                                                             idempotency-key metadata
                                                             event-id sequence)
  (make-persistent-event
   :event-id event-id
   :aggregate-type aggregate-type
   :aggregate-id aggregate-id
   :event-type event-type
   :payload payload
   :idempotency-key idempotency-key
   :metadata metadata
   :sequence sequence))

(test m33-state-repository-transactions-and-versioning
  (let* ((repository (make-memory-state-repository))
         (entity (make-persistent-record
                  :id "record-1"
                  :kind :task
                  :payload (list :status :pending :title "first")))
         (service (make-persistence-service :state-repository repository)))
    (is (null (repository-get repository "record-1")))
    (is (not (repository-exists-p repository "record-1")))
    (is (eq entity (persist-state repository entity)))
    (is (= 1 (entity-version entity)))
    (is (not (null (entity-created-at entity))))
    (is (not (null (entity-updated-at entity))))
    (is (repository-exists-p repository "record-1"))
    (let ((loaded (repository-get repository "record-1")))
      (is (eq entity loaded))
      (is (eq :task (persistent-record-kind loaded)))
      (is (eq :pending (getf (persistent-record-payload loaded) :status))))
    ;; Optimistic concurrency.
    (signals aggregate-version-mismatch
      (repository-save repository
                       (make-persistent-record :id "record-1" :kind :task
                                               :payload (list :status :completed))
                       :expected-version 99))
    (let ((updated (repository-save
                    repository
                    (make-persistent-record :id "record-1" :kind :task
                                            :payload (list :status :completed))
                    :expected-version 1)))
      (is (= 2 (entity-version updated)))
      (is (eq :completed (getf (persistent-record-payload updated) :status))))
    (let ((second (persist-state repository
                                 (make-persistent-record
                                  :id "record-2" :kind :task
                                  :payload (list :status :pending)))))
      (is (= 1 (entity-version second))))
    (is (= 2 (length (repository-list repository))))
    (is (= 1 (length (repository-list repository :filters '(:status :pending)))))
    (is (= 1 (length (repository-list repository :limit 1 :offset 1))))
    (signals aggregate-version-mismatch
      (repository-delete repository "record-1" :expected-version 1))
    (is (repository-delete repository "record-1" :expected-version 2))
    (is (not (repository-exists-p repository "record-1")))
    (is (null (repository-delete repository "record-1")))
    ;; Transaction seam and commit-state-transition happy path.
    (call-with-transaction service (lambda () :ok))
    (let* ((new-state (make-persistent-record :id "work-1" :kind :workflow
                                              :payload (list :status :running)))
           (event (m33-make-event :workflow "work-1" :run-started
                                  :payload (list :status :running))))
      (multiple-value-bind (stored stored-event outbox-record)
          (commit-state-transition service :workflow new-state event
                                   :repository-key :default
                                   :outbox-destination "runtime-event-bus")
        (is (eq new-state stored))
        (is (eq event stored-event))
        (is (not (null outbox-record)))
        (is (eq :pending (outbox-record-status outbox-record)))
        (is (eq :running (getf (persistent-record-payload
                               (repository-get repository "work-1"))
                              :status)))
        (is (= 1 (get-event-position
                  (persistence-service-event-store service) :workflow "work-1")))))
    ;; Rollback state when event append fails after state write.
    (let* ((before (repository-get repository "work-1"))
           (before-version (entity-version before))
           (bad-event (m33-make-event :workflow "work-1" :bad-event
                                      :payload (list :status :bad))))
      (setf (persistent-event-sequence bad-event) 99)
      (signals event-sequence-conflict
        (commit-state-transition
         service :workflow
         (make-persistent-record :id "work-1" :kind :workflow
                                 :payload (list :status :failed))
         bad-event
         :repository-key :default
         :expected-version before-version
         :outbox-destination "runtime-event-bus"))
      (let ((restored (repository-get repository "work-1")))
        (is (= before-version (entity-version restored)))
        (is (eq :running (getf (persistent-record-payload restored) :status))))
      (is (= 1 (get-event-position
                (persistence-service-event-store service) :workflow "work-1"))))
    ;; Register/find repositories and context injection.
    (let ((other (make-memory-state-repository)))
      (is (eq other (register-state-repository service :other other)))
      (is (eq other (find-state-repository service :other)))
      (signals invalid-persistence-config
        (register-state-repository service :other (make-memory-state-repository)))
      (is (eq other (persistence-service-state-repository service :other)))
      (signals invalid-persistence-config
        (persistence-service-state-repository service :missing)))
    (let ((context (make-context)))
      (is (null (context-persistence-service context)))
      (is (eq service (install-persistence-service context service)))
      (is (eq service (context-persistence-service context)))
      (is (eq service (context-resolve-service context :persistence-service))))
    ;; File repository survives reopening.
    (session-with-temp-dir (directory)
      (let* ((path (merge-pathnames "state/" directory))
             (file-repo (make-file-state-repository :directory path)))
        (repository-save file-repo
                         (make-persistent-record
                          :id "file-1" :kind :task
                          :payload (list :status :pending :title "persisted")))
        (repository-save file-repo
                         (make-persistent-record
                          :id "entity-1" :kind :workflow
                          :payload (list :status :completed))
                         :expected-version 1)
        (let ((reopened (make-file-state-repository :directory path)))
          (is (not (null (repository-get reopened "file-1"))))
          (is (= 2 (length (repository-list reopened))))
          (is (= 1 (length (repository-list reopened
                                           :filters '(:kind :task)))))
          (let ((record (repository-get reopened "file-1")))
            (is (eq :task (persistent-record-kind record)))
            (is (equal "persisted" (getf (persistent-record-payload record)
                                         :title))))
          (is (repository-delete reopened "entity-1" :expected-version 1))
          (is (null (repository-get reopened "entity-1"))))))))

(test m33-runtime-leases-epochs-and-fencing
  (let* ((store (make-memory-runtime-lease-store))
         (lease1 (acquire-runtime-lease store "runtime-1"
                                        :owner "owner-a"
                                        :lease-seconds 10
                                        :now 100)))
    (is (= 1 (runtime-lease-epoch lease1)))
    (is (eq :active (runtime-lease-status lease1)))
    (is (= 110 (runtime-lease-expires-at lease1)))
    (is (eq lease1 (current-runtime-lease store "runtime-1")))
    (is (runtime-lease-valid-p store "runtime-1" 1 :now 105))
    (is (not (runtime-lease-valid-p store "runtime-1" 1 :now 110)))
    (signals runtime-lease-conflict
      (acquire-runtime-lease store "runtime-1" :owner "owner-b" :now 109))
    (let ((renewed (renew-runtime-lease store "runtime-1" 1
                                        :lease-seconds 20 :now 105)))
      (is (= 125 (runtime-lease-expires-at renewed)))
      (is (= 105 (runtime-lease-heartbeat-at renewed))))
    (signals runtime-lease-lost
      (renew-runtime-lease store "runtime-1" 2 :now 106))
    ;; Expired lease can be superseded by a new epoch.
    (let ((lease2 (acquire-runtime-lease store "runtime-1"
                                         :owner "owner-b"
                                         :lease-seconds 10
                                         :now 125)))
      (is (= 2 (runtime-lease-epoch lease2)))
      (is (eq :expired (runtime-lease-status lease1)))
      (is (not (runtime-lease-valid-p store "runtime-1" 1 :now 126)))
      (is (runtime-lease-valid-p store "runtime-1" 2 :now 126))
      (signals runtime-lease-lost
        (renew-runtime-lease store "runtime-1" 1 :now 126))
      (let ((released (release-runtime-lease store "runtime-1" 2 :now 127)))
        (is (eq :released (runtime-lease-status released))))
      (signals runtime-lease-lost
        (release-runtime-lease store "runtime-1" 2 :now 128))
      (let ((lease3 (acquire-runtime-lease store "runtime-1"
                                           :owner "owner-c" :now 130)))
        (is (= 3 (runtime-lease-epoch lease3)))
        (is (eq "owner-c" (runtime-lease-owner lease3)))))))

(test m33-event-store-and-session-adapter
  (let* ((store (make-memory-event-store))
         (e1 (m33-make-event :agent-run "run-1" :turn-started
                             :payload (list :status :running)
                             :idempotency-key "run-1:start"
                             :event-id "evt-1"))
         (e2 (m33-make-event :agent-run "run-1" :turn-finished
                             :payload (list :status :completed :step 1)
                             :idempotency-key "run-1:finish"
                             :event-id "evt-2")))
    (is (= 0 (get-event-position store :agent-run "run-1")))
    (is (eq e1 (append-event store e1 :expected-sequence 1)))
    (is (= 1 (persistent-event-sequence e1)))
    (is (not (null (persistent-event-created-at e1))))
    ;; Idempotent duplicate returns existing event without advancing sequence.
    (is (eq e1 (append-event store
                            (m33-make-event :agent-run "run-1" :turn-started
                                            :event-id "evt-1"))))
    (is (= 1 (get-event-position store :agent-run "run-1")))
    (is (eq e1 (append-event store
                            (m33-make-event :agent-run "run-1" :turn-started
                                            :idempotency-key "run-1:start"))))
    (signals event-sequence-conflict
      (append-event store e2 :expected-sequence 9))
    (signals event-sequence-conflict
      (append-event store (m33-make-event :agent-run "run-1" :bad
                                          :sequence 7)))
    (is (eq e2 (append-event store e2 :expected-sequence 2)))
    (is (= 2 (persistent-event-sequence e2)))
    (is (eq e1 (get-event store "evt-1")))
    (is (null (get-event store "missing")))
    (is (= 2 (get-event-position store :agent-run "run-1")))
    (is (= 2 (length (query-events store :aggregate-type :agent-run
                                           :aggregate-id "run-1"))))
    (is (= 1 (length (query-events store :aggregate-type :agent-run
                                           :event-type :turn-finished))))
    (is (= 1 (length (query-events store :aggregate-id "run-1"
                                           :after-sequence 1))))
    (is (= 1 (length (query-events store :limit 1))))
    (is (= 1 (length (query-events store :idempotency-key "run-1:finish"))))
    (is (= 1 (length (replay-events store "run-1" :aggregate-type :agent-run
                                                  :from-sequence 2))))
    (is (eq t (verify-event-chain store "run-1" :aggregate-type :agent-run)))
    ;; Aggregate chains are independent.
    (let ((other (m33-make-event :task "run-1" :created
                                 :payload (list :status :pending))))
      (append-event store other)
      (is (= 1 (persistent-event-sequence other)))
      (is (= 2 (get-event-position store :agent-run "run-1")))
      (is (= 1 (get-event-position store :task "run-1"))))
    ;; Session event store adapter preserves session format and replay.
    (let* ((backend (make-memory-session-backend))
           (session-store (make-session-event-store :backend backend))
           (se1 (m33-make-event :task "task-1" :task
                                :payload (list :status :pending :title "one")
                                :idempotency-key "task-1:created"))
           (se2 (m33-make-event :task "task-1" :task
                                :payload (list :status :completed)
                                :idempotency-key "task-1:updated")))
      (is (= 0 (get-event-position session-store :task "task-1")))
      (is (eq se1 (append-event session-store se1 :expected-sequence 1)))
      (is (equal (persistent-event-id se1)
                 (persistent-event-id
                  (append-event session-store
                                (m33-make-event :task "task-1" :task
                                                :idempotency-key "task-1:created")))))
      (is (eq se2 (append-event session-store se2 :expected-sequence 2)))
      (is (= 2 (get-event-position session-store :task "task-1")))
      (is (equal (persistent-event-id se2)
                 (persistent-event-id
                  (get-event session-store (persistent-event-id se2)))))
      (is (= 2 (length (query-events session-store :aggregate-type :task
                                                    :aggregate-id "task-1"))))
      (is (= 1 (length (replay-events session-store "task-1"
                                                      :aggregate-type :task
                                                      :from-sequence 2))))
      (is (eq t (verify-event-chain session-store "task-1" :aggregate-type :task)))
      ;; Existing session reader sees standard extension events and metadata.
      (let ((reader (open-session-handle backend "task-1" :mode :read :recover nil)))
        (unwind-protect
             (let ((log-events (session-log-events (session-handle-log reader))))
               (is (= 2 (length log-events)))
               (is (every (lambda (event)
                            (and (typep event 'extension-event)
                                 (eq :persistence-event (extension-event-kind event))
                                 (equal "persistence" (extension-event-source event))))
                          log-events)))
          (session-handle-close reader)))
      ;; Unsafe aggregate ids are mapped deterministically to safe session ids.
      (let* ((unsafe (m33-make-event :task "../unsafe/id" :task
                                     :payload (list :status :pending)))
             (safe-session (format nil "aggregate-~A"
                                   (string-downcase
                                    (persistence-digest "../unsafe/id")))))
        (append-event session-store unsafe)
        (is (session-backend-exists-p backend safe-session))
        (is (= 1 (get-event-position session-store :task "../unsafe/id")))
        (is (equal (persistent-event-id unsafe)
                   (persistent-event-id
                    (get-event session-store (persistent-event-id unsafe))))))
      ;; Session file backend survives reopening.
      (session-with-temp-dir (directory)
        (let* ((file-backend (make-file-session-backend :directory directory))
               (file-store (make-session-event-store :backend file-backend)))
          (append-event file-store
                        (m33-make-event :workflow "wf-file" :workflow
                                        :payload (list :status :running)))
          (let* ((reopened-backend (make-file-session-backend
                                    :directory directory))
                 (reopened-store (make-session-event-store
                                  :backend reopened-backend)))
            (is (= 1 (get-event-position reopened-store :workflow "wf-file")))
            (let ((events (replay-events reopened-store "wf-file"
                                                       :aggregate-type :workflow)))
              (is (= 1 (length events)))
              (is (eq :workflow (persistent-event-event-type (first events))))
              (is (eq :running (getf (persistent-event-payload (first events))
                                     :status))))
            (is (eq t (verify-event-chain reopened-store "wf-file"
                                                          :aggregate-type :workflow)))))))))

(test m33-checkpoints-definition-snapshots-delivery-and-idempotency
  ;; Checkpoints: create/validate/latest/restore/invalidate.
  (let* ((store (make-memory-checkpoint-store))
         (payload (list :messages '((:role "user" :content "hi"))
                        :next-step 2))
         (run (list :run-id "run-cp" :event-position 4 :aggregate-version 3
                    :definition-snapshot-id "def-1" :payload payload))
         (cp1 (create-checkpoint store run :reason "turn-boundary"))
         (cp2 (create-checkpoint store (list :run-id "run-cp"
                                             :event-position 6
                                             :payload (list :next-step 3))
                                 :reason "second")))
    (is (equal "checkpoint-run-cp-1" (checkpoint-id cp1)))
    (is (= 1 (checkpoint-sequence-no cp1)))
    (is (= 2 (checkpoint-sequence-no cp2)))
    (is (string= (persistence-digest payload)
                 (checkpoint-payload-hash cp1)))
    (is (eq :active (checkpoint-status cp1)))
    (is (eq "def-1" (checkpoint-definition-snapshot-id cp1)))
    (is (eq cp1 (load-checkpoint store (checkpoint-id cp1))))
    (is (eq cp2 (latest-checkpoint store "run-cp")))
    (is (= 2 (length (checkpoint-store-list store :run-id "run-cp"))))
    (is (eq cp1 (validate-checkpoint store cp1)))
    (let ((restored (restore-checkpoint store run cp1)))
      (is (equal "checkpoint-run-cp-1" (getf restored :checkpoint-id)))
      (is (equal "run-cp" (getf restored :run-id)))
      (is (= 4 (getf restored :event-position)))
      (is (equal payload (getf restored :payload))))
    (let ((invalidated (invalidate-checkpoint store (checkpoint-id cp2) "corrupted")))
      (is (eq :invalidated (checkpoint-status invalidated)))
      (is (equal "corrupted" (checkpoint-invalidated-reason invalidated))))
    (is (eq cp1 (latest-checkpoint store "run-cp")))
    (signals checkpoint-invalid
      (validate-checkpoint store (load-checkpoint store (checkpoint-id cp2))))
    (signals checkpoint-invalid
      (restore-checkpoint store run cp2))
    (is (null (latest-checkpoint store "missing-run")))
    (signals checkpoint-invalid (load-checkpoint store "missing-checkpoint"))
    ;; Schema mismatch and payload hash mismatch are distinct failures.
    (let ((future (make-agent-checkpoint
                   :id "cp-future" :run-id "run-future" :sequence-no 1
                   :schema-version 99 :payload (list :x 1)
                   :payload-hash (persistence-digest (list :x 1)))))
      (signals checkpoint-incompatible (validate-checkpoint store future)))
    (let ((corrupt (make-agent-checkpoint
                    :id "cp-corrupt" :run-id "run-corrupt" :sequence-no 1
                    :payload (list :x 1) :payload-hash "wrong")))
      (signals checkpoint-invalid (validate-checkpoint store corrupt)))
    ;; File checkpoint store survives reopening and persists invalidations.
    (session-with-temp-dir (directory)
      (let* ((path (merge-pathnames "checkpoints/" directory))
             (file-store (make-file-checkpoint-store :directory path))
             (file-cp (create-checkpoint
                       file-store
                       (list :run-id "file-run"
                             :payload (list :position 7))
                       :reason "file")))
        (let* ((reopened (make-file-checkpoint-store :directory path))
               (loaded (load-checkpoint reopened (checkpoint-id file-cp))))
          (is (equal "file-run" (checkpoint-run-id loaded)))
          (is (equal (checkpoint-id loaded)
                     (checkpoint-id (latest-checkpoint reopened "file-run"))))
          (is (= 7 (getf (getf (restore-checkpoint reopened nil loaded) :payload)
                         :position)))
          (invalidate-checkpoint reopened (checkpoint-id file-cp) "stale")
          (is (null (latest-checkpoint reopened "file-run")))
          (is (equal "stale"
                     (checkpoint-invalidated-reason
                      (load-checkpoint reopened (checkpoint-id file-cp)))))))))
  ;; Definition snapshots: content hash, idempotent reuse, conflict, dependencies.
  (let* ((store (make-memory-definition-snapshot-store))
         (base-def (list :definition-id "base" :definition-version "1"
                         :normalized-content (list :name "base" :value 1)))
         (base (create-definition-snapshot store base-def)))
    (is (not (null (snapshot-id base))))
    (is (string= (persistence-digest (snapshot-normalized-content base))
                 (snapshot-content-hash base)))
    (is (eq base (create-definition-snapshot store base-def)))
    (is (eq base (load-definition-snapshot store (snapshot-id base))))
    (is (eq base (find-definition-snapshot store "base" "1")))
    (is (null (find-definition-snapshot store "base" "2")))
    (is (eq base (verify-definition-snapshot store base)))
    (signals definition-snapshot-conflict
      (create-definition-snapshot
       store
       (list :definition-id "base" :definition-version "1"
             :normalized-content (list :name "base" :value 2))))
    (let ((child (create-definition-snapshot
                  store
                  (list :definition-id "child" :definition-version "1"
                        :normalized-content (list :name "child")
                        :dependencies
                        (list (list :snapshot-id (snapshot-id base)))))))
      (is (equal (list (list :snapshot-id (snapshot-id base)))
                 (resolve-definition-dependencies store child))))
    (let ((bad-child (create-definition-snapshot
                      store
                      (list :definition-id "bad-child" :definition-version "1"
                            :normalized-content (list :name "bad-child")
                            :dependencies
                            (list (list :snapshot-id "missing-snapshot"))))))
      (signals invalid-persistent-entity
        (resolve-definition-dependencies store bad-child)))
    (signals invalid-persistent-entity
      (verify-definition-snapshot
       store
       (make-definition-snapshot :definition-id "x" :definition-version "1"
                                 :normalized-content (list :a 1)
                                 :content-hash "wrong")))
    (session-with-temp-dir (directory)
      (let* ((path (merge-pathnames "snapshots/" directory))
             (file-store (make-file-definition-snapshot-store :directory path))
             (created (create-definition-snapshot file-store base-def)))
        (let* ((reopened (make-file-definition-snapshot-store :directory path))
               (loaded (find-definition-snapshot reopened "base" "1")))
          (is (not (null loaded)))
          (is (equal (snapshot-id created) (snapshot-id loaded)))
          (is (equal (snapshot-id loaded)
                     (snapshot-id (load-definition-snapshot
                                   reopened (snapshot-id loaded)))))
          (is (equal (snapshot-id loaded)
                     (snapshot-id (create-definition-snapshot reopened base-def))))
          (signals definition-snapshot-conflict
            (create-definition-snapshot
             reopened
             (list :definition-id "base" :definition-version "1"
                   :normalized-content (list :name "base" :value 2))))))))
  ;; Outbox and inbox delivery semantics.
  (let* ((outbox (make-memory-outbox-store))
         (event (m33-make-event :task "task-ob" :created))
         (record (enqueue-outbox outbox event "runtime-bus")))
    (is (not (null (outbox-record-id record))))
    (is (eq :pending (outbox-record-status record)))
    (is (eq record (enqueue-outbox outbox event "runtime-bus")))
    (is (= 1 (outbox-count outbox)))
    (enqueue-outbox outbox (m33-make-event :task "task-ob" :updated) "runtime-bus")
    (is (= 2 (outbox-count outbox)))
    (let ((base-now (persistence-now)))
      (is (= 2 (length (outbox-pending outbox :now base-now))))
      (let ((claimed (claim-outbox outbox "worker-1" :now base-now
                                   :lease-seconds 5)))
        (is (= 2 (length claimed)))
        (is (every (lambda (item) (equal "worker-1" (outbox-record-locked-by item)))
                   claimed)))
      (is (null (outbox-pending outbox :now (+ base-now 1))))
      (is (= 2 (length (outbox-pending outbox :now (+ base-now 6)))))
      (let ((failed (mark-outbox-failed outbox (outbox-record-id record)
                                        :error "boom" :now (+ base-now 6)
                                        :backoff 10 :max-attempts 2)))
        (is (eq :pending (outbox-record-status failed)))
        (is (= 1 (outbox-record-attempts failed)))
        (is (= (+ base-now 16) (outbox-record-next-attempt-at failed)))
        (is (= 1 (length (outbox-pending outbox :now (+ base-now 7)))))
        (is (= 2 (length (outbox-pending outbox :now (+ base-now 17)))))
        (mark-outbox-failed outbox (outbox-record-id record)
                            :error "again" :now (+ base-now 17) :max-attempts 2)
        (is (eq :dead-letter (outbox-record-status record))))
      (let ((published (mark-outbox-published outbox (outbox-record-id record)
                                              :now (+ base-now 20))))
        (is (eq :published (outbox-record-status published)))
        (is (= (+ base-now 20) (outbox-record-published-at published)))))
    (is (= 1 (length (outbox-records outbox :status :published))))
    (is (= 1 (length (outbox-records outbox :destination "runtime-bus"
                                           :status :pending))))
    (signals outbox-error (mark-outbox-published outbox "missing"))
    ;; Inbox dedup and process-once semantics.
    (let* ((inbox (make-memory-inbox-store))
           (calls 0)
           (process (lambda (record)
                      (declare (ignore record))
                      (incf calls)
                      :processed)))
      (multiple-value-bind (inbox-record created-p)
          (inbox-receive inbox "consumer-1" "event-1")
        (is (not (null created-p)))
        (is (eq :received (inbox-record-status inbox-record))))
      (multiple-value-bind (inbox-record created-p)
          (inbox-receive inbox "consumer-1" "event-1")
        (is (null created-p))
        (is (eq :received (inbox-record-status inbox-record))))
      (is (equal :processed
                 (inbox-process-once inbox "consumer-1" "event-1" process)))
      (is (= 1 calls))
      (multiple-value-bind (result processed-p record)
          (inbox-process-once inbox "consumer-1" "event-1" process)
        (is (null result))
        (is (not processed-p))
        (is (eq :processed (inbox-record-status record))))
      (is (= 1 calls))
      (is (eq :processed (inbox-record-status
                          (find-inbox-record inbox "consumer-1" "event-1"))))
      (is (= 1 (length (inbox-records inbox :consumer "consumer-1"
                                             :status :processed))))
      (is (eq :received (inbox-record-status
                         (inbox-receive inbox "consumer-2" "event-1"))))
      (signals error
        (inbox-process-once inbox "consumer-2" "event-fail"
                            (lambda (record)
                              (declare (ignore record))
                              (error "failure"))))
      (is (eq :failed (inbox-record-status
                       (find-inbox-record inbox "consumer-2" "event-fail"))))
      (is (equal :recovered
                 (inbox-process-once inbox "consumer-2" "event-fail"
                                     (lambda (record)
                                       (declare (ignore record))
                                       :recovered))))
      (is (eq :processed (inbox-record-status
                          (find-inbox-record inbox "consumer-2" "event-fail"))))))
  ;; Idempotency records: replay, conflict, running/unknown, failure retry.
  (let* ((store (make-memory-idempotency-store))
         (calls 0))
    (is (null (idempotency-lookup store "scope" "key")))
    (multiple-value-bind (result record)
        (call-with-idempotency store "scope" "key" "hash-1"
                               (lambda (r)
                                 (declare (ignore r))
                                 (incf calls)
                                 (list :value 42))
                               :now 100)
      (is (equal (list :value 42) result))
      (is (eq :completed (idempotency-record-status record))))
    (is (= 1 calls))
    (multiple-value-bind (result record)
        (call-with-idempotency store "scope" "key" "hash-1"
                               (lambda (r)
                                 (declare (ignore r))
                                 (incf calls)
                                 :wrong)
                               :now 101)
      (is (equal (list :value 42) result))
      (is (eq :completed (idempotency-record-status record))))
    (is (= 1 calls))
    (signals idempotency-conflict
      (idempotency-begin store "scope" "key" "different-hash" :now 102))
    (let* ((running (idempotency-begin store "scope" "running-key" "hash-2"
                                       :now 100 :expires-at 110)))
      (is (eq :running (idempotency-record-status running)))
      (multiple-value-bind (result record)
          (call-with-idempotency store "scope" "running-key" "hash-2"
                                 (lambda (r)
                                   (declare (ignore r))
                                   (error "must not run"))
                                 :now 101)
        (is (null result))
        (is (eq :running (idempotency-record-status record)))))
    (let ((unknown (idempotency-begin store "scope" "unknown-key" "hash-3"
                                      :status :unknown :now 100)))
      (is (eq :unknown (idempotency-record-status unknown)))
      (multiple-value-bind (result record)
          (call-with-idempotency store "scope" "unknown-key" "hash-3"
                                 (lambda (r)
                                   (declare (ignore r))
                                   (error "must not run"))
                                 :now 101)
        (is (null result))
        (is (eq :unknown (idempotency-record-status record)))))
    (multiple-value-bind (result record)
        (call-with-idempotency store "scope" "retry-key" "hash-4"
                               (lambda (r)
                                 (declare (ignore r))
                                 (incf calls)
                                 :first)
                               :now 200 :expires-at 210)
      (is (eq :first result))
      (is (eq :completed (idempotency-record-status record))))
    ;; Expired record permits a new execution attempt.
    (multiple-value-bind (result record)
        (call-with-idempotency store "scope" "retry-key" "hash-4"
                               (lambda (r)
                                 (declare (ignore r))
                                 (incf calls)
                                 :second)
                               :now 220)
      (is (eq :second result))
      (is (eq :completed (idempotency-record-status record)))
      (is (>= (idempotency-record-created-at record) 220)))
    (handler-case
        (call-with-idempotency store "scope" "fail-key" "hash-5"
                               (lambda (r)
                                 (declare (ignore r))
                                 (error "boom"))
                               :now 300)
      (error () nil))
    (is (eq :failed (idempotency-record-status
                     (idempotency-lookup store "scope" "fail-key"))))
    (multiple-value-bind (result record)
        (call-with-idempotency store "scope" "fail-key" "hash-5"
                               (lambda (r)
                                 (declare (ignore r))
                                 :recovered)
                               :now 301)
      (is (eq :recovered result))
      (is (eq :completed (idempotency-record-status record))))
    (is (= 0 (length (idempotency-records store :scope "other"))))
    (is (= 3 (length (idempotency-records store :scope "scope"
                                                :status :completed)))))
  ;; Reconciliation mapping and dedup by idempotency key.
  (let* ((service (make-reconciliation-service))
         (intent (record-side-effect-intent
                  service :idempotency-key "exec-1" :tool-call-id "call-1"
                          :session-id "session-1"
                          :evidence (list :status :unknown))))
    (is (eq intent (record-side-effect-intent
                    service :idempotency-key "exec-1" :tool-call-id "call-1"
                            :session-id "session-1")))
    (is (= 1 (length (side-effect-records service))))
    (is (= 1 (length (unresolved-side-effects service))))
    (is (eq :reconcile
            (reconciliation-decision service (side-effect-record-id intent)
                                     :evidence (list :status :unknown))))
    (multiple-value-bind (record decision)
        (reconcile-side-effect service (side-effect-record-id intent)
                               (list :status :completed :result (list :ok t)))
      (is (eq :resume decision))
      (is (eq :completed (side-effect-record-status record)))
      (is (equal (list :ok t) (side-effect-record-result record))))
    (is (null (unresolved-side-effects service)))
    (let* ((retry-intent (record-side-effect-intent
                          service :idempotency-key "exec-2"
                                  :tool-call-id "call-2"))
           (retry-record (reconcile-side-effect
                          service (side-effect-record-id retry-intent)
                          (list :status :not-executed))))
      (is (eq :retry-safe (side-effect-record-status retry-record)))
      (is (= 2 (length (side-effect-records service)))))
    (let* ((manual-intent (record-side-effect-intent
                           service :idempotency-key "exec-3"))
           (manual-record (reconcile-side-effect
                           service (side-effect-record-id manual-intent)
                           (list :status :manual))))
      (is (eq :manual (side-effect-record-status manual-record))))
    (signals invalid-persistent-entity
      (reconciliation-decision service "missing"
                               :evidence (list :status :manual)))
    (signals invalid-persistent-entity
      (reconcile-side-effect service (side-effect-record-id intent) :not-a-plist))))

(defun m33-append-session-events (backend session-id events)
  (let ((handle (open-session-handle backend session-id :mode :write :recover nil)))
    (unwind-protect
         (progn
           (session-handle-append-events handle events)
           (session-handle-flush handle)
           handle)
      (session-handle-close handle))))

(test m33-startup-recovery-session-workflows-approvals
  (let ((platform (make-fake-platform :now 0.0d0 :universal-time 1000)))
    (with-platform (platform)
      (let* ((backend (make-memory-session-backend))
         (checkpoints (make-memory-checkpoint-store))
         (definitions (make-memory-definition-snapshot-store))
         (reconciliation (make-reconciliation-service))
         (lease-store (make-memory-runtime-lease-store))
         (event-store (make-memory-event-store)))
    (create-definition-snapshot
     definitions
     (list :id "def-1" :definition-id "agent-def" :definition-version "1"
           :normalized-content (list :model "test")))
    (create-checkpoint
     checkpoints
     (list :run-id "agent-run-1" :event-position 4
           :definition-snapshot-id "def-1"
           :payload (list :step 1 :messages '()))
     :reason "turn-boundary")
    ;; Interrupted agent run with a pending approval and an unknown tool side effect.
    (m33-append-session-events
     backend "agent-run-1"
     (list
      (make-turn-start-event :turn 1)
      (make-step-start-event :turn 1 :step 1 :kind :model)
      (make-approval-event :turn 1 :step 1 :tool-call-id "call-1"
                           :tool-id :bash :phase :requested
                           :approved-p nil :arguments nil)
      (make-tool-intent-event :turn 1 :step 1 :tool-call-id "call-1"
                              :tool-id :bash :arguments nil
                              :side-effect-p t)))
    ;; Completed run should not be reported.
    (m33-append-session-events
     backend "agent-run-done"
     (list
      (make-turn-start-event :turn 1)
      (make-step-start-event :turn 1 :step 1 :kind :model)
      (make-step-end-event :turn 1 :step 1 :kind :model :status :ok)
      (make-turn-end-event :turn 1 :status :ok :stop-reason :end)))
    ;; Orchestration events: one pending task, one completed task, one incomplete
    ;; workflow stopped after step-started, and one completed workflow.
    (m33-append-session-events
     backend "orchestration-1"
     (list
      (make-extension-event
       :kind :task :source "test"
       :data (list :action :created
                   :task (list :id "task-1" :title "created" :status :created)))
      (make-extension-event
       :kind :task :source "test"
       :data (list :action :created
                   :task (list :id "task-done" :title "done" :status :created)))
      (make-extension-event
       :kind :task :source "test"
       :data (list :action :updated
                   :task (list :id "task-done" :title "done" :status :completed)))
      (make-extension-event
       :kind :workflow :source "test"
       :data (list :action :run-started :run-id "wf-1" :workflow-id "wf-def"
                   :status :running))
      (make-extension-event
       :kind :workflow :source "test"
       :data (list :action :step-started :run-id "wf-1" :workflow-id "wf-def"
                   :step-id "step-1" :next-step-index 1))
      (make-extension-event
       :kind :workflow :source "test"
       :data (list :action :run-started :run-id "wf-done" :workflow-id "wf-def"
                   :status :running))
      (make-extension-event
       :kind :workflow :source "test"
       :data (list :action :run-finished :run-id "wf-done" :workflow-id "wf-def"
                   :status :completed))))
    (let* ((manager (make-recovery-manager
                     :runtime-id "runtime-1"
                     :session-backend backend
                     :event-store event-store
                     :checkpoint-store checkpoints
                     :definition-store definitions
                     :reconciliation-service reconciliation
                     :runtime-lease-store lease-store
                     :lease-seconds 30)))
      (is (null (recovery-runtime-epoch manager)))
      (is (eq manager (initialize-recovery-manager manager :now 100)))
      (is (= 1 (recovery-runtime-epoch manager)))
      (let ((status (recovery-status manager)))
        (is (eq :ready (getf status :state)))
        (is (= 1 (getf status :runtime-epoch)))
        (is (not (null (getf status :lease-valid-p)))))
      ;; A competing manager cannot steal an active lease.
      (let ((competitor (make-recovery-manager
                         :runtime-id "runtime-1"
                         :session-backend backend
                         :runtime-lease-store lease-store
                         :lease-seconds 30)))
        (signals runtime-lease-conflict
          (initialize-recovery-manager competitor :now 101)))
      ;; Scan unfinished work.
      (let ((runs (scan-incomplete-runs manager))
            (tasks (scan-incomplete-tasks manager))
            (workflows (scan-incomplete-workflows manager))
            (approvals (scan-incomplete-approvals manager)))
        (is (= 1 (length runs)))
        (is (equal "agent-run-1" (recovery-candidate-id (first runs))))
        (is (eq :reconcile (recovery-candidate-decision (first runs))))
        (is (equal (list "call-1")
                   (getf (recovery-candidate-metadata (first runs))
                         :unknown-tool-calls)))
        (is (= 1 (length tasks)))
        (is (equal "task-1" (recovery-candidate-id (first tasks))))
        (is (eq :retry (recovery-candidate-decision (first tasks))))
        (is (= 1 (length workflows)))
        (is (equal "wf-1" (recovery-candidate-id (first workflows))))
        (is (eq :reconcile (recovery-candidate-decision (first workflows))))
        (is (= 1 (length approvals)))
        (is (equal "agent-run-1:approval:call-1"
                   (recovery-candidate-id (first approvals))))
        (is (eq :manual (recovery-candidate-decision (first approvals)))))
      ;; Checkpoint selection validates definition snapshots and restores payload.
      (let* ((run (first (scan-incomplete-runs manager)))
             (checkpoint (select-recovery-checkpoint manager run)))
        (is (not (null checkpoint)))
        (is (equal "checkpoint-agent-run-1-1" (checkpoint-id checkpoint)))
        (let ((restored (restore-agent-run manager run checkpoint)))
          (is (equal "agent-run-1" (getf restored :run-id)))
          (is (= 1 (getf (getf restored :payload) :step)))))
      ;; Run full recovery cycle.
      (let ((report (run-recovery-cycle manager :now 100)))
        (is (eq :completed (getf report :status)))
        (is (= 1 (getf report :runtime-epoch)))
        (is (= 4 (getf report :candidates)))
        (is (= 4 (getf report :attempts)))
        (let ((run-result (find :agent-run (getf report :results)
                                :key #'recovery-result-kind :test #'eq))
              (approval-result (find :approval (getf report :results)
                                     :key #'recovery-result-kind :test #'eq))
              (task-result (find :task (getf report :results)
                                 :key #'recovery-result-kind :test #'eq))
              (workflow-result (find :workflow (getf report :results)
                                     :key #'recovery-result-kind :test #'eq))
              (external-result (find :external-execution (getf report :results)
                                     :key #'recovery-result-kind :test #'eq)))
          (is (not (null run-result)))
          (is (eq :requires-reconciliation (recovery-result-status run-result)))
          (is (eq :manual (recovery-result-status approval-result)))
          (is (eq :ready-to-retry (recovery-result-status task-result)))
          (is (eq :requires-reconciliation (recovery-result-status workflow-result)))
          (is (not (null external-result)))
          (is (eq :external-execution (recovery-result-kind external-result)))
          (is (eq :requires-reconciliation (recovery-result-status external-result)))
          (is (not (null (getf (recovery-result-metadata run-result)
                               :recovered-p)))))
        (is (= 3 (getf report :reconciliation-count)))
        (is (= 1 (getf report :manual-count)))
        (is (= 4 (length (recovery-attempts manager))))
        (is (eq report (recovery-last-report manager))))
      ;; Session log received synthetic unknown tool result and closers, no re-execution.
      (let ((reader (open-session-handle backend "agent-run-1"
                                         :mode :read :recover nil)))
        (unwind-protect
             (let* ((events (session-log-events (session-handle-log reader)))
                    (results (remove-if-not
                              (lambda (event)
                                (and (typep event 'tool-result-event)
                                     (equal "call-1"
                                            (tool-result-event-tool-call-id event))))
                              events)))
               (is (= 10 (length events)))
               (is (= 1 (length results)))
               (is (eq :unknown (tool-result-event-outcome (first results))))
               (is (eq :unknown (tool-result-event-status (first results)))))
          (session-handle-close reader)))
      ;; Unknown side effect is tracked for reconciliation.
      (let ((effects (unresolved-side-effects reconciliation)))
        (is (= 1 (length effects)))
        (is (equal "call-1" (side-effect-record-tool-call-id (first effects))))
        (is (equal "agent-run-1:call-1" (side-effect-record-idempotency-key
                                         (first effects)))))
      (let ((effect (first (side-effect-records reconciliation))))
        (is (eq :requires-reconciliation (recovery-result-status
                                          (reconcile-external-execution
                                           manager (side-effect-record-id effect)))))
        (multiple-value-bind (record decision)
            (reconcile-side-effect reconciliation (side-effect-record-id effect)
                                   (list :status :not-executed))
          (is (eq :retry decision))
          (is (eq :retry-safe (side-effect-record-status record))))
        (is (eq :ready-to-retry (recovery-result-status
                                 (reconcile-external-execution
                                  manager (side-effect-record-id effect)))))
        (is (eq :not-found (recovery-result-status
                            (reconcile-external-execution manager "missing-effect")))))
      ;; Second cycle sees recovered run closed and approvals/tasks/workflows still pending.
      (let ((report (run-recovery-cycle manager :now 101)))
        (is (null (find :agent-run (getf report :results)
                        :key #'recovery-result-kind :test #'eq)))
        (is (= 3 (getf report :candidates))))
      ;; Recovery actions are recorded as event-store events.
      (is (= 7 (get-event-position event-store :recovery "runtime-1")))
      (is (eq t (verify-event-chain event-store "runtime-1"
                                                  :aggregate-type :recovery)))
      ;; Lease expiry fences the old manager and allows a new epoch.
      (signals runtime-lease-lost
        (run-recovery-cycle manager :now 200))
      (let ((next (make-recovery-manager
                   :runtime-id "runtime-1"
                   :session-backend backend
                   :event-store event-store
                   :checkpoint-store checkpoints
                   :definition-store definitions
                   :reconciliation-service reconciliation
                   :runtime-lease-store lease-store
                   :lease-seconds 30)))
        (initialize-recovery-manager next :now 200)
        (is (= 2 (recovery-runtime-epoch next)))
        (is (eq :expired (runtime-lease-status (recovery-lease manager))))))))))

(test m33-recovery-policy-scanners-file-restart-and-app-service
  (let ((platform (make-fake-platform :now 0.0d0 :universal-time 1000)))
    (with-platform (platform)
  ;; Recovery policy defaults and overrides.
  (let ((policy (default-recovery-policy)))
    (is (eq :checkpoint-resume (recovery-policy-value policy :agent-run :on-crash)))
    (is (eq :requeue-if-unstarted (recovery-policy-value policy :task :on-crash)))
    (is (eq :manual (recovery-policy-value policy :approval :on-pending)))
    (is (eq :resume-from-checkpoint (recovery-policy-value policy :workflow :on-crash))))
  (let ((custom (make-recovery-policy
                 :approval (list :on-pending :cancel)
                 :task (list :on-crash :manual)
                 :workflow (list :on-unknown-step :manual))))
    (is (eq :cancel (recovery-policy-value custom :approval :on-pending)))
    (is (eq :manual (recovery-policy-value custom :task :on-crash)))
    (is (eq :manual (recovery-policy-value custom :workflow :on-unknown-step)))
    (is (eq :resume-from-checkpoint
            (recovery-policy-value custom :workflow :on-crash)))
    (is (eq :reconcile (recovery-policy-value custom :task :on-running)))
    (is (eq :manual (recovery-policy-value custom :external-execution
                                           :on-unavailable-backend))))
  ;; Event-store and state-repository candidates plus custom policy decisions.
  (let* ((events (make-memory-event-store))
         (repository (make-memory-state-repository))
         (checkpoints (make-memory-checkpoint-store))
         (definitions (make-memory-definition-snapshot-store))
         (lease-store (make-memory-runtime-lease-store)))
    (append-event events (m33-make-event
                          :agent-run "event-run" :run-started
                          :payload (list :status :running :session-id "s-event")))
    (append-event events (m33-make-event
                          :agent-run "event-tool" :tool-intent
                          :payload (list :status :running :tool-call-id "call-event")))
    (append-event events (m33-make-event
                          :agent-run "event-done" :run-finished
                          :payload (list :status :completed)))
    (append-event events (m33-make-event
                          :task "event-task" :created
                          :payload (list :status :created)))
    (append-event events (m33-make-event
                          :task "event-task-done" :created
                          :payload (list :status :completed)))
    (append-event events (m33-make-event
                          :workflow "event-wf" :run-started
                          :payload (list :status :running :session-id "s-wf")))
    (persist-state repository
                   (make-persistent-record
                    :id "state-wf" :kind :workflow
                    :payload (list :status :running :session-id "s-state")))
    (persist-state repository
                   (make-persistent-record
                    :id "state-done" :kind :workflow
                    :payload (list :status :completed)))
    (persist-state repository
                   (make-persistent-record
                    :id "state-task" :kind :task
                    :payload (list :status :running)))
    (let ((manager (make-recovery-manager
                    :runtime-id "runtime-scan"
                    :event-store events
                    :state-repository repository
                    :checkpoint-store checkpoints
                    :definition-store definitions
                    :runtime-lease-store lease-store
                    :recovery-policy
                    (make-recovery-policy
                     :approval (list :on-pending :cancel)
                     :task (list :on-crash :manual)
                     :workflow (list :on-unknown-step :manual)))))
      (initialize-recovery-manager manager :now 100)
      (let ((runs (scan-incomplete-runs manager)))
        (is (= 2 (length runs)))
        (let ((normal (find "event-run" runs
                            :key #'recovery-candidate-id :test #'equal))
              (tool (find "event-tool" runs
                          :key #'recovery-candidate-id :test #'equal)))
          (is (eq :resume (recovery-candidate-decision normal)))
          (is (equal "s-event" (recovery-candidate-session-id normal)))
          (is (eq :reconcile (recovery-candidate-decision tool)))
          (is (equal (list "call-event")
                     (getf (recovery-candidate-metadata tool)
                           :unknown-tool-calls)))))
      (let ((tasks (scan-incomplete-tasks manager)))
        (is (= 2 (length tasks)))
        (let ((event-task (find "event-task" tasks
                                :key #'recovery-candidate-id :test #'equal))
              (state-task (find "state-task" tasks
                                :key #'recovery-candidate-id :test #'equal)))
          (is (eq :manual (recovery-candidate-decision event-task)))
          (is (eq :reconcile (recovery-candidate-decision state-task)))))
      (let ((workflows (scan-incomplete-workflows manager)))
        (is (= 2 (length workflows)))
        (let ((event-wf (find "event-wf" workflows
                              :key #'recovery-candidate-id :test #'equal))
              (state-wf (find "state-wf" workflows
                              :key #'recovery-candidate-id :test #'equal)))
          (is (equal "s-state" (recovery-candidate-session-id state-wf)))
          (is (eq :replay (recovery-candidate-decision event-wf)))
          (is (eq :replay (recovery-candidate-decision state-wf)))))
      (is (null (scan-incomplete-approvals manager)))
      ;; Direct candidate validation and per-kind recovery APIs.
      (let ((candidate (make-recovery-candidate :kind :approval :id "approval-x"
                                                :status :pending)))
        (is (eq candidate (validate-recovery-candidate manager candidate)))
        (is (eq :cancel (recovery-candidate-decision candidate))))
      (signals recovery-error
        (make-recovery-candidate :kind :unknown :id "x"))
      (signals recovery-error
        (make-recovery-candidate :kind :task :id ""))
      (is (equal :validated
                 (recovery-result-status (recover-agent-run manager "event-run"))))
      (is (eq :requires-reconciliation
              (recovery-result-status (recover-agent-run manager "event-tool"))))
      (is (eq :manual
              (recovery-result-status (recover-task manager "event-task"))))
      (is (eq :ready-to-replay
              (recovery-result-status (recover-workflow manager "event-wf"))))
      (is (null (recover-approval manager "missing-approval")))
      (is (null (recover-task manager "missing-task")))
      ;; Checkpoint fallback skips a checkpoint referencing a missing definition.
      (create-definition-snapshot
       definitions
       (list :id "def-good" :definition-id "def" :definition-version "1"
             :normalized-content (list :ok t)))
      (create-checkpoint checkpoints (list :run-id "fallback-run"
                                           :payload (list :step 1))
                         :reason "first")
      (create-checkpoint checkpoints (list :run-id "fallback-run"
                                           :definition-snapshot-id "missing-def"
                                           :payload (list :step 2))
                         :reason "second")
      (let ((selected (select-recovery-checkpoint manager "fallback-run")))
        (is (not (null selected)))
        (is (= 1 (checkpoint-sequence-no selected))))
      (create-checkpoint checkpoints (list :run-id "fallback-run"
                                           :definition-snapshot-id "def-good"
                                           :payload (list :step 3))
                         :reason "third")
      (let ((selected (select-recovery-checkpoint manager "fallback-run")))
        (is (= 3 (checkpoint-sequence-no selected))))))
  ;; File-backed sessions and checkpoints survive a process-style restart.
  (session-with-temp-dir (directory)
    (let* ((session-dir (merge-pathnames "sessions/" directory))
           (checkpoint-dir (merge-pathnames "checkpoints/" directory))
           (lease-store (make-memory-runtime-lease-store))
           (backend (make-file-session-backend :directory session-dir))
           (checkpoint-store (make-file-checkpoint-store :directory checkpoint-dir)))
      (create-checkpoint checkpoint-store
                         (list :run-id "file-restart-run" :payload (list :step 5))
                         :reason "before-crash")
      (m33-append-session-events
       backend "file-restart-run"
       (list (make-turn-start-event :turn 1)
             (make-step-start-event :turn 1 :step 1 :kind :model)))
      (let ((first-manager (make-recovery-manager
                            :runtime-id "runtime-restart"
                            :session-backend backend
                            :checkpoint-store checkpoint-store
                            :runtime-lease-store lease-store
                            :lease-seconds 10)))
        (initialize-recovery-manager first-manager :now 100)
        (is (= 1 (length (scan-incomplete-runs first-manager))))
        (run-recovery-cycle first-manager :now 100)
        (is (null (scan-incomplete-runs first-manager)))
        ;; Reopen backend and manager after lease expiry.
        (let* ((reopened-backend (make-file-session-backend
                                  :directory session-dir))
               (reopened-store (make-file-checkpoint-store
                                :directory checkpoint-dir))
               (second-manager (make-recovery-manager
                                :runtime-id "runtime-restart"
                                :session-backend reopened-backend
                                :checkpoint-store reopened-store
                                :runtime-lease-store lease-store
                                :lease-seconds 10)))
          (signals runtime-lease-lost
            (run-recovery-cycle first-manager :now 120))
          (initialize-recovery-manager second-manager :now 120)
          (is (= 2 (recovery-runtime-epoch second-manager)))
          (is (eq :expired (runtime-lease-status (recovery-lease first-manager))))
          (is (null (scan-incomplete-runs second-manager)))
          (let ((reader (open-session-handle reopened-backend "file-restart-run"
                                             :mode :read :recover nil)))
            (unwind-protect
                 (is (>= (length (session-log-events
                                  (session-handle-log reader)))
                         2))
              (session-handle-close reader)))))))
  ;; Application service startup recovery seam.
  (let* ((backend (make-memory-session-backend))
         (events (make-memory-event-store))
         (checkpoints (make-memory-checkpoint-store))
         (lease-store (make-memory-runtime-lease-store)))
    (m33-append-session-events
     backend "app-run"
     (list (make-turn-start-event :turn 1)
           (make-step-start-event :turn 1 :step 1 :kind :model)))
    (create-checkpoint checkpoints
                       (list :run-id "app-run" :payload (list :step 9))
                       :reason "app")
    (let* ((host (make-standalone-control-host :session-backend backend))
           (service (ailh-services:make-application-service :host host))
           (report (ailh-services:application-service-recovery
                    service
                    :runtime-id "app-runtime"
                    :event-store events
                    :checkpoint-store checkpoints
                    :runtime-lease-store lease-store
                    :now 100)))
      (is (eq :completed (getf report :status)))
      (is (= 1 (getf report :candidates)))
      (let ((result (first (getf report :results))))
        (is (eq :agent-run (recovery-result-kind result)))
        (is (eq :recovered (recovery-result-status result))))
      ;; Status-only invocation returns manager status without running a cycle.
      (let ((status (ailh-services:application-service-recovery
                     service
                     :runtime-id "app-runtime-2"
                     :runtime-lease-store lease-store
                     :run-cycle nil
                     :now 100)))
        (is (eq :ready (getf status :state)))
        (is (= 1 (getf status :runtime-epoch)))))))))

(test m33-rfc0003-task-recovery-nonterminal-statuses
  (let* ((backend (make-memory-session-backend))
         (handle (open-session-handle backend "rfc-task-recovery" :mode :write))
         (store (make-task-store :handle handle)))
    (unwind-protect
         (progn
           (task-store-create store :id "created" :title "Created" :status :created)
           (task-store-create store :id "running" :title "Running" :status :created)
           (task-store-queue store "running")
           (task-store-assign store "running" :agent-id :worker)
           (task-store-start store "running")
           (task-store-create store :id "waiting" :title "Waiting" :status :created)
           (task-store-queue store "waiting")
           (task-store-assign store "waiting" :agent-id :worker)
           (task-store-start store "waiting")
           (task-store-wait store "waiting")
           (task-store-create store :id "paused" :title "Paused" :status :created)
           (task-store-queue store "paused")
           (task-store-assign store "paused" :agent-id :worker)
           (task-store-start store "paused")
           (task-store-pause store "paused"))
      (session-handle-close handle))
    (let* ((manager (make-recovery-manager
                     :runtime-id "runtime-rfc"
                     :session-backend backend))
           (candidates (scan-incomplete-tasks manager)))
      (is (= 4 (length candidates)))
      (flet ((decision-for (id)
               (recovery-candidate-decision
                (find id candidates :key #'recovery-candidate-id
                                 :test #'string=))))
        (is (eq :retry (decision-for "created")))
        (is (eq :reconcile (decision-for "running")))
        (is (eq :reconcile (decision-for "waiting")))
        (is (eq :reconcile (decision-for "paused")))))))

(test m33-recovery-ignores-legacy-task-status-aliases
  (let* ((events (make-memory-event-store))
         (repository (make-memory-state-repository)))
    (append-event events (m33-make-event :task "legacy-pending" :created
                                         :payload (list :status :pending)))
    (append-event events (m33-make-event :task "legacy-in-progress" :created
                                         :payload (list :status :in-progress)))
    (persist-state repository
                   (make-persistent-record
                    :id "state-legacy" :kind :task
                    :payload (list :status :pending)))
    (let* ((manager (make-recovery-manager
                     :runtime-id "runtime-legacy-task"
                     :event-store events
                     :state-repository repository))
           (candidates (scan-incomplete-tasks manager)))
      (is (null candidates)))))

(test m33-persistence-codec-registry-and-domain-registrations
  (let ((registry (make-persistence-codec-registry)))
    (is (= 0 (persistence-codec-count registry)))
    (is (null (find-persistence-codec registry :event :missing)))
    (signals invalid-persistence-codec
      (register-persistence-event-codec registry :type :invalid
                                         :encoder nil :decoder #'identity))
    (let ((codec
            (register-persistence-event-codec
             registry
             :type :sample
             :version 1
             :encoder (lambda (payload) (list :encoded payload))
             :decoder (lambda (data) (getf data :encoded))
             :owner :test
             :metadata (list :description "sample event codec"))))
      (is (eq :event (persistence-codec-kind codec)))
      (is (eq :sample (persistence-codec-key codec)))
      (is (= 1 (persistence-codec-version codec)))
      (is (eq codec (find-persistence-event-codec registry :sample :version 1)))
      (is (eq codec (find-persistence-event-codec registry :sample)))
      (is (= 1 (persistence-codec-count registry :kind :event)))
      (signals duplicate-persistence-codec
        (register-persistence-event-codec registry :type :sample :version 1
                                           :encoder #'identity :decoder #'identity))
      (let ((version-2
              (register-persistence-event-codec registry :type :sample :version 2
                                                 :encoder #'identity :decoder #'identity)))
        (is (eq version-2 (find-persistence-event-codec registry :sample)))
        (is (eq codec (find-persistence-event-codec registry :sample :version 1))))
      (let* ((event (make-persistent-event :aggregate-type :test
                                           :aggregate-id "codec-1"
                                           :event-type :sample
                                           :payload (list :value 7)))
             (data (persistent-event-data event :registry registry)))
        (is (equal (list :encoded (list :value 7)) (getf data :payload)))
        (let ((decoded (persistent-event-from-data data :registry registry)))
          (is (equal (list :value 7) (persistent-event-payload decoded)))))
      ;; Unregistered event types fail closed instead of preserving raw payloads.
      (let ((generic (make-persistent-event :aggregate-type :test
                                            :aggregate-id "codec-2"
                                            :event-type :unregistered
                                            :payload (list :value 8))))
        (signals invalid-persistence-codec
          (persistent-event-data generic :registry registry))
        (signals invalid-persistence-codec
          (decode-persistent-event-payload :unregistered (list :value 8)
                                           :registry registry))))
    (signals invalid-persistence-codec
      (encode-definition-snapshot-content "missing" 'value :registry registry))
    (register-persistence-snapshot-codec
     registry
     :source-reference "sample-snapshot"
     :version 1
     :encoder (lambda (value) (list :value value))
     :decoder (lambda (data) (getf data :value))
     :owner :test
     :metadata (list :category :definition-snapshot))
    (let* ((store (make-memory-definition-snapshot-store))
           (snapshot (create-definition-snapshot-for-value
                      store 'hello
                      :source-reference "sample-snapshot"
                      :definition-id "sample-definition"
                      :definition-version "1"
                      :registry registry)))
      (is (equal 'hello (decode-definition-snapshot-content snapshot :registry registry)))
      (is (eq snapshot (load-definition-snapshot store (snapshot-id snapshot))))))
  ;; Built-in domain registrations are available in the default registry.
  (let ((registry (current-persistence-codec-registry)))
    (dolist (source-reference '("agent-definition"
                                "orchestration-agent-descriptor"
                                "orchestration-workflow-version"))
      (is (not (null (find-persistence-snapshot-codec registry source-reference)))
          "missing snapshot codec for ~A" source-reference))
    (is (eq :agent-runtime (persistence-codec-owner
                              (find-persistence-snapshot-codec registry "agent-definition"))))
    (is (eq :orchestration (persistence-codec-owner
                            (find-persistence-snapshot-codec registry "orchestration-agent-descriptor"))))
    (is (eq :workflow (persistence-codec-owner
                       (find-persistence-snapshot-codec registry "orchestration-workflow-version"))))
    (dolist (event-type '(:run/started :run/completed :agent/definition-registered
                          :recovery.action :task :workflow-version))
      (is (not (null (find-persistence-event-codec registry event-type :version 1)))
          "missing event codec for ~A" event-type))
    (dolist (event-type '(:workflow :workflow-version))
      (is (eq :workflow (persistence-codec-owner
                         (find-persistence-event-codec registry event-type :version 1)))
          "workflow event codec owner for ~A" event-type)))
  ;; Agent definition snapshot codec round-trip.
  (let* ((definition (make-agent-definition :id "codec-agent"
                                            :name "Codec Agent"
                                            :instructions "Use the codec."))
         (store (make-memory-definition-snapshot-store))
         (snapshot (create-definition-snapshot-for-value
                    store definition
                    :source-reference "agent-definition"
                    :definition-id "codec-agent"
                    :definition-version (agent-definition-version definition)))
         (restored (decode-definition-snapshot-content snapshot)))
    (is (string= "codec-agent" (agent-definition-id restored)))
    (is (string= "Use the codec." (agent-definition-instructions restored))))
  ;; Orchestration descriptor snapshot codec round-trip.
  (let* ((descriptor (make-agent-descriptor :id :codec-worker
                                            :name "Codec Worker"
                                            :capabilities '(:codec)))
         (encoded (encode-definition-snapshot-content
                   "orchestration-agent-descriptor" descriptor))
         (snapshot (make-definition-snapshot
                    :definition-id "codec-worker"
                    :definition-version (agent-descriptor-version descriptor)
                    :source-reference "orchestration-agent-descriptor"
                    :normalized-content encoded))
         (restored (decode-definition-snapshot-content snapshot)))
    (is (eq :codec-worker (agent-descriptor-id restored)))))
