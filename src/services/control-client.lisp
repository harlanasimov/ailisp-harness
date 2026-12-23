(in-package #:ailh-services)

;;; Public control protocol transport, client, and query/command facade

(defun application-service-serve-control-stream (service &key (input *standard-input*)
                                                             (output *standard-output*))
  "Serve line-delimited control protocol requests for SERVICE on INPUT/OUTPUT."
  (%with-service-control-errors
    (control-serve-stream (%service-host (ensure-application-service service))
                          :input input :output output)))

(defun application-service-start-control-socket-server (service
                                                        &key (host-address "127.0.0.1")
                                                          (port 0))
  "Start a loopback control socket server for SERVICE."
  (%with-service-control-errors
    (start-control-socket-server (%service-host (ensure-application-service service))
                                 :host-address host-address :port port)))

(defun application-service-stop-control-socket-server (server)
  "Stop the control socket SERVER."
  (stop-control-socket-server server))

(defun application-service-control-socket-server-port (server)
  "Return SERVER's bound TCP port."
  (control-socket-server-port server))

(defun application-service-control-socket-server-running-p (server)
  "Return true while SERVER is listening."
  (control-socket-server-running-p server))

(defun application-service-connect-control-client (&key (host "127.0.0.1") port token timeout)
  "Connect a public control client to a loopback control socket."
  (%with-service-control-errors
    (connect-control-socket-client :host host :port port :token token :timeout timeout)))

(defun application-service-control-client-call (client method &key params)
  "Call protocol METHOD on CLIENT and return its result or signal a remote error."
  (%with-service-control-errors
    (control-client-call client method :params params)))

(defun application-service-control-client-ping (client)
  "Send a protocol ping through CLIENT."
  (%with-service-control-errors
    (control-client-ping client)))

(defun application-service-control-client-capabilities (client)
  "Return capability discovery data through CLIENT."
  (%with-service-control-errors
    (control-client-capabilities client)))

(defun application-service-control-client-snapshot (client)
  "Return a protocol snapshot through CLIENT."
  (%with-service-control-errors
    (control-client-snapshot client)))

(defun application-service-control-client-follow (client &key after limit)
  "Follow control events through CLIENT."
  (%with-service-control-errors
    (control-client-follow client :after after :limit limit)))

(defun application-service-control-client-close (client)
  "Close CLIENT and its transport."
  (control-client-close client))

(defun application-service-default-control-call (method &optional params)
  "Call METHOD on the optional default control host through the public bridge."
  (%with-service-control-errors
    (control-default-call method params)))

(defun application-service-error-code-reference ()
  "Return the structured control/provider error-code reference."
  (control-error-code-reference))

(defun application-service-query-methods ()
  "Return read-only control protocol query methods."
  (control-query-methods))

(defun application-service-command-methods ()
  "Return mutating control protocol command methods."
  (control-command-methods))

(defun application-service-query-method-p (method)
  "Return true when METHOD is a read-only query operation."
  (control-query-method-p method))

(defun application-service-command-method-p (method)
  "Return true when METHOD is a control command operation."
  (control-command-method-p method))
