(in-package #:ailh-tests)

(in-suite :ailh-protocols)

;;; R5-04 protocol adapter extraction

(test r504-protocol-adapter-uses-service-token-and-protocol-version
  (let* ((host (make-standalone-control-host :auth-token "r504-protocol-token"))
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

;;; R5-06 public protocol default client

(test r506-protocol-control-default-call-uses-public-service-bridge
  (let* ((host (make-standalone-control-host :auth-token "r506-protocol-client"))
         (ailh-control:*control-host* host)
         (response (ailh-protocols:protocol-control-default-call "capabilities"))
         (result (getf response :result)))
    (is (getf response :ok))
    (is (= +control-protocol-version+
           (getf result :protocol-version)))
    (is (member :snapshot (getf result :query-methods)))
    (is (member :agent/prompt (getf result :command-methods)))
    (is (equal (getf result :query-methods)
               (ailh-services:application-service-query-methods)))
    (is (equal (getf result :command-methods)
               (ailh-services:application-service-command-methods))))
  (let ((ailh-control:*control-host* nil))
    (let ((response (ailh-protocols:protocol-control-default-call
                     :capabilities '())))
      (is (not (getf response :ok)))
      (is (eq :no-host (getf (getf response :error) :code))))))

;;; bootstrap-host entrypoints and Emacs default bridge

(test protocol-adapters-and-default-bridge-route-through-bootstrap-host
  (let* ((context (make-context))
         (config (make-runtime-config
                  :workspace-root (uiop:getcwd)
                  :workspace-directory (uiop:getcwd)))
         (runtime (make-runtime
                   :context context
                   :config config
                   :service-registry
                   (make-test-runtime-services context config)))
         (profile (make-headless-profile
                   :id "protocol-profile"
                   :context context
                   :runtime runtime))
         (host (headless-profile-bootstrap-host profile)))
    (unwind-protect
         (progn
           (let ((adapter (make-control-adapter :bootstrap-host host)))
             (is (typep adapter 'ailh-protocols:control-adapter))
             (is (= +control-protocol-version+
                    (getf (ailh-protocols:control-adapter-capabilities adapter)
                          :protocol-version))))
           (let ((sdk (make-sdk-server :bootstrap-host host))
                 (acp (make-acp-server :bootstrap-host host)))
             (is (typep sdk 'ailh-protocols:sdk-server))
             (is (typep acp 'ailh-protocols:acp-server)))
           (signals ailh-protocols:protocol-adapter-error
             (make-control-adapter :host (make-standalone-control-host)
                                   :bootstrap-host host))
           (signals ailh-protocols:protocol-adapter-error
             (make-sdk-server :service (make-standalone-control-host)
                              :bootstrap-host host))
           (signals ailh-protocols:protocol-adapter-error
             (make-acp-server :service (make-standalone-control-host)
                              :bootstrap-host host))
           (unwind-protect
                (progn
                  (is (eq host
                          (ailh-protocols:protocol-install-bootstrap-host host)))
                  (let ((caps
                          (ailh-protocols:protocol-control-default-call
                           "capabilities")))
                    (is (getf caps :ok))
                    (is (= +control-protocol-version+
                           (getf (getf caps :result) :protocol-version))))
                  (let ((created
                          (ailh-protocols:protocol-control-default-call
                           :session/create '(:id "bridge-session"))))
                    (is (getf created :ok))
                    (let ((listed
                            (ailh-protocols:protocol-control-default-call
                             :session/list '(:id "bridge-session"))))
                      (is (getf listed :ok))
                      (is (= 1 (length (getf listed :result)))))))
             (ailh-protocols:protocol-clear-bootstrap-host))
           (is (eq :no-host
                   (getf (getf (let ((ailh-control:*control-host* nil))
                                 (ailh-protocols:protocol-control-default-call
                                  :capabilities '()))
                               :error)
                         :code))))
      (ignore-errors (runtime-close (headless-profile-runtime profile)))
      (ignore-errors (ailh-boot:bootstrap-shutdown host)))))
