(in-package #:ailh-kernel)

(defclass lifecycle-event ()
  ((type :initarg :type
         :reader lifecycle-event-type)
   (kernel :initarg :kernel
           :reader lifecycle-event-kernel)
   (plugin :initarg :plugin
           :reader lifecycle-event-plugin)
   (plugin-id :initarg :plugin-id
              :reader lifecycle-event-plugin-id)
   (condition :initarg :condition
              :initform nil
              :reader lifecycle-event-condition)
   (data :initarg :data
         :initform nil
         :reader lifecycle-event-data))
  (:documentation "Structured notification of a plugin lifecycle transition.

TYPE is one of :REGISTERED, :INITIALIZED, :STARTED, :DEGRADED, :WAITING,
:RECOVERED, :STOPPED, :FAILED, or :UNREGISTERED. CONDITION is non-NIL only for
:FAILED events. DATA is optional structured context such as missing service
injections."))

(defclass recording-observer ()
  ((events :initform (make-array 0 :adjustable t :fill-pointer 0)
           :reader %recording-observer-events))
  (:documentation "Lifecycle observer that records every event in order."))

(defun make-recording-observer ()
  "Create and return an empty recording observer."
  (make-instance 'recording-observer))

(defmethod observe-lifecycle-event ((observer recording-observer) event)
  (vector-push-extend event (%recording-observer-events observer))
  event)

(defun recording-observer-events (observer)
  "Return events recorded by OBSERVER in chronological order."
  (check-type observer recording-observer)
  (coerce (%recording-observer-events observer) 'list))

(defun recording-observer-clear (observer)
  "Remove all recorded events from OBSERVER and return OBSERVER."
  (check-type observer recording-observer)
  (setf (fill-pointer (%recording-observer-events observer)) 0)
  observer)
