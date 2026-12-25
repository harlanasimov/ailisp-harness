(in-package #:ailh-tests)

(in-suite :ailh-architecture)

(defparameter *contract-matrix-key-events*
  '((:security/policy :cascade)
    (:security/approval :cascade)
    (:tool/question :cascade)
    (:kernel/service-available :emit)
    (:kernel/service-unavailable :emit)
    (:kernel/service-rebound :emit)))

(defparameter *contract-matrix-critical-session-events*
  '(:approval :permission :tool-intent :tool-result :tool-guard :sandbox))

(test key-event-descriptors-expose-payload-schema-and-dispatch-invariants
  (let* ((registry (ailh-event-registry:current-event-registry))
         (report (ailh-event-registry:event-registry-contract-report registry)))
    (is (getf report :ok)
        "event contract report must be clean: ~S" (getf report :issues))
    (is (null (getf report :issues)))
    (dolist (entry *contract-matrix-key-events*)
      (let* ((type (first entry))
             (expected-mode (second entry))
             (descriptor (ailh-event-registry:find-event-descriptor registry type)))
        (is (typep descriptor 'ailh-event-registry:event-descriptor)
            "key event descriptor ~S must be registered" type)
        (when descriptor
          (is (ailh-event-registry:event-descriptor-key-event-p descriptor))
          (is (eq expected-mode
                  (ailh-event-registry:event-descriptor-dispatch-mode descriptor)))
          (is (not (null (ailh-event-registry:event-descriptor-payload-schema
                          descriptor))))
          (is (eq expected-mode
                  (ailh-event-registry:check-event-dispatch-mode
                   registry type expected-mode)))
          (when (eq expected-mode :cascade)
            (is (eq :cascade
                    (ailh-event-registry:check-event-dispatch-mode
                     registry type :waterfall)))))))
    (dolist (type *contract-matrix-critical-session-events*)
      (let ((descriptor (ailh-event-registry:find-event-descriptor registry type)))
        (is (typep descriptor 'ailh-event-registry:event-descriptor)
            "critical session event descriptor ~S must be registered" type)
        (when descriptor
          (is (not (null (ailh-event-registry:event-descriptor-payload-schema
                          descriptor)))
              "critical session event ~S must declare a payload schema" type)
          (is (not (null (ailh-event-registry:event-descriptor-encoder descriptor))))
          (is (not (null (ailh-event-registry:event-descriptor-decoder descriptor)))))))
    (is (member :cascade (getf report :dispatch-modes)))
    (is (member :emit (getf report :dispatch-modes)))))

(test key-event-payload-schemas-reject-invalid-dispatch-data
  (let ((registry (ailh-event-registry:current-event-registry)))
    (ailh-event-registry:validate-event-payload
     registry :security/policy
     '(:manager #'identity :request #'identity))
    (signals ailh-event-registry:invalid-event-payload
      (ailh-event-registry:validate-event-payload
       registry :security/policy
       '(:manager #'identity)))
    (ailh-event-registry:validate-event-payload
     registry :security/approval
     '(:correlation-id "corr-1" :request #'identity :metadata nil :decision nil))
    (signals ailh-event-registry:invalid-event-payload
      (ailh-event-registry:validate-event-payload
       registry :security/approval
       '(:correlation-id "corr-1" :request #'identity :decision nil)))
    (ailh-event-registry:validate-event-payload
     registry :tool/question
     '(:tool-id :demo :request #'identity :execution-context nil))
    (signals ailh-event-registry:invalid-event-payload
      (ailh-event-registry:validate-event-payload
       registry :tool/question
       '(:tool-id :demo :execution-context nil)))
    (ailh-event-registry:validate-event-payload
     registry :kernel/service-available
     '(:service-id :demo :contract-version "1.0" :owner :demo/plugin))
    (signals ailh-event-registry:invalid-event-payload
      (ailh-event-registry:validate-event-payload
       registry :kernel/service-available
       '(:contract-version "1.0" :owner :demo/plugin)))))

(test critical-session-event-payload-schemas-validate-encoded-shapes
  (let ((registry (ailh-event-registry:current-event-registry)))
    (ailh-event-registry:validate-event-payload
     registry :approval
     '(:approval :tool-call-id "call-1" :tool-id :bash :phase :requested
       :approved-p nil :reason nil :arguments nil))
    (signals ailh-event-registry:invalid-event-payload
      (ailh-event-registry:validate-event-payload
       registry :approval
       '(:approval :tool-call-id "call-1" :tool-id :bash :phase :requested
         :approved-p :not-boolean :reason nil :arguments nil)))
    (signals ailh-event-registry:invalid-event-payload
      (ailh-event-registry:validate-event-payload
       registry :approval
       '(:wrong-tag :tool-call-id "call-1" :tool-id :bash :phase :requested
         :approved-p nil :reason nil :arguments nil)))
    (ailh-event-registry:validate-event-payload
     registry :permission
     '(:permission :tool-call-id "call-1" :tool-id :bash
       :arguments nil :permission-summary nil :outcome :allowed))
    (signals ailh-event-registry:invalid-event-payload
      (ailh-event-registry:validate-event-payload
       registry :permission
       '(:permission :tool-call-id "call-1" :tool-id :bash
         :arguments nil :permission-summary nil :outcome :bogus)))
    (ailh-event-registry:validate-event-payload
     registry :tool-result
     '(:tool-result :tool-call-id "call-1" :tool-name :bash
       :observation "ok" :status :ok :outcome :completed :condition nil))
    (signals ailh-event-registry:invalid-event-payload
      (ailh-event-registry:validate-event-payload
       registry :tool-result
       '(:tool-result :tool-call-id "call-1" :tool-name :bash
         :observation 42 :status :ok :outcome :completed :condition nil)))))

