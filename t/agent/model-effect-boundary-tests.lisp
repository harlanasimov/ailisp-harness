(in-package #:ailh-tests)

(in-suite :ailh-agent-effect)

(defun agent-effect-test-context (&key provider policy-checker
                                       authorization-checker gateway-access-policy)
  (let* ((pipeline (make-effect-pipeline
                    :policy-checker policy-checker
                    :authorization-checker authorization-checker))
         (kernel (make-kernel :effect-pipeline pipeline))
         (context (make-context)))
    (context-bind-service-registry context (kernel-service-registry kernel))
    (ailh-llm:install-model-effect-handlers pipeline :owner :core/model-gateway)
    (install-provider-registry
     context
     (make-provider-registry :providers (when provider (list provider))))
    (let ((gateway (make-model-gateway
                    :context context
                    :provider-registry (context-provider-registry context)
                    :access-policy gateway-access-policy)))
      (ailh-llm:install-model-gateway context gateway))
    context))

(defun agent-effect-test-agent (context &rest arguments)
  (apply #'make-standalone-agent
         :context context
         :provider-id :fake
         :model "test-model"
         :conversation (make-conversation
                        :messages (list (make-user-message "hello")))
         arguments))

(test agent-model-calls-route-through-model-effect-pipeline
  (let* ((provider (make-fake-provider :id :fake :responses '("answer")))
         (context (agent-effect-test-context :provider provider))
         (pipeline (kernel-effect-pipeline (context-kernel context)))
         (agent (agent-effect-test-agent context)))
    (effect-pipeline-clear-audit pipeline)
    (let ((result (run-agent agent)))
      (is (eq :completed (agent-run-result-stop-reason result)))
      (is (string= "answer"
                   (message-content (agent-run-result-final-message result)))))
    (is (= 1 (length (fake-provider-calls provider))))
    (let ((record (car (last (effect-pipeline-audit-records pipeline)))))
      (is (eq :succeeded (getf record :status)))
      (is (eq :model/complete (getf record :effect-type)))
      (is (eq :model-complete (getf record :handler-id)))
      (let ((metadata (getf record :metadata)))
        (is (eq :complete (getf metadata :operation)))
        (is (eq :fake (getf metadata :provider-id)))
        (is (string= "test-model" (getf metadata :model)))
        (is (= 1 (getf metadata :attempt)))))))

(test agent-model-effect-policy-and-authorization-fail-closed
  ;; Kernel policy checker denies before handler execution.
  (let* ((provider (make-fake-provider :id :fake :responses '("never")))
         (context (agent-effect-test-context
                   :provider provider
                   :policy-checker
                   (lambda (effect context)
                     (declare (ignore context))
                     (if (eq (effect-type effect) :model/complete)
                         (values nil "agent model policy denied")
                         (values t nil)))))
         (pipeline (kernel-effect-pipeline (context-kernel context)))
         (agent (agent-effect-test-agent context)))
    (effect-pipeline-clear-audit pipeline)
    (signals effect-denied (run-agent agent))
    (is (null (fake-provider-calls provider)))
    (let ((record (car (last (effect-pipeline-audit-records pipeline)))))
      (is (eq :denied (getf record :status)))
      (is (string= "agent model policy denied" (getf record :reason)))))
  ;; Pipeline authorization checker denies before handler execution.
  (let* ((provider (make-fake-provider :id :fake :responses '("never")))
         (context (agent-effect-test-context
                   :provider provider
                   :authorization-checker
                   (lambda (effect context)
                     (declare (ignore effect context))
                     (values nil "agent model unauthorized"))))
         (pipeline (kernel-effect-pipeline (context-kernel context)))
         (agent (agent-effect-test-agent context)))
    (effect-pipeline-clear-audit pipeline)
    (signals effect-unauthorized (run-agent agent))
    (is (null (fake-provider-calls provider)))
    (is (eq :unauthorized
            (getf (car (last (effect-pipeline-audit-records pipeline))) :status))))
  ;; Gateway access policy denial also fails closed through the handler.
  (let* ((provider (make-fake-provider :id :fake :responses '("never")))
         (policy (ailh-llm:make-provider-access-policy
                  :denied-providers '(:fake)))
         (context (agent-effect-test-context
                   :provider provider :gateway-access-policy policy))
         (pipeline (kernel-effect-pipeline (context-kernel context)))
         (agent (agent-effect-test-agent context)))
    (effect-pipeline-clear-audit pipeline)
    (signals ailh-llm:provider-access-denied (run-agent agent))
    (is (null (fake-provider-calls provider)))
    (let ((record (car (last (effect-pipeline-audit-records pipeline)))))
      (is (eq :failed (getf record :status)))
      (is (typep (getf record :condition)
                 'ailh-llm:provider-access-denied)))))

(test agent-model-effect-timeout-and-cancellation-abort-request
  (let* ((provider
           (make-fake-provider
            :id :fake
            :responses (list (list :delay 0.5 :content "late"))))
         (context (agent-effect-test-context :provider provider))
         (pipeline (kernel-effect-pipeline (context-kernel context)))
         (agent (agent-effect-test-agent
                 context
                 :timeout 0.05
                 :retry-policy (make-retry-policy :max-attempts 1))))
    (effect-pipeline-clear-audit pipeline)
    (signals provider-timeout-error (run-agent agent))
    (is (= 1 (length (fake-provider-calls provider))))
    (let ((record (car (last (effect-pipeline-audit-records pipeline)))))
      (is (member (getf record :status) '(:failed :timed-out)))))
  ;; Cancellation without dispatch leaves the provider untouched.
  (let* ((provider (make-fake-provider :id :fake :responses '("never")))
         (context (agent-effect-test-context :provider provider))
         (pipeline (kernel-effect-pipeline (context-kernel context)))
         (token (make-cancellation-token)))
    (cancel-cancellation-token token "stop")
    (effect-pipeline-clear-audit pipeline)
    (signals ailh-llm:model-request-cancelled
      (ailh-llm:submit-model-complete-effect
       pipeline
       (ailh-llm:make-model-complete-effect
        (make-model-request
         :request-id "req-agent-cancel"
         :model "test-model"
         :messages (list (make-user-message "hello")))
        :provider-id :fake :context context
        :cancellation-token token)))
    (is (null (fake-provider-calls provider)))
    (is (eq :cancelled
            (getf (car (last (effect-pipeline-audit-records pipeline))) :status))))
  ;; Agent loop cancellation returns a cancelled run without model dispatch.
  (let* ((provider (make-fake-provider :id :fake :responses '("never")))
         (context (agent-effect-test-context :provider provider))
         (agent (agent-effect-test-agent context))
         (token (make-cancellation-token)))
    (cancel-cancellation-token token "stop")
    (let ((result (run-agent agent :cancellation-token token)))
      (is (eq :cancelled (agent-run-result-stop-reason result)))
      (is (null (fake-provider-calls provider))))))

(test agent-model-effects-cannot-bypass-effect-pipeline
  (let* ((provider (make-fake-provider :id :fake :responses '("never")))
         (context (agent-effect-test-context :provider provider))
         (pipeline (kernel-effect-pipeline (context-kernel context)))
         (agent (agent-effect-test-agent context)))
    ;; Without registered handlers the agent must fail closed and never fall
    ;; back to calling the gateway/provider directly.
    (effect-pipeline-unregister-handler pipeline :model/complete)
    (effect-pipeline-unregister-handler pipeline :model/stream-open)
    (effect-pipeline-clear-audit pipeline)
    (signals unknown-effect-handler (run-agent agent))
    (is (null (fake-provider-calls provider)))
    (is (eq :no-handler
            (getf (car (last (effect-pipeline-audit-records pipeline))) :status))
        "The model request must have been submitted as an Effect."))
  ;; Guard against reintroducing direct gateway/provider calls in upper layers.
  (dolist (relative '("src/agent/loop-steps.lisp"
                      "src/agent/model-effect.lisp"
                      "src/agent/agent.lisp"
                      "src/services/runtime.lisp"))
    (let ((source (string-downcase
                   (uiop:read-file-string
                    (asdf:system-relative-pathname "ailh" relative)))))
      (dolist (forbidden '("complete-once-with-context"
                           "stream-once-with-context"
                           "complete-with-context"
                           "stream-with-context"
                           "gateway-complete"
                           "gateway-stream"
                           "gateway-resolve-model"
                           "provider-complete"
                           "provider-stream"))
        (is (null (search forbidden source))
            "~A must not reference ~A directly." relative forbidden)))))
