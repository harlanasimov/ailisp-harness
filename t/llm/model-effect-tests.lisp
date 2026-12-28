(in-package #:ailh-tests)

(in-suite :ailh-llm-effect)

(defun model-effect-test-request (&key (id "req-effect") (content "hello") (model "m"))
  (make-model-request
   :request-id id
   :model model
   :messages (list (make-user-message content))))

(defun model-effect-test-kernel (&key policy-checker authorization-checker)
  (let* ((pipeline (make-effect-pipeline
                    :policy-checker policy-checker
                    :authorization-checker authorization-checker))
         (kernel (make-kernel :effect-pipeline pipeline)))
    (kernel-register-plugin kernel (ailh-llm:make-model-gateway-core-plugin))
    (kernel-start kernel)
    (values kernel (kernel-context kernel) pipeline)))

(defun model-effect-test-register-provider (context provider)
  (provider-registry-register
   (context-resolve-service context :provider-registry)
   provider)
  provider)

(test model-effect-handlers-register-unregister-and-clean-up
  (let* ((kernel (make-kernel))
         (pipeline (kernel-effect-pipeline kernel)))
    (unwind-protect
         (progn
           (kernel-register-plugin kernel (ailh-llm:make-model-gateway-core-plugin))
           (kernel-start kernel)
           (let ((complete (effect-pipeline-handler pipeline :model/complete))
                 (stream-open (effect-pipeline-handler pipeline :model/stream-open)))
             (is (typep complete 'ailh-llm:model-complete-effect-handler))
             (is (typep stream-open 'ailh-llm:model-stream-open-effect-handler))
             (is (eq :core/model-gateway (effect-handler-owner complete)))
             (is (eq :core/model-gateway (effect-handler-owner stream-open)))
             (is (eq :model/complete (effect-handler-type complete)))
             (is (eq :model/stream-open (effect-handler-type stream-open)))
             (is (eq :model-complete (effect-handler-id complete)))
             (is (eq :model-stream-open (effect-handler-id stream-open))))
           (kernel-stop-plugin kernel :core/model-gateway)
           (is (null (effect-pipeline-handler pipeline :model/complete)))
           (is (null (effect-pipeline-handler pipeline :model/stream-open)))
           (kernel-start-plugin kernel :core/model-gateway)
           (is (typep (effect-pipeline-handler pipeline :model/complete)
                      'ailh-llm:model-complete-effect-handler))
           (is (typep (effect-pipeline-handler pipeline :model/stream-open)
                      'ailh-llm:model-stream-open-effect-handler))
           (kernel-stop-plugin kernel :core/model-gateway)
           (kernel-unload-plugin kernel :core/model-gateway)
           (is (null (kernel-find-plugin kernel :core/model-gateway)))
           (is (null (effect-pipeline-handler pipeline :model/complete)))
           (is (null (effect-pipeline-handler pipeline :model/stream-open))))
      (when (kernel-running-p kernel)
        (kernel-stop kernel)))))

(test model-effect-policy-authorization-budget-cancellation-and-audit
  (let* ((policy-allow t)
         (policy-reason nil)
         (authorization-allow t)
         (authorization-reason nil)
         (provider (make-fake-provider :id :fake :responses '("ok")))
         (kernel (model-effect-test-kernel
                  :policy-checker
                  (lambda (effect context)
                    (declare (ignore effect context))
                    (values policy-allow policy-reason))
                  :authorization-checker
                  (lambda (effect context)
                    (declare (ignore effect context))
                    (values authorization-allow authorization-reason))))
         (context (kernel-context kernel))
         (pipeline (kernel-effect-pipeline kernel)))
    (unwind-protect
         (progn
           (model-effect-test-register-provider context provider)
           (effect-pipeline-clear-audit pipeline)
           ;; Policy denial fails closed before the handler runs.
           (setf policy-allow nil policy-reason "model policy denied")
           (handler-case
               (progn
                 (ailh-llm:submit-model-complete-effect
                  pipeline
                  (ailh-llm:make-model-complete-effect
                   (model-effect-test-request)
                   :provider-id :fake :context context))
                 (fail "Expected EFFECT-DENIED."))
             (effect-denied (condition)
               (is (string= "model policy denied" (effect-denied-reason condition)))))
           (is (null (fake-provider-calls provider)))
           (let ((record (car (last (effect-pipeline-audit-records pipeline)))))
             (is (eq :denied (getf record :status)))
             (is (string= "model policy denied" (getf record :reason)))
             (is (eq :model/complete (getf record :effect-type))))
           (setf policy-allow t policy-reason nil)
           ;; Authorization denial fails closed.
           (setf authorization-allow nil authorization-reason "not authorized")
           (handler-case
               (progn
                 (ailh-llm:submit-model-complete-effect
                  pipeline
                  (ailh-llm:make-model-complete-effect
                   (model-effect-test-request :id "req-auth")
                   :provider-id :fake :context context))
                 (fail "Expected EFFECT-UNAUTHORIZED."))
             (effect-unauthorized (condition)
               (is (string= "not authorized" (effect-unauthorized-reason condition)))))
           (is (null (fake-provider-calls provider)))
           (is (eq :unauthorized
                   (getf (car (last (effect-pipeline-audit-records pipeline)))
                         :status)))
           (setf authorization-allow t authorization-reason nil)
           ;; Pre-cancelled token aborts before handler dispatch.
           (let ((token (make-cancellation-token)))
             (cancel-cancellation-token token "stop")
             (signals ailh-llm:model-request-cancelled
               (ailh-llm:submit-model-complete-effect
                pipeline
                (ailh-llm:make-model-complete-effect
                 (model-effect-test-request :id "req-cancel")
                 :provider-id :fake :context context
                 :cancellation-token token)))
             (is (null (fake-provider-calls provider)))
             (is (eq :cancelled
                     (getf (car (last (effect-pipeline-audit-records pipeline)))
                           :status))))
           ;; Expired deadline aborts before handler dispatch.
           (let ((effect (ailh-llm:make-model-complete-effect
                          (model-effect-test-request :id "req-deadline")
                          :provider-id :fake :context context
                          :deadline (make-platform-deadline 0.01))))
             (platform-sleep 0.02)
             (signals provider-timeout-error
               (ailh-llm:submit-model-complete-effect pipeline effect))
             (is (null (fake-provider-calls provider)))
             (is (eq :timed-out
                     (getf (car (last (effect-pipeline-audit-records pipeline)))
                           :status))))
           ;; Handler-level budget fails closed before provider call.
           (let ((effect (ailh-llm:make-model-complete-effect
                          (model-effect-test-request
                           :id "req-budget"
                           :content "a prompt that exceeds one token")
                          :provider-id :fake :context context
                          :budget '(:max-prompt-tokens 1))))
             (signals model-request-budget-error
               (ailh-llm:submit-model-complete-effect pipeline effect))
             (is (null (fake-provider-calls provider)))
             (let ((record (car (last (effect-pipeline-audit-records pipeline)))))
               (is (eq :failed (getf record :status)))
               (is (typep (getf record :condition)
                          'model-request-budget-error))))
           ;; Successful effect path and audit metadata.
           (let* ((request (model-effect-test-request :id "req-success"))
                  (effect (ailh-llm:make-model-complete-effect
                           request
                           :provider-id :fake :context context
                           :metadata '(:test-tag :audit)))
                  (response
                    (ailh-llm:submit-model-complete-effect pipeline effect))
                  (record (car (last (effect-pipeline-audit-records pipeline)))))
             (is (typep response 'completion-response))
             (is (string= "ok"
                          (message-content
                           (completion-response-message response))))
             (is (= 1 (length (fake-provider-calls provider))))
             (is (eq :succeeded (getf record :status)))
             (is (eq :model/complete (getf record :effect-type)))
             (is (eq :model-complete (getf record :handler-id)))
             (is (eq :core/model-gateway (getf record :handler-owner)))
             (let ((metadata (getf record :metadata)))
               (is (string= "req-success" (getf metadata :request-id)))
               (is (eq :complete (getf metadata :operation)))
               (is (eq :audit (getf metadata :test-tag))))))
      (when (kernel-running-p kernel)
        (kernel-stop kernel)))))

(test model-effect-stream-open-and-timeout
  (let* ((provider
           (make-fake-provider
            :id :stream-fake
            :stream-responses
            (list (list :deltas '("hello" " world") :finish-reason :stop)
                  (list :delay 0.5 :deltas '("late") :finish-reason :stop))))
         (kernel (model-effect-test-kernel))
         (context (kernel-context kernel))
         (pipeline (kernel-effect-pipeline kernel)))
    (unwind-protect
         (progn
           (model-effect-test-register-provider context provider)
           (let* ((effect (ailh-llm:make-model-stream-open-effect
                           (model-effect-test-request :id "req-stream")
                           :provider-id :stream-fake :context context))
                  (stream
                    (ailh-llm:submit-model-stream-open-effect pipeline effect)))
             (is (typep stream 'llm-stream))
             (multiple-value-bind (text finish)
                 (collect-llm-stream stream)
               (is (string= "hello world" text))
               (is (eq :stop finish)))
             (let ((record (car (last (effect-pipeline-audit-records pipeline)))))
               (is (eq :succeeded (getf record :status)))
               (is (eq :model/stream-open (getf record :effect-type)))
               (is (eq :model-stream-open (getf record :handler-id)))))
           (let ((effect (ailh-llm:make-model-stream-open-effect
                          (model-effect-test-request :id "req-stream-timeout")
                          :provider-id :stream-fake :context context
                          :deadline 0.05 :timeout 0.05)))
             (signals provider-timeout-error
               (ailh-llm:submit-model-stream-open-effect pipeline effect)))
           (let ((token (make-cancellation-token)))
             (cancel-cancellation-token token "stop")
             (signals ailh-llm:model-request-cancelled
               (ailh-llm:submit-model-stream-open-effect
                pipeline
                (ailh-llm:make-model-stream-open-effect
                 (model-effect-test-request :id "req-stream-cancel")
                 :provider-id :stream-fake :context context
                 :cancellation-token token))))
           (is (= 2 (length (fake-provider-calls provider)))))
      (when (kernel-running-p kernel)
        (kernel-stop kernel)))))
