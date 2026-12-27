(in-package #:mini-agent)

(defun run-app ()
  "Start a Kernel with MINI-AGENT-PLUGIN, run the agent on a sample input, and stop."
  (let* ((kernel (make-kernel))
         (context (kernel-context kernel))
         (plugin (make-mini-agent-plugin :model "mini-agent-demo" :max-turns 4)))
    (unwind-protect
         (progn
           (kernel-register-plugin kernel plugin)
           (kernel-start kernel)
           (format t "kernel running: ~S~%" (kernel-running-p kernel))
           (format t "plugins: ~S~%"
                   (mapcar #'plugin-id (kernel-plugins kernel)))
           (format t "plugin state: ~S~%" (plugin-state plugin))
           (multiple-value-bind (agent found-p)
               (context-resolve-service context +mini-agent-service-id+)
             (unless found-p
               (error 'mini-agent-error
                      :reason "The :MINI-AGENT/SERVICE service is not available."))
             (format t "agent model: ~A~%" (mini-agent-model agent))
             (let ((result (mini-agent-run agent "hello mini agent")))
               (format t "turns: ~D~%" (mini-agent-result-turns result))
               (format t "stop reason: ~S~%" (mini-agent-result-stop-reason result))
               (format t "final message: ~A~%"
                       (mini-agent-result-final-message result))
               result)))
      (kernel-stop kernel)
      (format t "plugin state after stop: ~S~%" (plugin-state plugin))
      (format t "kernel running: ~S~%" (kernel-running-p kernel)))))
