(in-package #:ailh-tests)

(defun ensure-model-effect-handlers-for-kernel (kernel &key owner)
  (let ((pipeline (kernel-effect-pipeline kernel)))
    (unless (and (effect-pipeline-handler pipeline :model/complete)
                 (effect-pipeline-handler pipeline :model/stream-open))
      (ailh-llm:install-model-effect-handlers pipeline :owner owner)))
  kernel)

(defun make-effect-context (&rest context-arguments)
  (let* ((kernel (ensure-model-effect-handlers-for-kernel (make-kernel)))
         (context (apply #'make-context context-arguments)))
    (context-bind-service-registry context (kernel-service-registry kernel))
    context))

(defun make-model-effect-context (&key provider
                                      (provider-registry-p t)
                                      (gateway-p t))
  (let ((context (make-effect-context)))
    (when provider-registry-p
      (install-provider-registry
       context
       (make-provider-registry :providers (when provider (list provider)))))
    (when gateway-p
      (install-default-model-gateway context))
    context))

(defun make-provider-context (provider)
  (make-model-effect-context :provider provider))

(defun %standalone-argument-present-p (arguments key)
  (loop for tail on arguments by #'cddr
        thereis (eq (car tail) key)))

(defun %standalone-live-scope (arguments)
  (let ((scope (getf arguments :scope)))
    (and (typep scope 'scope)
         (not (scope-disposed-p scope))
         scope)))

(defun make-standalone-agent (&rest arguments)
  "Test-only convenience supplying explicit standalone agent tool collaborators."
  (let ((arguments (copy-list arguments)))
    (unless (%standalone-argument-present-p arguments :tool-registry)
      (setf arguments
            (append arguments
                    (list :tool-registry
                          (make-tool-registry
                           :scope (%standalone-live-scope arguments))))))
    (unless (%standalone-argument-present-p arguments :tool-executor)
      (setf arguments
            (append arguments
                    (list :tool-executor (make-tool-executor :security-manager (default-security-manager))))))
    (apply #'make-agent arguments)))

(defun make-standalone-subagent (&rest arguments)
  "Test-only convenience supplying explicit standalone subagent collaborators."
  (let ((arguments (copy-list arguments)))
    (unless (%standalone-argument-present-p arguments :tool-registry)
      (setf arguments
            (append arguments
                    (list :tool-registry
                          (make-tool-registry
                           :scope (%standalone-live-scope arguments))))))
    (unless (%standalone-argument-present-p arguments :tool-executor)
      (setf arguments
            (append arguments
                    (list :tool-executor (make-tool-executor :security-manager (default-security-manager))))))
    (apply #'make-subagent arguments)))

(defun make-standalone-context-governor (&rest arguments)
  "Test-only convenience supplying explicit standalone governor collaborators."
  (let ((arguments (copy-list arguments)))
    (unless (%standalone-argument-present-p arguments :compaction-policy)
      (setf arguments
            (append arguments
                    (list :compaction-policy (make-compaction-policy)))))
    (unless (%standalone-argument-present-p arguments :spill-policy)
      (setf arguments
            (append arguments
                    (list :spill-policy (make-spill-policy)))))
    (unless (%standalone-argument-present-p arguments :content-store)
      (setf arguments
            (append arguments
                    (list :content-store (make-memory-content-store)))))
    (apply #'make-context-governor arguments)))
