(in-package #:ailh-tests)

(in-suite :ailh-dsl)

(defparameter *rfc0014-side-effect* nil)

(defun rfc0014-error-of-type (type thunk)
  (handler-case
      (progn (funcall thunk) nil)
    (condition (condition)
      (if (typep condition type) condition (error condition)))))

(test rfc0014-definition-macros-and-domain-adapters
  (let* ((model (ailh-dsl:define-model rfc14-model
                  (:version "1.0.0")
                  (:provider mock)
                  (:model "mock-1")
                  (:temperature 0.2)
                  (:max-output-tokens 512)
                  (:streaming t)))
         (tool (ailh-dsl:define-tool rfc14-tool
                 (:version "1.0.0")
                 (:description "Read a file")
                 (:input-schema (:object (:properties (:path (:string)))))
                 (:output-schema (:object))
                 (:capabilities :filesystem-read)
                 (:timeout 5)
                 (:side-effects :read-only)
                 (:idempotency :idempotent)))
         (agent (ailh-dsl:define-agent rfc14-agent
                  (:version "1.0.0")
                  (:description "Research agent")
                  (:model rfc14-model)
                  (:system-prompt "Research carefully.")
                  (:tools rfc14-tool)
                  (:skills planning)
                  (:limits :max-turns 8)
                  (:memory :scope :project)))
         (workflow (ailh-dsl:define-workflow rfc14-workflow
                     (:version "1.0.0")
                     (:steps
                      (step search (:tool rfc14-tool) (:input (:query "q")))
                      (step read (:tool rfc14-tool) (:depends-on search)))))
         (policy (ailh-dsl:define-policy rfc14-policy
                   (:default :deny)
                   (:rules
                    (allow :action :tool-invoke :resource :web-search)
                    (deny :action :execution :operation :shell
                          :unless :explicit-approval))))
         (plugin (ailh-dsl:define-plugin rfc14-plugin
                   (:version "1.0.0")
                   (:type :memory-provider)
                   (:requires (:system "postmodern"))
                   (:provides :memory-storage)))
         (memory-scope (ailh-dsl:define-memory-scope rfc14-memory-scope
                         (:type :project)
                         (:owner "alice")
                         (:sharing-policy :explicit)
                         (:retention :long-term)))
         (memory-policy (ailh-dsl:define-memory-policy rfc14-memory-policy
                         (:version "1.0.0")
                         (:allow :read)
                         (:allow :search)
                         (:deny :delete)))
         (memory-processor (ailh-dsl:define-memory-processor rfc14-memory-processor
                             (:version "1.0.0")
                             (:input :episodic)
                             (:output :semantic)
                             (:strategy :summarize)))
         (memory-retrieval (ailh-dsl:define-memory-retrieval rfc14-memory-retrieval
                             (:version "1.0.0")
                             (:mode :hybrid)
                             (:memory-types (:semantic :episodic))
                             (:max-results 5)))
         (memory-consolidation (ailh-dsl:define-memory-consolidation
                                   rfc14-memory-consolidation
                                 (:version "1.0.0")
                                 (:scope :project)
                                 (:strategy :merge)
                                 (:preserve-source t)))
         (execution (ailh-dsl:define-execution-profile rfc14-execution
                      (:version "1.0.0")
                      (:backend :container)
                      (:isolation-level :container)
                      (:filesystem :workspace-only :read-only-root t)
                      (:network :default-deny t)
                      (:process :allow-shell t :max-processes 8)
                      (:resources :cpu-seconds 30 :memory-mb 512)
                      (:timeout 60)))
         (team (ailh-dsl:define-team rfc14-team
                 (:version "1.0.0")
                 (:agents rfc14-agent)
                 (:coordinator rfc14-agent)
                 (:coordination-strategy :sequential)))
         (runtime (ailh-dsl:define-runtime-profile rfc14-runtime
                    (:version "1.0.0")
                    (:configuration (:profile :production))
                    (:bundles core)
                    (:plugins rfc14-plugin))))
    (is (typep model 'ailh-dsl:model-definition))
    (is (string= "1.0.0" (ailh-dsl:definition-version model)))
    (is (eq :model (ailh-dsl:definition-kind model)))
    (is (eq 'mock (ailh-dsl:model-definition-provider model)))
    (is (string= "mock-1" (ailh-dsl:model-definition-model model)))
    (is (typep tool 'ailh-dsl:tool-definition))
    (is (eq :tool (ailh-dsl:definition-kind tool)))
    (is (equal '(:filesystem-read)
               (ailh-dsl:tool-definition-capabilities tool)))
    (is (typep (ailh-dsl:definition-domain-object tool)
               'ailh-ir:tool-definition))
    (is (typep agent 'ailh-dsl:agent-definition))
    (is (eq 'rfc14-model (ailh-dsl:agent-definition-model agent)))
    (is (equal '(rfc14-tool) (ailh-dsl:agent-definition-tools agent)))
    (is (typep (ailh-dsl:definition-domain-object agent)
               'ailh-agent-runtime:agent-definition))
    (is (typep (ailh-dsl:definition-domain-object workflow)
               'ailh-workflow:workflow-definition))
    (is (= 2 (length (ailh-dsl:workflow-definition-steps workflow))))
    (let ((step (first (ailh-dsl:workflow-definition-steps workflow))))
      (is (eq 'search (getf step :id)))
      (is (eq :tool (getf step :kind)))
      (is (eq 'rfc14-tool (getf step :tool-id))))
    (is (typep policy 'ailh-dsl:policy-definition))
    (is (eq :deny (ailh-dsl:policy-definition-default-decision policy)))
    (is (typep (ailh-dsl:definition-domain-object policy)
               'ailh-security:security-policy))
    (is (typep plugin 'ailh-dsl:plugin-definition))
    (is (typep memory-scope 'ailh-dsl:memory-definition))
    (is (eq :memory-scope (ailh-dsl:memory-definition-kind memory-scope)))
    (is (typep (ailh-dsl:definition-domain-object memory-scope)
               'ailh-memory:memory-scope))
    (is (eq :memory-policy (ailh-dsl:memory-definition-kind memory-policy)))
    (is (eq :memory-processor (ailh-dsl:memory-definition-kind memory-processor)))
    (is (eq :memory-retrieval (ailh-dsl:memory-definition-kind memory-retrieval)))
    (is (eq :memory-consolidation
            (ailh-dsl:memory-definition-kind memory-consolidation)))
    (is (typep execution 'ailh-dsl:execution-profile-definition))
    (is (eq :l3 (ailh-dsl:execution-profile-definition-isolation-level execution)))
    (let ((domain (ailh-dsl:definition-domain-object execution)))
      (is (typep domain 'ailh-execution-core:execution-profile))
      (is (eq :l3 (ailh-execution-core:execution-profile-isolation-level domain))))
    (is (typep team 'ailh-dsl:team-definition))
    (is (equal '(rfc14-agent) (ailh-dsl:team-definition-agents team)))
    (is (eq :sequential (ailh-dsl:team-definition-coordination-strategy team)))
    (is (typep runtime 'ailh-dsl:runtime-definition))
    (is (equal '(core) (ailh-dsl:runtime-definition-bundles runtime)))
    (is (equal '(rfc14-plugin) (ailh-dsl:runtime-definition-plugins runtime)))
    (is (not (eq (ailh-dsl:definition-content-hash agent)
                 (ailh-dsl:definition-content-hash tool))))
    (let ((generic-form '(ailh-dsl:define-definition :agent rfc14-generic
                          (:version "1.0.0")
                          (:model :default))))
      (is (eq 'ailh-dsl:make-definition (first (macroexpand generic-form))))
      (is (getf (ailh-dsl:validate-definition-form generic-form) :valid-p))
      (is (ailh-dsl:definition-expansion-valid-p
           (ailh-dsl:macroexpand-definition generic-form))))))

(test rfc0014-expansion-validation-and-introspection
  (let* ((valid-form '(ailh-dsl:define-agent rfc14-expanded
                       (:version "1.0.0")
                       (:model :default)
                       (:tools rfc14-tool)))
         (expansion (ailh-dsl:macroexpand-definition valid-form))
         (definition (ailh-dsl:definition-expansion-definition expansion)))
    (is (ailh-dsl:definition-expansion-p expansion))
    (is (ailh-dsl:definition-expansion-valid-p expansion))
    (is (eq :agent (ailh-dsl:definition-expansion-kind expansion)))
    (is (typep definition 'ailh-dsl:agent-definition))
    (is (eq (first (ailh-dsl:definition-expansion-expanded expansion))
            'ailh-dsl:make-definition))
    (let ((validated (ailh-dsl:validate-definition-form valid-form)))
      (is (getf validated :valid-p))
      (is (eq :agent (getf validated :kind)))
      (is (eq 'rfc14-expanded (getf (getf validated :spec) :id))))
    (is (not (getf (ailh-dsl:validate-definition-form
                    '(ailh-dsl:define-agent rfc14-bad (:bogus 1)))
                   :valid-p)))
    (is (not (ailh-dsl:definition-expansion-valid-p
              (ailh-dsl:macroexpand-definition
               '(ailh-dsl:define-agent rfc14-bad (:bogus 1))))))
    (let ((condition (rfc0014-error-of-type
                      'ailh-dsl:dsl-syntax-error
                      (lambda ()
                        (macroexpand '(ailh-dsl:define-agent rfc14-dup
                                       (:version "1.0.0")
                                       (:version "2.0.0")))))))
      (is (typep condition 'ailh-dsl:dsl-syntax-error)))
    (let ((condition (rfc0014-error-of-type
                      'ailh-dsl:dsl-syntax-error
                      (lambda ()
                        (macroexpand '(ailh-dsl:define-policy rfc14-bad-policy
                                       (:rules (maybe :action :x))))))))
      (is (typep condition 'ailh-dsl:dsl-syntax-error)))
    (is (stringp (with-output-to-string (stream)
                   (ailh-dsl:show-definition-expansion expansion :stream stream))))
    (is (search "valid-p: T"
                (with-output-to-string (stream)
                  (ailh-dsl:show-definition-expansion expansion :stream stream))))
    (is (stringp (with-output-to-string (stream)
                   (ailh-dsl:describe-definition definition :stream stream))))
    (is (eq 'rfc14-expanded (getf (ailh-dsl:inspect-definition definition) :id)))
    (is (stringp (with-output-to-string (stream)
                   (ailh-dsl:show-definition-source definition :stream stream))))
    (is (search "define-agent"
                (string-downcase
                 (with-output-to-string (stream)
                   (ailh-dsl:show-definition-source definition :stream stream)))))
    (let ((condition (rfc0014-error-of-type
                      'ailh-dsl:dsl-syntax-error
                      (lambda ()
                        (macroexpand '(ailh-dsl:define-tool rfc14-bad-tool
                                       (:version "1.0.0")
                                       (:bogus 1)))))))
      (is (typep condition 'ailh-dsl:dsl-error))
      (is (eq condition
              (ailh-dsl:explain-definition-error
               condition :stream (make-broadcast-stream)))))
    (let ((side-effect-form
            `(ailh-dsl:define-agent rfc14-no-eval
               (:version "1.0.0")
               (:metadata (:boom (setf *rfc0014-side-effect* t))))))
      (ailh-dsl:macroexpand-definition side-effect-form)
      (is (null *rfc0014-side-effect*)))
    (let ((secret-form
            '(ailh-dsl:define-model rfc14-secret
              (:provider mock)
              (:model "mock-1")
              (:metadata (:api-key "do-not-store")))))
      (is (not (getf (ailh-dsl:validate-definition-form secret-form)
                     :valid-p))))))

(test rfc0014-registry-versioning-and-namespace-isolation
  (let* ((registry (ailh-dsl:make-dsl-registry))
         (tool-v1 (ailh-dsl:define-tool rfc14-reg-tool
                    (:version "1.0.0")
                    (:description "v1")
                    (:input-schema (:object))))
         (tool-v2 (ailh-dsl:define-tool rfc14-reg-tool
                    (:version "2.0.0")
                    (:description "v2")
                    (:input-schema (:object))))
         (model (ailh-dsl:define-model rfc14-reg-model
                  (:version "1.0.0")
                  (:provider mock)
                  (:model "mock-1"))))
    (ailh-dsl:register-definition registry tool-v1)
    (ailh-dsl:register-definition registry tool-v2)
    (ailh-dsl:register-definition registry model)
    (is (string= "1.0.0"
                 (ailh-dsl:definition-version
                  (ailh-dsl:find-definition-version registry 'rfc14-reg-tool "1.0.0"
                                                    :kind :tool))))
    (is (string= "2.0.0"
                 (ailh-dsl:definition-version
                  (ailh-dsl:find-definition registry 'rfc14-reg-tool :kind :tool))))
    (is (equal '("1.0.0" "2.0.0")
               (ailh-dsl:definition-versions registry 'rfc14-reg-tool :kind :tool)))
    (is (= 2 (length (ailh-dsl:list-definitions registry :kind :tool))))
    (is (= 1 (length (ailh-dsl:list-definitions registry :kind :model))))
    (is (null (ailh-dsl:find-definition registry 'rfc14-reg-tool :kind :model)))
    (is (eq :registered
            (ailh-dsl:definition-status
             (ailh-dsl:find-definition registry 'rfc14-reg-tool :kind :tool))))
    (let ((condition (rfc0014-error-of-type
                      'ailh-dsl:definition-version-conflict
                      (lambda ()
                        (ailh-dsl:register-definition
                         registry
                         (ailh-dsl:define-tool rfc14-reg-tool
                           (:version "1.0.0")
                           (:description "changed")
                           (:input-schema (:object))))))))
      (is (typep condition 'ailh-dsl:definition-version-conflict))
      (is (string= "1.0.0"
                   (ailh-dsl:definition-version-conflict-version condition))))
    (is (ailh-dsl:register-definition registry tool-v1))
    (let* ((package-a (make-package "AILH-DSL-NS-A" :use nil))
           (package-b (make-package "AILH-DSL-NS-B" :use nil)))
      (unwind-protect
           (let* ((symbol-a (intern "SHARED" package-a))
                  (symbol-b (intern "SHARED" package-b))
                  (ns-registry (ailh-dsl:make-dsl-registry))
                  (def-a (ailh-dsl:make-definition
                          :kind :tool :id symbol-a :name "shared-a" :version "1.0.0"
                          :content '(:description "a")))
                  (def-b (ailh-dsl:make-definition
                          :kind :tool :id symbol-b :name "shared-b" :version "1.0.0"
                          :content '(:description "b"))))
             (ailh-dsl:register-definition ns-registry def-a)
             (ailh-dsl:register-definition ns-registry def-b)
             (is (eq symbol-a
                     (ailh-dsl:definition-id
                      (ailh-dsl:find-definition ns-registry symbol-a :kind :tool))))
             (is (eq symbol-b
                     (ailh-dsl:definition-id
                      (ailh-dsl:find-definition ns-registry symbol-b :kind :tool))))
             (is (= 2 (length (ailh-dsl:list-definitions ns-registry :kind :tool)))))
        (delete-package package-a)
        (delete-package package-b)))
    (let ((removed (ailh-dsl:unregister-definition registry 'rfc14-reg-tool
                                                   :kind :tool :version "1.0.0")))
      (is (= 1 (length removed)))
      (is (null (ailh-dsl:find-definition-version registry 'rfc14-reg-tool "1.0.0"
                                                   :kind :tool))))))

(test rfc0014-dependency-resolution-constraints-and-graph
  (let* ((registry (ailh-dsl:make-dsl-registry))
         (lib (ailh-dsl:define-tool rfc14-lib-tool
                (:version "1.2.0")
                (:input-schema (:object))))
         (agent (ailh-dsl:define-agent rfc14-dependent-agent
                  (:version "1.0.0")
                  (:model rfc14-lib-model)
                  (:requires
                   (:tool rfc14-lib-tool :version "^1.0.0")
                   (:service :database))
                  (:tools rfc14-lib-tool)))
         (model (ailh-dsl:define-model rfc14-lib-model
                  (:version "1.0.0")
                  (:provider mock)
                  (:model "mock-1"))))
    (ailh-dsl:register-definition registry lib)
    (ailh-dsl:register-definition registry model)
    (let* ((resolved (ailh-dsl:resolve-definition-dependencies registry agent))
           (resolved-ids (mapcar #'ailh-dsl:definition-id resolved)))
      (is (= 2 (length resolved)))
      (is (member 'rfc14-lib-tool resolved-ids))
      (is (member 'rfc14-lib-model resolved-ids)))
    (let ((report (ailh-dsl:validate-definition-dependencies registry agent)))
      (is (getf report :valid-p)))
    (let ((invalid-agent (ailh-dsl:define-agent rfc14-incompatible-agent
                           (:version "1.0.0")
                           (:requires (:tool rfc14-lib-tool :version ">=2.0.0")))))
      (let ((condition (rfc0014-error-of-type
                        'ailh-dsl:definition-incompatible
                        (lambda ()
                          (ailh-dsl:resolve-definition-dependencies
                           registry invalid-agent)))))
        (is (typep condition 'ailh-dsl:definition-incompatible)))
      (let ((report (ailh-dsl:validate-definition-dependencies registry invalid-agent)))
        (is (not (getf report :valid-p)))
        (is (eq :incompatible (getf (first (getf report :errors)) :kind)))))
    (let ((missing-agent (ailh-dsl:define-agent rfc14-missing-agent
                           (:version "1.0.0")
                           (:requires (:tool rfc14-does-not-exist)))))
      (let ((condition (rfc0014-error-of-type
                        'ailh-dsl:definition-dependency-missing
                        (lambda ()
                          (ailh-dsl:resolve-definition-dependencies
                           registry missing-agent)))))
        (is (typep condition 'ailh-dsl:definition-dependency-missing))
        (is (eq :tool (ailh-dsl:definition-dependency-missing-kind condition))))
      (let ((optional-agent (ailh-dsl:define-agent rfc14-optional-agent
                              (:version "1.0.0")
                              (:requires
                               (:tool rfc14-does-not-exist :optional t)))))
        (is (null (ailh-dsl:resolve-definition-dependencies
                   registry optional-agent)))))
    (let* ((cycle-a (ailh-dsl:define-agent rfc14-cycle-a
                      (:version "1.0.0")
                      (:requires (:agent rfc14-cycle-b))))
           (cycle-b (ailh-dsl:define-agent rfc14-cycle-b
                      (:version "1.0.0")
                      (:requires (:agent rfc14-cycle-a)))))
      (ailh-dsl:register-definition registry cycle-a)
      (ailh-dsl:register-definition registry cycle-b)
      (let ((condition (rfc0014-error-of-type
                        'ailh-dsl:definition-dependency-cycle
                        (lambda ()
                          (ailh-dsl:resolve-definition-dependencies
                           registry cycle-a)))))
        (is (typep condition 'ailh-dsl:definition-dependency-cycle)))
      (let* ((graph (ailh-dsl:definition-dependency-graph registry))
             (cycles (getf graph :cycles)))
        (is (not (null cycles)))))))

(test rfc0014-activation-atomic-switch-rollback-and-audit
  (let* ((registry (ailh-dsl:make-dsl-registry))
         (v1 (ailh-dsl:define-tool rfc14-activation-tool
               (:version "1.0.0")
               (:description "v1")
               (:input-schema (:object))))
         (v2 (ailh-dsl:define-tool rfc14-activation-tool
               (:version "2.0.0")
               (:description "v2")
               (:input-schema (:object))))
         (broken (ailh-dsl:define-agent rfc14-broken-agent
                   (:version "1.0.0")
                   (:requires (:model rfc14-missing-model)))))
    (ailh-dsl:register-definition registry v1)
    (is (eq :active
            (ailh-dsl:definition-status
             (ailh-dsl:activate-definition registry v1))))
    (is (eq :active
            (ailh-dsl:definition-status
             (ailh-dsl:find-definition registry 'rfc14-activation-tool
                                       :kind :tool))))
    (ailh-dsl:register-definition registry v2)
    (ailh-dsl:activate-definition registry v2)
    (is (string= "2.0.0"
                 (ailh-dsl:definition-version
                  (ailh-dsl:find-definition registry 'rfc14-activation-tool
                                            :kind :tool))))
    (is (eq :disabled
            (ailh-dsl:definition-status
             (ailh-dsl:find-definition-version registry 'rfc14-activation-tool
                                               "1.0.0" :kind :tool))))
    (let ((condition (rfc0014-error-of-type
                      'ailh-dsl:definition-dependency-missing
                      (lambda ()
                        (ailh-dsl:activate-definition registry broken))))
          (active (ailh-dsl:find-definition registry 'rfc14-activation-tool
                                            :kind :tool)))
      (is (typep condition 'ailh-dsl:definition-dependency-missing))
      (is (string= "2.0.0" (ailh-dsl:definition-version active)))
      (is (eq :active (ailh-dsl:definition-status active))))
    (is (string= "1.0.0"
                 (ailh-dsl:definition-version
                  (ailh-dsl:rollback-definition registry 'rfc14-activation-tool
                                                "1.0.0" :kind :tool))))
    (is (string= "1.0.0"
                 (ailh-dsl:definition-version
                  (ailh-dsl:find-definition registry 'rfc14-activation-tool
                                            :kind :tool))))
    (is (eq :disabled
            (ailh-dsl:definition-status
             (ailh-dsl:deactivate-definition registry 'rfc14-activation-tool
                                             :kind :tool))))
    (let ((audit (ailh-dsl:definition-audit-log registry)))
      (is (equal '(:register :activate :register :activate :register
                   :rollback :deactivate)
                 (mapcar (lambda (entry) (getf entry :action)) audit)))
      (is (eq :rollback
              (getf (ailh-dsl:definition-audit-entry registry :action :rollback)
                    :action))))
    (let ((condition (rfc0014-error-of-type
                      'ailh-dsl:definition-not-found
                      (lambda ()
                        (ailh-dsl:activate-definition registry 'rfc14-no-such
                                                      :kind :tool)))))
      (is (typep condition 'ailh-dsl:definition-not-found)))
    (let ((condition (rfc0014-error-of-type
                      'ailh-dsl:definition-not-found
                      (lambda ()
                        (ailh-dsl:rollback-definition registry 'rfc14-no-such
                                                      "1.0.0" :kind :tool)))))
      (is (typep condition 'ailh-dsl:definition-not-found)))))

(test rfc0014-immutable-snapshots
  (let* ((store (ailh-persistence:make-memory-definition-snapshot-store))
         (registry (ailh-dsl:make-dsl-registry :snapshot-store store))
         (v1 (ailh-dsl:define-tool rfc14-snapshot-tool
               (:version "1.0.0")
               (:description "snapshot v1")
               (:input-schema (:object))))
         (v2 (ailh-dsl:define-tool rfc14-snapshot-tool
               (:version "2.0.0")
               (:description "snapshot v2")
               (:input-schema (:object)))))
    (ailh-dsl:register-definition registry v1)
    (ailh-dsl:activate-definition registry v1)
    (let ((snapshot (ailh-dsl:definition-snapshot-for
                     registry 'rfc14-snapshot-tool :kind :tool :version "1.0.0")))
      (is (typep snapshot 'ailh-persistence:definition-snapshot))
      (is (string= "1.0.0"
                   (ailh-persistence:snapshot-definition-version snapshot)))
      (is (stringp (ailh-persistence:snapshot-id snapshot)))
      (is (stringp (ailh-persistence:snapshot-content-hash snapshot)))
      (is (string= "snapshot v1"
                   (getf (getf (ailh-persistence:snapshot-normalized-content snapshot)
                               :content)
                         :description)))
      (is (typep (ailh-persistence:load-definition-snapshot
                  store (ailh-persistence:snapshot-id snapshot))
                 'ailh-persistence:definition-snapshot))
      (is (eq snapshot
              (ailh-dsl:verify-definition-snapshot-for
               registry 'rfc14-snapshot-tool :kind :tool :version "1.0.0")))
      (ailh-dsl:register-definition registry v2)
      (ailh-dsl:activate-definition registry v2)
      (let ((stored-v1 (ailh-dsl:definition-snapshot-for
                        registry 'rfc14-snapshot-tool :kind :tool :version "1.0.0"))
            (stored-v2 (ailh-dsl:definition-snapshot-for
                        registry 'rfc14-snapshot-tool :kind :tool :version "2.0.0")))
        (is (string= (ailh-persistence:snapshot-content-hash snapshot)
                     (ailh-persistence:snapshot-content-hash stored-v1)))
        (is (string= "snapshot v1"
                     (getf (getf (ailh-persistence:snapshot-normalized-content stored-v1)
                                 :content)
                           :description)))
        (is (string= "snapshot v2"
                     (getf (getf (ailh-persistence:snapshot-normalized-content stored-v2)
                                 :content)
                           :description)))
        (is (not (string= (ailh-persistence:snapshot-content-hash stored-v1)
                          (ailh-persistence:snapshot-content-hash stored-v2))))))
    (let* ((manual (ailh-dsl:snapshot-definition v1 :source-reference "manual"))
           (stored (ailh-dsl:store-definition-snapshot store manual))
           (summary (ailh-dsl:definition-snapshot-summary stored)))
      (is (stringp (getf summary :source-reference)))
      (is (string= "1.0.0" (getf summary :definition-version)))
      (is (string= (ailh-persistence:snapshot-content-hash manual)
                   (ailh-persistence:snapshot-content-hash stored))))))

(test rfc0014-policy-evaluation-and-security-manager-integration
  (let* ((policy (ailh-dsl:define-policy rfc14-security-policy
                   (:default :deny)
                   (:priority 5)
                   (:rules
                    (allow :action :tool-invoke :resource :web-search)
                    (allow :action :execution :operation :shell)
                    (deny :action :execution :operation :shell
                          :unless :explicit-approval)
                    (require-approval :action :file-write :scope :workspace))))
         (allow-request '(:action :tool-invoke :resource :web-search))
         (default-request '(:action :tool-invoke :resource :other))
         (shell-request '(:action :execution :operation :shell))
         (shell-approved '(:action :execution :operation :shell
                           :approvals (:explicit-approval)))
         (approval-request '(:action :file-write :scope :workspace)))
    (let ((decision (ailh-dsl:policy-definition-evaluate policy allow-request)))
      (is (eq :allow (getf decision :decision)))
      (is (not (getf decision :approval-required-p))))
    (is (eq :deny (getf (ailh-dsl:policy-definition-evaluate policy default-request)
                        :decision)))
    (is (eq :deny (getf (ailh-dsl:policy-definition-evaluate policy shell-request)
                        :decision)))
    (let ((decision (ailh-dsl:policy-definition-evaluate policy approval-request)))
      (is (eq :require-approval (getf decision :decision)))
      (is (eq t (getf decision :approval-required-p))))
    (let ((condition (rfc0014-error-of-type
                      'ailh-dsl:dsl-syntax-error
                      (lambda ()
                        (macroexpand '(ailh-dsl:define-policy rfc14-bad-decision
                                       (:default :maybe)))))))
      (is (typep condition 'ailh-dsl:dsl-syntax-error)))
    (let* ((security-policy (ailh-dsl:policy-definition-security-policy policy))
           (manager (ailh-security:make-security-manager
                     :policies (list security-policy)))
           (request (ailh-security:make-security-request
                     :principal (ailh-security:make-security-principal :id :agent-1)
                     :action :tool-invoke
                     :resource :web-search))
           (decision (ailh-security:evaluate-policy manager request)))
      (is (typep security-policy 'ailh-security:security-policy))
      (is (= 5 (ailh-security:security-policy-priority security-policy)))
      (is (eq :allow (ailh-security:policy-decision-decision decision))))
    (let* ((security-policy (ailh-dsl:policy-definition-security-policy policy))
           (manager (ailh-security:make-security-manager
                     :policies (list security-policy)))
           (pipeline (ailh-security:make-security-decision-pipeline
                      :security-manager manager
                      :approval-policy :never))
           (denied-request (ailh-security:make-security-request
                            :principal (ailh-security:make-security-principal
                                        :id :agent-1)
                            :action :execution
                            :resource :shell
                            :context '(:operation :shell)))
           (result (ailh-security:authorize-security-request
                    pipeline denied-request)))
      (is (ailh-security:security-decision-result-denied-p result)))
    ;; A deny rule always wins over an allow rule for the same request.
    (let ((conflict (ailh-dsl:define-policy rfc14-conflict-policy
                      (:rules
                       (allow :action :x)
                       (deny :action :x)))))
      (is (eq :deny
              (getf (ailh-dsl:policy-definition-evaluate conflict '(:action :x))
                    :decision))))
    ;; Unless semantics: an explicit approval suppresses the deny rule.
    (let ((approved-shell (getf (ailh-dsl:policy-definition-evaluate
                                 policy shell-approved)
                                :decision)))
      (is (not (eq :deny approved-shell))))))

(test rfc0014-security-boundaries
  (let ((condition (rfc0014-error-of-type
                    'ailh-dsl:dsl-validation-error
                    (lambda ()
                      (ailh-dsl:make-definition
                       :kind :model :id 'rfc14-secret-model :version "1.0.0"
                       :content '(:provider mock :model "mock-1")
                       :metadata '(:api-key "secret"))))))
    (is (typep condition 'ailh-dsl:dsl-validation-error)))
  (let ((execution (ailh-dsl:define-execution-profile rfc14-isolated
                    (:isolation-level :in-process)
                    (:allowed-operations :read))))
    (is (eq :l0 (ailh-dsl:execution-profile-definition-isolation-level execution)))
    (let ((domain (ailh-dsl:definition-domain-object execution)))
      (is (typep domain 'ailh-execution-core:execution-profile))
      (is (eq :l0 (ailh-execution-core:execution-profile-isolation-level domain)))))
  (is (not (getf (ailh-dsl:validate-definition-form
                  '(ailh-dsl:define-execution-profile rfc14-unknown-level
                     (:isolation-level :definitely-not-a-level)))
                 :valid-p))))

(test rfc0014-restarts-and-error-recovery
  (let* ((registry (ailh-dsl:make-dsl-registry))
         (v1 (ailh-dsl:define-tool rfc14-restart-tool
               (:version "1.0.0")
               (:input-schema (:object))))
         (broken (ailh-dsl:define-agent rfc14-restart-broken
                   (:version "1.0.0")
                   (:requires (:model rfc14-missing-model)))))
    (ailh-dsl:register-definition registry v1)
    (ailh-dsl:activate-definition registry v1)
    (is (null (handler-bind
                  ((ailh-dsl:definition-dependency-missing
                     (lambda (condition)
                       (declare (ignore condition))
                       (invoke-restart 'ailh-dsl:abort-definition))))
                (ailh-dsl:activate-definition registry broken))))
    (is (string= "1.0.0"
                 (ailh-dsl:definition-version
                  (ailh-dsl:find-definition registry 'rfc14-restart-tool
                                            :kind :tool))))
    (is (null (handler-bind
                  ((ailh-dsl:definition-dependency-missing
                     (lambda (condition)
                       (declare (ignore condition))
                       (invoke-restart 'ailh-dsl:defer-activation))))
                (ailh-dsl:activate-definition registry broken))))
    (is (string= "1.0.0"
                 (ailh-dsl:definition-version
                  (handler-bind
                      ((ailh-dsl:definition-dependency-missing
                         (lambda (condition)
                           (declare (ignore condition))
                           (invoke-restart
                            'ailh-dsl:restore-previous-version))))
                    (ailh-dsl:activate-definition registry broken)))))
    (let ((expansion (handler-bind
                         ((ailh-dsl:dsl-syntax-error
                            (lambda (condition)
                              (declare (ignore condition))
                              (invoke-restart 'ailh-dsl:abort-definition))))
                       (ailh-dsl:macroexpand-definition
                        '(ailh-dsl:define-agent rfc14-restart-bad (:bogus 1))))))
      (is (not (ailh-dsl:definition-expansion-valid-p expansion))))
    (is (null (handler-bind
                  ((ailh-dsl:dsl-compilation-error
                     (lambda (condition)
                       (declare (ignore condition))
                       (invoke-restart 'ailh-dsl:abort-definition))))
                (ailh-dsl:compile-definition registry broken))))))
