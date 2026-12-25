(in-package #:ailh-tests)

(defun make-provider-context (provider)
  (let ((context (make-context)))
    (install-provider-registry
     context
     (make-provider-registry :providers (list provider)))
    (install-default-model-gateway context)
    context))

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

(defun make-standalone-agent-manager (&rest arguments)
  "Test-only convenience supplying explicit standalone manager collaborators."
  (let ((arguments (copy-list arguments)))
    (unless (%standalone-argument-present-p arguments :agent-loop)
      (setf arguments
            (append arguments
                    (list :agent-loop (ailh-agent:make-default-agent-loop)))))
    (unless (%standalone-argument-present-p arguments :tool-registry)
      (setf arguments
            (append arguments
                    (list :tool-registry (make-tool-registry)))))
    (unless (%standalone-argument-present-p arguments :tool-executor)
      (setf arguments
            (append arguments
                    (list :tool-executor (make-tool-executor :security-manager (default-security-manager))))))
    (apply #'make-agent-manager arguments)))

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
