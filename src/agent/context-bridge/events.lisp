(in-package #:ailh-context-bridge)

;;; Agent session-log and event specializations for the context protocol

(defmethod agent-runtime-log-events ((log session-log))
  (session-log-events log))

(defmethod agent-runtime-log-model-messages ((log session-log))
  (session-log-model-messages log))

(defmethod agent-runtime-log-length ((log session-log))
  (session-log-length log))

(defmethod agent-runtime-log-frozen-p ((log session-log))
  (session-log-frozen-p log))

(defmethod agent-runtime-log-append ((log session-log) event)
  (session-log-append log event))

(defmethod agent-runtime-event-message ((event message-event))
  (message-event-message event))

(defmethod agent-runtime-event-instruction-source ((event instruction-event))
  (instruction-event-source event))

(defmethod agent-runtime-event-instruction-message ((event instruction-event))
  (instruction-event-message event))

(defmethod agent-runtime-event-instruction-digest ((event instruction-event))
  (instruction-event-digest event))

(defmethod agent-runtime-event-instruction-supersedes ((event instruction-event))
  (instruction-event-supersedes event))

(defmethod agent-runtime-event-tool-call ((event tool-call-event))
  (tool-call-event-tool-call event))

(defmethod agent-runtime-event-tool-name ((event tool-result-event))
  (tool-result-event-tool-name event))

(defmethod agent-runtime-event-tool-observation ((event tool-result-event))
  (tool-result-event-observation event))

(defmethod agent-runtime-event-tool-status ((event tool-result-event))
  (tool-result-event-status event))

(defmethod agent-runtime-event-compaction-summary ((event compaction-event))
  (compaction-event-summary event))

(defmethod agent-runtime-event-compaction-start-sequence ((event compaction-event))
  (compaction-event-start-sequence event))

(defmethod agent-runtime-event-compaction-end-sequence ((event compaction-event))
  (compaction-event-end-sequence event))

(defmethod agent-runtime-event-compaction-pruned-sequences ((event compaction-event))
  (compaction-event-pruned-sequences event))

(defmethod agent-runtime-append-compaction-event
    ((log session-log) &key (strategy :region) reason start-sequence end-sequence
                          summary pruned-sequences artifact-references metadata
                          turn step)
  (session-log-append
   log
   (make-compaction-event
    :strategy strategy
    :reason reason
    :start-sequence start-sequence
    :end-sequence end-sequence
    :summary summary
    :pruned-sequences pruned-sequences
    :artifact-references artifact-references
    :metadata metadata
    :turn turn
    :step step)))

(defmethod agent-runtime-append-instruction-event
    ((log session-log) &key source digest message (truncated-p nil)
                          supersedes metadata turn step)
  (session-log-append
   log
   (make-instruction-event
    :source source
    :digest digest
    :message message
    :truncated-p truncated-p
    :supersedes supersedes
    :metadata metadata
    :turn turn
    :step step)))

(defmethod agent-runtime-make-artifact-event
    (&key artifact-id (kind :artifact) locator (media-type "text/plain") size digest
          source-sequence metadata turn step)
  (make-artifact-event
   :artifact-id artifact-id
   :kind kind
   :locator locator
   :media-type media-type
   :size size
   :digest digest
   :source-sequence source-sequence
   :metadata metadata
   :turn turn
   :step step))
