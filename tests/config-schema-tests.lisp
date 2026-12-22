(in-package #:lisp-harness.tests)

(in-suite :lisp-harness.configuration)

(test config-schema-registry-registration-validation-and-dumps
  (let ((registry (make-config-schema-registry)))
    (register-config-domain
     registry :base
     :description "Base test domain."
     :fields
     (list (list :key :enabled :type :boolean :default t
                 :description "Enable feature.")
           (list :key :count :type :integer :minimum 1 :maximum 5 :default 2)
           (list :key :mode :type :enum :choices '(:a :b) :normalizer :keyword
                 :default :a)
           (list :key :domains :type :list :normalizer :domain-list :default '())))
    (register-config-domain
     registry :child
     :extends '(:base)
     :fields
     (list (list :key :extra :type :string :allow-nil t)
           (list :key :patch :type :list :control-p t :allow-nil t)))
    (is (equal '(:extra :patch :enabled :count :mode :domains)
               (config-domain-keys (config-schema-domain registry :child)
                                   :registry registry)))
    (multiple-value-bind (value supplied-p)
        (config-default-value registry :base :enabled)
      (is (eq t value))
      (is (eq t supplied-p)))
    (let ((normalized
            (validate-config-plist
             registry :child
             (list :extra "value"
                   :count 3
                   :mode "b"
                   :domains '("Example.TEST" ".example.test" "other.test")))))
      (is (equal "value" (getf normalized :extra)))
      (is (= 3 (getf normalized :count)))
      (is (eq :b (getf normalized :mode)))
      (is (equal '("example.test" "other.test")
                 (getf normalized :domains))))
    (let ((effective (config-effective-values registry :child
                                              (list :count 4 :extra "y"))))
      (is (eq t (getf effective :enabled)))
      (is (= 4 (getf effective :count)))
      (is (eq :a (getf effective :mode)))
      (is (null (getf effective :domains)))
      (is (equal "y" (getf effective :extra))))
    (let ((include-defaults
            (normalize-config-plist registry :child (list :extra "x")
                                    :include-defaults t)))
      (is (eq t (getf include-defaults :enabled)))
      (is (= 2 (getf include-defaults :count)))
      (is (eq :a (getf include-defaults :mode))))
    (signals invalid-configuration
      (validate-config-plist registry :child '(:unknown 1)))
    (signals invalid-configuration
      (validate-config-keys registry :child '(:patch () :patch ())))
    (signals invalid-configuration
      (validate-config-plist registry :child '(:count 9)))
    (signals invalid-configuration
      (validate-config-plist registry :child '(:enabled :yes)))
    (signals invalid-configuration
      (validate-config-plist registry :child '(:mode :unknown)))
    (signals invalid-configuration
      (validate-config-plist registry :child '(:domains ("bad/domain"))))
    (signals invalid-configuration
      (validate-config-plist registry :child '(:patch ())
                             :allow-control-p nil))
    (let ((custom-called nil))
      (signals invalid-management-profile
        (validate-config-plist
         registry :child '(:unknown 1)
         :error-function
         (lambda (control &rest arguments)
           (setf custom-called t)
           (error 'invalid-management-profile
                  :reason (apply #'format nil control arguments)))))
      (is (eq t custom-called)))
    (let* ((dump (config-schema-dump registry :domain :child))
           (field (find :count (getf dump :fields)
                        :key (lambda (entry) (getf entry :key)))))
      (is (eq :child (getf dump :name)))
      (is (equal '(:extra :patch :enabled :count :mode :domains)
                 (getf dump :keys)))
      (is (= 1 (getf field :minimum)))
      (is (= 5 (getf field :maximum)))
      (is (not (null (getf (config-schema-dump registry) :domains)))))))

(test config-default-registry-covers-runtime-subsystems
  (let* ((registry (default-config-schema-registry))
         (domains (config-schema-domain-names registry)))
    (dolist (domain '(:profile :profile-management :profile-control
                      :runtime :runtime-context :provider :model-capability
                      :model-route :model-route-target :web :terminal :run-code
                      :run-code-language :worktree :attachment :mcp-server
                      :mcp-authorization :lsp-server))
      (is (member domain domains :test #'eq)))
    (is (equal +runtime-profile-keys+
               (config-schema-domain-keys registry :runtime)))
    (is (equal +profile-keys+
               (config-schema-domain-keys registry :profile)))
    (is (equal +management-profile-keys+
               (config-schema-domain-keys registry :profile-management)))
    (is (equal +profile-composition-control-keys+
               (config-schema-domain-keys registry :profile-control)))
    (is (equal +terminal-config-keys+
               (config-schema-domain-keys registry :terminal)))
    (is (equal +run-code-config-keys+
               (config-schema-domain-keys registry :run-code)))
    (is (equal +run-code-language-keys+
               (config-schema-domain-keys registry :run-code-language)))
    (is (equal +worktree-config-keys+
               (config-schema-domain-keys registry :worktree)))
    (is (member :authorization
                (config-schema-domain-keys registry :mcp-server)))
    (is (member :attachment-max-image-bytes
                (config-schema-domain-keys registry :runtime)))
    (is (= +attachment-max-files+
           (multiple-value-bind (value supplied-p)
               (config-default-value registry :attachment :attachment-max-files)
             (is (eq t supplied-p))
             value)))
    (is (= +attachment-max-image-bytes+
           (multiple-value-bind (value supplied-p)
               (config-default-value registry :attachment :attachment-max-image-bytes)
             (is (eq t supplied-p))
             value)))
    (let ((web-defaults (config-effective-values registry :web nil)))
      (is (eq t (getf web-defaults :enabled)))
      (is (= 3 (getf web-defaults :max-redirects)))
      (is (= 65536 (getf web-defaults :max-bytes)))
      (is (eq :none (getf web-defaults :search-backend))))))

(test config-schema-drives-profile-runtime-and-subsystem-validation
  (let ((registry (default-config-schema-registry)))
    (let* ((schema (profile-config-schema)))
      (is (= (config-schema-version) (getf schema :schema-version)))
      (is (member :runtime (getf schema :domains)))
      (is (not (null (getf schema :profile))))
      (is (not (null (getf schema :runtime)))))
    (let ((runtime-schema (runtime-config-schema)))
      (is (find :workspace-root (getf runtime-schema :top-level)
                :key (lambda (entry) (getf entry :key))))
      (is (find :context-window (getf runtime-schema :context)
                :key (lambda (entry) (getf entry :key))))
      (is (find :attachment-max-image-bytes
                (getf runtime-schema :attachment)
                :key (lambda (entry) (getf entry :key))))
      (let ((context-field
              (find :context-window (getf runtime-schema :context)
                    :key (lambda (entry) (getf entry :key)))))
        (is (= 8192 (getf context-field :default)))))
    (signals invalid-management-profile
      (validate-profile-plist '(:unknown 1)))
    (signals invalid-runtime-config
      (runtime-config-from-profile-plist '(:web (:unknown 1))))
    (signals invalid-runtime-config
      (runtime-config-from-profile-plist '(:web (:max-redirects 99))))
    (signals invalid-runtime-config
      (runtime-config-from-profile-plist '(:terminal (:max-sessions 0))))
    (signals invalid-runtime-config
      (runtime-config-from-profile-plist '(:worktrees (:directory "../outside"))))
    (signals invalid-runtime-config
      (runtime-config-from-profile-plist '(:context (:context-window 0))))
    (signals invalid-execution-config (make-terminal-config :max-sessions 0))
    (signals invalid-execution-config (make-terminal-config :default-mode :bogus))
    (signals invalid-execution-config (make-worktree-config :directory "../outside"))
    (signals invalid-execution-config
      (make-run-code-config :languages (list (list :name :broken :executable "/missing"
                                                  :arguments '("{script}") :extension "sh"))))
    (signals builtin-tool-error
      (make-web-config :allowed-domains '("bad/domain")))
    (signals builtin-tool-error
      (make-web-config :search-backend :tavily))
    (signals invalid-provider-config
      (make-provider-from-config '(:kind :deepseek :unknown 1)))
    (signals invalid-provider-config
      (make-provider-from-config '(:kind :openai-compatible :id :p :model "m"
                                   :model-capabilities
                                   (list (list :model "m" :unknown 1)))))
    (signals invalid-integration-config
      (make-mcp-authorization-provider '(:token-env "MCP_TOKEN")))
    (signals invalid-integration-config
      (make-mcp-server-config :id :mock :transport :http :url "http://127.0.0.1:9/mcp"
                              :sampling-policy :bogus))
    (signals invalid-attachment (make-attachment-store :max-files 0))
    ;; Domain normalizers still apply through the shared registry.
    (let ((web (make-web-config :allowed-domains '("Example.TEST" ".example.test")
                               :search-backend "tavily"
                               :search-endpoint "https://api.example.test/search"
                               :search-api-key-env "SEARCH_KEY")))
      (is (equal '("example.test") (web-config-allowed-domains web)))
      (is (eq :tavily (web-config-search-backend web))))
    (let ((effective-web (config-effective-values registry :web
                                                  '(:enabled nil))))
      (is (null (getf effective-web :enabled)))
      (is (= 65536 (getf effective-web :max-bytes))))))
