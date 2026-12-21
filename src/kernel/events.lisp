(in-package #:lisp-harness.kernel)

(defclass <lifecycle-event> ()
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
              :reader lifecycle-event-condition))
  (:documentation "Structured notification of a plugin lifecycle transition.

TYPE is one of :REGISTERED, :INITIALIZED, :STARTED, :STOPPED, :FAILED, or
:UNREGISTERED. CONDITION is non-NIL only for :FAILED events."))

(defclass <recording-observer> ()
  ((events :initform (make-array 0 :adjustable t :fill-pointer 0)
           :reader %recording-observer-events))
  (:documentation "Lifecycle observer that records every event in order."))

(defun make-recording-observer ()
  "Create and return an empty recording observer."
  (make-instance '<recording-observer>))

(defmethod observe-lifecycle-event ((observer <recording-observer>) event)
  (vector-push-extend event (%recording-observer-events observer))
  event)

(defun recording-observer-events (observer)
  "Return events recorded by OBSERVER in chronological order."
  (check-type observer <recording-observer>)
  (coerce (%recording-observer-events observer) 'list))

(defun recording-observer-clear (observer)
  "Remove all recorded events from OBSERVER and return OBSERVER."
  (check-type observer <recording-observer>)
  (setf (fill-pointer (%recording-observer-events observer)) 0)
  observer)
