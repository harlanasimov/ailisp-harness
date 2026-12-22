(in-package #:ailh-control)

;;; Line-delimited local control transports

(defun control-handle-line (host line)
  "Decode one request LINE, dispatch it, and return a response envelope.

Malformed wire data yields a structured :INVALID-REQUEST response with a NIL id."
  (check-type host control-host)
  (handler-case
      (let ((form (decode-control-message line)))
        (control-host-dispatch host form))
    (control-protocol-error (condition)
      (let ((error (condition-to-control-error condition)))
        (control-error-response nil
                                (getf error :code)
                                (getf error :message)
                                :details (getf error :details))))
    (harness-error (condition)
      (let ((error (condition-to-control-error condition)))
        (control-error-response nil
                                (getf error :code)
                                (getf error :message)
                                :details (getf error :details))))
    (error (condition)
      (let ((error (condition-to-control-error condition)))
        (control-error-response nil
                                (getf error :code)
                                (getf error :message)
                                :details (getf error :details))))))

(defun control-serve-stream (host &key (input *standard-input*) (output *standard-output*))
  "Serve line-delimited control requests from INPUT and write responses to OUTPUT.

Returns NIL at end of input. Blank lines are ignored."
  (check-type host control-host)
  (loop
    (let ((line (read-line input nil :eof)))
      (when (eq line :eof)
        (return nil))
      (unless (string= (string-trim '(#\Space #\Tab #\Return) line) "")
        (let ((response (control-handle-line host line)))
          (control-write-message output response))))))

(defun control-stdio-loop (host &key (input *standard-input*) (output *standard-output*))
  "Run the stdio local control transport for HOST."
  (control-serve-stream host :input input :output output))

(defclass control-socket-server ()
  ((host :initarg :host :reader control-socket-server-host)
   (listener :initarg :listener :reader %control-socket-server-listener)
   (port :initarg :port :reader control-socket-server-port)
   (host-address :initarg :host-address :reader control-socket-server-host-address)
   (stopped-p :initarg :stopped-p :initform nil :accessor %control-socket-server-stopped-p)
   (thread :initarg :thread :initform nil :accessor %control-socket-server-thread)
   (connections :initform '() :accessor %control-socket-server-connections)
   (connection-threads :initform '() :accessor %control-socket-server-connection-threads)
   (mutex :initarg :mutex :reader %control-socket-server-mutex))
  (:documentation "Loopback TCP socket server exposing the line-delimited control protocol."))

(defun %control-socket-remove-connection (server connection)
  (with-lock ((%control-socket-server-mutex server))
    (setf (%control-socket-server-connections server)
          (remove connection (%control-socket-server-connections server)))))

(defun %control-socket-serve-connection (server connection)
  (unwind-protect
       (handler-case
           (let ((stream (ailh-transport:tcp-connection-stream
                          connection
                          :input t
                          :output t
                          :buffering :none
                          :external-format :utf-8)))
             (unwind-protect
                  (control-serve-stream (control-socket-server-host server)
                                        :input stream
                                        :output stream)
               (ailh-kernel:with-cleanup-errors-ignored
       (finish-output stream))
               (ailh-kernel:with-cleanup-errors-ignored
       (close stream))))
         (error () nil))
    (%control-socket-remove-connection server connection)
    (ailh-kernel:with-cleanup-errors-ignored
       (ailh-transport:close-tcp-connection connection))))

(defun start-control-socket-server (host &key (host-address "127.0.0.1") (port 0))
  "Start a loopback-only TCP control server for HOST and return it.

Only 127.0.0.1 is accepted; the bound port is available from
CONTROL-SOCKET-SERVER-PORT. Requests still require HOST's auth token."
  (check-type host control-host)
  (unless (string= host-address "127.0.0.1")
    (error 'control-transport-unavailable
           :transport :socket
           :reason "Control socket transport only binds loopback address 127.0.0.1."))
  (unless (and (integerp port) (<= 0 port 65535))
    (error 'invalid-control-request
           :reason "Control socket port must be an integer from 0 to 65535."))
  (handler-case
      (let* ((listener (ailh-transport:open-tcp-listener "127.0.0.1" port :backlog 16))
             (bound-port (ailh-transport:tcp-listener-port listener))
             (server
               (make-instance 'control-socket-server
                              :host host
                              :listener listener
                              :port bound-port
                              :host-address host-address
                              :mutex (make-lock :name "control-socket-server"))))
        (setf (%control-socket-server-thread server)
              (spawn-thread
               (lambda ()
                 (loop until (%control-socket-server-stopped-p server)
                       do (handler-case
                              (when (ailh-transport:tcp-listener-readable-p
                                     (%control-socket-server-listener server) 0.05)
                                (let ((connection
                                        (ailh-transport:tcp-listener-accept
                                         (%control-socket-server-listener server))))
                                  (if (%control-socket-server-stopped-p server)
                                      (ailh-kernel:with-cleanup-errors-ignored
       (ailh-transport:close-tcp-connection connection))
                                      (progn
                                        (with-lock ((%control-socket-server-mutex server))
                                          (setf (%control-socket-server-connections server)
                                                (cons connection
                                                      (%control-socket-server-connections server))))
                                        (let ((thread
                                                (spawn-thread
                                                 (lambda ()
                                                   (%control-socket-serve-connection
                                                    server connection))
                                                 :name "control-socket-connection")))
                                          (with-lock ((%control-socket-server-mutex server))
                                            (setf (%control-socket-server-connection-threads server)
                                                  (cons thread
                                                        (%control-socket-server-connection-threads
                                                         server)))))))))
                            (error () nil))))
               :name "control-socket-accept"))
        server)
    (error (condition)
      (error 'control-transport-unavailable
             :transport :socket
             :reason (format nil "Could not start control socket server: ~A" condition)))))

(defun control-socket-server-running-p (server)
  "Return true while SERVER is listening."
  (check-type server control-socket-server)
  (let ((thread (%control-socket-server-thread server)))
    (and (not (%control-socket-server-stopped-p server))
         thread
         (thread-alive-p thread))))

(defun stop-control-socket-server (server)
  "Stop SERVER, close its listener and client connections, and return SERVER."
  (check-type server control-socket-server)
  (setf (%control-socket-server-stopped-p server) t)
  (ailh-kernel:with-cleanup-errors-ignored
       (ailh-transport:close-tcp-listener (%control-socket-server-listener server)))
  (let ((thread (%control-socket-server-thread server)))
    (when (and thread (thread-alive-p thread))
      (handler-case
          (join-thread thread :timeout 1)
        (error () nil))))
  (let ((connections nil) (threads nil))
    (with-lock ((%control-socket-server-mutex server))
      (setf connections (%control-socket-server-connections server)
            threads (%control-socket-server-connection-threads server)
            (%control-socket-server-connections server) nil
            (%control-socket-server-connection-threads server) nil))
    (dolist (connection connections)
      (ailh-kernel:with-cleanup-errors-ignored
       (ailh-transport:close-tcp-connection connection)))
    (dolist (connection-thread threads)
      (when (and connection-thread
                 (thread-alive-p connection-thread))
        (handler-case
            (join-thread connection-thread :timeout 0.5)
          (error () nil)))))
  server)
