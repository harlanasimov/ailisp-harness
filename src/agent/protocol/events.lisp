(in-package #:ailh-agent-protocol)

;;; Event query protocol

(defgeneric agent-runtime-event-type (event)
  (:documentation "Return the keyword event type of EVENT."))

(defgeneric agent-runtime-event-sequence (event)
  (:documentation "Return the monotonic sequence number of EVENT, or NIL."))

(defgeneric agent-runtime-query-events (runtime &key type after-sequence limit)
  (:documentation "Query RUNTIME's event stream in chronological order.

TYPE filters by keyword event type; AFTER-SEQUENCE keeps events with a
greater sequence number; LIMIT bounds the returned list."))

(defun agent-runtime-filter-events (events &key type after-sequence limit)
  "Filter EVENTS with the shared runtime event query semantics."
  (unless (or (null limit)
              (and (integerp limit) (>= limit 0)))
    (%invalid-runtime "Runtime event query limit must be NIL or a non-negative integer, got ~S."
                      limit))
  (unless (or (null after-sequence)
              (and (integerp after-sequence) (>= after-sequence 0)))
    (%invalid-runtime "Runtime event query after-sequence must be NIL or a non-negative integer, got ~S."
                      after-sequence))
  (let ((matched
          (loop for event in events
                for event-type = (agent-runtime-event-type event)
                for sequence = (agent-runtime-event-sequence event)
                when (and (or (null type) (eq type event-type))
                          (or (null after-sequence)
                              (and (integerp sequence)
                                   (> sequence after-sequence))))
                  collect event)))
    (if limit
        (subseq matched 0 (min limit (length matched)))
        matched)))

(defun agent-runtime-latest-event (runtime &key type)
  "Return the latest event for RUNTIME, optionally filtered by TYPE."
  (car (last (agent-runtime-query-events runtime :type type))))
