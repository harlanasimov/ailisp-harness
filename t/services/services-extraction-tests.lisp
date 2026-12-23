(in-package #:ailh-tests)

(in-suite :ailh-services)

;;; R5-04 services extraction

(test r504-application-service-auth-and-protocol-helpers
  (let* ((host (make-control-host :auth-token "r504-service-token"))
         (service (ailh-services:ensure-application-service host)))
    (is (typep service 'ailh-services:application-service))
    (is (string= "r504-service-token"
                 (ailh-services:application-service-auth-token service)))
    (is (= +control-protocol-version+
           (ailh-services:application-service-control-protocol-version service)))
    (is (= +control-protocol-version+
           (getf (ailh-services:application-service-capabilities service)
                 :protocol-version)))
    (let ((response (ailh-services:application-service-request
                     service :capabilities :params '())))
      (is (getf response :ok))
      (is (= +control-protocol-version+
             (getf (getf response :result) :protocol-version))))))

(test r504-services-facade-coerces-host-and-profile
  (let* ((host (make-control-host :auth-token "r504-coerce"))
         (from-host (ailh-services:ensure-application-service host))
         (profile (make-headless-profile :id "r504-service"))
         (from-profile (ailh-services:ensure-application-service profile)))
    (is (eq host (ailh-services:application-service-host from-host)))
    (is (eq profile (ailh-services:application-service-profile from-profile)))
    (is (eq (headless-profile-runtime profile)
            (ailh-services:application-service-runtime from-profile)))))

;;; R5-06 public application service and query/command boundary

(test r506-control-query-and-command-method-classification
  (let* ((host (make-control-host :auth-token "r506-query-command"))
         (service (ailh-services:ensure-application-service host))
         (capabilities (ailh-services:application-service-capabilities service))
         (query (ailh-services:application-service-query-methods))
         (command (ailh-services:application-service-command-methods)))
    (is (member :snapshot query))
    (is (member :session/list query))
    (is (member :agent/prompt command))
    (is (member :session/create command))
    (is (null (intersection query command :test #'eq)))
    (is (null (set-difference (getf capabilities :methods)
                              (append query command)
                              :test #'eq)))
    (is (null (set-difference (append query command)
                              (getf capabilities :methods)
                              :test #'eq)))
    (is (equal query (getf capabilities :query-methods)))
    (is (equal command (getf capabilities :command-methods)))
    (dolist (method query)
      (is (ailh-services:application-service-query-method-p method))
      (is (not (ailh-services:application-service-command-method-p method))))
    (dolist (method command)
      (is (ailh-services:application-service-command-method-p method))
      (is (not (ailh-services:application-service-query-method-p method))))
    (is (not (ailh-services:application-service-query-method-p :human-command)))
    (is (not (ailh-services:application-service-command-method-p :human-command)))))

(test r506-human-commands-are-separated-from-query-operations
  (let* ((host (make-control-host :auth-token "r506-human-command"))
         (service (ailh-services:ensure-application-service host))
         (captured nil))
    (ailh-services:application-service-register-human-command
     service
     "status"
     :description "Show status."
     :usage "/status TEXT"
     :handler (lambda (arguments context)
                (setf captured (list arguments context))
                (list :action :none :output (format nil "status:~A" arguments))))
    (is (member "status"
                (ailh-services:application-service-human-command-names service)
                :test #'string=))
    (let ((descriptions
            (ailh-services:application-service-human-command-descriptions service)))
      (is (= 1 (length descriptions)))
      (is (string= "status" (getf (first descriptions) :name))))
    (is (ailh-services:application-service-find-human-command service "status"))
    (let ((parsed (ailh-services:application-service-parse-human-command
                   "/status ready now")))
      (is (string= "status" (getf parsed :name)))
      (is (string= "ready now" (getf parsed :arguments))))
    (let ((result
            (ailh-services:application-service-dispatch-human-command
             service "status" "ready" :context '(:session-id "s1"))))
      (is (string= "status:ready" (getf result :output)))
      (is (equal "ready" (first captured)))
      (is (string= "s1" (getf (second captured) :session-id))))
    (let* ((follow (control-host-follow host :after 0 :limit 16))
           (types (mapcar (lambda (event) (getf event :type))
                          (getf follow :events))))
      (is (member :human-command.started types))
      (is (member :human-command.finished types)))
    (let ((response (ailh-services:application-service-request
                     service :snapshot :params '())))
      (is (getf response :ok)))))
