(in-package #:ailh-services)

;;; Human command registry and dispatch facade (separate from query services)

(defun application-service-human-command-registry (service)
  "Return the human command registry for SERVICE."
  (control-host-human-command-registry (%service-host service)))

(defun application-service-register-human-command (service name &rest args)
  "Register a human command with SERVICE."
  (apply #'control-host-register-human-command (%service-host service) name args))

(defun application-service-dispatch-human-command (service name arguments &rest args)
  "Dispatch human command NAME with ARGUMENTS through SERVICE."
  (apply #'control-host-dispatch-human-command
         (%service-host service) name arguments args))

(defun application-service-human-command-names (service)
  "Return registered human command names for SERVICE."
  (human-command-names (control-host-human-command-registry (%service-host service))))

(defun application-service-human-command-descriptions (service)
  "Return ordered human-command description plists for SERVICE."
  (human-command-descriptions
   (application-service-human-command-registry service)))

(defun application-service-find-human-command (service name)
  "Return SERVICE's registered human command NAME, or NIL."
  (find-human-command (application-service-human-command-registry service) name))

(defun application-service-parse-human-command (line)
  "Parse LINE as a slash command, returning (:NAME ... :ARGUMENTS ...) or NIL."
  (parse-human-command line))
