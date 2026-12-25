(in-package #:ailh-kernel)

(defconstant +diagnostics-context-key+ :ailh-kernel/diagnostics
  "Kernel infrastructure context key storing the optional diagnostics sink.

Production code outside AILH-KERNEL-DIAGNOSTICS must use
CONTEXT-DIAGNOSTICS-SINK instead of reading this key directly.")

(defclass diagnostics-sink ()
  ()
  (:documentation "Base class for diagnostics sinks injected through the context."))

(defgeneric diagnostics-write (sink level message &key data)
  (:documentation "Write diagnostic MESSAGE at LEVEL to SINK.

LEVEL is one of :DEBUG, :INFO, :WARN, or :ERROR. DATA is an optional plist
of structured details."))

(defclass null-diagnostics (diagnostics-sink)
  ()
  (:documentation "Diagnostics sink that discards every message."))

(defmethod diagnostics-write ((sink null-diagnostics) level message &key data)
  (declare (ignore sink level message data))
  nil)

(defclass stream-diagnostics (diagnostics-sink)
  ((stream :initarg :stream
           :initform *error-output*
           :reader diagnostics-stream))
  (:documentation "Diagnostics sink that prints messages to a character stream."))

(defmethod diagnostics-write ((sink stream-diagnostics) level message &key data)
  (let ((stream (diagnostics-stream sink)))
    (format stream "[~A] ~A~@[ ~S~]~%"
            (string-upcase level)
            message
            data)
    message))

(defclass recording-diagnostics (diagnostics-sink)
  ((entries :initform (make-array 0 :adjustable t :fill-pointer 0)
            :reader %recording-diagnostics-entries))
  (:documentation "Diagnostics sink that records entries in memory for tests and introspection."))

(defun make-recording-diagnostics ()
  "Create and return an empty recording diagnostics sink."
  (make-instance 'recording-diagnostics))

(defmethod diagnostics-write ((sink recording-diagnostics) level message &key data)
  (vector-push-extend (list :level level :message message :data data)
                      (%recording-diagnostics-entries sink))
  message)

(defun recording-diagnostics-entries (sink)
  "Return diagnostics entries recorded by SINK in chronological order.

Each entry is a fresh plist of the form (:LEVEL level :MESSAGE message
:DATA data)."
  (check-type sink recording-diagnostics)
  (mapcar #'copy-list
          (coerce (%recording-diagnostics-entries sink) 'list)))

(defun recording-diagnostics-clear (sink)
  "Remove all recorded entries from SINK and return SINK."
  (check-type sink recording-diagnostics)
  (setf (fill-pointer (%recording-diagnostics-entries sink)) 0)
  sink)

(defun context-diagnostics-sink (context)
  "Return CONTEXT's optional diagnostics sink, or NIL when none is installed.

The diagnostics sink is a reviewed kernel infrastructure binding rather than a
service-registry service so diagnostics remain available during plugin startup,
failure paths, and standalone composition."
  (check-type context context)
  (context-get context +diagnostics-context-key+ nil))

(defun diagnostics-emit (context level message &key data)
  "Emit diagnostic MESSAGE at LEVEL through the diagnostics sink in CONTEXT.

Return true when a sink handled the message, or NIL when no sink is registered
or the sink signaled an error. Diagnostics are best-effort and must never
interrupt kernel operation."
  (check-type context context)
  (check-type level (member :debug :info :warn :error))
  (check-type message string)
  (let ((sink (context-diagnostics-sink context)))
    (when sink
      (handler-case
          (progn
            (diagnostics-write sink level message :data data)
            t)
        (error ()
          nil)))))
