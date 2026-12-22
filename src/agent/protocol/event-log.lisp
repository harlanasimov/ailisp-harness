(in-package #:ailh-agent-protocol)

;;; Context event/log protocol

(defclass agent-runtime-log ()
  ()
  (:documentation "Marker class for an append-only runtime event log used by
protocol-based context governance. Concrete agent session logs subclass it and
implement the log/event protocol methods below."))

(defgeneric agent-runtime-log-events (log)
  (:documentation "Return LOG's events in chronological order as a fresh list."))

(defgeneric agent-runtime-log-model-messages (log)
  (:documentation "Return LOG's model-visible message projection."))

(defgeneric agent-runtime-log-length (log)
  (:documentation "Return the number of events in LOG."))

(defgeneric agent-runtime-log-frozen-p (log)
  (:documentation "Return true when LOG is frozen and rejects appends."))

(defgeneric agent-runtime-log-append (log event)
  (:documentation "Append EVENT to LOG and return EVENT."))

(defgeneric agent-runtime-event-message (event)
  (:documentation "Return the MESSAGE payload of a :MESSAGE runtime event."))

(defgeneric agent-runtime-event-instruction-source (event)
  (:documentation "Return the source path of an :INSTRUCTION runtime event."))

(defgeneric agent-runtime-event-instruction-message (event)
  (:documentation "Return the MESSAGE payload of an :INSTRUCTION runtime event."))

(defgeneric agent-runtime-event-instruction-digest (event)
  (:documentation "Return the content digest of an :INSTRUCTION runtime event."))

(defgeneric agent-runtime-event-instruction-supersedes (event)
  (:documentation "Return the superseded sequences of an :INSTRUCTION runtime event."))

(defgeneric agent-runtime-event-tool-call (event)
  (:documentation "Return the TOOL-CALL payload of a :TOOL-CALL runtime event."))

(defgeneric agent-runtime-event-tool-name (event)
  (:documentation "Return the tool name of a :TOOL-RESULT runtime event."))

(defgeneric agent-runtime-event-tool-observation (event)
  (:documentation "Return the observation text of a :TOOL-RESULT runtime event."))

(defgeneric agent-runtime-event-tool-status (event)
  (:documentation "Return the status keyword of a :TOOL-RESULT runtime event."))

(defgeneric agent-runtime-event-compaction-summary (event)
  (:documentation "Return the summary message of a :COMPACTION runtime event, or NIL."))

(defgeneric agent-runtime-event-compaction-start-sequence (event)
  (:documentation "Return the start sequence of a :COMPACTION runtime event, or NIL."))

(defgeneric agent-runtime-event-compaction-end-sequence (event)
  (:documentation "Return the end sequence of a :COMPACTION runtime event, or NIL."))

(defgeneric agent-runtime-event-compaction-pruned-sequences (event)
  (:documentation "Return the pruned sequences of a :COMPACTION runtime event."))

(defgeneric agent-runtime-append-compaction-event
    (log &key strategy reason start-sequence end-sequence summary
         pruned-sequences artifact-references metadata turn step)
  (:documentation "Construct and append a :COMPACTION event to LOG, returning the event."))

(defgeneric agent-runtime-append-instruction-event
    (log &key source digest message truncated-p supersedes metadata turn step)
  (:documentation "Construct and append an :INSTRUCTION event to LOG, returning the event."))

(defgeneric agent-runtime-make-artifact-event
    (&key artifact-id kind locator media-type size digest source-sequence
          metadata turn step)
  (:documentation "Construct an :ARTIFACT runtime event for an artifact payload."))
