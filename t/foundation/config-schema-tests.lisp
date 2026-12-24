(in-package #:ailh-tests)

(in-suite :ailh-configuration)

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
                      :runtime :runtime-context :time-context :provider :model-capability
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
      (is (= 1048576 (getf web-defaults :max-bytes)))
      (is (= 20 (getf web-defaults :max-pdf-pages)))
      (is (eq :none (getf web-defaults :search-backend))))
    (let ((time-defaults (config-effective-values registry :time-context nil)))
      (is (eq t (getf time-defaults :enabled)))
      (is (equal '(:utc :us-eastern) (getf time-defaults :timezones)))
      (is (eq t (getf time-defaults :market-session-p))))))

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
        (is (= 32768 (getf context-field :default)))))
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
      (is (= 1048576 (getf effective-web :max-bytes)))
      (is (= 20 (getf effective-web :max-pdf-pages))))))

(test r505-config-layer-resolution-merge-and-error-attribution
  (let ((registry (make-config-schema-registry)))
    (register-config-domain
     registry :base
     :fields
     (list (list :key :enabled :type :boolean :default t)
           (list :key :count :type :integer :minimum 1 :maximum 5 :default 2)
           (list :key :mode :type :enum :choices '(:a :b) :normalizer :keyword
                 :default :a)
           (list :key :nested :type :plist :merge-policy :deep-merge
                 :allow-nil t)))
    (let* ((low (ailh-config:make-config-layer
                 :low '(:count 3 :mode "b" :nested (:a 1))
                 :priority 0 :source "base"))
           (mid (ailh-config:make-config-layer
                 :mid '(:nested (:b 2))
                 :priority 5 :source "profile.sexp"))
           (high (ailh-config:make-config-layer
                  :high '(:count 4)
                  :priority 10 :source "patch.sexp"))
           (layers (list high mid low)))
      (multiple-value-bind (effective normalized)
          (ailh-config:resolve-config-layers
           registry :base layers
           :error-function
           (lambda (control &rest arguments)
             (error 'invalid-configuration
                    :reason (apply #'format nil control arguments)))
           :include-defaults t)
        (is (eq t (getf effective :enabled)))
        (is (= 4 (getf effective :count)))
        (is (eq :b (getf effective :mode)))
        (is (= 1 (getf (getf effective :nested) :a)))
        (is (= 2 (getf (getf effective :nested) :b)))
        (is (equal '(:low :mid :high)
                   (mapcar #'ailh-config:config-layer-name normalized)))))
    (let ((broken (ailh-config:make-config-layer
                   :broken '(:count 99)
                   :priority 1 :source "patch.sexp")))
      (handler-case
          (progn
            (ailh-config:resolve-config-layers
             registry :base (list broken))
            (is nil "Expected layer validation to fail."))
        (invalid-configuration (condition)
          (is (eq :broken (ailh-config:invalid-configuration-layer condition)))
          (is (eq :count (ailh-config:invalid-configuration-key condition)))
          (is (string= "patch.sexp"
                       (ailh-config:invalid-configuration-source condition)))
          (is (search "layer :BROKEN" (ailh-config:invalid-configuration-reason condition)))
          (is (search "source patch.sexp" (ailh-config:invalid-configuration-reason condition))))))))

(test r505-safe-config-reader-and-normalization-helpers
  (is (ailh-config:config-plist-key-p '(:a 1 :b 2) :b))
  (is (not (ailh-config:config-plist-key-p '(:a 1) :b)))
  (is (ailh-config:config-proper-list-p '(1 2 3)))
  (is (not (ailh-config:config-proper-list-p '(1 . 2))))
  (is (ailh-config:config-proper-plist-p '(:a 1)))
  (is (not (ailh-config:config-proper-plist-p '(:a))))
  (is (eq t (ailh-config:config-normalize-boolean t :description "Flag")))
  (signals invalid-configuration
    (ailh-config:config-normalize-boolean :yes :description "Flag"))
  (is (equal #P"/tmp/example"
             (ailh-config:config-resolve-pathname "example" #P"/tmp/")))
  (is (ailh-config:config-safe-value-p '(:a (1 "x" :b))))
  (is (not (ailh-config:config-safe-value-p '(:a #'identity))))
  (session-with-temp-dir (directory)
    (let ((valid (merge-pathnames "valid.sexp" directory))
          (unsafe (merge-pathnames "unsafe.sexp" directory))
          (trailing (merge-pathnames "trailing.sexp" directory)))
      (with-open-file (stream valid :direction :output :if-exists :supersede
                                :external-format :utf-8)
        (write-string "(:id \"ok\" :max-turns 3)" stream))
      (with-open-file (stream unsafe :direction :output :if-exists :supersede
                                :external-format :utf-8)
        (write-string "(:id #.(error \"boom\"))" stream))
      (with-open-file (stream trailing :direction :output :if-exists :supersede
                                :external-format :utf-8)
        (write-string "(:id \"x\") (:id \"y\")" stream))
      (is (equal '(:id "ok" :max-turns 3)
                 (ailh-config:read-safe-config-sexp-file valid)))
      (signals invalid-configuration
        (ailh-config:read-safe-config-sexp-file unsafe))
      (signals invalid-configuration
        (ailh-config:read-safe-config-sexp-file trailing)))))

(test config-ownership-single-layer-resolution-and-defaults
  (let ((registry (ailh-config:make-config-schema-registry)))
    (ailh-config:register-config-domain
     registry :app-demo
     :fields
     (list (list :key :name :type :string :required-p t)
           (list :key :port :type :integer :default 8080)
           (list :key :debug :type :boolean :default nil)
           (list :key :mode :type :enum :choices '(:fast :safe)
                 :normalizer :keyword :default :safe)))
    (let* ((local (ailh-config:make-config-layer
                   :local '(:name "local" :port 9000)
                   :priority 40 :source "local"))
           (profile (ailh-config:make-config-layer
                     :profile '(:name "profile" :port 2000)
                     :priority 20 :source "profile.sexp"))
           (defaults (ailh-config:make-config-layer
                      :defaults '(:name "defaults" :port 1 :mode :fast)
                      :priority 0 :source "shipped"))
           (bundle (ailh-config:make-config-layer
                    :bundle '(:name "bundle" :port 500)
                    :priority 10 :source "bundle"))
           (project (ailh-config:make-config-layer
                     :project '(:name "project" :port 3000)
                     :priority 30 :source "project")))
      (multiple-value-bind (effective normalized)
          (ailh-config:resolve-config-layers
           registry :app-demo (list local profile defaults bundle project)
           :include-defaults t)
        (is (equal '(:defaults :bundle :profile :project :local)
                   (mapcar #'ailh-config:config-layer-name normalized)))
        (is (string= "local" (getf effective :name)))
        (is (= 9000 (getf effective :port)))
        (is (null (getf effective :debug)))
        (is (eq :fast (getf effective :mode)))
        (is (= 30 (ailh-config:config-layer-priority
                   (find :project normalized
                         :key #'ailh-config:config-layer-name)))
            "normalized layers preserve priority metadata")
        (let ((values (ailh-config:config-layer-values local)))
          (setf (getf values :port) 1)
          (is (= 9000 (getf (ailh-config:config-layer-values local) :port)))
          (is (equal '(:defaults :bundle :profile :project :local)
                     (mapcar #'ailh-config:config-layer-name normalized)))))
      (signals invalid-configuration
        (ailh-config:resolve-config-layers
         registry :app-demo
         (list (ailh-config:make-config-layer
                :missing-name '(:port 500)
                :priority 0 :source "missing-name"))))
      (signals invalid-configuration
        (ailh-config:resolve-config-layers
         registry :app-demo
         (list (ailh-config:make-config-layer
                :project '(:name "abc" :unknown 1)
                :priority 30 :source "bad.sexp"))))
      (signals invalid-configuration
        (ailh-config:resolve-config-layers
         registry :app-demo
         (list (ailh-config:make-config-layer
                :project '(:name "abc" :port "not-an-integer")
                :priority 30 :source "bad.sexp"))))
      (let ((effective (ailh-config:config-effective-values
                        registry :app-demo '(:name "only"))))
        (is (= 8080 (getf effective :port)))
        (is (null (getf effective :debug)))
        (is (eq :safe (getf effective :mode)))))))
