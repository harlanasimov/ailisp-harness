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
