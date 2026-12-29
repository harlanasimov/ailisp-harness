(in-package #:ailh-tests)

(in-suite :ailh-tools)

(test rfc0022-tool-model-versions-and-dsl
  (let* ((definition
           (ailh-tools:define-tool web-search
             (:version "1.0.0")
             (:description "Search public web resources")
             (:provider :mcp :server web-search-server)
             (:input-schema web-search-input)
             (:output-schema web-search-output)
             (:side-effects :read-only)
             (:idempotency :idempotent)
             (:timeout "30s")
             (:capabilities (:network :public-web))))
         (versioned
           (ailh-tools:define-tool web-search
             (:version "1.1.0")
             (:description "Updated search")
             (:side-effects :read-only)
             (:capabilities (:network)))))
    (is (eq :web-search (ailh-tools:tool-definition-id definition)))
    (is (string= "1.0.0" (ailh-tools:tool-definition-version definition)))
    (is (eq :mcp (ailh-tools:tool-definition-provider-id definition)))
    (is (eq :read-only (ailh-tools:tool-definition-side-effect-class definition)))
    (is (not (ailh-tools:tool-definition-side-effect-p definition)))
    (is (eq :idempotent (ailh-tools:tool-definition-idempotency definition)))
    (is (= 30 (ailh-tools:tool-definition-timeout definition)))
    (is (equal '(:network :public-web)
               (ailh-tools:tool-definition-required-capabilities definition)))
    (let ((registry (ailh-tools:make-tool-registry
                     :definitions (list definition versioned))))
      (is (eq versioned (ailh-tools:tool-registry-find registry :web-search)))
      (is (eq definition
              (ailh-tools:tool-registry-find registry :web-search
                                             :version "1.0.0")))
      (is (= 2 (length (ailh-tools:tool-registry-versions-for
                        registry :web-search))))
      (is (= 1 (length (ailh-tools:tool-registry-list
                        registry :capability :public-web))))
      (signals ailh-tools:duplicate-tool
        (ailh-tools:tool-registry-register
         registry (make-tool-definition
                   :id :web-search :version "1.0.0")))
      (ailh-tools:tool-registry-remove registry :web-search :version "1.1.0")
      (is (eq definition (ailh-tools:tool-registry-find registry :web-search))))
    (let ((normalized
            (ailh-tools:normalize-tool-definition
             (list :id :echo :version "2.0.0" :description "Echo"
                   :parameters (list (list :name :text :type 'string
                                           :required t))
                   :side-effect-class :read-only))))
      (is (string= "2.0.0" (ailh-tools:tool-definition-version normalized)))
      (is (= 1 (length (ailh-tools:tool-definition-parameters normalized))))
      (is (eq :read-only
              (ailh-tools:tool-definition-side-effect-class normalized))))))

(test rfc0022-tool-provider-binding-and-discovery
  (let* ((definition
           (make-tool-definition
            :id :web-search
            :version "1.0.0"
            :description "Search the web."
            :required-capabilities '(:network)
            :side-effect-class :network
            :security-profile '(:requires-approval-p t
                                :required-permissions (:network-access))
            :tags '(:search)))
         (registry (ailh-tools:make-tool-registry
                    :definitions (list definition)))
         (native
           (ailh-tools:define-tool-provider native-web-provider
             (:type :native)
             (:tools web-search)
             (:capabilities (:network))
             (:health-check nil)))
         (backup
           (ailh-tools:make-tool-provider
            :id :backup-web-provider
            :kind :remote
            :status :available
            :capabilities '(:network)
            :tool-ids '(:web-search)))
         (providers (ailh-tools:make-tool-provider-registry
                     :providers (list native backup))))
    (is (eq :native (ailh-tools:tool-provider-kind native)))
    (is (equal '(:web-search) (ailh-tools:tool-provider-tool-ids native)))
    (is (eq :healthy (ailh-tools:tool-provider-health native)))
    (let ((inspection (ailh-tools:inspect-tool-provider native nil)))
      (is (eq :healthy (getf inspection :health)))
      (is (eq :native (getf inspection :kind))))
    (ailh-tools:tool-provider-bind providers :web-search :native-web-provider
                                   :configuration (list :priority 10))
    (ailh-tools:tool-provider-bind providers :web-search :backup-web-provider
                                   :configuration (list :priority 20))
    (multiple-value-bind (provider binding)
        (ailh-tools:select-tool-provider providers :web-search)
      (is (eq :native-web-provider (ailh-tools:tool-provider-id provider)))
      (is (eq :native-web-provider
              (ailh-tools:tool-binding-provider-id binding))))
    (is (equal '(:native-web-provider :backup-web-provider)
               (mapcar #'ailh-tools:tool-provider-id
                       (ailh-tools:tool-provider-failover-order
                        providers :web-search))))
    (let* ((request (ailh-tools:make-tool-discovery-request
                     :query "search" :capabilities '(:network)))
           (results (ailh-tools:discover-tools registry request providers)))
      (is (= 1 (length results)))
      (let ((result (first results)))
        (is (eq :web-search (ailh-tools:tool-discovery-result-tool-id result)))
        (is (eq :native-web-provider
                (ailh-tools:tool-discovery-result-provider-id result)))
        (is (ailh-tools:tool-discovery-result-available-p result))
        (is (equal '(:network-access)
                   (ailh-tools:tool-discovery-result-required-permissions result)))
        (is (ailh-tools:tool-discovery-result-required-approval-p result))))
    (let ((availability (ailh-tools:check-tool-availability
                         registry :web-search providers)))
      (is (getf availability :available-p))
      (is (eq :native-web-provider (getf availability :provider-id))))
    (ailh-tools:register-tool-provider
     providers (ailh-tools:make-tool-provider
                :id :disabled-provider :status :disabled
                :capabilities '(:network)))
    (is (null (select-tool-provider-or-nil providers :missing)))
    (is (null (nth-value 0 (ailh-tools:select-tool-provider
                            providers :web-search :capabilities '(:missing)))))
    (let ((policy (ailh-tools:define-discovery-policy default-tool-discovery
                    (:sources :native :plugin :mcp)
                    (:ranking :relevance :availability)
                    (:exclude :revoked :disabled)
                    (:max-results 20))))
      (is (= 20 (getf policy :max-results)))
      (is (equal '(:native :plugin :mcp) (getf policy :sources))))))

(defun select-tool-provider-or-nil (providers tool-id)
  (nth-value 0 (ailh-tools:select-tool-provider providers tool-id)))
