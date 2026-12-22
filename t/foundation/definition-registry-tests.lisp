(in-package #:ailh-tests)

(in-suite :ailh-definition-registry)

(defun dr-test-descriptor (&rest overrides)
  (flet ((value (key default)
           (if (member key overrides :test #'eq)
               (getf overrides key)
               default)))
    (make-definition-descriptor
     :id (value :id :sample)
     :kind (value :kind :tool)
     :version (value :version "1.0.0")
     :schema (value :schema :sample-v1)
     :source (value :source :builtin)
     :owner (value :owner :tests)
     :status (value :status :active)
     :lifecycle (getf overrides :lifecycle)
     :metadata (value :metadata nil)
     :content (value :content (list :value "one"))
     :content-hash (getf overrides :content-hash))))

(test definition-descriptor-validation-and-canonicalization
  (let* ((descriptor (dr-test-descriptor
                      :metadata (list :note "one")
                      :content (list :instructions "be helpful")))
         (same (dr-test-descriptor
                :metadata (list :note "one")
                :content (list :instructions "be helpful")))
         (changed (dr-test-descriptor
                   :metadata (list :note "one")
                   :content (list :instructions "be brief"))))
    (is (definition-descriptor-p descriptor))
    (is (eq :sample (definition-descriptor-id descriptor)))
    (is (eq :tool (definition-descriptor-kind descriptor)))
    (is (string= "1.0.0" (definition-descriptor-version descriptor)))
    (is (eq :sample-v1 (definition-descriptor-schema descriptor)))
    (is (eq :builtin (definition-descriptor-source descriptor)))
    (is (eq :tests (definition-descriptor-owner descriptor)))
    (is (eq :active (definition-descriptor-status descriptor)))
    (is (equal '(:active) (definition-descriptor-lifecycle descriptor)))
    (is (equal '(:note "one") (definition-descriptor-metadata descriptor)))
    (is (equal '(:instructions "be helpful")
               (definition-descriptor-content descriptor)))
    (is (definition-descriptor-valid-p descriptor))
    (is (string= (definition-descriptor-content-hash descriptor)
                 (definition-digest
                  (definition-descriptor-canonical-data descriptor))))
    (is (string= (definition-descriptor-content-hash descriptor)
                 (definition-descriptor-content-hash same)))
    (is (not (string= (definition-descriptor-content-hash descriptor)
                      (definition-descriptor-content-hash changed))))
    (let ((canonical (definition-descriptor-canonical-data descriptor)))
      (is (not (member :status canonical)))
      (is (not (member :lifecycle canonical)))
      (is (not (member :content-hash canonical))))
    (let* ((data (definition-descriptor-data descriptor))
           (restored (definition-descriptor-from-data data)))
      (is (string= (definition-descriptor-content-hash descriptor)
                   (definition-descriptor-content-hash restored)))
      (is (eq :active (definition-descriptor-status restored)))
      (is (equal '(:active) (definition-descriptor-lifecycle restored))))
    (let ((metadata (definition-descriptor-metadata descriptor))
          (content (definition-descriptor-content descriptor)))
      (setf (getf metadata :note) "mutated")
      (setf (car content) :mutated)
      (is (equal '(:note "one") (definition-descriptor-metadata descriptor)))
      (is (equal '(:instructions "be helpful")
                 (definition-descriptor-content descriptor))))
    (signals invalid-definition-descriptor (dr-test-descriptor :id nil))
    (signals invalid-definition-descriptor (dr-test-descriptor :kind "tool"))
    (signals invalid-definition-descriptor (dr-test-descriptor :version "1..0"))
    (signals invalid-definition-descriptor (dr-test-descriptor :schema 42))
    (signals invalid-definition-descriptor (dr-test-descriptor :source 42))
    (signals invalid-definition-descriptor (dr-test-descriptor :owner nil))
    (signals invalid-definition-descriptor (dr-test-descriptor :status :unknown))
    (signals invalid-definition-descriptor
      (dr-test-descriptor :status :active :lifecycle '(:draft)))
    (signals invalid-definition-descriptor
      (dr-test-descriptor :metadata '(:odd)))
    (signals invalid-definition-descriptor
      (dr-test-descriptor :metadata (list :fn #'identity)))
    (signals invalid-definition-descriptor
      (dr-test-descriptor :content (list :fn #'identity)))
    (signals invalid-definition-descriptor
      (dr-test-descriptor :content-hash "BOGUS"))))

(test definition-lifecycle-status-transitions
  (is (valid-definition-id-p :sample))
  (is (valid-definition-id-p "sample"))
  (is (not (valid-definition-id-p nil)))
  (is (valid-definition-version-p "1.2.3"))
  (is (not (valid-definition-version-p "1.2")))
  (is (not (valid-definition-version-p "1..2")))
  (is (not (valid-definition-version-p :one)))
  (is (definition-status-p :active))
  (is (not (definition-status-p :bogus)))
  (is (definition-terminal-status-p :retired))
  (is (not (definition-terminal-status-p :active)))
  (is (definition-transition-allowed-p :draft :expanded))
  (is (definition-transition-allowed-p :active :deprecated))
  (is (not (definition-transition-allowed-p :retired :active)))
  (let* ((draft (dr-test-descriptor :status :draft))
         (expanded (definition-descriptor-with-status draft :expanded))
         (validated (definition-descriptor-with-status expanded :validated))
         (compiled (definition-descriptor-with-status validated :compiled))
         (registered (definition-descriptor-with-status compiled :registered))
         (active (definition-descriptor-with-status registered :active)))
    (is (eq draft (definition-descriptor-with-status draft :draft)))
    (is (eq :active (definition-descriptor-status active)))
    (is (equal '(:draft :expanded :validated :compiled :registered :active)
               (definition-descriptor-lifecycle active)))
    (is (string= (definition-descriptor-content-hash draft)
                 (definition-descriptor-content-hash active)))
    (is (definition-descriptor-valid-p active))
    (signals invalid-definition-descriptor
      (definition-descriptor-with-status active :bogus))
    (signals invalid-definition-transition
      (definition-descriptor-with-status active :draft))
    (let* ((disabled (definition-descriptor-with-status active :disabled))
           (retired (definition-descriptor-with-status disabled :retired)))
      (is (equal '(:draft :expanded :validated :compiled :registered :active
                   :disabled :retired)
                 (definition-descriptor-lifecycle retired)))
      (signals invalid-definition-transition
        (definition-descriptor-with-status retired :active)))
    (let ((deprecated (definition-descriptor-with-status active :deprecated)))
      (is (equal '(:draft :expanded :validated :compiled :registered :active
                   :deprecated)
                 (definition-descriptor-lifecycle deprecated)))
      (signals invalid-definition-transition
        (definition-descriptor-with-status deprecated :active)))))

(test definition-registry-versioning-duplicate-and-lifecycle
  (let* ((registry (make-definition-registry))
         (v1 (dr-test-descriptor :id :echo :kind :tool :version "1.0.0"))
         (v1-same (dr-test-descriptor :id :echo :kind :tool :version "1.0.0"))
         (v1-conflict (dr-test-descriptor
                       :id :echo :kind :tool :version "1.0.0"
                       :content (list :value "two")))
         (v2 (dr-test-descriptor :id :echo :kind :tool :version "1.2.0"))
         (v3 (dr-test-descriptor :id :echo :kind :tool :version "1.10.0")))
    (is (eq v1 (definition-registry-register registry v1)))
    (is (eq v1 (definition-registry-register registry v1-same)))
    (is (= 1 (definition-registry-count registry)))
    (handler-case
        (progn
          (definition-registry-register registry v1-conflict)
          (fail "Expected DUPLICATE-DEFINITION."))
      (duplicate-definition (condition)
        (is (eq :tool (duplicate-definition-kind condition)))
        (is (eq :echo (duplicate-definition-id condition)))
        (is (string= "1.0.0" (duplicate-definition-version condition)))
        (is (string= (definition-descriptor-content-hash v1)
                     (duplicate-definition-existing-content-hash condition)))
        (is (string= (definition-descriptor-content-hash v1-conflict)
                     (duplicate-definition-content-hash condition)))))
    (definition-registry-register registry v2)
    (definition-registry-register registry v3)
    (is (= 3 (definition-registry-count registry)))
    (is (= 3 (definition-registry-count registry :kind :tool :id :echo)))
    (is (equal '(:echo) (definition-registry-ids registry)))
    (is (equal '(:echo) (definition-registry-ids registry :kind :tool)))
    (is (null (definition-registry-ids registry :kind :agent)))
    (is (equal '("1.0.0" "1.2.0" "1.10.0")
               (definition-registry-versions registry :tool :echo)))
    (is (eq v3 (definition-registry-find registry :tool :echo)))
    (is (eq v2 (definition-registry-find registry :tool :echo :version "1.2.0")))
    (is (eq v1 (definition-registry-find registry :tool :echo :version "1.0.0")))
    (is (null (definition-registry-find registry :tool :echo :version "0.9.0")))
    (is (null (definition-registry-find registry :tool :missing)))
    (is (equal (list v1 v2 v3)
               (definition-registry-list registry :kind :tool :id :echo)))
    (is (equal (list v1 v2 v3) (definition-registry-list registry :kind :tool)))
    (is (equal (list v1 v2 v3) (definition-registry-list registry :id :echo)))
    (is (equal (list v1 v2 v3)
               (definition-registry-list registry :status :active)))
    (is (= 3 (length (definition-registry-dump registry))))
    (let ((updated (definition-registry-set-status registry v3 :deprecated)))
      (is (eq :deprecated (definition-descriptor-status updated)))
      (is (equal '(:active :deprecated)
                 (definition-descriptor-lifecycle updated)))
      (is (eq updated (definition-registry-find registry :tool :echo)))
      (is (equal (list v1 v2)
                 (definition-registry-list registry :status :active
                                           :id :echo :kind :tool)))
      (is (= 1 (length (definition-registry-list registry :status :deprecated)))))
    (signals unknown-definition
      (definition-registry-set-status
       registry
       (dr-test-descriptor :id :missing :kind :tool :version "1.0.0")
       :deprecated))
    (let* ((updated (definition-registry-find registry :tool :echo))
           (retired (definition-registry-set-status registry updated :retired)))
      (is (eq :retired (definition-descriptor-status retired)))
      (signals invalid-definition-transition
        (definition-registry-set-status registry retired :disabled)))
    (let ((removed (definition-registry-unregister registry :tool :echo
                                                   :version "1.2.0")))
      (is (= 1 (length removed)))
      (is (eq v2 (first removed)))
      (is (equal '("1.0.0" "1.10.0")
                 (definition-registry-versions registry :tool :echo))))
    (let ((removed (definition-registry-unregister registry :tool :echo)))
      (is (= 2 (length removed)))
      (is (null (definition-registry-find registry :tool :echo)))
      (is (null (definition-registry-ids registry :kind :tool)))
      (is (null (definition-registry-versions registry :tool :echo)))
      (is (= 0 (definition-registry-count registry))))))

(test agent-tool-workflow-policy-and-skill-definitions-adapt
  (let ((agent-descriptor
          (definition-descriptor-of
           (make-agent-definition
            :id :researcher
            :name "Researcher"
            :version "1.2.0"
            :metadata (list :source :profile)))))
    (is (eq :agent (definition-descriptor-kind agent-descriptor)))
    (is (eq :researcher (definition-descriptor-id agent-descriptor)))
    (is (string= "1.2.0" (definition-descriptor-version agent-descriptor)))
    (is (eq :agent-definition-v1 (definition-descriptor-schema agent-descriptor)))
    (is (eq :profile (definition-descriptor-source agent-descriptor)))
    (is (eq :agent-lifecycle (definition-descriptor-owner agent-descriptor)))
    (is (eq :active (definition-descriptor-status agent-descriptor)))
    (is (definition-descriptor-valid-p agent-descriptor)))
  (let ((dispatch-descriptor
          (definition-descriptor-of
           (make-agent-descriptor
            :id :analyst
            :version "1.1.0"
            :metadata (list :source :registry)))))
    (is (eq :agent (definition-descriptor-kind dispatch-descriptor)))
    (is (eq :analyst (definition-descriptor-id dispatch-descriptor)))
    (is (string= "1.1.0" (definition-descriptor-version dispatch-descriptor)))
    (is (eq :agent-descriptor-v1 (definition-descriptor-schema dispatch-descriptor)))
    (is (eq :registry (definition-descriptor-source dispatch-descriptor)))
    (is (eq :orchestration (definition-descriptor-owner dispatch-descriptor)))
    (is (eq :active (definition-descriptor-status dispatch-descriptor)))
    (is (definition-descriptor-valid-p dispatch-descriptor)))
  (let* ((tool-definition
           (make-tool-definition
            :id :echo
            :description "Echo text."
            :parameters (list (make-tool-parameter
                               :name :text :type 'string :required-p t))))
         (tool-descriptor (definition-descriptor-of tool-definition)))
    (is (eq :tool (definition-descriptor-kind tool-descriptor)))
    (is (eq :echo (definition-descriptor-id tool-descriptor)))
    (is (string= +definition-default-version+
                 (definition-descriptor-version tool-descriptor)))
    (is (eq :tool-definition-v1 (definition-descriptor-schema tool-descriptor)))
    (is (eq :tools (definition-descriptor-owner tool-descriptor)))
    (is (eq :active (definition-descriptor-status tool-descriptor)))
    (is (definition-descriptor-valid-p tool-descriptor))
    (is (string= (definition-descriptor-content-hash tool-descriptor)
                 (definition-descriptor-content-hash
                  (definition-descriptor-of
                   (make-tool-definition
                    :id :echo
                    :description "Echo text."
                    :parameters (list (make-tool-parameter
                                       :name :text :type 'string :required-p t))))))))
  (let* ((workflow
           (make-workflow
            :id :simple
            :steps (list (make-workflow-step :id :one :prompt "Do it"))))
         (workflow-descriptor (definition-descriptor-of workflow)))
    (is (eq :workflow (definition-descriptor-kind workflow-descriptor)))
    (is (eq :simple (definition-descriptor-id workflow-descriptor)))
    (is (eq :workflow-definition-v1
            (definition-descriptor-schema workflow-descriptor)))
    (is (eq :orchestration (definition-descriptor-owner workflow-descriptor)))
    (is (definition-descriptor-valid-p workflow-descriptor)))
  (let* ((versioned
           (make-workflow-version
            :id :graph
            :version "1.3.0"
            :activities (list (make-workflow-activity :id :a :prompt "Do it"))))
         (versioned-descriptor (definition-descriptor-of versioned)))
    (is (eq :workflow (definition-descriptor-kind versioned-descriptor)))
    (is (eq :graph (definition-descriptor-id versioned-descriptor)))
    (is (string= "1.3.0" (definition-descriptor-version versioned-descriptor)))
    (is (eq :workflow-version-v1
            (definition-descriptor-schema versioned-descriptor)))
    (is (definition-descriptor-valid-p versioned-descriptor)))
  (let* ((policy
           (make-security-policy
            :id :allow-read
            :name "Allow read"
            :priority 5
            :enabled-p nil))
         (policy-descriptor (definition-descriptor-of policy))
         (enabled-policy
           (make-security-policy
            :id :allow-write :name "Allow write" :enabled-p t))
         (enabled-descriptor (definition-descriptor-of enabled-policy)))
    (is (eq :policy (definition-descriptor-kind policy-descriptor)))
    (is (eq :allow-read (definition-descriptor-id policy-descriptor)))
    (is (eq :security-policy-v1
            (definition-descriptor-schema policy-descriptor)))
    (is (eq :security (definition-descriptor-owner policy-descriptor)))
    (is (eq :disabled (definition-descriptor-status policy-descriptor)))
    (is (eq :active (definition-descriptor-status enabled-descriptor)))
    (is (definition-descriptor-valid-p policy-descriptor))
    (is (definition-descriptor-valid-p enabled-descriptor)))
  (let* ((skill (make-skill :id :review
                            :description "Review code."
                            :instructions "Review carefully."
                            :keywords '(:code :review)))
         (skill-descriptor (definition-descriptor-of skill)))
    (is (eq :skill (definition-descriptor-kind skill-descriptor)))
    (is (eq :review (definition-descriptor-id skill-descriptor)))
    (is (string= +definition-default-version+
                 (definition-descriptor-version skill-descriptor)))
    (is (eq :skill-v1 (definition-descriptor-schema skill-descriptor)))
    (is (eq :orchestration (definition-descriptor-owner skill-descriptor)))
    (is (eq :active (definition-descriptor-status skill-descriptor)))
    (is (definition-descriptor-valid-p skill-descriptor)))
  (signals invalid-definition-descriptor
    (definition-descriptor-of (list :not-a-definition))))
