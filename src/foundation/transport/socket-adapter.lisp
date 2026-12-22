(in-package #:ailh-transport)

(defvar *socket-adapter* nil
  "Dynamically bindable socket adapter used by control transports.")

(defclass socket-adapter ()
  ()
  (:documentation "Protocol for TCP socket operations used by local control transports."))

(defclass tcp-listener ()
  ((adapter :initarg :adapter :reader %socket-endpoint-adapter))
  (:documentation "Abstract listening TCP socket."))

(defclass tcp-connection ()
  ((adapter :initarg :adapter :reader %socket-endpoint-adapter))
  (:documentation "Abstract connected TCP socket."))

(defun current-socket-adapter ()
  "Return the current dynamically bound socket adapter."
  (or *socket-adapter*
      (error 'transport-error
             :reason "No socket adapter is installed.")))

(defun call-with-socket-adapter (adapter function)
  "Invoke FUNCTION with ADAPTER bound as the current socket adapter."
  (check-type adapter socket-adapter)
  (check-type function function)
  (let ((*socket-adapter* adapter))
    (funcall function)))

(defmacro with-socket-adapter ((adapter) &body body)
  "Evaluate BODY with ADAPTER bound as the current socket adapter."
  `(call-with-socket-adapter ,adapter (lambda () ,@body)))

(defgeneric socket-adapter-implementation-name (adapter)
  (:documentation "Return a keyword identifying ADAPTER's socket implementation."))

(defgeneric socket-adapter-open-listener (adapter host port backlog)
  (:documentation "Open a listening TCP socket bound to HOST and PORT using ADAPTER."))

(defgeneric socket-adapter-open-connection (adapter host port)
  (:documentation "Open a TCP connection to HOST and PORT using ADAPTER."))

(defgeneric socket-adapter-listener-port (adapter listener)
  (:documentation "Return the local port bound by LISTENER using ADAPTER."))

(defgeneric socket-adapter-listener-readable-p (adapter listener timeout)
  (:documentation "Return true when LISTENER is readable within TIMEOUT seconds using ADAPTER."))

(defgeneric socket-adapter-listener-accept (adapter listener)
  (:documentation "Accept and return one TCP connection from LISTENER using ADAPTER."))

(defgeneric socket-adapter-listener-close (adapter listener)
  (:documentation "Close LISTENER using ADAPTER."))

(defgeneric socket-adapter-connection-stream (adapter connection options)
  (:documentation "Return a stream for CONNECTION using ADAPTER and plist OPTIONS."))

(defgeneric socket-adapter-connection-close (adapter connection)
  (:documentation "Close CONNECTION using ADAPTER."))

(defun open-tcp-listener (host port &key (backlog 16) (adapter (current-socket-adapter)))
  "Open a TCP listener bound to HOST and PORT and return it.

Only loopback hosts are supported by the control transport adapters."
  (check-type adapter socket-adapter)
  (check-type host string)
  (unless (and (integerp port) (<= 0 port 65535))
    (error 'transport-invalid-config
           :reason (format nil "TCP port must be an integer from 0 to 65535, got ~S." port)))
  (unless (and (integerp backlog) (plusp backlog))
    (error 'transport-invalid-config
           :reason (format nil "TCP backlog must be a positive integer, got ~S." backlog)))
  (socket-adapter-open-listener adapter host port backlog))

(defun open-tcp-connection (host port &key (adapter (current-socket-adapter)))
  "Open a TCP connection to HOST and PORT and return it."
  (check-type adapter socket-adapter)
  (check-type host string)
  (unless (and (integerp port) (<= 1 port 65535))
    (error 'transport-invalid-config
           :reason (format nil "TCP port must be an integer from 1 to 65535, got ~S." port)))
  (socket-adapter-open-connection adapter host port))

(defun tcp-listener-port (listener)
  "Return the local port bound by TCP LISTENER."
  (check-type listener tcp-listener)
  (socket-adapter-listener-port (%socket-endpoint-adapter listener) listener))

(defun tcp-listener-readable-p (listener timeout)
  "Return true when TCP LISTENER becomes readable within TIMEOUT seconds."
  (check-type listener tcp-listener)
  (unless (and (realp timeout) (>= timeout 0))
    (error 'transport-invalid-config
           :reason (format nil "Socket wait timeout must be a non-negative real, got ~S." timeout)))
  (socket-adapter-listener-readable-p (%socket-endpoint-adapter listener) listener timeout))

(defun tcp-listener-accept (listener)
  "Accept and return one TCP connection from LISTENER."
  (check-type listener tcp-listener)
  (socket-adapter-listener-accept (%socket-endpoint-adapter listener) listener))

(defun close-tcp-listener (listener)
  "Close TCP LISTENER and return NIL."
  (check-type listener tcp-listener)
  (socket-adapter-listener-close (%socket-endpoint-adapter listener) listener)
  nil)

(defun tcp-connection-stream (connection
                              &key (input t) (output t)
                                (buffering :none) (external-format :utf-8))
  "Return a stream for TCP CONNECTION with the requested buffering and encoding."
  (check-type connection tcp-connection)
  (socket-adapter-connection-stream
   (%socket-endpoint-adapter connection) connection
   (list :input input
         :output output
         :buffering buffering
         :external-format external-format)))

(defun close-tcp-connection (connection)
  "Close TCP CONNECTION and return NIL."
  (check-type connection tcp-connection)
  (socket-adapter-connection-close (%socket-endpoint-adapter connection) connection)
  nil)
