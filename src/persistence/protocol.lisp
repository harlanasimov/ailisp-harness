(in-package #:ailh-persistence)

;;; Session/domain adapter protocol

(defgeneric persistence-session-backend-p (backend)
  (:documentation "Return true when BACKEND implements the persistence session
backend adapter protocol."))

(defmethod persistence-session-backend-p ((backend t))
  (declare (ignore backend))
  nil)

(defgeneric persistence-session-backend-ids (backend)
  (:documentation "Return the session identifiers exposed by BACKEND."))

(defgeneric persistence-session-backend-exists-p (backend session-id)
  (:documentation "Return true when SESSION-ID exists in BACKEND."))

(defgeneric persistence-session-read-events (backend session-id)
  (:documentation "Return SESSION-ID's durable session events in order."))

(defgeneric persistence-session-append-extension-event (backend session-id kind data source)
  (:documentation "Append a durable extension event with KIND/DATA/SOURCE to SESSION-ID
and return the appended event."))

(defgeneric persistence-session-recover-backend (backend session-id)
  (:documentation "Recover SESSION-ID through BACKEND and return true when a
recovered handle was reopened."))

(defgeneric persistence-session-event-record (event)
  (:documentation "Return a normalized, portable plist projection of a session
event for persistence recovery adapters.

The projection contains :TYPE plus optional :TURN, :STEP, :TOOL-CALL-ID,
:TOOL-ID, :PHASE, :EXTENSION-KIND, :EXTENSION-SOURCE, and :EXTENSION-DATA
keys as applicable."))
