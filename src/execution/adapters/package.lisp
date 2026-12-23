(defpackage #:ailh-execution-adapters
  (:use #:cl)
  (:import-from #:ailh-config
                #:config-default-value
                #:config-schema-domain-keys
                #:default-config-schema-registry
                #:normalize-config-plist
                #:config-field-spec
                #:register-default-config-domain
                #:validate-config-keys
                #:config-normalize-keyword)
  (:import-from #:ailh-tools
                #:tool-execution-context
                #:make-tool-execution-context
                #:tool-execution-context-agent
                #:tool-execution-context-context
                #:tool-execution-context-definition
                #:tool-execution-context-permission
                #:tool-execution-context-sandbox-policy
                #:tool-execution-context-cancellation-token
                #:tool-permission-tool-id
                #:authorize-tool-operation
                #:make-local-process-execution-backend
                #:tool-cancellation-requested-p
                #:tool-execution-cancelled
                #:tool-execution-context-timeout
                #:authorize-tool-path
                #:write-tool-file
                #:prepare-tool-process
                #:terminate-tool-process
                #:run-tool-process
                #:tool-process-result-exit-code
                #:tool-process-result-stdout
                #:tool-process-result-stderr
                #:tool-process-result-stdout-truncated-p
                #:tool-process-result-stderr-truncated-p)
  (:import-from #:ailh-security
                #:security-manager
                #:default-security-manager)
  (:import-from #:ailh-execution-core
                #:advanced-execution-error
                #:advanced-terminal-error
                #:advanced-code-execution-error
                #:advanced-browser-adapter-error
                #:advanced-computer-use-adapter-error
                #:advanced-worktree-error
                #:execution-service
                #:make-execution-service
                #:make-default-execution-profile
                #:make-execution-request
                #:make-execution-result
                #:make-function-execution-backend
                #:execution-service-register-backend
                #:execution-service-find-backend
                #:execution-service-security-manager
                #:execute-with-service
                #:execution-result-value
                #:execution-backend-id
                #:execution-service-health
                #:close-execution-service)
  (:import-from #:ailh-platform
                #:make-lock
                #:with-lock
                #:spawn-thread
                #:join-thread
                #:thread-alive-p
                #:platform-threading-supported-p
                #:platform-sleep
                #:platform-universal-time
)
  (:import-from #:ailh-telemetry
                #:call-with-telemetry-span
                #:make-telemetry-metric
                #:record-telemetry-metric)
  (:import-from #:ailh-ir
                #:tool-definition-id)
  (:documentation "Advanced execution: persistent terminal/PTY sessions, sandboxed run_code languages, browser/computer-use adapters, and workspace worktrees.

Extension boundary: these concrete execution adapters provide transport and
execution mechanics only. RFC-0017 identity/tenant/authorization/trust and
RFC-0018 governance/risk/oversight policies attach through AILH-SECURITY and
the tool/execution decision pipeline, never inside adapter or backend code;
adapters consume the final decision and constraints.")
  (:export
   ;; Conditions
   #:execution-error
   #:execution-error-reason
   #:invalid-execution-config
   #:terminal-error
   #:terminal-not-found
   #:terminal-not-found-session-id
   #:terminal-limit-exceeded
   #:terminal-unavailable
   #:terminal-closed
   #:code-execution-error
   #:browser-adapter-error
   #:browser-adapter-unavailable
   #:computer-use-adapter-error
   #:computer-use-adapter-unavailable
   #:worktree-error
   #:worktree-not-found
   #:worktree-not-found-name
   ;; Executable discovery and configuration
   #:find-executable
   #:default-shell-executable
   #:resolve-shell-executable
   #:+terminal-config-keys+
   #:+run-code-config-keys+
   #:+run-code-language-keys+
   #:+worktree-config-keys+
   #:terminal-config
   #:make-terminal-config
   #:terminal-config-enabled-p
   #:terminal-config-max-sessions
   #:terminal-config-max-buffer-bytes
   #:terminal-config-max-output-bytes
   #:terminal-config-default-timeout
   #:terminal-config-default-mode
   #:terminal-config-shell
   #:terminal-config-effective-plist
   #:run-code-config
   #:make-run-code-config
   #:run-code-config-enabled-p
   #:run-code-config-max-source-bytes
   #:run-code-config-timeout
   #:run-code-config-max-output-bytes
   #:run-code-config-default-language
   #:run-code-config-languages
   #:run-code-config-language
   #:run-code-config-effective-plist
   #:run-code-adapter
   #:make-run-code-adapter
   #:run-code-adapter-config
   #:run-code-adapter-execute
   #:worktree-config
   #:make-worktree-config
   #:worktree-config-enabled-p
   #:worktree-config-directory
   #:worktree-config-max-worktrees
   #:worktree-config-git-executable
   #:worktree-config-effective-plist
   ;; Persistent terminal/PTY
   #:terminal-pty-supported-p
   #:terminal-manager
   #:make-terminal-manager
   #:terminal-manager-config
   #:terminal-manager-shell
   #:terminal-manager-open
   #:terminal-manager-send
   #:terminal-manager-read
   #:terminal-manager-close
   #:terminal-manager-list
   #:terminal-manager-summary
   #:terminal-manager-close-all
   #:terminal-manager-execution-service
   #:terminal-manager-security-manager
   ;; Browser and computer-use adapters
   #:browser-adapter
   #:browser-adapter-name
   #:browser-adapter-available-p
   #:browser-adapter-open
   #:browser-adapter-navigate
   #:browser-adapter-snapshot
   #:browser-adapter-click
   #:browser-adapter-type
   #:browser-adapter-screenshot
   #:browser-adapter-close
   #:make-disabled-browser-adapter
   #:function-browser-adapter
   #:make-function-browser-adapter
   #:computer-use-adapter
   #:computer-use-adapter-name
   #:computer-use-adapter-available-p
   #:computer-use-adapter-screenshot
   #:computer-use-adapter-click
   #:computer-use-adapter-type
   #:computer-use-adapter-key
   #:make-disabled-computer-use-adapter
   #:function-computer-use-adapter
   #:make-function-computer-use-adapter
   ;; Worktree manager
   #:worktree-manager
   #:make-worktree-manager
   #:worktree-manager-workspace-root
   #:worktree-manager-directory
   #:worktree-manager-git-executable
   #:worktree-manager-list
   #:worktree-manager-create
   #:worktree-manager-enter
   #:worktree-manager-exit
   #:worktree-manager-remove
   #:worktree-manager-active
   #:worktree-manager-effective-directory
   #:worktree-manager-summary
   #:worktree-manager-execution-service
   #:worktree-manager-security-manager
   ;; Advanced execution facade
   #:advanced-execution
   #:make-advanced-execution
   #:advanced-execution-workspace-root
   #:advanced-execution-workspace-directory
   #:advanced-execution-terminal-config
   #:advanced-execution-run-code-config
   #:advanced-execution-run-code-adapter
   #:advanced-execution-worktree-config
   #:advanced-execution-terminal-manager
   #:advanced-execution-worktree-manager
   #:advanced-execution-browser-adapter
   #:advanced-execution-computer-use-adapter
   #:advanced-execution-execution-service
   #:advanced-execution-security-manager
   #:advanced-execution-execution-health
   #:advanced-execution-terminal-shell
   #:advanced-execution-code-executables
   #:advanced-execution-worktree-git-executable
   #:advanced-execution-workspace-for
   #:advanced-execution-browser-action
   #:advanced-execution-computer-action
   #:advanced-execution-close
   #:advanced-execution-report))