(test bootstrap-generated-contract-diagnostics-and-matrix
  (let* ((report (ailh-boot:bootstrap-service-contract-diagnostics))
         (matrix (ailh-boot:bootstrap-service-contract-matrix))
         (contracts (getf report :contracts))
         (catalog (ailh-boot:default-core-plugin-catalog)))
    (is (getf report :ok) "service contract diagnostics must be clean: ~S"
        (getf report :issues))
    (is (null (getf report :issues)))
    (is (= (length matrix) (length contracts)))
    (is (= (getf (getf report :summary) :protected-contracts)
           (length (ailh-boot:protected-service-contracts))))
    (dolist (entry contracts)
      (is (not (null (getf entry :service-id))))
      (is (not (null (getf entry :provider-plugins))))
      (is (eq (getf entry :protected-p)
              (not (null (ailh-boot:protected-service-p
                          (getf entry :service-id)))))))
    (dolist (service-id '(:security-manager :execution-service :tool-registry
                          :tool-executor :agent-loop :orchestration-runtime))
      (is (not (null (find service-id contracts
                           :key (lambda (entry) (getf entry :service-id))
                           :test #'eq)))
          "service contract matrix must include ~S" service-id))
    (is (> (length (ailh-boot:core-plugin-catalog-descriptors catalog)) 40))
    (let ((combined (ailh-boot:bootstrap-contract-diagnostics)))
      (is (getf combined :ok))
      (is (null (getf combined :issues)))
      (is (= (getf (getf combined :summary) :service-contracts)
             (length contracts)))
      (is (not (null (getf (getf combined :event-contracts) :key-events)))))))

(test contract-matrix-script-check-passes
  (let ((script (namestring
                 (merge-pathnames "scripts/contract-matrix.sh"
                                  (asdf:system-source-directory "ailh")))))
    (sb-ext:with-timeout 180
      (multiple-value-bind (output error-output code)
          (uiop:run-program (list script "--check")
                            :output :string
                            :error-output :string
                            :ignore-error-status t)
        (is (= 0 code)
            "contract matrix check failed: ~A~%~A" output error-output)
        (is (search "Contract matrix documentation check OK" output))))))
