(in-package #:lisp-harness.control)

#+sbcl
(eval-when (:compile-toplevel :load-toplevel :execute)
  (require :sb-bsd-sockets))

;;; Line-delimited local control transports

(defun control-handle-line (host line)
  "Decode one request LINE, dispatch it, and return a response envelope.

Malformed wire data yields a structured :INVALID-REQUEST response with a NIL id."
  (check-type host <control-host>)
  (handler-case
      (let ((form (decode-control-message line)))
        (control-host-dispatch host form))
    (control-protocol-error (condition)
      (let ((error (condition->control-error condition)))
        (control-error-response nil
                                (getf error :code)
                                (getf error :message)
                                :details (getf error :details))))
    (harness-error (condition)
      (let ((error (condition->control-error condition)))
        (control-error-response nil
                                (getf error :code)
                                (getf error :message)
                                :details (getf error :details))))
    (error (condition)
      (let ((error (condition->control-error condition)))
        (control-error-response nil
                                (getf error :code)
                                (getf error :message)
                                :details (getf error :details))))))

(defun control-serve-stream (host &key (input *standard-input*) (output *standard-output*))
  "Serve line-delimited control requests from INPUT and write responses to OUTPUT.

Returns NIL at end of input. Blank lines are ignored."
  (check-type host <control-host>)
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

#+sbcl
(defclass <control-socket-server> ()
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

#+sbcl
(defun %control-socket-remove-connection (server connection)
  (sb-thread:with-mutex ((%control-socket-server-mutex server))
    (setf (%control-socket-server-connections server)
          (remove connection (%control-socket-server-connections server)))))

#+sbcl
(defun %control-socket-serve-connection (server connection)
  (unwind-protect
       (handler-case
           (let ((stream (sb-bsd-sockets:socket-make-stream
                          connection
                          :input t
                          :output t
                          :buffering :none
                          :external-format :utf-8)))
             (unwind-protect
                  (control-serve-stream (control-socket-server-host server)
                                        :input stream
                                        :output stream)
               (ignore-errors (finish-output stream))
               (ignore-errors (close stream))))
         (error () nil))
    (%control-socket-remove-connection server connection)
    (ignore-errors (sb-bsd-sockets:socket-close connection))))

#+sbcl
(defun start-control-socket-server (host &key (host-address "127.0.0.1") (port 0))
  "Start a loopback-only TCP control server for HOST and return it.

Only 127.0.0.1 is accepted; the bound port is available from
CONTROL-SOCKET-SERVER-PORT. Requests still require HOST's auth token."
  (check-type host <control-host>)
  (unless (string= host-address "127.0.0.1")
    (error 'control-transport-unavailable
           :transport :socket
           :reason "Control socket transport only binds loopback address 127.0.0.1."))
  (unless (and (integerp port) (<= 0 port 65535))
    (error 'invalid-control-request
           :reason "Control socket port must be an integer from 0 to 65535."))
  (let ((listener (make-instance 'sb-bsd-sockets:inet-socket
                                 :type :stream
                                 :protocol :tcp)))
    (handler-case
        (progn
          (sb-bsd-sockets:socket-bind listener #(127 0 0 1) port)
          (sb-bsd-sockets:socket-listen listener 16)
          (multiple-value-bind (address bound-port)
              (sb-bsd-sockets:socket-name listener)
            (declare (ignore address))
            (let ((server
                    (make-instance '<control-socket-server>
                                   :host host
                                   :listener listener
                                   :port bound-port
                                   :host-address host-address
                                   :mutex (sb-thread:make-mutex
                                           :name "control-socket-server"))))
              (setf (%control-socket-server-thread server)
                    (sb-thread:make-thread
                     (lambda ()
                       (loop until (%control-socket-server-stopped-p server)
                             do (handler-case
                                    (when (sb-sys:wait-until-fd-usable
                                           (sb-bsd-sockets:socket-file-descriptor
                                            (%control-socket-server-listener server))
                                           :input 0.05)
                                      (let ((connection
                                              (sb-bsd-sockets:socket-accept
                                               (%control-socket-server-listener server))))
                                        (if (%control-socket-server-stopped-p server)
                                            (ignore-errors
                                              (sb-bsd-sockets:socket-close connection))
                                            (progn
                                              (sb-thread:with-mutex
                                                  ((%control-socket-server-mutex server))
                                                (setf (%control-socket-server-connections server)
                                                      (cons connection
                                                            (%control-socket-server-connections server))))
                                              (let ((thread
                                                      (sb-thread:make-thread
                                                       (lambda ()
                                                         (%control-socket-serve-connection
                                                          server connection))
                                                       :name "control-socket-connection")))
                                                (sb-thread:with-mutex
                                                    ((%control-socket-server-mutex server))
                                                  (setf (%control-socket-server-connection-threads server)
                                                        (cons thread
                                                              (%control-socket-server-connection-threads
                                                               server)))))))))
                                  (error () nil))))
                     :name "control-socket-accept"))
              server)))
      (error (condition)
        (ignore-errors (sb-bsd-sockets:socket-close listener))
        (error 'control-transport-unavailable
               :transport :socket
               :reason (format nil "Could not start control socket server: ~A" condition))))))

#+sbcl
(defun control-socket-server-running-p (server)
  "Return true while SERVER is listening."
  (check-type server <control-socket-server>)
  (let ((thread (%control-socket-server-thread server)))
    (and (not (%control-socket-server-stopped-p server))
         thread
         (sb-thread:thread-alive-p thread))))

#+sbcl
(defun stop-control-socket-server (server)
  "Stop SERVER, close its listener and client connections, and return SERVER."
  (check-type server <control-socket-server>)
  (setf (%control-socket-server-stopped-p server) t)
  (ignore-errors (sb-bsd-sockets:socket-close (%control-socket-server-listener server)))
  (let ((thread (%control-socket-server-thread server)))
    (when (and thread (sb-thread:thread-alive-p thread))
      (handler-case
          (sb-ext:with-timeout 1
            (sb-thread:join-thread thread))
        (error () nil))))
  (let ((connections nil) (threads nil))
    (sb-thread:with-mutex ((%control-socket-server-mutex server))
      (setf connections (%control-socket-server-connections server)
            threads (%control-socket-server-connection-threads server)
            (%control-socket-server-connections server) nil
            (%control-socket-server-connection-threads server) nil))
    (dolist (connection connections)
      (ignore-errors (sb-bsd-sockets:socket-close connection)))
    (dolist (connection-thread threads)
      (when (and connection-thread
                 (sb-thread:thread-alive-p connection-thread))
        (handler-case
            (sb-ext:with-timeout 0.5
              (sb-thread:join-thread connection-thread))
          (error () nil)))))
  server)

#-sbcl
(defun start-control-socket-server (host &key host-address port)
  (declare (ignore host host-address port))
  (error 'control-transport-unavailable
         :transport :socket
         :reason "Socket control transport requires SBCL."))
