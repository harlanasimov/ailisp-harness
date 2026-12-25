(in-package #:ailh-tests)

(in-suite :ailh-m32)

(defun m32i-test-worker (&key (id :worker-a)
                              (fingerprint "sha256:worker-a")
                              (runtime-id :runtime-a)
                              (operations '(:process :python))
                              (profiles :all)
                              (capacity '(:memory-bytes 536870912
                                          :cpu-time 120
                                          :wall-clock-time 120
                                          :output-bytes 2097152
                                          :process-count 256))
                              (software-version "1.0.0")
                              (health :healthy)
                              (authenticated t))
  (make-remote-worker
   :id id
   :certificate-fingerprint fingerprint
   :runtime-id runtime-id
   :operations operations
   :supported-profiles profiles
   :resource-capacity capacity
   :software-version software-version
   :health-status health
   :authenticated-p authenticated
   :endpoint (format nil "tls://~A:7443" id)))

(defun m32i-test-remote-payload (&key (operation :process) (status :completed)
                                       (exit-code 0) (stdout "remote-ok") (stderr "")
                                       value (duration 0.25) resource-usage artifacts
                                       (integrity nil integrity-p)
                                       (idempotency-key "exec-1")
                                       (started-at 10) completed-at)
  (let* ((body (list :operation operation
                     :status status
                     :exit-code exit-code
                     :stdout stdout
                     :stderr stderr
                     :value value
                     :duration duration
                     :resource-usage (copy-tree resource-usage)
                     :idempotency-key idempotency-key
                     :artifacts (copy-tree artifacts)
                     :started-at started-at
                     :completed-at (or completed-at (+ started-at duration))))
         (integrity (if integrity-p
                        integrity
                        (remote-execution-payload-digest body))))
    (append body (list :integrity integrity))))

(defun m32i-test-remote-response (worker submit payload
                                  &key (sequence 2) (type :execution-completed)
                                    (protocol-version +remote-execution-protocol-version+)
                                    worker-id execution-id request-id correlation-id
                                    auth-context timestamp)
  (make-remote-execution-message
   :type type
   :protocol-version protocol-version
   :worker-id (or worker-id (remote-worker-id worker))
   :execution-id (or execution-id (remote-message-execution-id submit))
   :request-id (or request-id (remote-message-request-id submit))
   :correlation-id (or correlation-id (remote-message-correlation-id submit))
   :sequence sequence
   :timestamp (or timestamp (platform-universal-time))
   :auth-context (or auth-context (remote-auth-context worker))
   :payload payload))

(test rfc0006-isolation-quota-plans-and-service-integration
  (is (= 0 (execution-isolation-level-rank :l0)))
  (is (= 5 (execution-isolation-level-rank :l5)))
  (is (execution-isolation-level-at-least-p :l5 :l3))
  (is (not (execution-isolation-level-at-least-p :l2 :l3)))
  (is (eq :output-bytes (execution-resource-limit-key :max-output-bytes)))
  (is (eq :process-count (execution-resource-limit-key :max-process-count)))
  (let* ((backend (make-function-execution-backend
                   :id :quota :operations '(:echo)
                   :capabilities (list :operations '(:echo)
                                       :isolation-level :l2
                                       :enforced-resources '(:output-bytes))
                   :handler (lambda (backend request)
                              (declare (ignore backend request))
                              :ok))))
    (is (eq :l2 (backend-declared-isolation-level backend)))
    (is (equal '(:output-bytes)
               (backend-declared-resource-enforcement backend)))
    (is (backend-enforces-resource-p backend :output-bytes))
    (is (not (backend-enforces-resource-p backend :tokens)))
    (is (backend-supports-isolation-level-p backend :l2))
    (is (not (backend-supports-isolation-level-p backend :l3)))
    (let* ((descriptor (backend-capability-descriptor backend)))
      (is (eq :l2 (getf descriptor :isolation-level)))
      (is (equal '(:output-bytes) (getf descriptor :enforced-resources)))
      (is (not (null (getf descriptor :resource-enforcement)))))
    (let* ((profile (make-execution-profile
                     :id :quota-profile
                     :isolation-level :l2
                     :resource-limits '(:max-output-bytes 10 :max-tokens 5)))
           (request (make-execution-request
                     :operation :echo :profile profile))
           (limits (execution-effective-resource-limits profile request))
           (plan (prepare-execution-isolation backend request limits)))
      (let ((plan-limits (execution-isolation-plan-limits plan))
            (backend-limits (execution-isolation-plan-backend-enforced-limits plan))
            (service-limits (execution-isolation-plan-service-enforced-limits plan)))
        (is (= 10 (getf plan-limits :output-bytes)))
        (is (= 5 (getf plan-limits :tokens)))
        (is (= 10 (getf backend-limits :output-bytes)))
        (is (null (getf backend-limits :tokens)))
        (is (= 5 (getf service-limits :tokens)))
        (is (null (getf service-limits :output-bytes))))
      (is (equal '(:output-bytes)
                 (execution-isolation-plan-enforced-resources plan)))
      (is (eq :l2 (execution-isolation-plan-isolation-level plan)))
      (is (eq :l2 (getf (execution-isolation-plan-data plan)
                        :required-isolation-level)))
      (is (eq backend (progn (validate-execution-isolation backend request plan)
                             backend)))
      (signals execution-quota-unsupported
        (validate-execution-isolation
         backend
         (copy-execution-request
          request :metadata '(:require-backend-quota-enforcement t))
         plan))
      (let* ((l3-profile (make-execution-profile
                          :id :l3-test
                          :isolation-level :l3
                          :allowed-operations :all))
             (l3-request (copy-execution-request request :profile l3-profile)))
        (signals execution-isolation-unsupported
          (validate-execution-isolation
           backend l3-request
           (prepare-execution-isolation backend l3-request limits))))))
  (let* ((captured-plan nil)
         (handled 0)
         (backend (make-function-execution-backend
                   :id :quota-svc :operations '(:echo)
                   :capabilities (list :operations '(:echo)
                                       :isolation-level :l2
                                       :enforced-resources '(:output-bytes))
                   :handler (lambda (backend request)
                              (declare (ignore backend))
                              (incf handled)
                              (setf captured-plan
                                    (execution-request-isolation-plan request))
                              (make-execution-result
                               :backend-id :quota-svc
                               :value :ok
                               :stdout "abc"
                               :resource-usage '(:tokens 2 :output-bytes 3)))))
         (service (make-standalone-execution-service
                   :name "quota-service"
                   :default-profile
                   (make-execution-profile
                    :id :quota-svc-profile
                    :isolation-level :l2
                    :allowed-operations '(:echo)
                    :resource-limits '(:max-output-bytes 10 :max-tokens 5)))))
    (execution-service-register-backend service backend)
    (signals execution-quota-unsupported
      (execute-with-service
       service
       (make-execution-request
        :operation :echo :backend-id :quota-svc
        :metadata '(:require-backend-quota-enforcement t))))
    (is (= 0 handled))
    (let ((result (execute-with-service
                   service
                   (make-execution-request
                    :operation :echo :backend-id :quota-svc
                    :resource-limits '(:max-output-bytes 8)))))
      (is (= 1 handled))
      (is (eq :ok (execution-result-value result)))
      (is (not (null captured-plan)))
      (is (= 8 (getf (execution-isolation-plan-backend-enforced-limits
                      captured-plan)
                     :output-bytes)))
      (is (= 5 (getf (execution-isolation-plan-service-enforced-limits
                      captured-plan)
                     :tokens)))
      (let ((metadata (execution-result-metadata result)))
        (is (eq :l2 (getf metadata :execution-isolation-level)))
        (is (equal '(:output-bytes)
                   (getf (getf metadata :execution-isolation)
                         :enforced-resources)))))
    (signals execution-isolation-unsupported
      (execute-with-service
       service
       (make-execution-request
        :operation :echo :backend-id :quota-svc
        :profile (make-execution-profile
                  :id :l3-test :isolation-level :l3
                  :allowed-operations :all))))
    (close-execution-service service))
  (let* ((legacy (make-function-execution-backend
                  :id :legacy :operations '(:echo)
                  :handler (lambda (backend request)
                             (declare (ignore backend request))
                             :legacy)))
         (legacy-service (make-standalone-execution-service :name "legacy")))
    (is (eq :l0 (backend-declared-isolation-level legacy)))
    (execution-service-register-backend legacy-service legacy)
    (is (eq :legacy
            (execution-result-value
             (execute-with-service
              legacy-service
              (make-execution-request :operation :echo :backend-id :legacy)))))
    (close-execution-service legacy-service)))

(test rfc0006-container-profile-security-and-backend-isolation
  (let ((container-profile (make-container-sandbox-execution-profile))
        (remote-profile (make-remote-worker-execution-profile)))
    (is (eq :container-sandbox (execution-profile-id container-profile)))
    (is (eq :l3 (execution-profile-isolation-level container-profile)))
    (is (member :process (execution-profile-allowed-operations container-profile)))
    (is (eq :remote-worker (execution-profile-id remote-profile)))
    (is (eq :l5 (execution-profile-isolation-level remote-profile))))
  (let* ((image "ghcr.io/example/app:1")
         (digest "sha256:0123456789abcdef")
         (valid (make-container-profile
                 :id :valid-container
                 :image image
                 :image-digest digest
                 :network-mode :none
                 :filesystem-mounts
                 '((:source "/workspace" :target "/workspace" :read-only t))))
         (validate (lambda (profile &key (registry '("ghcr.io")) (runtime '(:docker)))
                     (validate-container-profile
                      profile :registry-allowlist registry
                      :runtime-allowlist runtime))))
    (is (eq valid (funcall validate valid)))
    (let ((data (container-profile-data valid)))
      (is (equal image (getf data :image)))
      (is (equal digest (getf data :image-digest)))
      (is (eq :none (getf data :network-mode)))
      (is (eq :docker (getf data :runtime)))
      (is (not (null (getf data :read-only-root)))))
    (dolist (candidate
              (list
               (make-container-profile :image image :image-digest digest :privileged t)
               (make-container-profile :image image :image-digest digest :user "root")
               (make-container-profile :image image :image-digest digest :read-only-root nil)
               (make-container-profile :image image :image-digest digest
                                       :filesystem-mounts
                                       '((:source "/" :target "/host" :read-only t)))
               (make-container-profile :image image :image-digest digest
                                       :filesystem-mounts
                                       '((:source "/var/run/docker.sock"
                                          :target "/var/run/docker.sock"
                                          :read-only t)))
               (make-container-profile :image image :image-digest digest
                                       :filesystem-mounts
                                       '((:source "/workspace" :target "/workspace"
                                          :read-only nil)))
               (make-container-profile :image image :image-digest digest :network-mode :host)
               (make-container-profile :image image :image-digest digest
                                       :capabilities '(:sys-admin))
               (make-container-profile :image image :image-digest digest
                                       :seccomp-profile nil)
               (make-container-profile :image image :image-digest nil)
               (make-container-profile :image image :image-digest "mutable-tag")))
      (signals container-security-violation (funcall validate candidate)))
    (signals container-security-violation
      (funcall validate valid :registry '("docker.io")))
    (signals container-security-violation
      (funcall validate valid :runtime '(:podman)))
    (signals invalid-container-profile
      (make-container-profile :image "")))
  ;; Full container backend lifecycle through the execution service.
  (let* ((events '())
         (captured-profile nil)
         (captured-request nil)
         (active-during nil)
         (backend-ref nil)
         (profile (make-container-profile
                   :id :test-container
                   :image "ghcr.io/example/app:1"
                   :image-digest "sha256:0123456789abcdef"
                   :network-mode :none
                   :cpu-limit 1.0
                   :memory-limit 100000
                   :pid-limit 32
                   :timeout 20
                   :filesystem-mounts
                   '((:source "/workspace" :target "/workspace" :read-only t))))
         (driver (make-function-container-driver
                  :id :fake-docker :runtime :docker
                  :create-function
                  (lambda (driver profile request)
                    (declare (ignore driver))
                    (push :create events)
                    (setf captured-profile profile captured-request request)
                    (list :container-id "cid-1"))
                  :start-function
                  (lambda (driver handle)
                    (declare (ignore driver handle))
                    (push :start events)
                    t)
                  :wait-function
                  (lambda (driver handle &key timeout)
                    (declare (ignore driver handle timeout))
                    (push :wait events)
                    (setf active-during
                          (container-execution-backend-active-containers backend-ref))
                    (list :exit-code 0
                          :stdout "hello"
                          :stderr ""
                          :resource-usage '(:memory-bytes 512 :cpu-time 0.1)
                          :value :container-ok))
                  :status-function
                  (lambda (driver handle)
                    (declare (ignore driver handle))
                    :running)
                  :stop-function
                  (lambda (driver handle &key reason)
                    (declare (ignore driver handle reason))
                    (push :stop events)
                    t)
                  :remove-function
                  (lambda (driver handle)
                    (declare (ignore driver handle))
                    (push :remove events)
                    t)))
         (backend (make-container-execution-backend
                   :id :container
                   :operations '(:process)
                   :driver driver
                   :container-profile profile
                   :registry-allowlist '("ghcr.io")
                   :runtime-allowlist '(:docker)))
         (service (make-standalone-execution-service
                   :name "container-service"
                   :default-profile (make-container-sandbox-execution-profile))))
    (setf backend-ref backend)
    (is (eq :l3 (backend-declared-isolation-level backend)))
    (is (backend-enforces-resource-p backend :memory-bytes))
    (is (backend-enforces-resource-p backend :process-count))
    (is (not (null (getf (backend-capability-descriptor backend)
                         :container-isolation))))
    (execution-service-register-backend service backend)
    (let ((result
            (execute-with-service
             service
             (make-execution-request
              :operation :process
              :backend-id :container
              :parameters '(:command "echo" :arguments '("hi"))
              :resource-limits '(:max-memory-bytes 1024
                                 :max-wall-clock-time 5
                                 :max-cpu-time 2
                                 :max-process-count 4)
              :metadata '(:require-backend-quota-enforcement t)))))
      (is (eq :container-ok (execution-result-value result)))
      (is (string= "hello" (execution-result-stdout result)))
      (is (equal '(:create :start :wait :stop :remove) (reverse events)))
      (is (= 1 (length active-during)))
      (is (equal "cid-1" (getf (first active-during) :container-id)))
      (is (null (container-execution-backend-active-containers backend)))
      (let ((usage (execution-result-resource-usage result))
            (metadata (execution-result-metadata result)))
        (is (= 512 (getf usage :memory-bytes)))
        (is (= 0.1 (getf usage :cpu-time)))
        (is (= 5 (getf usage :output-bytes)))
        (is (= 1 (getf usage :process-count)))
        (is (plusp (getf usage :wall-clock-time)))
        (is (equal "cid-1" (getf metadata :container-id)))
        (is (eq :docker (getf metadata :container-runtime)))
        (is (eq :test-container (getf metadata :container-profile-id)))
        (is (eq :l3 (getf metadata :execution-isolation-level)))
        (let ((enforced (getf (getf metadata :execution-isolation)
                              :backend-enforced-limits)))
          (is (= 1024 (getf enforced :memory-bytes)))
          (is (= 5 (getf enforced :wall-clock-time)))
          (is (= 2 (getf enforced :cpu-time)))
          (is (= 4 (getf enforced :process-count)))
          (is (null (getf (getf metadata :execution-isolation)
                          :service-enforced-limits)))))
      (is (= 5 (container-profile-timeout captured-profile)))
      (is (= 1024 (container-profile-memory-limit captured-profile)))
      (is (= 2 (container-profile-cpu-limit captured-profile)))
      (is (= 4 (container-profile-pid-limit captured-profile)))
      (is (not (null (execution-request-isolation-plan captured-request))))
      (let ((ledger-usage (execution-usage-ledger-backend-usage
                           (execution-service-usage-ledger service) :container)))
        (is (= 1 (getf ledger-usage :executions)))
        (is (= 512 (getf ledger-usage :memory-bytes)))
        (is (= 0.1 (getf ledger-usage :cpu-time)))
        (is (= 5 (getf ledger-usage :output-bytes)))
        (is (= 1 (getf ledger-usage :process-count)))))
    ;; Request cannot override security-sensitive container fields.
    (let ((creates 0))
      (setf events nil)
      (execution-service-unregister-backend service :container)
      (let ((guarded-driver
              (make-function-container-driver
               :id :guarded :runtime :docker
               :create-function (lambda (driver profile request)
                                  (declare (ignore driver profile request))
                                  (incf creates)
                                  (list :container-id "cid-x"))
               :start-function (lambda (driver handle)
                                 (declare (ignore driver handle))
                                 t)
               :wait-function (lambda (driver handle &key timeout)
                                (declare (ignore driver handle timeout))
                                (list :exit-code 0)))))
        (execution-service-register-backend
         service
         (make-container-execution-backend
          :id :container :operations '(:process)
          :driver guarded-driver :container-profile profile
          :registry-allowlist '("ghcr.io") :runtime-allowlist '(:docker)))
        (signals container-security-violation
          (execute-with-service
           service
           (make-execution-request
            :operation :process :backend-id :container
            :parameters '(:command "echo" :image "evil/image"))))
        (is (= 0 creates))))
    ;; Container cleanup and native quota failure.
    (let ((cleanup-events '())
          (quota-failures 0))
      (execution-service-unregister-backend service :container)
      (let ((driver
              (make-function-container-driver
               :id :cleanup-driver :runtime :docker
               :create-function (lambda (driver profile request)
                                  (declare (ignore driver profile request))
                                  (push :create cleanup-events)
                                  (list :container-id "cid-boom"))
               :start-function (lambda (driver handle)
                                 (declare (ignore driver handle))
                                 (push :start cleanup-events)
                                 t)
               :wait-function (lambda (driver handle &key timeout)
                                (declare (ignore driver handle timeout))
                                (push :wait cleanup-events)
                                (if (= 1 (incf quota-failures))
                                    (list :exit-code 0 :stdout "12345")
                                    (error 'container-runtime-error
                                           :runtime :docker :reason "boom")))
               :stop-function (lambda (driver handle &key reason)
                                (declare (ignore driver handle reason))
                                (push :stop cleanup-events)
                                t)
               :remove-function (lambda (driver handle)
                                  (declare (ignore driver handle))
                                  (push :remove cleanup-events)
                                  t))))
        (execution-service-register-backend
         service
         (make-container-execution-backend
          :id :container :operations '(:process)
          :driver driver :container-profile profile
          :registry-allowlist '("ghcr.io") :runtime-allowlist '(:docker)))
        (handler-case
            (progn
              (execute-with-service
               service
               (make-execution-request
                :operation :process :backend-id :container
                :resource-limits '(:max-output-bytes 4)))
              (fail "Expected native container quota failure."))
          (resource-limit-exceeded (condition)
            (is (eq :output-bytes (resource-limit-exceeded-resource condition)))
            (is (= 5 (resource-limit-exceeded-used condition)))
            (is (= 4 (resource-limit-exceeded-limit condition)))
            (is (eq :container (resource-limit-exceeded-backend-id condition)))))
        (is (equal '(:create :start :wait :stop :remove) (reverse cleanup-events)))
        (setf cleanup-events nil)
        (signals container-runtime-error
          (execute-with-service
           service
           (make-execution-request
            :operation :process :backend-id :container)))
        (is (equal '(:create :start :wait :stop :remove) (reverse cleanup-events)))
        (is (null (container-execution-backend-active-containers
                   (execution-service-find-backend service :container))))))
    ;; Unavailable container driver fails closed.
    (execution-service-unregister-backend service :container)
    (execution-service-register-backend
     service
     (make-container-execution-backend
      :id :container :operations '(:process)
      :driver (make-unavailable-container-driver :runtime :docker)
      :container-profile profile))
    (signals container-runtime-error
      (execute-with-service
       service
       (make-execution-request :operation :process :backend-id :container)))
    (close-execution-service service)))

(test rfc0006-remote-worker-registry-and-protocol-validation
  (let* ((registry (make-worker-registry))
         (worker (m32i-test-worker
                  :operations '(:process :python)
                  :profiles '(:remote-worker :container-sandbox)
                  :capacity '(:memory-bytes 1024 :cpu-time 10
                              :wall-clock-time 10 :output-bytes 100
                              :process-count 8))))
    (is (eq worker (register-worker registry worker)))
    (is (eq worker (find-remote-worker registry :worker-a)))
    (is (= 1 (length (list-remote-workers registry))))
    (is (eq worker (first (discover-workers registry
                                            :capabilities '(:process)
                                            :profile :remote-worker))))
    (is (null (discover-workers registry :capabilities '(:missing))))
    (is (null (discover-workers registry :profile :unknown-profile)))
    (is (worker-supports-operation-p worker :python))
    (is (not (worker-supports-operation-p worker :missing)))
    (is (worker-supports-profile-p worker :remote-worker))
    (is (not (worker-supports-profile-p worker :unknown-profile)))
    (is (worker-has-capacity-p worker '(:memory-bytes 512)))
    (is (not (worker-has-capacity-p worker '(:memory-bytes 2048))))
    (let ((health (worker-health worker))
          (capabilities (worker-capabilities worker)))
      (is (not (null (getf health :healthy-p))))
      (is (equal "1.0.0" (getf health :software-version)))
      (is (equal '(:process :python) (getf capabilities :operations)))
      (is (equal '(:remote-worker :container-sandbox)
                 (getf capabilities :supported-profiles))))
    (signals remote-worker-untrusted
      (register-worker
       registry
       (make-remote-worker :id :untrusted :runtime-id :runtime-u
                           :operations '(:process)
                           :resource-capacity '(:memory-bytes 10))))
    (signals remote-worker-untrusted
      (register-worker
       registry
       (make-remote-worker :id :no-fingerprint :runtime-id :runtime-u
                           :operations '(:process)
                           :resource-capacity '(:memory-bytes 10)
                           :authenticated-p t)))
    (signals invalid-remote-worker
      (make-remote-worker :id :bad :runtime-id :runtime-u
                          :operations '(:process)
                          :resource-capacity '(:memory-bytes -1)
                          :authenticated-p t))
    (let ((updated (m32i-test-worker :software-version "1.1.0")))
      (register-worker registry updated)
      (is (eq updated (find-remote-worker registry :worker-a)))
      (is (equal "1.1.0" (remote-worker-software-version
                          (find-remote-worker registry :worker-a)))))
    (is (unregister-worker registry :worker-a))
    (is (not (unregister-worker registry :worker-a)))
    (is (null (find-remote-worker registry :worker-a))))
  (let* ((worker (m32i-test-worker))
         (message (make-remote-execution-message
                   :type :execution-completed
                   :worker-id :worker-a
                   :execution-id "exec-1"
                   :request-id "req-1"
                   :correlation-id "corr-1"
                   :sequence 2
                   :auth-context (remote-auth-context worker)
                   :payload '(:status :completed)))
         (data (remote-message-data message)))
    (is (eq :execution-completed (getf data :type)))
    (is (equal "1.0" (getf data :protocol-version)))
    (is (eq message (validate-remote-execution-message
                     message
                     :worker worker
                     :expected-execution-id "exec-1"
                     :expected-request-id "req-1"
                     :expected-correlation-id "corr-1"
                     :min-sequence 1
                     :now (remote-message-timestamp message)
                     :max-age 10)))
    (signals remote-protocol-error
      (validate-remote-execution-message message :worker worker :min-sequence 2))
    (signals remote-protocol-error
      (validate-remote-execution-message
       (make-remote-execution-message
        :type :execution-completed :protocol-version "2.0"
        :worker-id :worker-a :execution-id "exec-1"
        :request-id "req-1" :correlation-id "corr-1"
        :sequence 2 :auth-context (remote-auth-context worker)
        :payload '(:status :completed))
       :worker worker))
    (signals remote-protocol-error
      (validate-remote-execution-message
       (make-remote-execution-message
        :type :execution-completed :worker-id :worker-b
        :execution-id "exec-1" :request-id "req-1" :correlation-id "corr-1"
        :sequence 2 :auth-context (remote-auth-context worker)
        :payload '(:status :completed))
       :worker worker))
    (signals remote-protocol-error
      (validate-remote-execution-message
       (make-remote-execution-message
        :type :execution-completed :worker-id :worker-a
        :execution-id "exec-1" :request-id "req-1" :correlation-id "corr-1"
        :sequence 2
        :auth-context '(:authenticated-p t :certificate-fingerprint "sha256:other")
        :payload '(:status :completed))
       :worker worker))
    (signals remote-protocol-error
      (validate-remote-execution-message
       message :worker worker
       :now (+ (remote-message-timestamp message) 100) :max-age 10)))
  (let* ((base '(:a 1 :b (:c 2 :d 3)))
         (reordered '(:b (:d 3 :c 2) :a 1)))
    (is (string= (remote-execution-payload-digest base)
                 (remote-execution-payload-digest reordered)))
    (is (not (string= (remote-execution-payload-digest base)
                      (remote-execution-payload-digest '(:a 2 :b (:c 2 :d 3))))))))

(test rfc0006-remote-worker-backend-quota-and-result-validation
  (let* ((registry (make-worker-registry))
         (worker (m32i-test-worker))
         (submitted '())
         (cancel-messages '())
         (terminate-messages '())
         (status-messages '())
         (response-builder nil)
         (submit-calls 0)
         (backend nil)
         (active-during nil)
         (channel
           (make-function-remote-channel
            :id :fake-channel
            :submit-function
            (lambda (channel message)
              (declare (ignore channel))
              (incf submit-calls)
              (push (remote-message-data message) submitted)
              (setf active-during (remote-backend-active-executions backend))
              (funcall response-builder message))
            :status-function
            (lambda (channel message)
              (declare (ignore channel))
              (push (remote-message-data message) status-messages)
              '(:state :running))
            :cancel-function
            (lambda (channel message)
              (declare (ignore channel))
              (push (remote-message-data message) cancel-messages)
              (remote-message-data message))
            :terminate-function
            (lambda (channel message)
              (declare (ignore channel))
              (push (remote-message-data message) terminate-messages)
              (remote-message-data message))))
         (real-backend (make-remote-worker-execution-backend
                        :id :remote
                        :operations '(:process)
                        :registry registry
                        :channel channel))
         (service (make-standalone-execution-service
                   :name "remote-service"
                   :default-profile (make-remote-worker-execution-profile))))
    (setf backend real-backend)
    (register-worker registry worker)
    (is (eq :l5 (backend-declared-isolation-level real-backend)))
    (is (backend-enforces-resource-p real-backend :memory-bytes))
    (is (backend-supports-isolation-level-p real-backend :l5))
    (let ((descriptor (backend-capability-descriptor real-backend)))
      (is (eq :l5 (getf descriptor :isolation-level)))
      (is (not (null (getf descriptor :remote-execution)))))
    (execution-service-register-backend service real-backend)
    (setf response-builder
          (lambda (message)
            (let* ((submit-payload (remote-message-payload message))
                   (payload
                     (m32i-test-remote-payload
                      :operation (getf submit-payload :operation)
                      :idempotency-key (getf submit-payload :idempotency-key)
                      :stdout "remote-ok"
                      :value :remote-ok
                      :duration 0.25
                      :resource-usage '(:memory-bytes 128 :cpu-time 0.5
                                        :wall-clock-time 0.25 :output-bytes 9
                                        :process-count 1))))
              (m32i-test-remote-response worker message payload))))
    (let ((result
            (execute-with-service
             service
             (make-execution-request
              :id "exec-success"
              :operation :process
              :backend-id :remote
              :parameters '(:command "echo" :arguments '("hi"))
              :timeout 5
              :resource-limits '(:max-memory-bytes 2048
                                 :max-wall-clock-time 5
                                 :max-cpu-time 4
                                 :max-output-bytes 100)
              :metadata '(:require-backend-quota-enforcement t
                          :idempotency-key "idem-success")))))
      (is (eq :remote-ok (execution-result-value result)))
      (is (string= "remote-ok" (execution-result-stdout result)))
      (is (eq :completed (execution-result-status result)))
      (is (= 1 (length active-during)))
      (is (eq :worker-a (getf (first active-during) :worker-id)))
      (is (null (remote-backend-active-executions real-backend)))
      (let ((usage (execution-result-resource-usage result))
            (metadata (execution-result-metadata result)))
        (is (= 128 (getf usage :memory-bytes)))
        (is (= 0.5 (getf usage :cpu-time)))
        (is (= 9 (getf usage :output-bytes)))
        (is (= 1 (getf usage :process-count)))
        (is (eq :worker-a (getf metadata :remote-worker-id)))
        (is (equal "1.0" (getf metadata :remote-protocol-version)))
        (is (= 2 (getf metadata :remote-message-sequence)))
        (is (stringp (getf metadata :remote-integrity)))
        (is (equal "idem-success" (getf metadata :remote-idempotency-key)))
        (is (eq :l5 (getf metadata :execution-isolation-level)))
        (let ((plan-data (getf metadata :execution-isolation)))
          (is (= 2048 (getf (getf plan-data :backend-enforced-limits)
                            :memory-bytes)))
          (is (null (getf plan-data :service-enforced-limits)))))
      (let ((submit-data (first submitted)))
        (is (eq :execution-submit (getf submit-data :type)))
        (is (= 1 (getf submit-data :sequence)))
        (is (eq :worker-a (getf submit-data :worker-id)))
        (is (equal "exec-success" (getf submit-data :request-id)))
        (is (equal "exec-success" (getf submit-data :correlation-id)))
        (is (equal "sha256:worker-a"
                   (getf (getf submit-data :auth-context)
                         :certificate-fingerprint)))
        (let ((payload (getf submit-data :payload)))
          (is (eq :process (getf payload :operation)))
          (is (equal "idem-success" (getf payload :idempotency-key)))
          (is (= 2048 (getf (getf payload :resource-limits) :memory-bytes)))
          (is (eq :remote-worker (getf (getf payload :profile) :id)))
          (is (= 2048 (getf (getf (getf payload :isolation-plan)
                                  :backend-enforced-limits)
                            :memory-bytes)))))
      (let ((ledger-usage (execution-usage-ledger-backend-usage
                           (execution-service-usage-ledger service) :remote)))
        (is (= 1 (getf ledger-usage :executions)))
        (is (= 128 (getf ledger-usage :memory-bytes)))
        (is (= 0.5 (getf ledger-usage :cpu-time)))
        (is (= 9 (getf ledger-usage :output-bytes)))
        (is (= 1 (getf ledger-usage :process-count)))))
    ;; Duplicate execution id is rejected before another channel submission.
    (signals remote-protocol-error
      (execute-with-service
       service
       (make-execution-request
        :id "exec-success"
        :operation :process :backend-id :remote
        :metadata '(:idempotency-key "idem-success"))))
    (is (= 1 submit-calls))
    (flet ((run-case (id response-fn &key timeout metadata)
             (setf response-builder response-fn)
             (execute-with-service
              service
              (make-execution-request
               :id id :operation :process :backend-id :remote
               :timeout timeout :metadata metadata))))
      ;; Response validation failures.
      (signals remote-protocol-error
        (run-case "bad-worker"
                  (lambda (message)
                    (m32i-test-remote-response
                     worker message
                     (m32i-test-remote-payload :idempotency-key "bad-worker")
                     :worker-id :worker-b))))
      (signals remote-protocol-error
        (run-case "bad-exec-id"
                  (lambda (message)
                    (m32i-test-remote-response
                     worker message
                     (m32i-test-remote-payload :idempotency-key "bad-exec-id")
                     :execution-id "other-exec"))))
      (signals remote-protocol-error
        (run-case "bad-protocol"
                  (lambda (message)
                    (m32i-test-remote-response
                     worker message
                     (m32i-test-remote-payload :idempotency-key "bad-protocol")
                     :protocol-version "9.9"))))
      (signals remote-protocol-error
        (run-case "bad-integrity"
                  (lambda (message)
                    (m32i-test-remote-response
                     worker message
                     (m32i-test-remote-payload
                      :idempotency-key "bad-integrity"
                      :integrity "fnv1a64:0000000000000000")))))
      (signals remote-protocol-error
        (run-case "bad-artifact"
                  (lambda (message)
                    (m32i-test-remote-response
                     worker message
                     (m32i-test-remote-payload
                      :idempotency-key "bad-artifact"
                      :artifacts '((:name "out.txt" :hash "md5:bad")))))))
      (signals remote-protocol-error
        (run-case "bad-status"
                  (lambda (message)
                    (m32i-test-remote-response
                     worker message
                     (m32i-test-remote-payload
                      :idempotency-key "bad-status" :status :bogus)))))
      (signals remote-protocol-error
        (run-case "bad-idempotency"
                  (lambda (message)
                    (m32i-test-remote-response
                     worker message
                     (m32i-test-remote-payload
                      :idempotency-key "wrong-key")))
                  :metadata '(:idempotency-key "expected-key")))
      (signals remote-protocol-error
        (run-case "deadline"
                  (lambda (message)
                    (m32i-test-remote-response
                     worker message
                     (m32i-test-remote-payload
                      :idempotency-key "deadline" :duration 3.0)))
                  :timeout 1))
      (signals remote-protocol-error
        (run-case "replay"
                  (lambda (message)
                    (m32i-test-remote-response
                     worker message
                     (m32i-test-remote-payload :idempotency-key "replay")
                     :sequence 1))))
      (signals remote-protocol-error
        (run-case "unexpected-type"
                  (lambda (message)
                    (m32i-test-remote-response
                     worker message
                     (m32i-test-remote-payload :idempotency-key "unexpected-type")
                     :type :execution-accepted))))
      ;; Failed remote state is mapped into a result.
      (let ((failed
              (run-case "remote-failed"
                        (lambda (message)
                          (m32i-test-remote-response
                           worker message
                           (m32i-test-remote-payload
                            :status :failed :exit-code 1
                            :stdout "" :idempotency-key "remote-failed")
                           :type :execution-failed)))))
        (is (eq :failed (execution-result-status failed)))
        (is (= 1 (execution-result-exit-code failed)))))
    ;; Cancel/terminate/status messages route to the channel while active.
    (let (cancel-result terminate-result status-result)
      (setf response-builder
            (lambda (message)
              (let ((execution-id (remote-message-execution-id message))
                    (submit-payload (remote-message-payload message)))
                (setf cancel-result
                      (cancel-execution real-backend execution-id :reason "test cancel"))
                (setf terminate-result
                      (terminate-execution real-backend execution-id :reason "test term"))
                (setf status-result (execution-status real-backend execution-id))
                (m32i-test-remote-response
                 worker message
                 (m32i-test-remote-payload
                  :operation (getf submit-payload :operation)
                  :idempotency-key (getf submit-payload :idempotency-key)
                  :stdout "after-hooks")))))
      (let ((result (execute-with-service
                     service
                     (make-execution-request
                      :id "exec-hooks" :operation :process :backend-id :remote))))
        (is (string= "after-hooks" (execution-result-stdout result))))
      (is (eq t cancel-result))
      (is (eq t terminate-result))
      (is (equal '(:state :running) status-result))
      (is (= 1 (length cancel-messages)))
      (is (= 1 (length terminate-messages)))
      (is (= 1 (length status-messages)))
      (let ((cancel (first cancel-messages))
            (terminate (first terminate-messages))
            (status (first status-messages)))
        (is (eq :execution-cancel (getf cancel :type)))
        (is (= 2 (getf cancel :sequence)))
        (is (equal "test cancel" (getf (getf cancel :payload) :reason)))
        (is (eq :execution-cancel (getf terminate :type)))
        (is (= 3 (getf terminate :sequence)))
        (is (not (null (getf (getf terminate :payload) :terminate))))
        (is (eq :execution-status (getf status :type)))
        (is (= 4 (getf status :sequence)))
        (is (equal "sha256:worker-a"
                   (getf (getf status :auth-context)
                         :certificate-fingerprint)))))
    ;; No worker / capacity failure fails closed before channel submission.
    (let ((calls submit-calls))
      (unregister-worker registry :worker-a)
      (signals remote-worker-unavailable
        (execute-with-service
         service
         (make-execution-request
          :id "no-worker" :operation :process :backend-id :remote)))
      (is (= calls submit-calls)))
    (close-execution-service service))
  (let* ((registry (make-worker-registry))
         (worker (m32i-test-worker
                  :id :small
                  :fingerprint "sha256:small"
                  :capacity '(:memory-bytes 100 :cpu-time 120
                              :wall-clock-time 120 :output-bytes 2097152
                              :process-count 256)))
         (channel (make-function-remote-channel
                   :id :should-not-submit
                   :submit-function (lambda (channel message)
                                      (declare (ignore channel message))
                                      (error "Channel must not be called."))))
         (backend (make-remote-worker-execution-backend
                   :id :remote-small :operations '(:process)
                   :registry registry :channel channel))
         (service (make-standalone-execution-service
                   :name "small-remote"
                   :default-profile (make-remote-worker-execution-profile))))
    (register-worker registry worker)
    (execution-service-register-backend service backend)
    (signals remote-worker-unavailable
      (execute-with-service
       service
       (make-execution-request
        :id "too-big" :operation :process :backend-id :remote-small
        :resource-limits '(:max-memory-bytes 1000))))
    (close-execution-service service)))
