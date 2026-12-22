(in-package #:lisp-harness.control)

#+sbcl
(eval-when (:compile-toplevel :load-toplevel :execute)
  (require :sb-bsd-sockets))

;;; Single-user line-delimited control client

(defclass <control-client> ()
  ((input :initarg :input :reader %control-client-input)
   (output :initarg :output :reader %control-client-output)
   (socket :initarg :socket :initform nil :reader %control-client-socket)
   (token :initarg :token :initform nil :reader control-client-token)
   (next-id :initform 0 :accessor %control-client-next-id)
   (closed-p :initform nil :accessor %control-client-closed-p)
   (owns-streams-p :initarg :owns-streams-p :initform nil
                   :reader %control-client-owns-streams-p)
   (transport :initarg :transport :initform :stream
              :reader control-client-transport)
   (host :initarg :host :initform nil :reader control-client-host)
   (port :initarg :port :initform nil :reader control-client-port)
   (last-cursor :initarg :last-cursor :initform 0
                :accessor control-client-last-cursor))
  (:documentation "Thread-unsafe single-user client for the versioned line-delimited control protocol."))

(defun %control-client-validate-token (token)
  (unless (or (null token) (stringp token))
    (error 'invalid-control-request
           :reason (format nil "Control client token must be NIL or a string, got ~S." token)))
  token)

(defun make-control-stream-client (&key input output token (close-streams-p nil))
  "Create a <CONTROL-CLIENT> over existing INPUT/OUTPUT streams.

When CLOSE-STREAMS-P is true, CONTROL-CLIENT-CLOSE closes the streams."
  (unless (and input output)
    (error 'invalid-control-request
           :reason "A stream control client requires :INPUT and :OUTPUT streams."))
  (%control-client-validate-token token)
  (make-instance '<control-client>
                 :input input
                 :output output
                 :token token
                 :owns-streams-p (not (null close-streams-p))
                 :transport :stream))

(defun %validate-loopback-host (host)
  (unless (and (stringp host) (plusp (length host)))
    (error 'control-client-transport-error
           :reason "Control socket host must be a non-empty string."))
  (unless (member host '("127.0.0.1" "localhost") :test #'string=)
    (error 'control-client-transport-error
           :reason "Control socket client only connects to loopback 127.0.0.1/localhost; use SSH port forwarding for remote hosts."))
  host)

(defun %validate-control-port (port)
  (unless (and (integerp port) (<= 1 port 65535))
    (error 'control-client-transport-error
           :reason (format nil "Control socket port must be an integer from 1 to 65535, got ~S."
                           port)))
  port)

#+sbcl
(defun connect-control-socket-client (&key (host "127.0.0.1") port token timeout)
  "Connect a <CONTROL-CLIENT> to a loopback control socket server.

HOST must be 127.0.0.1 or localhost. PORT is the listener port. TIMEOUT,
when non-NIL, bounds connection setup in seconds. The client owns and closes
the socket/stream."
  (%validate-loopback-host host)
  (%validate-control-port port)
  (%control-client-validate-token token)
  (when (and timeout (not (and (realp timeout) (plusp timeout))))
    (error 'control-client-transport-error
           :reason "Control socket timeout must be NIL or a positive real."))
  (let ((socket (make-instance 'sb-bsd-sockets:inet-socket
                               :type :stream
                               :protocol :tcp)))
    (handler-case
        (progn
          (flet ((connect ()
                   (sb-bsd-sockets:socket-connect socket #(127 0 0 1) port)))
            (if timeout
                (call-with-platform-timeout timeout #'connect)
                (connect)))
          (let ((stream (sb-bsd-sockets:socket-make-stream
                         socket
                         :input t
                         :output t
                         :buffering :none
                         :external-format :utf-8)))
            (make-instance '<control-client>
                           :input stream
                           :output stream
                           :socket socket
                           :token token
                           :owns-streams-p t
                           :transport :socket
                           :host host
                           :port port)))
      (platform-timeout ()
        (ignore-errors (sb-bsd-sockets:socket-close socket))
        (error 'control-client-transport-error
               :reason (format nil "Timed out connecting to control socket 127.0.0.1:~D." port)))
      (error (condition)
        (ignore-errors (sb-bsd-sockets:socket-close socket))
        (error 'control-client-transport-error
               :reason (format nil "Could not connect to control socket 127.0.0.1:~D: ~A"
                               port condition))))))

#-sbcl
(defun connect-control-socket-client (&key host port token timeout)
  (declare (ignore host port token timeout))
  (error 'control-transport-unavailable
         :transport :socket
         :reason "Socket control client requires SBCL."))

(defun control-client-connected-p (client)
  "Return true while CLIENT has not been closed."
  (check-type client <control-client>)
  (not (%control-client-closed-p client)))

(defun %control-client-next-request-id (client)
  (format nil "client-~D" (incf (%control-client-next-id client))))

(defun %control-client-write (client message)
  (handler-case
      (control-write-message (%control-client-output client) message)
    (error (condition)
      (error 'control-client-transport-error
             :reason (format nil "Could not write control request: ~A" condition)))))

(defun %control-client-read (client)
  (handler-case
      (control-read-message (%control-client-input client))
    (error (condition)
      (error 'control-client-transport-error
             :reason (format nil "Could not read control response: ~A" condition)))))

(defun control-client-request (client method &key params)
  "Send METHOD/PARAMS to CLIENT's host and return the validated response envelope.

Signals CONTROL-CLIENT-TRANSPORT-ERROR for transport failures and
CONTROL-CLIENT-ERROR for malformed/correlated response failures. Remote :OK NIL
responses are returned as envelopes; use CONTROL-CLIENT-CALL to signal
CONTROL-REMOTE-ERROR."
  (check-type client <control-client>)
  (when (%control-client-closed-p client)
    (error 'control-client-transport-error
           :reason "Control client is closed."))
  (let* ((id (%control-client-next-request-id client))
         (request (make-control-request method
                                        :params params
                                        :token (control-client-token client)
                                        :id id)))
    (%control-client-write client request)
    (let ((response (%control-client-read client)))
      (unless response
        (error 'control-client-transport-error
               :reason "Control connection closed before a response was received."))
      (handler-case
          (validate-control-response response)
        (control-protocol-error (condition)
          (error 'control-client-error
                 :reason (control-protocol-error-reason condition)
                 :code (control-protocol-error-code condition)
                 :details (control-protocol-error-details condition))))
      (let ((response-id (getf response :id)))
        (unless (and (stringp response-id) (string= response-id id))
          (error 'control-client-error
                 :reason (format nil "Control response id ~S did not match request ~S."
                                 response-id id)
                 :code :invalid-response-id)))
      response)))

(defun control-client-call (client method &key params)
  "Send METHOD/PARAMS to CLIENT's host and return the result or signal CONTROL-REMOTE-ERROR."
  (let ((response (control-client-request client method :params params)))
    (if (getf response :ok)
        (getf response :result)
        (let* ((error-data (getf response :error))
               (code (getf error-data :code))
               (message (or (getf error-data :message)
                            "Remote control request failed.")))
          (error 'control-remote-error
                 :reason message
                 :code code
                 :details (getf error-data :details)
                 :response response)))))

(defun control-client-ping (client)
  "Call :PING on CLIENT's host and return the result."
  (control-client-call client :ping))

(defun control-client-capabilities (client)
  "Call :CAPABILITIES on CLIENT's host and return the result."
  (control-client-call client :capabilities))

(defun control-client-snapshot (client)
  "Call :SNAPSHOT on CLIENT's host and return the result."
  (control-client-call client :snapshot))

(defun control-client-follow (client &key after limit)
  "Call :FOLLOW on CLIENT's host, updating LAST-CURSOR and returning the result."
  (let ((result (control-client-call
                 client :follow
                 :params (list :after (or after (control-client-last-cursor client))
                               :limit (or limit +control-default-follow-limit+)))))
    (let ((cursor (getf result :cursor)))
      (when (integerp cursor)
        (setf (control-client-last-cursor client) cursor)))
    result))

(defun control-client-close (client)
  "Close CLIENT and release owned streams/socket. Idempotent; returns NIL."
  (check-type client <control-client>)
  (unless (%control-client-closed-p client)
    (setf (%control-client-closed-p client) t)
    (when (%control-client-owns-streams-p client)
      (ignore-errors (finish-output (%control-client-output client)))
      (ignore-errors (close (%control-client-input client))))
    (let ((socket (%control-client-socket client)))
      (when socket
        #+sbcl (ignore-errors (sb-bsd-sockets:socket-close socket)))))
  nil)
