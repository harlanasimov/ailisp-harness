(in-package #:ailh-platform)

(defclass fake-runtime-adapter (runtime-adapter)
  ((implementation-name :initarg :implementation-name
                        :initform :fake
                        :reader %fake-runtime-adapter-implementation-name)
   (threading-supported-p :initarg :threading-supported-p
                          :initform nil
                          :reader fake-runtime-adapter-threading-supported-p)
   (program-supported-p :initarg :program-supported-p
                        :initform nil
                        :reader %fake-runtime-adapter-program-supported-p)
   (environment :initarg :environment
                :initform nil
                :reader fake-runtime-adapter-environment)
   (overrides :initarg :overrides
              :initform nil
              :accessor %fake-runtime-adapter-overrides)
   (calls :initform nil
          :accessor %fake-runtime-adapter-calls))
  (:documentation "Mock runtime adapter that records operations and allows per-operation overrides.

Overrides are keyed by operation keywords such as :GETENV, :CALL-WITH-TIMEOUT,
:RUN-PROGRAM, :MAKE-THREAD, :WAIT-UNTIL-FD-USABLE, or :FILE-KIND."))

(defun make-fake-runtime-adapter
    (&key (implementation-name :fake)
          threading-supported-p
          program-supported-p
          environment
          overrides)
  "Create a mock runtime adapter recording operations and optional OVERRIDES."
  (make-instance 'fake-runtime-adapter
                 :implementation-name implementation-name
                 :threading-supported-p (not (null threading-supported-p))
                 :program-supported-p (not (null program-supported-p))
                 :environment environment
                 :overrides overrides))

(defun fake-runtime-adapter-calls (adapter)
  "Return recorded operations for fake runtime ADAPTER in chronological order.

Each entry is a cons whose car is the operation keyword and whose cdr is the
argument list passed to that operation."
  (check-type adapter fake-runtime-adapter)
  (reverse (copy-list (%fake-runtime-adapter-calls adapter))))

(defun fake-runtime-adapter-clear-calls (adapter)
  "Clear recorded operations for fake runtime ADAPTER and return ADAPTER."
  (check-type adapter fake-runtime-adapter)
  (setf (%fake-runtime-adapter-calls adapter) nil)
  adapter)

(defun fake-runtime-adapter-override (adapter operation)
  "Return the override function for OPERATION on fake runtime ADAPTER, or NIL."
  (check-type adapter fake-runtime-adapter)
  (cdr (assoc operation (%fake-runtime-adapter-overrides adapter))))

(defun (setf fake-runtime-adapter-override) (function adapter operation)
  "Install or remove the override FUNCTION for OPERATION on fake runtime ADAPTER."
  (check-type adapter fake-runtime-adapter)
  (let ((overrides (%fake-runtime-adapter-overrides adapter)))
    (when function
      (check-type function function))
    (setf (%fake-runtime-adapter-overrides adapter)
          (if function
              (let ((entry (assoc operation overrides)))
                (if entry
                    (progn (setf (cdr entry) function) overrides)
                    (acons operation function overrides)))
              (remove operation overrides :key #'car)))
    function))

(defun %fake-runtime-adapter-dispatch (adapter operation arguments default-function)
  (push (cons operation arguments) (%fake-runtime-adapter-calls adapter))
  (let ((override (fake-runtime-adapter-override adapter operation)))
    (if override
        (apply override arguments)
        (funcall default-function))))

(defmacro %define-fake-runtime-adapter-method (operation name arguments &body default)
  `(defmethod ,name ((adapter fake-runtime-adapter) ,@arguments)
     (%fake-runtime-adapter-dispatch
      adapter ,operation (list ,@arguments)
      (lambda () ,@default))))

(%define-fake-runtime-adapter-method :implementation-name
    runtime-adapter-implementation-name ()
  (%fake-runtime-adapter-implementation-name adapter))

(%define-fake-runtime-adapter-method :threading-supported-p
    runtime-adapter-threading-supported-p ()
  (fake-runtime-adapter-threading-supported-p adapter))

(%define-fake-runtime-adapter-method :program-supported-p
    runtime-adapter-program-supported-p ()
  (%fake-runtime-adapter-program-supported-p adapter))

(%define-fake-runtime-adapter-method :call-with-timeout
    runtime-adapter-call-with-timeout (timeout function)
  (funcall function))

(%define-fake-runtime-adapter-method :string-to-octets
    runtime-adapter-string-to-octets (string)
  (runtime-adapter-string-to-octets *native-runtime-adapter* string))

(%define-fake-runtime-adapter-method :octets-to-string
    runtime-adapter-octets-to-string (octets)
  (runtime-adapter-octets-to-string *native-runtime-adapter* octets))

(%define-fake-runtime-adapter-method :getenv
    runtime-adapter-getenv (name)
  (cdr (assoc name (fake-runtime-adapter-environment adapter) :test #'string=)))

(%define-fake-runtime-adapter-method :finite-float-p
    runtime-adapter-finite-float-p (value)
  (runtime-adapter-finite-float-p *native-runtime-adapter* value))

(%define-fake-runtime-adapter-method :command-line-arguments
    runtime-adapter-command-line-arguments ()
  nil)

(%define-fake-runtime-adapter-method :runtime-pathname
    runtime-adapter-runtime-pathname ()
  nil)

(%define-fake-runtime-adapter-method :core-pathname
    runtime-adapter-core-pathname ()
  nil)

(%define-fake-runtime-adapter-method :make-mutex
    runtime-adapter-make-mutex (name)
  (list :fake-mutex name))

(%define-fake-runtime-adapter-method :call-with-mutex
    runtime-adapter-call-with-mutex (mutex function)
  (funcall function))

(%define-fake-runtime-adapter-method :make-thread
    runtime-adapter-make-thread (function name)
  (let ((result nil)
        (error nil))
    (handler-case
        (setf result (funcall function))
      (error (condition)
        (setf error condition)))
    (list :fake-thread result error)))

(%define-fake-runtime-adapter-method :join-thread
    runtime-adapter-join-thread (thread timeout)
  (if (and (consp thread) (eq (first thread) :fake-thread))
      (let ((error (third thread)))
        (if error
            (error error)
            (second thread)))
      thread))

(%define-fake-runtime-adapter-method :thread-alive-p
    runtime-adapter-thread-alive-p (thread)
  nil)

(%define-fake-runtime-adapter-method :run-program
    runtime-adapter-run-program (program arguments options)
  (error 'platform-unavailable
         :operation :run-program
         :reason "Fake runtime adapter does not execute external programs."))

(%define-fake-runtime-adapter-method :process-alive-p
    runtime-adapter-process-alive-p (process)
  nil)

(%define-fake-runtime-adapter-method :process-pid
    runtime-adapter-process-pid (process)
  nil)

(%define-fake-runtime-adapter-method :process-exit-code
    runtime-adapter-process-exit-code (process)
  nil)

(%define-fake-runtime-adapter-method :process-kill
    runtime-adapter-process-kill (process signal)
  nil)

(%define-fake-runtime-adapter-method :process-wait
    runtime-adapter-process-wait (process timeout)
  nil)

(%define-fake-runtime-adapter-method :process-close
    runtime-adapter-process-close (process)
  nil)

(%define-fake-runtime-adapter-method :process-input
    runtime-adapter-process-input (process)
  nil)

(%define-fake-runtime-adapter-method :process-output
    runtime-adapter-process-output (process)
  nil)

(%define-fake-runtime-adapter-method :process-pty
    runtime-adapter-process-pty (process)
  nil)

(%define-fake-runtime-adapter-method :kill-pid
    runtime-adapter-kill-pid (pid signal)
  nil)

(%define-fake-runtime-adapter-method :pid-alive-p
    runtime-adapter-pid-alive-p (pid)
  nil)

(%define-fake-runtime-adapter-method :stream-file-descriptor
    runtime-adapter-stream-file-descriptor (stream)
  nil)

(%define-fake-runtime-adapter-method :wait-until-fd-usable
    runtime-adapter-wait-until-fd-usable (fd direction timeout)
  nil)

(%define-fake-runtime-adapter-method :sync-stream
    runtime-adapter-sync-stream (stream)
  nil)

(%define-fake-runtime-adapter-method :sync-file
    runtime-adapter-sync-file (path)
  nil)

(%define-fake-runtime-adapter-method :sync-directory
    runtime-adapter-sync-directory (path)
  nil)

(%define-fake-runtime-adapter-method :make-private-directory
    runtime-adapter-make-private-directory (path)
  nil)

(%define-fake-runtime-adapter-method :set-private-file-mode
    runtime-adapter-set-private-file-mode (path)
  nil)

(%define-fake-runtime-adapter-method :remove-directory
    runtime-adapter-remove-directory (path)
  nil)

(%define-fake-runtime-adapter-method :file-kind
    runtime-adapter-file-kind (path)
  nil)

(%define-fake-runtime-adapter-method :call-with-interrupt-handler
    runtime-adapter-call-with-interrupt-handler (signal handler function)
  (funcall function))

(%define-fake-runtime-adapter-method :save-image
    runtime-adapter-save-image (path options)
  nil)
