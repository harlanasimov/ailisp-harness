(in-package #:ailh.tests)

(in-suite :ailh.services)

(test application-service-profile-facade-and-session-delegation
  (let* ((profile (make-headless-profile :id "m29-service"))
         (service (ailh.services:make-profile-application-service profile))
         (host (ailh.services:application-service-host service)))
    (is (typep service 'ailh.services:<application-service>))
    (is (typep host '<control-host>))
    (is (eq profile (ailh.services:application-service-profile service)))
    (is (eq (headless-profile-runtime profile)
            (ailh.services:application-service-runtime service)))
    (let ((created (ailh.services:application-service-session-create
                    service :id "m29-session" :title "M29 Session")))
      (is (string= "m29-session" (getf created :id)))
      (let ((summaries (ailh.services:application-service-session-summaries
                        service :id "m29-session")))
        (is (= 1 (length summaries)))
        (is (string= "M29 Session" (getf (first summaries) :title)))))
    (let* ((event (ailh.services:application-service-emit
                   service :test.m29 nil))
           (batch (ailh.services:application-service-follow
                   service :after (1- (getf event :sequence)) :limit 8)))
      (is-true (some (lambda (item) (eq :test.m29 (getf item :type)))
                     (getf batch :events))))))

(test application-service-ensure-coerces-host-service-and-profile
  (let* ((host (make-control-host))
         (from-host (ailh.services:ensure-application-service host))
         (same (ailh.services:ensure-application-service from-host))
         (profile (make-headless-profile :id "m29-coerce"))
         (from-profile (ailh.services:ensure-application-service profile)))
    (is (eq same from-host))
    (is (eq host (ailh.services:application-service-host from-host)))
    (is (eq profile
            (ailh.services:application-service-profile from-profile)))))

(test protocols-accept-application-service-facade
  (let* ((profile (make-headless-profile :id "m29-protocol"))
         (service (ailh.services:make-profile-application-service profile))
         (adapter (make-control-adapter :service service))
         (sdk (make-sdk-server :service service))
         (acp (make-acp-server :service service)))
    (is (eq service (control-adapter-service adapter)))
    (is (typep sdk '<sdk-server>))
    (is (typep acp '<acp-server>))
    (let ((capabilities (control-adapter-result adapter :capabilities)))
      (is (listp (getf capabilities :methods))))))
