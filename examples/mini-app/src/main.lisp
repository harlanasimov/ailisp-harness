(in-package #:mini-app)

(defun run-app ()
  "Start a Kernel with ECHO-PLUGIN, exercise its service, and stop the Kernel."
  (let* ((kernel (make-kernel))
         (context (kernel-context kernel))
         (plugin (make-echo-plugin :prefix "hello")))
    (unwind-protect
         (progn
           (kernel-register-plugin kernel plugin)
           (kernel-start kernel)
           (format t "running: ~S~%" (kernel-running-p kernel))
           (format t "plugins: ~S~%"
                   (mapcar #'plugin-id (kernel-plugins kernel)))
           (format t "plugin state: ~S~%" (plugin-state plugin))
           (let ((service (context-resolve-service context +echo-service-id+)))
             (format t "service: ~S~%"
                     (echo-message service "kernel-only app")))
           (format t "health: ~S~%" (plugin-health plugin context)))
      (kernel-stop kernel)
      (format t "after stop: ~S~%" (plugin-state plugin))
      (format t "running: ~S~%" (kernel-running-p kernel)))))
