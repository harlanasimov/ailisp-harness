(in-package #:ailh-config)

;;; Declarative schema for profile, runtime, provider, web, execution,
;;; attachment, MCP, and LSP configuration domains.

(defun %register-domain (registry name extends fields &optional description)
  (register-config-domain registry name
                          :extends extends
                          :description description
                          :fields fields))

(defun default-config-schema-registry ()
  "Return the canonical configuration schema registry for AILisp Harness."
  (let ((registry (make-config-schema-registry)))
    (labels ((f (key type &rest options)
               (append (list :key key :type type) options)))
      (%register-domain
       registry :runtime-context nil
       (list
        (f :context-window :positive-integer :default 8192
           :description "Model context window in tokens.")
        (f :output-reserve :non-negative-integer :default 0
           :description "Tokens reserved for model output.")
        (f :pressure-threshold :real :minimum 0 :minimum-exclusive-p t :maximum 1
           :default 0.75 :description "Compaction pressure threshold in (0,1].")
        (f :critical-threshold :real :minimum 0 :minimum-exclusive-p t :maximum 1
           :default 0.9 :description "Critical compaction threshold in (0,1].")
        (f :keep-recent-turns :non-negative-integer :default 1
           :description "Recent turns kept during compaction.")
        (f :keep-recent-events :non-negative-integer :default 4
           :description "Recent events kept during compaction.")
        (f :prune-tool-results :boolean :default t
           :description "Whether old tool results are pruned.")
        (f :keep-recent-tool-results :non-negative-integer :default 2
           :description "Recent tool results kept during pruning.")
        (f :max-summary-chars :positive-integer :default 4000
           :description "Maximum summary length in characters.")
        (f :spill-max-inline-bytes :positive-integer :default 2048
           :description "Inline tool-output bound before spilling.")
        (f :spill-preview-bytes :non-negative-integer :default 256
           :description "Preview size for spilled artifacts.")
        (f :spill-enabled :boolean :default t
           :description "Whether large tool output spills to artifacts.")
        (f :artifact-directory :path :allow-nil t :default nil
           :description "Artifact spill directory, or NIL for memory."))
       "Context governance, compaction, spill, and artifact configuration.")

      (%register-domain
       registry :web nil
       (list
        (f :enabled :boolean :default t :description "Enable web tools.")
        (f :allowed-domains :list :element-type :string :normalizer :domain-list
           :default '() :description "Allowed web domains; empty allows all non-denied.")
        (f :denied-domains :list :element-type :string :normalizer :domain-list
           :default '() :description "Denied web domains.")
        (f :max-redirects :integer :minimum 0 :maximum 10 :default 3
           :description "Maximum redirects followed by web_fetch.")
        (f :max-bytes :integer :minimum 1 :maximum 10485760 :default 65536
           :description "Response byte bound for web_fetch.")
        (f :timeout :real :minimum 0 :minimum-exclusive-p t :maximum 300
           :default 15 :description "Web request timeout in seconds.")
        (f :search-backend :enum :choices '(:none :tavily) :normalizer :keyword
           :default :none :description "Web search backend.")
        (f :search-endpoint :string :normalizer :http-url :allow-nil t :default nil
           :description "HTTP(S) search endpoint URL.")
        (f :search-api-key-env :string :normalizer :env-var-name :allow-nil t
           :default nil :secret-reference-p t
           :description "Environment variable holding the search API key.")
        (f :allow-private-network-p :boolean :default nil
           :description "Allow private/loopback network hosts."))
       "Web fetch/search policy, bounds, and backend configuration.")

      (%register-domain
       registry :terminal nil
       (list
        (f :enabled :boolean :default t)
        (f :max-sessions :integer :minimum 1 :maximum 64 :default 4)
        (f :max-buffer-bytes :integer :minimum 1024 :maximum 16777216
           :default (* 256 1024))
        (f :max-output-bytes :integer :minimum 1 :maximum 2097152 :default 65536)
        (f :default-timeout :real :minimum 0 :minimum-exclusive-p t :maximum 300
           :default 2.0)
        (f :default-mode :enum :choices '(:auto :pty :pipe) :normalizer :keyword
           :default :auto)
        (f :shell :path :allow-nil t :default nil))
       "Persistent terminal/PTY session configuration.")

      (%register-domain
       registry :run-code-language nil
       (list
        (f :name :keyword :normalizer :keyword :required-p t)
        (f :executable :path :required-p t)
        (f :arguments :string-list :default '("{script}"))
        (f :extension :string :default "txt"))
       "One external run_code language definition.")

      (%register-domain
       registry :run-code nil
       (list
        (f :enabled :boolean :default t)
        (f :max-source-bytes :integer :minimum 1 :maximum 1048576 :default 65536)
        (f :timeout :real :minimum 0 :minimum-exclusive-p t :maximum 3600
           :default 30)
        (f :max-output-bytes :integer :minimum 1 :maximum 4194304 :default 65536)
        (f :default-language :keyword :normalizer :keyword :default :shell)
        (f :languages :list :item-domain :run-code-language :allow-nil t))
       "Sandboxed run_code language allowlist and limits.")

      (%register-domain
       registry :worktree nil
       (list
        (f :enabled :boolean :default t)
        (f :directory :string :normalizer :safe-relative-directory
           :default ".ailisp-harness/worktrees")
        (f :max-worktrees :integer :minimum 1 :maximum 64 :default 8)
        (f :git-executable :path :allow-nil t :default nil))
       "Git worktree directory, limits, and executable configuration.")

      (%register-domain
       registry :attachment nil
       (list
        (f :attachment-directory :path :allow-nil t :default nil
           :description "File-backed local attachment store directory; NIL is memory.")
        (f :attachment-max-files :positive-integer :default 8
           :description "Maximum retained multimodal attachments.")
        (f :attachment-max-image-bytes :positive-integer :default (* 2 1024 1024)
           :description "Per-image attachment byte bound.")
        (f :attachment-max-file-bytes :positive-integer :default (* 1024 1024)
           :description "Per-file attachment byte bound.")
        (f :attachment-max-total-bytes :positive-integer :default (* 4 1024 1024)
           :description "Total attachment store byte bound."))
       "Multimodal attachment store directory and byte/count bounds.")

      (%register-domain
       registry :mcp-authorization nil
       (list
        (f :type :enum :choices '(:bearer :oauth-client-credentials :oauth-refresh)
           :normalizer :keyword :required-p t)
        (f :token-env :string :allow-nil t :secret-reference-p t)
        (f :token-url :string :normalizer :http-url :allow-nil t)
        (f :client-id :string :allow-nil t)
        (f :client-secret-env :string :allow-nil t :secret-reference-p t)
        (f :refresh-token-env :string :allow-nil t :secret-reference-p t)
        (f :scope :string :allow-nil t)
        (f :audience :string :allow-nil t)
        (f :client-auth-method :enum :choices '(:body :basic) :normalizer :keyword
           :allow-nil t)
        (f :timeout :real :minimum 0 :minimum-exclusive-p t :allow-nil t))
       "MCP HTTP bearer/OAuth authorization configuration (secret references only).")

      (%register-domain
       registry :mcp-server nil
       (list
        (f :id :any :required-p t)
        (f :transport :enum :choices '(:stdio :http) :normalizer :keyword
           :default :stdio)
        (f :command :path :allow-nil t)
        (f :arguments :string-list :allow-nil t)
        (f :environment :list :allow-nil t)
        (f :working-directory :path :allow-nil t)
        (f :url :string :normalizer :http-url :allow-nil t)
        (f :headers :list :allow-nil t)
        (f :timeout :real :minimum 0 :minimum-exclusive-p t :allow-nil t
           :default 30)
        (f :allow-tools :string-list :allow-nil t)
        (f :deny-tools :string-list :allow-nil t)
        (f :tool-loading-policy :enum :choices '(:eager :lazy) :normalizer :keyword
           :allow-nil t :default :eager)
        (f :auto-approve-read-only-p :boolean :allow-nil t :default t)
        (f :require-approval-for-writes-p :boolean :allow-nil t :default t)
        (f :authorization :plist :child-domain :mcp-authorization :allow-nil t)
        (f :roots :list :allow-nil t)
        (f :sampling-policy :enum :choices '(:disabled :allow) :normalizer :keyword
           :allow-nil t :default :disabled)
        (f :sampling-max-tokens :integer :minimum 1 :maximum 32768
           :default 1024)
        (f :elicitation-policy :enum :choices '(:disabled :ask) :normalizer :keyword
           :allow-nil t :default :disabled))
       "Declarative MCP server stdio/HTTP configuration.")

      (%register-domain
       registry :lsp-server nil
       (list
        (f :id :any :required-p t)
        (f :command :path :required-p t)
        (f :arguments :string-list :allow-nil t)
        (f :environment :list :allow-nil t)
        (f :working-directory :path :allow-nil t)
        (f :language-id :string :default "plaintext")
        (f :workspace-roots :list :allow-nil t)
        (f :timeout :real :minimum 0 :minimum-exclusive-p t :allow-nil t
           :default 30))
       "Declarative LSP stdio server configuration.")

      (%register-domain
       registry :runtime '(:attachment)
       (list
        (f :workspace-root :path :allow-nil t
           :description "Workspace root for instructions, sandbox, and containment.")
        (f :workspace-directory :path :allow-nil t
           :description "Working/instruction directory below workspace root.")
        (f :additional-roots :list :allow-nil t
           :description "Additional read-only sandbox roots.")
        (f :sandbox-mode :enum
           :choices '(:read-only :workspace-write :danger-full-access)
           :normalizer :keyword :allow-nil t
           :description "Sandbox capability mode.")
        (f :approval-policy :enum :choices '(:ask :never) :normalizer :keyword
           :allow-nil t :description "Approval policy for guarded tools.")
        (f :allow-network-p :boolean :allow-nil t
           :description "Whether sandboxed child processes may use the network.")
        (f :mcp-servers :list :item-domain :mcp-server :allow-nil t)
        (f :lsp-servers :list :item-domain :lsp-server :allow-nil t)
        (f :skill-directories :list :allow-nil t)
        (f :workflow-directories :list :allow-nil t)
        (f :subagent-max-active :positive-integer :default 4)
        (f :subagent-max-depth :non-negative-integer :default 2)
        (f :subagent-session-directory :path :allow-nil t)
        (f :enabled-tools :list :allow-nil t)
        (f :disabled-tools :list :allow-nil t)
        (f :web :plist :child-domain :web :allow-nil t)
        (f :terminal :plist :child-domain :terminal :allow-nil t)
        (f :run-code :plist :child-domain :run-code :allow-nil t)
        (f :worktrees :plist :child-domain :worktree :allow-nil t)
        (f :bundles :list :allow-nil t)
        (f :disabled-bundles :list :allow-nil t)
        (f :instruction-files :list :allow-nil t)
        (f :instruction-max-file-bytes :positive-integer :default 16384)
        (f :instruction-max-total-bytes :positive-integer :default 65536)
        (f :context :plist :child-domain :runtime-context :allow-nil t))
       "Profile runtime assembly configuration.")

      (%register-domain
       registry :profile-management nil
       (list
        (f :id :string :allow-nil t :description "Profile identifier.")
        (f :session-directory :path :allow-nil t)
        (f :plugin-directory :path :allow-nil t)
        (f :plugin-directories :list :element-type :path :allow-nil t)
        (f :start-plugins :boolean :default nil)
        (f :providers :list :allow-nil t)
        (f :model-routes :list :allow-nil t)
        (f :provider-id :symbol :allow-nil t)
        (f :model :string :allow-nil t)
        (f :system-prompt :string :allow-nil t)
        (f :max-turns :positive-integer :default 8)
        (f :auth-token :string :allow-nil t :secret-p t)
        (f :composition :enum :choices '(:headless :tui :serve) :normalizer :keyword))
       "Non-runtime headless profile fields.")

      (%register-domain
       registry :profile-control nil
       (list
        (f :extends :any :normalizer :path-or-path-list :allow-nil t :control-p t
           :description "Parent safe profile file(s) loaded before this profile.")
        (f :patches :list :element-type :path :allow-nil t :control-p t
           :description "Patch overlay files applied after this profile."))
       "Profile composition control keys removed from effective runtime values.")

      (%register-domain
       registry :profile '(:profile-management :profile-control :runtime)
       nil
       "Complete headless profile schema (management, control, and runtime keys).")

      (%register-domain
       registry :provider nil
       (list
        (f :kind :enum :choices '(:deepseek :openai-compatible) :normalizer :keyword
           :required-p t)
        (f :id :symbol :allow-nil t)
        (f :base-url :string :allow-nil t)
        (f :endpoint :string :allow-nil t)
        (f :model :string :allow-nil t)
        (f :credential-reference :any :allow-nil t :secret-reference-p t)
        (f :credential-env :string :allow-nil t :secret-reference-p t)
        (f :credential-name :any :allow-nil t :secret-reference-p t)
        (f :credential-provider :any :allow-nil t)
        (f :transport :any :allow-nil t)
        (f :timeout :real :minimum 0 :minimum-exclusive-p t :allow-nil t)
        (f :idle-timeout :real :minimum 0 :minimum-exclusive-p t :allow-nil t)
        (f :headers :list :allow-nil t)
        (f :attribution-headers :list :allow-nil t)
        (f :app-name :string :allow-nil t)
        (f :app-url :string :allow-nil t)
        (f :model-capabilities :list :allow-nil t)
        (f :diagnostics :any :allow-nil t)
        (f :auth-header-name :string :allow-nil t)
        (f :auth-prefix :string :allow-nil t)
        (f :default-max-tokens :positive-integer :allow-nil t)
        (f :api-version :string :allow-nil t)
        (f :include-stream-usage :boolean :allow-nil t)
        (f :reasoning-effort :any :allow-nil t))
       "Concrete provider configuration plist.")

      (%register-domain
       registry :model-capability nil
       (list
        (f :model :string :required-p t)
        (f :context-window :positive-integer :allow-nil t)
        (f :max-output-tokens :positive-integer :allow-nil t)
        (f :supports-streaming-p :boolean :allow-nil t)
        (f :supports-tools-p :boolean :allow-nil t)
        (f :supports-reasoning-p :boolean :allow-nil t)
        (f :supports-images-p :boolean :allow-nil t)
        (f :supports-files-p :boolean :allow-nil t)
        (f :supports-audio-p :boolean :allow-nil t)
        (f :supports-video-p :boolean :allow-nil t)
        (f :supports-documents-p :boolean :allow-nil t)
        (f :supports-streaming-v2-p :boolean :allow-nil t)
        (f :supports-system-prompt-p :boolean :allow-nil t)
        (f :supports-temperature-p :boolean :allow-nil t)
        (f :supports-max-tokens-p :boolean :allow-nil t)
        (f :supports-tool-choice-p :boolean :allow-nil t)
        (f :supports-parallel-tool-calls-p :boolean :allow-nil t)
        (f :metadata :plist :allow-nil t))
       "Advisory model capability configuration.")

      (%register-domain
       registry :model-route-target nil
       (list
        (f :provider-id :symbol :required-p t)
        (f :model :string :allow-nil t)
        (f :requires :keyword-list :allow-nil t))
       "One ordered model route fallback target.")

      (%register-domain
       registry :model-route nil
       (list
        (f :id :symbol :required-p t)
        (f :targets :list :required-p t)
        (f :fallback-on :keyword-list :allow-nil t))
       "Ordered provider/model fallback route configuration."))
    registry))

(defun config-schema-version ()
  "Return the configuration schema version string."
  +config-schema-version+)
