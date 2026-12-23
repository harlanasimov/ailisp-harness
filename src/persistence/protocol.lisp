(in-package #:ailh-persistence)

;;; Session/domain adapter protocol

(defgeneric persistence-session-adapter-p (adapter)
  (:documentation "Return true when ADAPTER implements the shared persistence
session adapter contract (ids, existence, delete, and a snapshot or event
backend capability)."))

(defmethod persistence-session-adapter-p ((adapter t))
  (declare (ignore adapter))
  nil)

(defgeneric persistence-session-adapter-kind (adapter)
  (:documentation "Return the adapter capability kind, such as :SNAPSHOT-STORE
or :EVENT-BACKEND, or NIL when ADAPTER is not a persistence session adapter."))

(defmethod persistence-session-adapter-kind ((adapter t))
  (declare (ignore adapter))
  nil)

(defgeneric persistence-session-adapter-ids (adapter)
  (:documentation "Return the session identifiers exposed by ADAPTER."))

(defgeneric persistence-session-adapter-exists-p (adapter session-id)
  (:documentation "Return true when SESSION-ID exists in ADAPTER."))

(defmethod persistence-session-adapter-exists-p ((adapter t) session-id)
  (not (null (member session-id (persistence-session-adapter-ids adapter)
                     :test #'equal))))

(defgeneric persistence-session-adapter-delete (adapter session-id)
  (:documentation "Delete SESSION-ID through ADAPTER and return true when removed."))

;;; Snapshot store capability

(defgeneric persistence-session-snapshot-p (adapter)
  (:documentation "Return true when ADAPTER stores whole session snapshots."))

(defmethod persistence-session-snapshot-p ((adapter t))
  (declare (ignore adapter))
  nil)

(defgeneric persistence-session-snapshot-save (adapter session)
  (:documentation "Persist SESSION snapshot in ADAPTER and return SESSION."))

(defgeneric persistence-session-snapshot-load (adapter session-id)
  (:documentation "Load and return the SESSION snapshot for SESSION-ID from ADAPTER."))

;;; Event backend capability

(defgeneric persistence-session-backend-p (backend)
  (:documentation "Return true when BACKEND implements the persistence session
event-backend adapter contract."))

(defmethod persistence-session-backend-p ((backend t))
  (declare (ignore backend))
  nil)

(defgeneric persistence-session-backend-ids (backend)
  (:documentation "Return the session identifiers exposed by BACKEND."))

(defmethod persistence-session-backend-ids ((backend t))
  (persistence-session-adapter-ids backend))

(defgeneric persistence-session-backend-exists-p (backend session-id)
  (:documentation "Return true when SESSION-ID exists in BACKEND."))

(defmethod persistence-session-backend-exists-p ((backend t) session-id)
  (persistence-session-adapter-exists-p backend session-id))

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
