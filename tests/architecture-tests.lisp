(in-package #:lisp-harness.tests)

(in-suite :lisp-harness.architecture)

(defun %direct-system-dependencies (name)
  (mapcar (lambda (dependency)
            (cond
              ((stringp dependency) dependency)
              ((typep dependency 'asdf:system)
               (asdf:component-name dependency))
              (t (princ-to-string dependency))))
          (asdf:system-depends-on (asdf:find-system name))))

(test shared-ir-system-dependency-boundaries
  (let ((ir-deps (%direct-system-dependencies "lisp-harness/ir"))
        (tools-deps (%direct-system-dependencies "lisp-harness/tools"))
        (llm-deps (%direct-system-dependencies "lisp-harness/llm"))
        (provider-deps (%direct-system-dependencies "lisp-harness/providers")))
    (is (member "lisp-harness" ir-deps :test #'string=))
    (is (not (member "lisp-harness/tools" ir-deps :test #'string=)))
    (is (not (member "lisp-harness/llm" ir-deps :test #'string=)))
    (is (member "lisp-harness/ir" tools-deps :test #'string=))
    (is (member "lisp-harness/ir" llm-deps :test #'string=))
    (is (not (member "lisp-harness/tools" llm-deps :test #'string=)))
    (is (member "lisp-harness/ir" provider-deps :test #'string=))
    (is (not (member "lisp-harness/tools" provider-deps :test #'string=)))))

(test shared-ir-symbols-remain-compatible
  (dolist (name '("<TOOL-CALL>" "MAKE-TOOL-CALL" "TOOL-CALL-ID"
                  "<TOOL-PARAMETER>" "MAKE-TOOL-PARAMETER"
                  "<TOOL-DEFINITION>" "MAKE-TOOL-DEFINITION"
                  "TOOL-ERROR" "INVALID-TOOL-CALL" "INVALID-TOOL-PARAMETER"
                  "INVALID-TOOL-DEFINITION"))
    (let ((ir-symbol (find-symbol name :lisp-harness.ir))
          (tools-symbol (find-symbol name :lisp-harness.tools)))
      (is (symbolp ir-symbol))
      (is (eq ir-symbol tools-symbol)))))

(test shared-config-schema-system-boundaries
  (let ((config-deps (%direct-system-dependencies "lisp-harness/config"))
        (runtime-deps (%direct-system-dependencies "lisp-harness/runtime"))
        (provider-deps (%direct-system-dependencies "lisp-harness/providers"))
        (builtins-deps (%direct-system-dependencies "lisp-harness/builtins"))
        (execution-deps (%direct-system-dependencies "lisp-harness/execution"))
        (integrations-deps (%direct-system-dependencies "lisp-harness/integrations"))
        (management-deps (%direct-system-dependencies "lisp-harness/management"))
        (services-deps (%direct-system-dependencies "lisp-harness/services"))
        (cli-deps (%direct-system-dependencies "lisp-harness/cli"))
        (attachment-deps (%direct-system-dependencies "lisp-harness/attachments")))
    (is (member "lisp-harness" config-deps :test #'string=))
    (dolist (forbidden '("lisp-harness/json" "lisp-harness/transport"
                         "lisp-harness/providers" "lisp-harness/runtime"
                         "lisp-harness/integrations" "lisp-harness/builtins"
                         "lisp-harness/execution" "lisp-harness/management"
                         "lisp-harness/cli"))
      (is (not (member forbidden config-deps :test #'string=))))
    (dolist (dependent (list runtime-deps provider-deps builtins-deps
                             execution-deps integrations-deps management-deps
                             services-deps attachment-deps))
      (is (member "lisp-harness/config" dependent :test #'string=)))
    (is (member "lisp-harness/services" cli-deps :test #'string=))
    (dolist (forbidden '("lisp-harness/runtime" "lisp-harness/management"
                         "lisp-harness/observability" "lisp-harness/providers"
                         "lisp-harness/attachments"))
      (is (not (member forbidden cli-deps :test #'string=))))))

(defun %m30-source-files ()
  (labels ((walk (directory)
             (append
              (uiop:directory-files directory "*.lisp")
              (mapcan (lambda (subdirectory)
                        (walk subdirectory))
                      (uiop:subdirectories directory)))))
    (walk (merge-pathnames "src/" (asdf:system-source-directory "lisp-harness")))))

(defun %m30-platform-literal-p (pathname)
  (let ((text (uiop:read-file-string pathname)))
    (some (lambda (needle)
            (search needle text))
          '("sb-thread" "sb-posix" "sb-ext:with-timeout"
            "get-internal-real-time" "get-universal-time" "(sleep "))))

(test m30-platform-and-event-registry-boundaries
  (let ((platform-deps (%direct-system-dependencies "lisp-harness/platform"))
        (event-deps (%direct-system-dependencies "lisp-harness/event-registry"))
        (main-deps (%direct-system-dependencies "lisp-harness"))
        (session-deps (%direct-system-dependencies "lisp-harness/session"))
        (agent-deps (%direct-system-dependencies "lisp-harness/agent"))
        (control-deps (%direct-system-dependencies "lisp-harness/control"))
        (observability-deps (%direct-system-dependencies "lisp-harness/observability"))
        (cli-deps (%direct-system-dependencies "lisp-harness/cli")))
    (is (null platform-deps))
    (is (member "lisp-harness" event-deps :test #'string=))
    (is (not (member "lisp-harness/platform" event-deps :test #'string=)))
    (is (member "lisp-harness/platform" main-deps :test #'string=))
    (dolist (dependent (list session-deps agent-deps control-deps
                             observability-deps cli-deps))
      (is (member "lisp-harness/event-registry" dependent :test #'string=))))
  (let ((offenders '()))
    (dolist (pathname (%m30-source-files))
      (unless (search "/src/platform/" (namestring pathname))
        (when (%m30-platform-literal-p pathname)
          (push pathname offenders))))
    (is (null offenders))))

(defun %m29-read-file (relative)
  (uiop:read-file-string
   (merge-pathnames relative (asdf:system-source-directory "lisp-harness"))))

(defun %m29-file-line-count (relative)
  (with-input-from-string (stream (%m29-read-file relative))
    (loop for line = (read-line stream nil nil)
          while line count line)))

(test m29-application-service-and-cli-decomposition-boundaries
  (let ((cli-deps (%direct-system-dependencies "lisp-harness/cli"))
        (service-deps (%direct-system-dependencies "lisp-harness/services"))
        (protocol-deps (%direct-system-dependencies "lisp-harness/protocols")))
    (is (member "lisp-harness/services" cli-deps :test #'string=))
    (is (member "lisp-harness/services" protocol-deps :test #'string=))
    (dolist (forbidden '("lisp-harness/runtime" "lisp-harness/management"
                         "lisp-harness/observability" "lisp-harness/providers"
                         "lisp-harness/attachments"))
      (is (not (member forbidden cli-deps :test #'string=))))
    (dolist (required '("lisp-harness/control" "lisp-harness/runtime"
                        "lisp-harness/management" "lisp-harness/observability"))
      (is (member required service-deps :test #'string=))))
  (let ((cli-files (list "src/cli/context.lisp"
                         "src/cli/cli.lisp"
                         "src/cli/interactive.lisp"
                         "src/cli/commands.lisp"
                         "src/cli/render.lisp"
                         "src/cli/agent-handlers.lisp"
                         "src/cli/management-handlers.lisp"
                         "src/cli/session-handlers.lisp"
                         "src/cli/transport-handlers.lisp")))
    (dolist (file cli-files)
      (let ((source (%m29-read-file file)))
        (is (not (search "*cli-" source)) "global CLI state remains in ~A" file)
        (is (not (search "(control-host-" source))
            "CLI directly calls control host internals in ~A" file)))
    (is (not (probe-file (merge-pathnames "src/cli/profile.lisp"
                                          (asdf:system-source-directory "lisp-harness")))))
    (is (not (probe-file (merge-pathnames "src/cli/attachments.lisp"
                                          (asdf:system-source-directory "lisp-harness"))))))
  (dolist (path '("src/services/profile.lisp"
                  "src/services/attachments.lisp"
                  "src/services/application.lisp"
                  "src/control/services/session.lisp"
                  "src/control/services/approval.lisp"
                  "src/control/services/agent.lisp"
                  "src/control/services/orchestration.lisp"
                  "src/control/services/protocol.lisp"))
    (is (probe-file (merge-pathnames path
                                     (asdf:system-source-directory "lisp-harness")))
        "missing decomposed module ~A" path))
  (is (< (%m29-file-line-count "src/control/host.lisp") 500))
  (dolist (path '("src/integrations/mcp-config.lisp"
                  "src/integrations/mcp-client.lisp"
                  "src/integrations/mcp-features.lisp"
                  "src/integrations/lsp-config.lisp"
                  "src/integrations/lsp-features.lisp"
                  "src/orchestration/workflow-definition.lisp"
                  "src/orchestration/workflow-run.lisp"
                  "src/orchestration/product-runtime.lisp"
                  "src/orchestration/product-tools.lisp"
                  "src/agent/loop-steps.lisp"
                  "src/agent/loop.lisp"))
    (is (<= (%m29-file-line-count path) 1000)
        "split module ~A remains oversized" path)))

(test m31-model-gateway-and-telemetry-boundaries
  (let ((telemetry-deps (%direct-system-dependencies "lisp-harness/telemetry"))
        (llm-deps (%direct-system-dependencies "lisp-harness/llm"))
        (network-or-provider-deps
          (mapcar (lambda (name) (%direct-system-dependencies name))
                  '("lisp-harness/tools" "lisp-harness/agent"
                    "lisp-harness/integrations" "lisp-harness/execution"
                    "lisp-harness/observability"))))
    (is (member "lisp-harness" telemetry-deps :test #'string=))
    (is (member "lisp-harness/platform" telemetry-deps :test #'string=))
    (dolist (forbidden '("lisp-harness/llm" "lisp-harness/tools"
                         "lisp-harness/agent" "lisp-harness/session"
                         "lisp-harness/providers" "lisp-harness/runtime"))
      (is (not (member forbidden telemetry-deps :test #'string=))))
    (is (member "lisp-harness/telemetry" llm-deps :test #'string=))
    (dolist (deps network-or-provider-deps)
      (is (member "lisp-harness/telemetry" deps :test #'string=)))
    (is (not (member "lisp-harness/llm" telemetry-deps :test #'string=))))
  (is (not (probe-file (merge-pathnames "src/providers/routing.lisp"
                                        (asdf:system-source-directory "lisp-harness")))))
  (let ((llm-symbol (find-symbol "MAKE-ROUTING-PROVIDER" :lisp-harness.llm))
        (provider-symbol (find-symbol "MAKE-ROUTING-PROVIDER" :lisp-harness.providers))
        (gateway-symbol (find-symbol "GATEWAY-COMPLETE" :lisp-harness.llm))
        (context-symbol (find-symbol "INSTALL-MODEL-GATEWAY" :lisp-harness.llm)))
    (is (symbolp llm-symbol))
    (is (eq llm-symbol provider-symbol))
    (is (symbolp gateway-symbol))
    (is (symbolp context-symbol))))
