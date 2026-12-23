(in-package #:ailh-tests)

(in-suite :ailh-protocols)

;;; R5-04 protocol adapter extraction

(test r504-protocol-adapter-uses-service-token-and-protocol-version
  (let* ((host (make-control-host :auth-token "r504-protocol-token"))
         (service (ailh-services:ensure-application-service host))
         (adapter (make-control-adapter :service service))
         (host-adapter (make-control-adapter :host host))
         (override-adapter (make-control-adapter
                            :service service :token "r504-override")))
    (is (eq service (control-adapter-service adapter)))
    (is (string= "r504-protocol-token"
                 (ailh-protocols:control-adapter-token adapter)))
    (is (string= "r504-protocol-token"
                 (ailh-protocols:control-adapter-token host-adapter)))
    (is (string= "r504-override"
                 (ailh-protocols:control-adapter-token override-adapter)))
    (signals ailh-protocols:protocol-adapter-error
      (make-control-adapter))
    (let* ((sdk (make-sdk-server :service service))
           (line (json-rpc-encode-line
                  (make-json-rpc-request "1" "initialize"
                                         (make-json-object nil) t)))
           (response (ailh-protocols:sdk-handle-line sdk line))
           (result (json-object-get response "result")))
      (is (= +control-protocol-version+
             (json-object-get result "protocolVersion")))
      (is (= +control-protocol-version+
             (json-object-get
              (json-object-get result "capabilities")
              "controlProtocolVersion"))))))
