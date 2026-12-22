(in-package #:ailh-transport)

(defclass fake-tcp-listener (tcp-listener)
  ((port :initarg :port :initform 0 :reader %fake-tcp-listener-port)
   (closed-p :initform nil :accessor %fake-tcp-listener-closed-p))
  (:documentation "Mock TCP listener returned by the fake socket adapter."))

(defclass fake-tcp-connection (tcp-connection)
  ((stream :initarg :stream :reader %fake-tcp-connection-stream)
   (closed-p :initform nil :accessor %fake-tcp-connection-closed-p))
  (:documentation "Mock TCP connection backed by an in-memory stream."))

(defclass fake-socket-adapter (socket-adapter)
  ((implementation-name :initarg :implementation-name
                        :initform :fake
                        :reader %fake-socket-adapter-implementation-name)
   (listener-port :initarg :listener-port
                  :initform 0
                  :reader fake-socket-adapter-listener-port)
   (overrides :initarg :overrides
              :initform nil
              :accessor %fake-socket-adapter-overrides)
   (calls :initform nil
          :accessor %fake-socket-adapter-calls))
  (:documentation "Mock socket adapter recording operations and allowing per-operation overrides.

Overrides are keyed by operation keywords such as :OPEN-LISTENER,
:LISTENER-ACCEPT, :LISTENER-READABLE-P, :OPEN-CONNECTION, or :CONNECTION-STREAM."))

(defun make-fake-socket-adapter (&key (implementation-name :fake)
                                      (listener-port 0)
                                      overrides)
  "Create a mock socket adapter recording operations and optional OVERRIDES."
  (make-instance 'fake-socket-adapter
                 :implementation-name implementation-name
                 :listener-port listener-port
                 :overrides overrides))

(defun make-fake-tcp-listener (&key adapter (port 0))
  "Create a mock TCP listener bound to ADAPTER and PORT."
  (make-instance 'fake-tcp-listener
                 :adapter adapter
                 :port port))

(defun make-fake-tcp-connection (&key adapter stream input output)
  "Create a mock TCP connection backed by STREAM or INPUT/OUTPUT streams."
  (unless stream
    (setf stream (make-two-way-stream
                  (or input (make-string-input-stream ""))
                  (or output (make-string-output-stream)))))
  (make-instance 'fake-tcp-connection
                 :adapter adapter
                 :stream stream))

(defun fake-socket-adapter-calls (adapter)
  "Return recorded operations for fake socket ADAPTER in chronological order.

Each entry is a cons whose car is the operation keyword and whose cdr is the
argument list passed to that operation."
  (check-type adapter fake-socket-adapter)
  (reverse (copy-list (%fake-socket-adapter-calls adapter))))

(defun fake-socket-adapter-clear-calls (adapter)
  "Clear recorded operations for fake socket ADAPTER and return ADAPTER."
  (check-type adapter fake-socket-adapter)
  (setf (%fake-socket-adapter-calls adapter) nil)
  adapter)

(defun fake-socket-adapter-override (adapter operation)
  "Return the override function for OPERATION on fake socket ADAPTER, or NIL."
  (check-type adapter fake-socket-adapter)
  (cdr (assoc operation (%fake-socket-adapter-overrides adapter))))

(defun (setf fake-socket-adapter-override) (function adapter operation)
  "Install or remove the override FUNCTION for OPERATION on fake socket ADAPTER."
  (check-type adapter fake-socket-adapter)
  (let ((overrides (%fake-socket-adapter-overrides adapter)))
    (when function
      (check-type function function))
    (setf (%fake-socket-adapter-overrides adapter)
          (if function
              (let ((entry (assoc operation overrides)))
                (if entry
                    (progn (setf (cdr entry) function) overrides)
                    (acons operation function overrides)))
              (remove operation overrides :key #'car)))
    function))

(defun %fake-socket-adapter-dispatch (adapter operation arguments default-function)
  (push (cons operation arguments) (%fake-socket-adapter-calls adapter))
  (let ((override (fake-socket-adapter-override adapter operation)))
    (if override
        (apply override arguments)
        (funcall default-function))))

(defmacro %define-fake-socket-adapter-method (operation name arguments &body default)
  `(defmethod ,name ((adapter fake-socket-adapter) ,@arguments)
     (%fake-socket-adapter-dispatch
      adapter ,operation (list ,@arguments)
      (lambda () ,@default))))

(%define-fake-socket-adapter-method :implementation-name
    socket-adapter-implementation-name ()
  (%fake-socket-adapter-implementation-name adapter))

(%define-fake-socket-adapter-method :open-listener
    socket-adapter-open-listener (host port backlog)
  (make-fake-tcp-listener :adapter adapter
                          :port (if (zerop port)
                                    (fake-socket-adapter-listener-port adapter)
                                    port)))

(%define-fake-socket-adapter-method :open-connection
    socket-adapter-open-connection (host port)
  (make-fake-tcp-connection :adapter adapter))

(%define-fake-socket-adapter-method :listener-port
    socket-adapter-listener-port (listener)
  (%fake-tcp-listener-port listener))

(%define-fake-socket-adapter-method :listener-readable-p
    socket-adapter-listener-readable-p (listener timeout)
  nil)

(%define-fake-socket-adapter-method :listener-accept
    socket-adapter-listener-accept (listener)
  (make-fake-tcp-connection :adapter adapter))

(%define-fake-socket-adapter-method :listener-close
    socket-adapter-listener-close (listener)
  (setf (%fake-tcp-listener-closed-p listener) t)
  nil)

(%define-fake-socket-adapter-method :connection-stream
    socket-adapter-connection-stream (connection options)
  (%fake-tcp-connection-stream connection))

(%define-fake-socket-adapter-method :connection-close
    socket-adapter-connection-close (connection)
  (setf (%fake-tcp-connection-closed-p connection) t)
  nil)
