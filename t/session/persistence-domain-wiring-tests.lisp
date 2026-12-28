(in-package #:ailh-tests)

(in-suite :ailh-persistence-domain-wiring)

(defparameter *domain-wiring-event-codecs*
  '((:session
     (:session/created :session/activated :session/idle :session/closed))
    (:workspace
     (:workspace/created :workspace/activated :workspace/suspended
      :workspace/archived :workspace/deleted))
    (:task
     (:task/created :task/ready :task/started :task/completed
      :task/failed :task/cancelled :task/blocked))
    (:content
     (:artifact/created :artifact/available :artifact/superseded
      :artifact/archived :artifact/deleted))
    (:security
     (:security/policy :security/approval))
    (:identity
     (:identity/registered :principal/created :tenant/created
      :delegation/created :trust/evaluated :federation/created)))
  "Domain-owned event codecs that must be registered in the default registry.")

(defparameter *domain-wiring-snapshot-codecs*
  '(("session-state" . :session)
    ("workspace-state" . :workspace)
    ("task-state" . :task)
    ("artifact-state" . :content)
    ("security-audit-record" . :security)
    ("identity-record" . :identity)
    ("principal-record" . :identity)
    ("credential-record" . :identity)
    ("tenant-record" . :identity)
    ("delegation-record" . :identity)
    ("trust-record" . :identity)
    ("trust-evidence" . :identity)
    ("trust-policy" . :identity)
    ("federation-record" . :identity)
    ("identity-mapping" . :identity))
  "Domain-owned snapshot codecs and their expected owner keywords.")

