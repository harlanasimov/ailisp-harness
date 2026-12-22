(in-package #:ailh-transport)

#+sbcl
(eval-when (:compile-toplevel :load-toplevel :execute)
  (require :sb-bsd-sockets))

(defclass native-socket-adapter (socket-adapter)
  ()
  (:documentation "Native SBCL sb-bsd-sockets TCP socket adapter."))

(defclass native-tcp-listener (tcp-listener)
  ((handle :initarg :handle :reader %native-tcp-listener-handle)
   (port :initarg :port :reader %native-tcp-listener-port))
  (:documentation "TCP listener backed by sb-bsd-sockets."))

(defclass native-tcp-connection (tcp-connection)
  ((handle :initarg :handle :reader %native-tcp-connection-handle))
  (:documentation "TCP connection backed by sb-bsd-sockets."))

(defun make-native-socket-adapter ()
  "Create a native socket adapter backed by sb-bsd-sockets."
  (make-instance 'native-socket-adapter))

(defparameter *native-socket-adapter* (make-native-socket-adapter)
  "Shared native TCP socket adapter instance.")

(setf *socket-adapter* *native-socket-adapter*)

#+sbcl
(defun %loopback-address-octets (host)
  (cond
    ((string= host "127.0.0.1") #(127 0 0 1))
    ((string= host "localhost") #(127 0 0 1))
    (t
     (error 'transport-invalid-config
            :reason (format nil "Loopback socket host must be 127.0.0.1 or localhost, got ~S."
                            host)))))

#+sbcl
(defmethod socket-adapter-implementation-name ((adapter native-socket-adapter))
  (declare (ignore adapter))
  :sb-bsd-sockets)

#-sbcl
(defmethod socket-adapter-implementation-name ((adapter native-socket-adapter))
  (declare (ignore adapter))
  :portable)

#+sbcl
(defmethod socket-adapter-open-listener ((adapter native-socket-adapter)
                                         host port backlog)
  (let ((socket (make-instance 'sb-bsd-sockets:inet-socket
                               :type :stream
                               :protocol :tcp)))
    (handler-case
        (progn
          (sb-bsd-sockets:socket-bind socket (%loopback-address-octets host) port)
          (sb-bsd-sockets:socket-listen socket backlog)
          (multiple-value-bind (address bound-port)
              (sb-bsd-sockets:socket-name socket)
            (declare (ignore address))
            (make-instance 'native-tcp-listener
                           :adapter adapter
                           :handle socket
                           :port bound-port)))
      (error (condition)
        (ailh-kernel:with-cleanup-errors-ignored
       (sb-bsd-sockets:socket-close socket))
        (error condition)))))

#-sbcl
(defmethod socket-adapter-open-listener ((adapter native-socket-adapter)
                                         host port backlog)
  (declare (ignore adapter host port backlog))
  (error 'transport-error
         :reason "TCP socket transport requires SBCL."))

#+sbcl
(defmethod socket-adapter-open-connection ((adapter native-socket-adapter)
                                           host port)
  (let ((socket (make-instance 'sb-bsd-sockets:inet-socket
                               :type :stream
                               :protocol :tcp)))
    (handler-case
        (progn
          (sb-bsd-sockets:socket-connect socket (%loopback-address-octets host) port)
          (make-instance 'native-tcp-connection
                         :adapter adapter
                         :handle socket))
      (error (condition)
        (ailh-kernel:with-cleanup-errors-ignored
       (sb-bsd-sockets:socket-close socket))
        (error condition)))))

#-sbcl
(defmethod socket-adapter-open-connection ((adapter native-socket-adapter)
                                           host port)
  (declare (ignore adapter host port))
  (error 'transport-error
         :reason "TCP socket transport requires SBCL."))

#+sbcl
(defmethod socket-adapter-listener-port ((adapter native-socket-adapter)
                                         listener)
  (declare (ignore adapter))
  (%native-tcp-listener-port listener))

#-sbcl
(defmethod socket-adapter-listener-port ((adapter native-socket-adapter)
                                         listener)
  (declare (ignore adapter listener))
  nil)

#+sbcl
(defmethod socket-adapter-listener-readable-p ((adapter native-socket-adapter)
                                               listener timeout)
  (declare (ignore adapter))
  (handler-case
      (and (ailh-platform:wait-until-file-descriptor-usable
            (sb-bsd-sockets:socket-file-descriptor
             (%native-tcp-listener-handle listener))
            :input timeout)
           t)
    (error () nil)))

#-sbcl
(defmethod socket-adapter-listener-readable-p ((adapter native-socket-adapter)
                                               listener timeout)
  (declare (ignore adapter listener timeout))
  nil)

#+sbcl
(defmethod socket-adapter-listener-accept ((adapter native-socket-adapter)
                                           listener)
  (make-instance 'native-tcp-connection
                 :adapter adapter
                 :handle (sb-bsd-sockets:socket-accept
                          (%native-tcp-listener-handle listener))))

#-sbcl
(defmethod socket-adapter-listener-accept ((adapter native-socket-adapter)
                                           listener)
  (declare (ignore adapter listener))
  (error 'transport-error
         :reason "TCP socket transport requires SBCL."))

#+sbcl
(defmethod socket-adapter-listener-close ((adapter native-socket-adapter)
                                          listener)
  (declare (ignore adapter))
  (ailh-kernel:with-cleanup-errors-ignored
       (sb-bsd-sockets:socket-close (%native-tcp-listener-handle listener)))
  nil)

#-sbcl
(defmethod socket-adapter-listener-close ((adapter native-socket-adapter)
                                          listener)
  (declare (ignore adapter listener))
  nil)

#+sbcl
(defmethod socket-adapter-connection-stream ((adapter native-socket-adapter)
                                             connection options)
  (declare (ignore adapter))
  (sb-bsd-sockets:socket-make-stream
   (%native-tcp-connection-handle connection)
   :input (getf options :input)
   :output (getf options :output)
   :buffering (getf options :buffering)
   :external-format (getf options :external-format)))

#-sbcl
(defmethod socket-adapter-connection-stream ((adapter native-socket-adapter)
                                             connection options)
  (declare (ignore adapter connection options))
  (error 'transport-error
         :reason "TCP socket transport requires SBCL."))

#+sbcl
(defmethod socket-adapter-connection-close ((adapter native-socket-adapter)
                                            connection)
  (declare (ignore adapter))
  (ailh-kernel:with-cleanup-errors-ignored
       (sb-bsd-sockets:socket-close (%native-tcp-connection-handle connection)))
  nil)

#-sbcl
(defmethod socket-adapter-connection-close ((adapter native-socket-adapter)
                                            connection)
  (declare (ignore adapter connection))
  nil)
