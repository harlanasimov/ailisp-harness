(in-package #:ailh-tests)

(in-suite :ailh-protocol-conformance)

(test event-codec-contract-conformance
  (let* ((registry (ailh-conformance-sample:make-sample-module-event-registry))
         (descriptor (find-event-descriptor registry :sample-module-event))
         (event (ailh-conformance-sample:make-sample-module-event
                 :name "roundtrip"
                 :count 5
                 :normalized-p t
                 :sequence 9)))
    (is (not (eq registry (current-event-registry))))
    (is (typep descriptor 'event-descriptor))
    (is (eq :sample-module-event (event-descriptor-type descriptor)))
    (is (= 2 (event-descriptor-version descriptor)))
    (is (eq 'ailh-conformance-sample:sample-module-event
            (event-descriptor-class-name descriptor)))
    (is (functionp (event-descriptor-encoder descriptor)))
    (is (functionp (event-descriptor-decoder descriptor)))
    (is (= 1 (length (event-descriptor-upcasters descriptor))))
    (is (= 1 (car (first (event-descriptor-upcasters descriptor)))))
    (is (equal '(:owner :conformance-sample :schema :sample-module-event-v2)
               (event-descriptor-metadata descriptor)))
    (is (equal '(:sample-module-event)
               (event-registry-types registry)))
    (is (= 1 (event-registry-descriptor-count registry)))
    (multiple-value-bind (payload version)
        (encode-event-payload registry :sample-module-event event)
      (is (= 2 version))
      (is (equal '(:sample-module-event
                   :name "roundtrip"
                   :count 5
                   :normalized-p t)
                 payload)))
    (let ((decoded (decode-event-payload
                    registry :sample-module-event
                    '(:sample-module-event :name "roundtrip" :count 5 :normalized-p t)
                    :version 2
                    :sequence 3)))
      (is (typep decoded 'ailh-conformance-sample:sample-module-event))
      (is (string= "roundtrip" (ailh-conformance-sample:sample-module-event-name decoded)))
      (is (= 5 (ailh-conformance-sample:sample-module-event-count decoded)))
      (is (ailh-conformance-sample:sample-module-event-normalized-p decoded))
      (is (= 3 (ailh-conformance-sample:sample-module-event-sequence decoded))))
    (let ((upcasted (decode-event-payload
                     registry :sample-module-event
                     '(:sample-module-event :name "legacy" :count 2)
                     :version 1
                     :sequence 4)))
      (is (typep upcasted 'ailh-conformance-sample:sample-module-event))
      (is (string= "legacy" (ailh-conformance-sample:sample-module-event-name upcasted)))
      (is (= 2 (ailh-conformance-sample:sample-module-event-count upcasted)))
      (is (ailh-conformance-sample:sample-module-event-normalized-p upcasted)))
    (let* ((envelope (encode-event-envelope
                      registry :sample-module-event event
                      :id "event-1"
                      :metadata '(:source :conformance-sample)
                      :correlation-id "correlation-1"
                      :causation-id "causation-1"
                      :occurred-at 12.5))
           (decoded (decode-event-envelope registry envelope :sequence 7)))
      (is (typep envelope 'event-envelope))
      (is (string= "event-1" (event-envelope-id envelope)))
      (is (eq :sample-module-event (event-envelope-type envelope)))
      (is (= 2 (event-envelope-version envelope)))
      (is (equal '(:sample-module-event
                   :name "roundtrip"
                   :count 5
                   :normalized-p t)
                 (event-envelope-payload envelope)))
      (is (equal '(:source :conformance-sample)
                 (event-envelope-metadata envelope)))
      (is (string= "correlation-1" (event-envelope-correlation-id envelope)))
      (is (string= "causation-1" (event-envelope-causation-id envelope)))
      (is (= 12.5 (event-envelope-occurred-at envelope)))
      (is (typep decoded 'ailh-conformance-sample:sample-module-event))
      (is (= 7 (ailh-conformance-sample:sample-module-event-sequence decoded))))
    (is (= 1 (event-registry-handler-count
              registry :kind :projection :type :sample-module-event)))
    (let ((handler (find-event-handler
                    registry :projection :sample-module-event
                    :name :sample-module-projection)))
      (is (not (null handler)))
      (is (= 1 (event-handler-priority handler))))
    (is (equal '(:sample-module-event
                 :name "roundtrip"
                 :count 5
                 :normalized-p t)
               (call-event-handler
                registry :projection :sample-module-event
                (list event)
                :name :sample-module-projection)))
    (is (equal '((:sample-module-event
                  :name "roundtrip"
                  :count 5
                  :normalized-p t))
               (dispatch-event-handlers
                registry :projection :sample-module-event
                (list event))))
    (signals unknown-event-type
      (encode-event-payload registry :missing-event event))
    (signals invalid-event-version
      (decode-event-payload registry :sample-module-event
                            '(:sample-module-event :name "x")
                            :version 0))
    (signals invalid-event-version
      (decode-event-payload registry :sample-module-event
                            '(:sample-module-event :name "x")
                            :version 3))
    (signals duplicate-event-type
      (register-event-type registry :type :sample-module-event :version 2
                           :encoder #'identity :decoder #'identity))
    (signals event-version-conflict
      (register-event-type registry :type :sample-module-event :version 1
                           :replace t :encoder #'identity :decoder #'identity))))

(test definition-registry-contract-conformance
  (let* ((definition (ailh-conformance-sample:make-sample-module-definition
                      :id :sample-conformance
                      :version "1.0.0"
                      :description "First version."
                      :metadata '(:owner :conformance-tests)))
         (draft (definition-descriptor-of definition)))
    (is (definition-descriptor-p draft))
    (is (eq :sample-module (definition-descriptor-kind draft)))
    (is (eq :sample-conformance (definition-descriptor-id draft)))
    (is (string= "1.0.0" (definition-descriptor-version draft)))
    (is (eq :sample-module-v1 (definition-descriptor-schema draft)))
    (is (eq :conformance-sample (definition-descriptor-source draft)))
    (is (eq :conformance-sample (definition-descriptor-owner draft)))
    (is (eq :draft (definition-descriptor-status draft)))
    (is (equal '(:draft) (definition-descriptor-lifecycle draft)))
    (is (equal '(:description "First version.")
               (definition-descriptor-content draft)))
    (let* ((active (ailh-conformance-sample:activate-sample-module-definition definition))
           (hash (definition-descriptor-content-hash active))
           (canonical (definition-descriptor-canonical-data active))
           (restored (definition-descriptor-from-data
                      (definition-descriptor-data active))))
      (is (eq :active (definition-descriptor-status active)))
      (is (equal '(:draft :expanded :validated :compiled :registered :active)
                 (definition-descriptor-lifecycle active)))
      (is (string= (definition-descriptor-content-hash draft) hash))
      (is (string= hash (definition-digest canonical)))
      (is (not (member :status canonical)))
      (is (not (member :lifecycle canonical)))
      (is (not (member :content-hash canonical)))
      (is (definition-descriptor-valid-p restored))
      (is (string= hash (definition-descriptor-content-hash restored)))
      (is (eq :active (definition-descriptor-status restored)))
      (let ((registry (make-definition-registry)))
        (is (eq active (definition-registry-register registry active)))
        (is (eq active (definition-registry-register registry restored)))
        (is (= 1 (definition-registry-count registry)))
        (let* ((conflict-definition
                 (ailh-conformance-sample:make-sample-module-definition
                  :id :sample-conformance
                  :version "1.0.0"
                  :description "Changed content."))
               (conflict (ailh-conformance-sample:activate-sample-module-definition
                          conflict-definition)))
          (handler-case
              (progn
                (definition-registry-register registry conflict)
                (fail "Expected DUPLICATE-DEFINITION."))
            (duplicate-definition (condition)
              (is (eq :sample-module (duplicate-definition-kind condition)))
              (is (eq :sample-conformance (duplicate-definition-id condition)))
              (is (string= "1.0.0" (duplicate-definition-version condition)))
              (is (string= hash (duplicate-definition-existing-content-hash condition)))
              (is (string= (definition-descriptor-content-hash conflict)
                           (duplicate-definition-content-hash condition)))))
          (let* ((v2-definition
                   (ailh-conformance-sample:make-sample-module-definition
                    :id :sample-conformance
                    :version "1.2.0"
                    :description "Second version."))
                 (v2 (ailh-conformance-sample:activate-sample-module-definition
                      v2-definition)))
            (is (eq v2 (definition-registry-register registry v2)))
            (is (= 2 (definition-registry-count registry)))
            (is (= 2 (definition-registry-count
                      registry :kind :sample-module :id :sample-conformance)))
            (is (equal '(:sample-conformance)
                       (definition-registry-ids registry :kind :sample-module)))
            (is (equal '("1.0.0" "1.2.0")
                       (definition-registry-versions
                        registry :sample-module :sample-conformance)))
            (is (eq v2 (definition-registry-find
                        registry :sample-module :sample-conformance)))
            (is (eq active (definition-registry-find
                            registry :sample-module :sample-conformance
                            :version "1.0.0")))
            (is (equal (list active v2)
                       (definition-registry-list
                        registry :kind :sample-module :id :sample-conformance)))
            (let* ((deprecated (definition-registry-set-status registry active :deprecated))
                   (dump (definition-registry-dump registry))
                   (restored-registry
                     (make-definition-registry
                      :descriptors (mapcar #'definition-descriptor-from-data dump))))
              (is (eq :deprecated (definition-descriptor-status deprecated)))
              (is (equal '(:draft :expanded :validated :compiled :registered
                           :active :deprecated)
                         (definition-descriptor-lifecycle deprecated)))
              (is (string= hash (definition-descriptor-content-hash deprecated)))
              (is (equal (list deprecated)
                         (definition-registry-list registry :status :deprecated)))
              (is (equal (list v2)
                         (definition-registry-list registry :status :active)))
              (is (= 2 (length dump)))
              (is (= 2 (definition-registry-count restored-registry)))
              (is (string= (definition-descriptor-content-hash v2)
                           (definition-descriptor-content-hash
                            (definition-registry-find
                             restored-registry :sample-module :sample-conformance))))
              (signals invalid-definition-transition
                (definition-registry-set-status registry deprecated :active))
              (signals unknown-definition
                (definition-registry-set-status
                 registry
                 (ailh-conformance-sample:activate-sample-module-definition
                  (ailh-conformance-sample:make-sample-module-definition
                   :id :missing-module :version "1.0.0"
                   :description "Missing."))
                 :deprecated)))
            (is (eq v2 (definition-registry-register registry v2)))
            (let ((removed (definition-registry-unregister
                            registry :sample-module :sample-conformance
                            :version "1.0.0")))
              (is (= 1 (length removed)))
              (is (string= "1.0.0"
                           (definition-descriptor-version (first removed))))
              (is (equal '("1.2.0")
                         (definition-registry-versions
                          registry :sample-module :sample-conformance))))))))))

(test runtime-protocol-contract-conformance
  (let* ((events (list (ailh-conformance-sample:make-sample-module-event
                        :name "one" :count 1 :sequence 1)
                       (ailh-conformance-sample:make-sample-module-event
                        :name "two" :count 2 :sequence 2)
                       (ailh-conformance-sample:make-sample-module-event
                        :name "three" :count 3 :sequence 3)))
         (tool (make-tool-definition
                :id :sample-echo
                :description "Echo sample tool."))
         (state (make-instance 'agent-run-state))
         (runtime (ailh-conformance-sample:make-sample-module-runtime
                   :state state
                   :events events
                   :tools (list tool)))
         (controller (ailh-conformance-sample:sample-module-runtime-controller
                      runtime))
         (request (make-completion-request
                   :model "test-model"
                   :messages (list (make-user-message "hello")))))
    (is (typep controller 'context-controller))
    (is (eq request (agent-context-prepare-request controller state request)))
    (is (= 1 (ailh-conformance-sample:sample-module-context-controller-prepare-count
              controller)))
    (is (null (agent-context-recover-request controller state request nil)))
    (is (null (agent-context-report controller nil)))
    (is (null (agent-compact-context controller nil)))
    (is (equal '(:observation "sample" :artifact nil)
               (agent-context-project-tool-output
                controller state "call-1" :echo "sample")))
    (is (eq state (ailh-conformance-sample:sample-module-runtime-state runtime)))
    (is (equal events (agent-runtime-query-events runtime)))
    (is (equal events (agent-runtime-query-events
                       runtime :type :sample-module-event)))
    (is (null (agent-runtime-query-events runtime :type :missing-event)))
    (is (equal (list (second events))
               (agent-runtime-query-events
                runtime :after-sequence 1 :limit 1)))
    (is (equal (list (second events) (third events))
               (agent-runtime-query-events runtime :after-sequence 1)))
    (is (eq (third events) (agent-runtime-latest-event runtime)))
    (is (eq (third events) (agent-runtime-latest-event
                            runtime :type :sample-module-event)))
    (is (null (agent-runtime-latest-event runtime :type :missing-event)))
    (is (eq tool (agent-runtime-tool-definition runtime :sample-echo)))
    (is (null (agent-runtime-tool-definition runtime :missing-tool)))
    (let ((definitions (agent-runtime-tool-definitions runtime)))
      (is (equal (list tool) definitions))
      (setf (first definitions) :mutated)
      (is (equal (list tool) (agent-runtime-tool-definitions runtime))))
    (is (equal '(:sample-module-tool-result :sample-echo)
               (agent-runtime-dispatch-tool
                runtime
                (make-tool-call :id "call-1" :name :sample-echo
                                :arguments (list :text "sample"))
                :state state
                :definition tool)))
    (is (= 1 (length (ailh-conformance-sample:sample-module-runtime-dispatches
                      runtime))))
    (is (equal '(:turn 1)
               (agent-runtime-observe-lifecycle
                runtime :pre-step '(:turn 1) :state state)))
    (is (= 1 (length (ailh-conformance-sample:sample-module-runtime-observations
                      runtime))))
    (signals invalid-agent-runtime-transition
      (agent-runtime-transition-state state :model-step))
    (is (eq :sample-module-run-complete (agent-runtime-run runtime)))
    (is (eq :completed (agent-run-state-phase state)))
    (is (= 1 (agent-run-state-current-turn state)))
    (is (eq :completed (agent-run-state-stop-reason state)))
    (is (= 2 (length (ailh-conformance-sample:sample-module-runtime-dispatches
                      runtime))))
    (is (some (lambda (observation)
                (eq :turn-stopping (first observation)))
              (ailh-conformance-sample:sample-module-runtime-observations
               runtime)))
    (signals invalid-agent-runtime-transition
      (agent-runtime-transition-state state :turn-start))))

(test sample-module-uses-contracts-end-to-end
  (let* ((result (ailh-conformance-sample:run-sample-module))
         (descriptor (getf result :descriptor))
         (definition-registry (getf result :definition-registry))
         (event-registry (getf result :event-registry))
         (runtime (getf result :runtime)))
    (is (typep descriptor 'definition-descriptor))
    (is (eq :active (definition-descriptor-status descriptor)))
    (is (equal '(:draft :expanded :validated :compiled :registered :active)
               (definition-descriptor-lifecycle descriptor)))
    (is (equal '(:description "Sample conformance module.")
               (definition-descriptor-content descriptor)))
    (is (eq descriptor (definition-registry-find
                        definition-registry :sample-module :sample-module)))
    (is (not (null (find-event-descriptor
                    event-registry :sample-module-event))))
    (is (= 1 (event-registry-handler-count
              event-registry :kind :projection :type :sample-module-event)))
    (let ((envelope (getf result :envelope))
          (decoded (getf result :decoded-event)))
      (is (typep envelope 'event-envelope))
      (is (string= "sample-event-1" (event-envelope-id envelope)))
      (is (eq :sample-module-event (event-envelope-type envelope)))
      (is (= 2 (event-envelope-version envelope)))
      (is (typep decoded 'ailh-conformance-sample:sample-module-event))
      (is (string= "sample-module-started"
                   (ailh-conformance-sample:sample-module-event-name decoded)))
      (is (= 1 (ailh-conformance-sample:sample-module-event-count decoded)))
      (is (ailh-conformance-sample:sample-module-event-normalized-p decoded))
      (is (equal '(:sample-module-event
                   :name "sample-module-started"
                   :count 1
                   :normalized-p t)
                 (getf result :projection))))
    (is (eq :sample-module-run-complete (getf result :run-result)))
    (is (eq :completed
            (agent-run-state-phase
             (ailh-conformance-sample:sample-module-runtime-state runtime))))
    (is (= 1 (length (ailh-conformance-sample:sample-module-runtime-dispatches
                      runtime))))
    (is (some (lambda (observation)
                (eq :turn-stopping (first observation)))
              (ailh-conformance-sample:sample-module-runtime-observations
               runtime)))
    (let ((fresh-envelope
            (encode-event-envelope
             event-registry :sample-module-event
             (ailh-conformance-sample:make-sample-module-event
              :name "after-run" :count 2 :normalized-p t)
             :id "after-run-1"))
          (legacy-decoded
            (decode-event-payload
             event-registry :sample-module-event
             '(:sample-module-event :name "legacy-after-run" :count 3)
             :version 1)))
      (is (= 2 (event-envelope-version fresh-envelope)))
      (is (string= "after-run"
                   (ailh-conformance-sample:sample-module-event-name
                    (decode-event-envelope event-registry fresh-envelope))))
      (is (ailh-conformance-sample:sample-module-event-normalized-p legacy-decoded))
      (is (= 3 (ailh-conformance-sample:sample-module-event-count legacy-decoded))))))

(test new-module-checklist-documents-contract-registration-points
  (let ((guide (uiop:read-file-string
                (merge-pathnames "docs/developer-guide.md"
                                 (asdf:system-source-directory "ailh")))))
    (is (search "New-module checklist and contract registration points" guide))
    (dolist (token '("ailh-event-registry"
                     "register-event-type"
                     "register-event-handler"
                     "encode-event-envelope"
                     "ailh-definition-registry"
                     "definition-descriptor-of"
                     "definition-registry-register"
                     "ailh-agent-protocol"
                     "agent-context-prepare-request"
                     "ailh-context-bridge"
                     "ailh-protocol-conformance"
                     "ailh-conformance-sample"))
      (is (search token guide)
          "new-module checklist must mention contract registration token ~A"
          token))))

(test security-and-governance-extension-seams-are-documented
  (let* ((root (asdf:system-source-directory "ailh"))
         (architecture (uiop:read-file-string
                        (merge-pathnames "docs/architecture.md" root)))
         (guide (uiop:read-file-string
                 (merge-pathnames "docs/developer-guide.md" root))))
    (is (search "Future identity, authorization, trust, and governance/oversight extension seams"
                architecture))
    (dolist (token '("RFC-0017" "RFC-0018"
                     "security-governance-hook" "security-approval-hook"
                     "authorize-security-request" "execution-adapters"
                     "No new protocol, registry, package, or"))
      (is (search token architecture)
          "architecture extension-seam section must mention ~A" token))
    (dolist (token '("RFC-0017" "RFC-0018"
                     "security-governance-hook" "security-approval-hook"
                     "authorize-security-request" "execution-adapters"))
      (is (search token guide)
          "developer guide must mention extension-seam token ~A" token))
    (dolist (entry (list (cons 'ailh-security:security-principal "RFC-0017")
                         (cons 'ailh-security:security-request "RFC-0017")
                         (cons 'ailh-security:capability "RFC-0017")
                         (cons 'ailh-security:policy-decision "RFC-0018")
                         (cons 'ailh-security:security-manager "RFC-0018")
                         (cons 'ailh-security:security-governance-hook "RFC-0018")
                         (cons 'ailh-security:security-approval-hook "RFC-0018")
                         (cons 'ailh-security:security-decision-pipeline "RFC-0017")))
      (is (search (cdr entry)
                  (or (documentation (find-class (car entry)) t) ""))
          "~S class documentation must identify ~A extension seam"
          (car entry) (cdr entry)))
    (dolist (entry (list (cons 'ailh-security:authorize-security-request "RFC-0017")
                         (cons 'ailh-security:authorize-security-request "RFC-0018")
                         (cons 'ailh-execution-core:execute "RFC-0017")
                         (cons 'ailh-execution-core:execute "RFC-0018")))
      (is (search (cdr entry)
                  (or (documentation (car entry) 'function) ""))
          "~S function documentation must identify ~A extension seam"
          (car entry) (cdr entry)))))