(test domain-persistence-codecs-register-events-and-roundtrip
  (let ((registry (current-persistence-codec-registry)))
    (dolist (entry *domain-wiring-event-codecs*)
      (destructuring-bind (owner types) entry
        (dolist (type types)
          (let ((codec (find-persistence-event-codec registry type :version 1)))
            (is (not (null codec)) "missing event codec for ~S" type)
            (when codec
              (is (eq owner (persistence-codec-owner codec))
                  "event codec owner for ~S" type)
              (let* ((payload (list :example type :count 2 :nested (list :ok t)))
                     (encoded (funcall (persistence-codec-encoder codec) payload))
                     (decoded (funcall (persistence-codec-decoder codec) encoded)))
                (is (equal payload decoded))))))))
    (dolist (entry *domain-wiring-snapshot-codecs*)
      (destructuring-bind (source-reference . owner) entry
        (let ((codec (find-persistence-snapshot-codec registry source-reference)))
          (is (not (null codec))
              "missing snapshot codec for ~A" source-reference)
          (when codec
            (is (eq owner (persistence-codec-owner codec))
                "snapshot codec owner for ~A" source-reference))))))
  ;; Payload codecs fail closed on malformed input.
  (let ((registry (current-persistence-codec-registry)))
    (signals invalid-persistence-codec
      (encode-registered-persistence-value
       registry :event :task/created :not-a-plist))
    (signals invalid-persistence-codec
      (encode-registered-persistence-value
       registry :event :workspace/created '("not-a-keyword" 1)))))

(test domain-persistence-security-event-codecs-redact-objects
  (let* ((registry (current-persistence-codec-registry))
         (principal (make-security-principal
                     :id "alice"
                     :attributes (list :token "secret-attr" :role "admin")))
         (request (make-security-request
                   :principal principal
                   :action :tool-call
                   :resource (list :task-id "task-1")
                   :metadata (list :api-key "secret-request-key"
                                   :visible "request-ok")))
         (manager (default-security-manager))
         (policy-payload (list :manager manager :request request))
         (encoded-policy (encode-registered-persistence-value
                          registry :event :security/policy policy-payload))
         (decoded-policy (decode-registered-persistence-value
                          registry :event :security/policy encoded-policy))
         (policy-text (format nil "~S" encoded-policy))
         (decision (make-policy-decision
                    :decision :require-approval
                    :reason "needs approval"
                    :approval-required-p t))
         (approval-request
           (make-security-approval-request
            :request request
            :decision decision
            :context (list :token "secret-context" :note "context-ok")
            :metadata (list :password "secret-approval-meta"
                            :visible "approval-ok")
            :correlation-id "corr-approval"))
         (approval-payload
           (list :correlation-id "corr-approval"
                 :request approval-request
                 :metadata (list :password "secret-outer")
                 :decision decision))
         (encoded-approval (encode-registered-persistence-value
                            registry :event :security/approval approval-payload))
         (decoded-approval (decode-registered-persistence-value
                            registry :event :security/approval encoded-approval))
         (approval-text (format nil "~S" encoded-approval)))
    (is (not (search "secret-attr" policy-text)))
    (is (not (search "secret-request-key" policy-text)))
    (is (search "[REDACTED]" policy-text))
    (is (string= "request-ok"
                 (getf (getf (getf decoded-policy :request) :metadata)
                       :visible)))
    (is (not (search "secret-context" approval-text)))
    (is (not (search "secret-approval-meta" approval-text)))
    (is (not (search "secret-outer" approval-text)))
    (is (search "[REDACTED]" approval-text))
    (is (string= "approval-ok"
                 (getf (getf (getf decoded-approval :request) :metadata)
                       :visible)))))

(test domain-persistence-snapshots-roundtrip
  (let ((store (make-memory-definition-snapshot-store))
        (registry (current-persistence-codec-registry)))
    ;; Session aggregate snapshot with messages and trace steps.
    (let* ((session
             (ailh-session:make-session
              :id "snapshot-session"
              :state :active
              :metadata (list :title "snapshot")
              :messages (list (make-user-message "hello"))
              :steps (list (ailh-agent-runtime:make-model-step :turn 1)
                           (ailh-agent-runtime:make-tool-step
                            :turn 1
                            :tool-call (ailh-ir:make-tool-call
                                        :id "call-1" :name :echo
                                        :arguments (list :text "hi"))
                            :arguments (list :text "hi")
                            :result "echo:hi"))
              :participants (list "alice")
              :agent-ids (list "agent-1")
              :run-ids (list "run-1")
              :task-ids (list "task-1")
              :workspace-ids (list "workspace-1")
              :history-ref "history-1"
              :history (list (list :event :session/created :at 10))
              :created-at 10 :updated-at 11 :version 3))
           (snapshot (create-definition-snapshot-for-value
                      store session
                      :source-reference "session-state"
                      :definition-id "snapshot-session"
                      :definition-version "1"
                      :registry registry))
           (restored (decode-definition-snapshot-content snapshot :registry registry)))
      (is (typep restored 'ailh-session:session))
      (is (string= "snapshot-session" (ailh-session:session-id restored)))
      (is (eq :active (ailh-session:session-state restored)))
      (is (= 1 (ailh-session:session-message-count restored)))
      (is (= 2 (ailh-session:session-step-count restored)))
      (is (equal (list "run-1") (ailh-session:session-run-ids restored)))
      (is (= 3 (ailh-session:session-version restored)))
      (is (equal (ailh-session:session-history restored)
                 (ailh-session:session-history session))))
    ;; Workspace aggregate snapshot.
    (let* ((workspace
             (ailh-workspace:make-workspace
              :workspace-id "snapshot-workspace"
              :state :active
              :owner "alice"
              :tenant-id "tenant-1"
              :resource-refs (list (list :kind :task :task-id "task-1"))
              :root-reference (list :path "/tmp/workspace")
              :retention (list :policy :keep)
              :access-policy (list :denied-actions nil)
              :created-at 10 :updated-at 11 :version 2
              :metadata (list :note "workspace")))
           (snapshot (create-definition-snapshot-for-value
                      store workspace
                      :source-reference "workspace-state"
                      :definition-id "snapshot-workspace"
                      :definition-version "1"
                      :registry registry))
           (restored (decode-definition-snapshot-content snapshot :registry registry)))
      (is (typep restored 'ailh-workspace:workspace))
      (is (equal (ailh-workspace:workspace-to-plist workspace)
                 (ailh-workspace:workspace-to-plist restored)))
      (is (= 2 (ailh-workspace:workspace-version restored))))
    ;; Task aggregate snapshot.
    (let* ((task
             (ailh-task:make-task
              :task-id "snapshot-task"
              :state :ready
              :objective "Ship snapshots"
              :description "Complete task snapshot"
              :owner "alice"
              :assignee "bob"
              :requirements (list :requirement-1)
              :depends-on (list "task-dependency")
              :completion-criteria (list (list :key :ok :expected t))
              :run-ids (list "run-1")
              :result-ref (list :result :ok)
              :artifact-refs (list "artifact-1")
              :retry-policy (list :max-retries 2)
              :workspace-id "snapshot-workspace"
              :session-id "snapshot-session"
              :created-at 10 :updated-at 11 :version 2
              :metadata (list :note "task")))
           (snapshot (create-definition-snapshot-for-value
                      store task
                      :source-reference "task-state"
                      :definition-id "snapshot-task"
                      :definition-version "1"
                      :registry registry))
           (restored (decode-definition-snapshot-content snapshot :registry registry)))
      (is (typep restored 'ailh-task:task))
      (is (equal (ailh-task:task-to-plist task)
                 (ailh-task:task-to-plist restored)))
      (is (= 2 (ailh-task:task-version restored))))
    ;; Artifact aggregate snapshot.
    (let* ((artifact
             (ailh-content:make-artifact
              :id "snapshot-artifact"
              :kind :report
              :media-type "text/plain"
              :size 5
              :state :available
              :name "Snapshot report"
              :description "Artifact snapshot"
              :content-reference (list :locator "memory://snapshot-artifact")
              :version 2
              :provenance (list :source :test)
              :integrity (list :digest "abc")
              :owner "alice"
              :created-at 10 :updated-at 11
              :retention (list :policy :keep)
              :supersedes "previous-artifact"
              :metadata (list :note "artifact")))
           (snapshot (create-definition-snapshot-for-value
                      store artifact
                      :source-reference "artifact-state"
                      :definition-id "snapshot-artifact"
                      :definition-version "1"
                      :registry registry))
           (restored (decode-definition-snapshot-content snapshot :registry registry)))
      (is (typep restored 'ailh-content:artifact))
      (is (string= "snapshot-artifact" (artifact-id restored)))
      (is (eq :available (ailh-content:artifact-state restored)))
      (is (string= "Snapshot report" (ailh-content:artifact-name restored)))
      (is (= 2 (ailh-content:artifact-version restored)))
      (is (equal (artifact-reference artifact)
                 (artifact-reference restored))))
    ;; Security audit record snapshot with redaction.
    (let* ((record
             (make-instance 'security-audit-record
                            :correlation-id "audit-snapshot-1"
                            :timestamp 42
                            :request-data
                            (list :action :tool-call
                                  :metadata (list :token "audit-secret"
                                                  :visible "audit-ok"))
                            :authorization-data (list :decision :allow)
                            :decision-data (list :decision :allow)
                            :governance-results nil
                            :approval (list :required-p t :approved-p t
                                            :resolved-p t)
                            :constraints (list :max-output-bytes 100)
                            :outcome :allowed
                            :reason "allowed"))
           (snapshot (create-definition-snapshot-for-value
                      store record
                      :source-reference "security-audit-record"
                      :definition-id "audit-snapshot-1"
                      :definition-version "1"
                      :registry registry))
           (content-text (format nil "~S" (snapshot-normalized-content snapshot)))
           (restored (decode-definition-snapshot-content snapshot :registry registry)))
      (is (typep restored 'security-audit-record))
      (is (string= "audit-snapshot-1"
                   (security-audit-record-correlation-id restored)))
      (is (eq :allowed (security-audit-record-outcome restored)))
      (is (not (search "audit-secret" content-text)))
      (is (search "[REDACTED]" content-text)))
    ;; Malformed domain snapshot payloads fail closed through the codec wrapper.
    (signals invalid-persistence-codec
      (encode-definition-snapshot-content "workspace-state" :not-a-plist
                                          :registry registry))
    (signals invalid-persistence-codec
      (encode-definition-snapshot-content "task-state" :not-a-plist
                                          :registry registry))))

(defun %domain-wiring-append-event (store event-id &optional (event-type :task/created))
  (append-event
   store
   (make-persistent-event
    :event-id event-id
    :aggregate-type :outbox-wiring
    :aggregate-id event-id
    :event-type event-type
    :schema-version 1
    :payload (list :task-id event-id :state :created))))

(test durable-outbox-dispatch-with-idempotent-publish-and-retry
  (let* ((base (+ (persistence-now) 1000))
         (service (make-persistence-service))
         (event-store (persistence-service-event-store service))
         (outbox (persistence-service-outbox service))
         (event (%domain-wiring-append-event event-store "outbox-event-1"))
         (record (enqueue-outbox outbox event :outbox-test))
         (delivered '())
         (calls 0)
         (dispatcher
           (make-persistence-service-outbox-dispatcher
            service
            (lambda (persisted-event outbox-record)
              (incf calls)
              (push (list (persistent-event-id persisted-event)
                          (outbox-record-id outbox-record))
                    delivered)
              :published)
            :destination :outbox-test))
         (results (dispatch-outbox dispatcher :now base)))
    (is (= 1 (length results)))
    (is (= 1 calls))
    (is (eq :published (outbox-record-status record)))
    (is (eq :published (getf (first results) :status)))
    (is (not (getf (first results) :duplicate-p)))
    ;; Simulate a crash after publish but before marking the outbox record:
    ;; the completed idempotency record prevents handler re-invocation.
    (setf (outbox-record-status record) :pending
          (outbox-record-locked-by record) nil
          (outbox-record-locked-until record) nil)
    (let ((recovered (dispatch-outbox dispatcher :now (+ base 1))))
      (is (= 1 (length recovered)))
      (is (getf (first recovered) :duplicate-p))
      (is (= 1 calls))
      (is (eq :published (outbox-record-status record))))
    ;; Normal handler failures retry with backoff and then publish.
    (let* ((retry-event (%domain-wiring-append-event event-store "outbox-event-2"))
           (retry-record (enqueue-outbox outbox retry-event :outbox-retry))
           (retry-calls 0)
           (retry-dispatcher
             (make-persistence-service-outbox-dispatcher
              service
              (lambda (persisted-event outbox-record)
                (declare (ignore persisted-event outbox-record))
                (incf retry-calls)
                (if (= retry-calls 1)
                    (error "transient delivery failure")
                    :published))
              :destination :outbox-retry
              :max-attempts 3
              :backoff-seconds 5)))
      (let ((first (dispatch-outbox retry-dispatcher :now (+ base 100))))
        (is (= 1 (length first)))
        (is (eq :retry (getf (first first) :status)))
        (is (= 1 (outbox-record-attempts retry-record)))
        (is (= (+ base 105) (outbox-record-next-attempt-at retry-record)))
        (is (= 1 retry-calls)))
      (is (null (dispatch-outbox retry-dispatcher :now (+ base 104))))
      (let ((second (dispatch-outbox retry-dispatcher :now (+ base 105))))
        (is (= 1 (length second)))
        (is (eq :published (getf (first second) :status)))
        (is (= 2 retry-calls))
        (is (eq :published (outbox-record-status retry-record)))))
    ;; Exhausted retries enter the dead-letter state.
    (let* ((dead-event (%domain-wiring-append-event event-store "outbox-event-3"))
           (dead-record (enqueue-outbox outbox dead-event :outbox-dead))
           (dead-dispatcher
             (make-persistence-service-outbox-dispatcher
              service
              (lambda (persisted-event outbox-record)
                (declare (ignore persisted-event outbox-record))
                (error "permanent delivery failure"))
              :destination :outbox-dead
              :max-attempts 2))
           (first (dispatch-outbox dead-dispatcher :now (+ base 200)))
           (second (dispatch-outbox dead-dispatcher :now (+ base 201))))
      (is (eq :retry (getf (first first) :status)))
      (is (eq :dead-letter (getf (first second) :status)))
      (is (eq :dead-letter (outbox-record-status dead-record)))
      (is (= 2 (outbox-record-attempts dead-record))))))

(test durable-outbox-uncertain-outcome-records-reconciliation
  (let* ((base (+ (persistence-now) 1000))
         (service (make-persistence-service))
         (event-store (persistence-service-event-store service))
         (outbox (persistence-service-outbox service))
         (reconciliation (persistence-service-reconciliation-service service))
         (event (%domain-wiring-append-event event-store "outbox-uncertain-1"))
         (record (enqueue-outbox outbox event :outbox-uncertain))
         (calls 0)
         (dispatcher
           (make-persistence-service-outbox-dispatcher
            service
            (lambda (persisted-event outbox-record)
              (declare (ignore persisted-event outbox-record))
              (incf calls)
              (error 'outbox-delivery-uncertain :reason "network timeout"))
            :destination :outbox-uncertain
            :max-attempts 4)))
    (let ((result (first (dispatch-outbox dispatcher :now base))))
      (is (getf result :uncertain-p))
      (is (eq :retry (getf result :status)))
      (is (= 1 calls))
      (is (= 1 (outbox-record-attempts record)))
      (is (eq :pending (outbox-record-status record))))
    (is (= 1 (length (unresolved-side-effects reconciliation))))
    (let* ((side-effect (first (unresolved-side-effects reconciliation)))
           (evidence (side-effect-record-evidence side-effect)))
      (is (eq :outbox-delivery (getf evidence :kind)))
      (is (string= "outbox-uncertain-1" (getf evidence :event-id)))
      (is (eq :outbox-uncertain (getf evidence :destination))))
    (let ((idempotency (persistence-service-idempotency-store service)))
      (is (= 1 (length (idempotency-records idempotency))))
      (is (eq :unknown (idempotency-record-status
                        (first (idempotency-records idempotency))))))
    ;; Unknown outcomes are not blindly republished.
    (let ((retry-result (first (dispatch-outbox dispatcher :now (+ base 1)))))
      (is (getf retry-result :uncertain-p))
      (is (= 1 calls))
      (is (= 2 (outbox-record-attempts record)))
      (is (= 1 (length (unresolved-side-effects reconciliation)))))))

(test durable-outbox-inbox-deduplicates-consumer-delivery
  (let* ((base (+ (persistence-now) 1000))
         (service (make-persistence-service))
         (event-store (persistence-service-event-store service))
         (outbox (persistence-service-outbox service))
         (inbox (make-memory-inbox-store))
         (event (%domain-wiring-append-event event-store "outbox-inbox-1"))
         (record (enqueue-outbox outbox event :outbox-inbox))
         (calls 0)
         (dispatcher
           (make-outbox-dispatcher
            :outbox outbox
            :event-store event-store
            :inbox inbox
            :handler (lambda (persisted-event outbox-record)
                       (declare (ignore persisted-event outbox-record))
                       (incf calls)
                       :published)
            :destination :outbox-inbox)))
    (is (= 1 (length (dispatch-outbox dispatcher :now base))))
    (is (= 1 calls))
    (setf (outbox-record-status record) :pending
          (outbox-record-locked-by record) nil
          (outbox-record-locked-until record) nil)
    (let ((result (first (dispatch-outbox dispatcher :now (+ base 1)))))
      (is (eq :published (getf result :status)))
      (is (= 1 calls))
      (is (eq :published (outbox-record-status record)))
      (is (= 1 (length (inbox-records inbox :consumer "outbox-consumer:OUTBOX-INBOX")))))))

(test durable-outbox-file-store-recovers-after-restart
  (session-with-temp-dir (directory)
    (let* ((base (+ (persistence-now) 1000))
           (outbox-dir (merge-pathnames "outbox/" directory))
           (idempotency-dir (merge-pathnames "idempotency/" directory))
           (event-store (make-memory-event-store))
           (event (%domain-wiring-append-event event-store "outbox-file-1"))
           (outbox (make-file-outbox-store :directory outbox-dir))
           (idempotency (make-file-idempotency-store :directory idempotency-dir))
           (record (enqueue-outbox outbox event :outbox-file))
           (first-dispatcher
             (make-outbox-dispatcher
              :outbox outbox
              :event-store event-store
              :idempotency-store idempotency
              :handler (lambda (persisted-event outbox-record)
                         (declare (ignore persisted-event outbox-record))
                         (error "process interrupted"))
              :destination :outbox-file
              :max-attempts 3
              :backoff-seconds 0))
           (first-result (first (dispatch-outbox first-dispatcher :now base)))
           (reopened-outbox (make-file-outbox-store :directory outbox-dir))
           (reopened-idempotency
             (make-file-idempotency-store :directory idempotency-dir))
           (restarted-dispatcher
             (make-outbox-dispatcher
              :outbox reopened-outbox
              :event-store event-store
              :idempotency-store reopened-idempotency
              :handler (lambda (persisted-event outbox-record)
                         (declare (ignore persisted-event outbox-record))
                         :published)
              :destination :outbox-file
              :max-attempts 3))
           (second-result (first (dispatch-outbox restarted-dispatcher :now (+ base 1)))))
      (is (eq :retry (getf first-result :status)))
      (is (not (null record)))
      (is (= 1 (getf first-result :attempts)))
      (is (eq :published (getf second-result :status)))
      (let ((reloaded (first (outbox-records reopened-outbox
                                             :destination :outbox-file))))
        (is (not (null reloaded)))
        (is (eq :published (outbox-record-status reloaded)))
        (is (not (null (find-if (lambda (item)
                                  (eq :completed
                                      (idempotency-record-status item)))
                                (idempotency-records
                                 reopened-idempotency)))))))))

(test durable-outbox-delivers-model-events-from-persistence-service
  (let* ((base (+ (persistence-now) 1000))
         (service (make-persistence-service))
         (delivered '())
         (secret-payload
           (list :request-id "req-outbox-model"
                 :operation :complete
                 :status :completed
                 :usage nil
                 :cost nil
                 :metadata (list :token "Bearer sk-outbox-secret"
                                 :visible "ok")))
         (dispatcher
           (make-persistence-service-outbox-dispatcher
            service
            (lambda (persisted-event outbox-record)
              (declare (ignore outbox-record))
              (push persisted-event delivered)
              :published)
            :destination :model-events)))
    (multiple-value-bind (stored outbox-record)
        (ailh-agent-runtime:record-model-event
         (persistence-service-event-store service)
         :model/request-completed
         secret-payload
         :outbox (persistence-service-outbox service))
      (is (not (null stored)))
      (is (not (null outbox-record)))
      (let ((results (dispatch-outbox dispatcher :now base)))
        (is (= 1 (length results)))
        (is (eq :published (getf (first results) :status)))
        (is (= 1 (length delivered)))
        (let* ((event (first delivered))
               (payload (persistent-event-payload event))
               (text (format nil "~S" payload)))
          (is (eq :model/request-completed (persistent-event-event-type event)))
          (is (string= "req-outbox-model" (getf payload :request-id)))
          (is (not (search "sk-outbox-secret" text)))
          (is (string= "ok" (getf (getf payload :metadata) :visible))))))))
