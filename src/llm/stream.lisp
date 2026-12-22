(in-package #:ailh-llm)

;;; Cooperative cancellation protocol

(defmethod llm-cancellation-requested-p ((token null))
  (declare (ignore token))
  nil)

(defmethod llm-cancellation-requested-p ((token function))
  (funcall token))

;;; Block assembler

(defclass stream-block-entry ()
  ((index :initarg :index
          :reader stream-block-entry-index)
   (type :initarg :type
         :reader stream-block-entry-type)
   (metadata :initarg :metadata
             :initform nil
             :reader stream-block-entry-metadata)
   (parts :initform '()
          :accessor %stream-block-entry-parts)
   (tool-call-id :initform nil
                 :accessor %stream-block-entry-tool-call-id)
   (tool-call-name :initform nil
                   :accessor %stream-block-entry-tool-call-name)
   (arguments :initform nil
              :accessor %stream-block-entry-arguments)
   (content-block :initform nil
                  :accessor %stream-block-entry-content-block)
   (closed-p :initform nil
             :accessor %stream-block-entry-closed-p)
   (implicit-p :initarg :implicit-p
               :initform nil
               :reader stream-block-entry-implicit-p)))

(defun %invalid-stream-sequence (format-control &rest arguments)
  (error 'invalid-stream-event
         :reason (apply #'format nil format-control arguments)))

(defun %stream-block-merge-arguments (existing delta)
  (let ((result (copy-list existing)))
    (loop for (key value) on delta by #'cddr
          do (let ((pair (member key result :test #'eq)))
               ;; MEMBER returns tail starting at key; key is followed by value.
               (if pair
                   (setf (second pair) value)
                   (setf result (append result (list key value))))))
    result))

(defclass stream-block-assembler ()
  ((entries :initform (make-hash-table :test #'eql))
   (order :initform '())
   (event-count :initform 0
                :accessor %stream-block-assembler-event-count)
   (timing :initform '()
           :accessor %stream-block-assembler-timing-reversed)
   (finished-p :initform nil
               :accessor %stream-block-assembler-finished-p)
   (finish-event :initform nil
                 :accessor %stream-block-assembler-finish-event)
   (usage-event :initform nil
                :accessor %stream-block-assembler-usage-event))
  (:documentation "Validates and assembles v2 stream chunks into ordered content blocks."))

(defun make-stream-block-assembler ()
  "Create an empty STREAM-BLOCK-ASSEMBLER."
  (make-instance 'stream-block-assembler))

(defun %assembler-entry (assembler index)
  (gethash index (slot-value assembler 'entries)))

(defun %assembler-open-entry (assembler index type metadata implicit-p)
  (when (%assembler-entry assembler index)
    (%invalid-stream-sequence "Block index ~D was already opened." index))
  (let ((entry (make-instance 'stream-block-entry
                              :index index
                              :type type
                              :metadata metadata
                              :implicit-p implicit-p)))
    (setf (gethash index (slot-value assembler 'entries)) entry)
    (setf (slot-value assembler 'order)
          (append (slot-value assembler 'order) (list index)))
    entry))

(defun %assembler-require-open-entry (assembler index expected-type description)
  (let ((entry (%assembler-entry assembler index)))
    (unless entry
      (%invalid-stream-sequence "~A references unopened block index ~D." description index))
    (unless (eq (stream-block-entry-type entry) expected-type)
      (%invalid-stream-sequence "~A expects block ~D of type ~S, found ~S."
                               description index expected-type
                               (stream-block-entry-type entry)))
    (when (%stream-block-entry-closed-p entry)
      (%invalid-stream-sequence "~A targets closed block index ~D." description index))
    entry))

(defun stream-block-assembler-feed (assembler event &key index elapsed-seconds)
  "Validate and feed one stream EVENT into ASSEMBLER.

Returns EVENT. Invalid block ordering or malformed chunks signal
INVALID-STREAM-EVENT fail-closed."
  (check-type assembler stream-block-assembler)
  (check-type event stream-event)
  (when (%stream-block-assembler-finished-p assembler)
    (%invalid-stream-sequence "Received ~S after terminal stream finish."
                              (stream-event-kind event)))
  (let ((ordinal (incf (%stream-block-assembler-event-count assembler)))
        (effective-index (or index (stream-event-index event)))
        (effective-elapsed (or elapsed-seconds
                               (stream-event-elapsed-seconds event))))
    (unless (or (null effective-index) (and (integerp effective-index) (>= effective-index 0)))
      (%invalid-stream-sequence "Event timing index must be NIL or non-negative integer, got ~S."
                                effective-index))
    (unless (or (null effective-elapsed) (and (realp effective-elapsed) (>= effective-elapsed 0)))
      (%invalid-stream-sequence "Event elapsed time must be NIL or non-negative real, got ~S."
                                effective-elapsed))
    (push (list :ordinal ordinal
                :kind (stream-event-kind event)
                :index effective-index
                :elapsed-seconds effective-elapsed)
          (%stream-block-assembler-timing-reversed assembler)))
  (cond
    ((typep event 'block-start)
     (%assembler-open-entry assembler
                            (block-start-block-index event)
                            (block-start-block-type event)
                            (block-start-metadata event)
                            nil))
    ((typep event 'text-delta)
     (let* ((explicit-index (text-delta-block-index event))
            (block-index (or explicit-index 0))
            (entry (or (%assembler-entry assembler block-index)
                       (when (null explicit-index)
                         (%assembler-open-entry assembler 0 :text nil t)))))
       (unless entry
         (%invalid-stream-sequence "Text delta references unopened block index ~D." block-index))
       (unless (eq (stream-block-entry-type entry) :text)
         (%invalid-stream-sequence "Text delta targets non-text block index ~D." block-index))
       (when (%stream-block-entry-closed-p entry)
         (%invalid-stream-sequence "Text delta targets closed block index ~D." block-index))
       (push (text-delta-text event) (%stream-block-entry-parts entry))))
    ((typep event 'reasoning-delta)
     (let* ((block-index (reasoning-delta-block-index event))
            (entry (%assembler-require-open-entry assembler block-index :reasoning
                                                  "Reasoning delta")))
       (push (reasoning-delta-text event) (%stream-block-entry-parts entry))))
    ((typep event 'tool-call-delta)
     (let* ((block-index (tool-call-delta-block-index event))
            (entry (%assembler-require-open-entry assembler block-index :tool-call
                                                  "Tool-call delta"))
            (id (tool-call-delta-tool-call-id event))
            (name (tool-call-delta-tool-call-name event))
            (arguments (tool-call-delta-arguments-delta event)))
       (when id
         (let ((existing (%stream-block-entry-tool-call-id entry)))
           (when (and existing (not (string= existing id)))
             (%invalid-stream-sequence "Conflicting tool call id ~S for block ~D."
                                       id block-index))
           (setf (%stream-block-entry-tool-call-id entry) id)))
       (when name
         (let ((existing (%stream-block-entry-tool-call-name entry)))
           (when (and existing (not (eq existing name)))
             (%invalid-stream-sequence "Conflicting tool call name ~S for block ~D."
                                       name block-index))
           (setf (%stream-block-entry-tool-call-name entry) name)))
       (when arguments
         (setf (%stream-block-entry-arguments entry)
               (%stream-block-merge-arguments
                (%stream-block-entry-arguments entry) arguments)))))
    ((typep event 'block-end)
     (let* ((block-index (block-end-block-index event))
            (block-type (block-end-block-type event))
            (entry (%assembler-entry assembler block-index)))
       (unless entry
         (%invalid-stream-sequence "Block end references unopened block index ~D." block-index))
       (unless (eq (stream-block-entry-type entry) block-type)
         (%invalid-stream-sequence "Block end type ~S does not match block ~D type ~S."
                                   block-type block-index (stream-block-entry-type entry)))
       (when (%stream-block-entry-closed-p entry)
         (%invalid-stream-sequence "Block ~D was ended more than once." block-index))
       (when (block-end-content-block event)
         (setf (%stream-block-entry-content-block entry)
               (block-end-content-block event)))
       (setf (%stream-block-entry-closed-p entry) t)))
    ((typep event 'usage-event)
     (setf (%stream-block-assembler-usage-event assembler) event))
    ((typep event 'stream-finish)
     (dolist (block-index (slot-value assembler 'order))
       (let ((entry (%assembler-entry assembler block-index)))
         (when (and (not (%stream-block-entry-closed-p entry))
                    (stream-block-entry-implicit-p entry))
           (setf (%stream-block-entry-closed-p entry) t))))
     (let ((open-blocks
             (remove-if-not (lambda (block-index)
                              (not (%stream-block-entry-closed-p
                                    (%assembler-entry assembler block-index))))
                            (slot-value assembler 'order))))
       (when open-blocks
         (%invalid-stream-sequence "Stream finished with unclosed block indexes ~S."
                                   open-blocks)))
     (setf (%stream-block-assembler-finish-event assembler) event
           (%stream-block-assembler-finished-p assembler) t))
    (t
     (%invalid-stream-sequence "Unsupported stream event ~S." event)))
  event)

(defun %stream-block-entry-to-content-block (entry)
  (let ((explicit (%stream-block-entry-content-block entry))
        (type (stream-block-entry-type entry)))
    (unless (or (%stream-block-entry-closed-p entry)
                (stream-block-entry-implicit-p entry))
      (%invalid-stream-sequence "Block index ~D of type ~S is still open."
                                (stream-block-entry-index entry) type))
    (when explicit
      (unless (eq (content-block-kind explicit) type)
        (%invalid-stream-sequence "Explicit content block kind ~S does not match ~S."
                                  (content-block-kind explicit) type))
      (return-from %stream-block-entry-to-content-block explicit))
    (let ((text (with-output-to-string (output)
                  (dolist (part (reverse (%stream-block-entry-parts entry)))
                    (write-string part output)))))
      (case type
        (:text (make-text-block text))
        (:reasoning (make-reasoning-block text))
        (:tool-call
         (let ((id (%stream-block-entry-tool-call-id entry))
               (name (%stream-block-entry-tool-call-name entry)))
           (unless (and id name)
             (%invalid-stream-sequence "Tool-call block ~D is missing id or name."
                                       (stream-block-entry-index entry)))
           (make-tool-call-block :id id :name name
                                 :arguments (%stream-block-entry-arguments entry))))
        ((:image :file :audio :video :document :json
          :refusal :untrusted-text :tool-result)
         (%invalid-stream-sequence "Block index ~D of type ~S requires a content block at BLOCK-END."
                                   (stream-block-entry-index entry) type))
        (otherwise
         (%invalid-stream-sequence "Unsupported block type ~S." type))))))

(defun stream-block-assembler-blocks (assembler)
  "Return ASSEMBLER's assembled content blocks in open order.

Blocks must be closed (legacy implicit text blocks are auto-closed at finish)."
  (check-type assembler stream-block-assembler)
  (loop for block-index in (slot-value assembler 'order)
        for entry = (%assembler-entry assembler block-index)
        collect (%stream-block-entry-to-content-block entry)))

(defun stream-block-assembler-finish (assembler)
  "Validate that ASSEMBLER saw a terminal finish and return ASSEMBLER."
  (check-type assembler stream-block-assembler)
  (unless (%stream-block-assembler-finished-p assembler)
    (%invalid-stream-sequence "Stream ended without a STREAM-FINISH event."))
  (let ((open-blocks
          (loop for block-index in (slot-value assembler 'order)
                for entry = (%assembler-entry assembler block-index)
                unless (%stream-block-entry-closed-p entry)
                  collect block-index)))
    (when open-blocks
      (%invalid-stream-sequence "Stream has unclosed block indexes ~S." open-blocks)))
  (stream-block-assembler-blocks assembler)
  assembler)

(defun stream-block-assembler-finish-reason (assembler)
  "Return the finish reason recorded on ASSEMBLER, or NIL."
  (check-type assembler stream-block-assembler)
  (let ((finish (%stream-block-assembler-finish-event assembler)))
    (and finish (stream-finish-finish-reason finish))))

(defun stream-block-assembler-finish-error (assembler)
  "Return the terminal stream error recorded on ASSEMBLER, or NIL."
  (check-type assembler stream-block-assembler)
  (let ((finish (%stream-block-assembler-finish-event assembler)))
    (and finish (stream-finish-error finish))))

(defun stream-block-assembler-usage (assembler)
  "Return token usage collected by ASSEMBLER."
  (check-type assembler stream-block-assembler)
  (let* ((finish (%stream-block-assembler-finish-event assembler))
         (finish-usage (and finish (stream-finish-usage finish)))
         (usage-event (%stream-block-assembler-usage-event assembler)))
    (or finish-usage
        (and usage-event (usage-event-usage usage-event)))))

(defun stream-block-assembler-timing (assembler)
  "Return chronological timing metadata plists recorded by ASSEMBLER."
  (check-type assembler stream-block-assembler)
  (reverse (%stream-block-assembler-timing-reversed assembler)))

(defun stream-block-assembler-event-count (assembler)
  "Return the number of stream events processed by ASSEMBLER."
  (check-type assembler stream-block-assembler)
  (%stream-block-assembler-event-count assembler))

(defun stream-block-assembler-terminal-p (assembler)
  "Return true when ASSEMBLER reached a terminal state."
  (check-type assembler stream-block-assembler)
  (%stream-block-assembler-finished-p assembler))

;;; Assistant stream accumulator

(defclass assistant-stream-accumulator ()
  ((assembler :initarg :assembler
              :initform (make-stream-block-assembler)
              :reader assistant-stream-accumulator-assembler)
   (events :initform '()
           :accessor %assistant-stream-accumulator-events-reversed))
  (:documentation "Accumulates stream chunks, blocks, timing, and terminal state for an assistant attempt."))

(defun make-assistant-stream-accumulator ()
  "Create an empty ASSISTANT-STREAM-ACCUMULATOR."
  (make-instance 'assistant-stream-accumulator))

(defun assistant-stream-accumulate (accumulator event &key index elapsed-seconds)
  "Feed one stream EVENT into ACCUMULATOR and return EVENT."
  (check-type accumulator assistant-stream-accumulator)
  (check-type event stream-event)
  (stream-block-assembler-feed (assistant-stream-accumulator-assembler accumulator)
                               event
                               :index index
                               :elapsed-seconds elapsed-seconds)
  (push event (%assistant-stream-accumulator-events-reversed accumulator))
  event)

(defun assistant-stream-accumulator-events (accumulator)
  "Return raw events accumulated so far in chronological order."
  (check-type accumulator assistant-stream-accumulator)
  (reverse (%assistant-stream-accumulator-events-reversed accumulator)))

(defun assistant-stream-accumulator-timing (accumulator)
  "Return timing measurements collected by ACCUMULATOR."
  (check-type accumulator assistant-stream-accumulator)
  (stream-block-assembler-timing (assistant-stream-accumulator-assembler accumulator)))

(defun assistant-stream-accumulator-blocks (accumulator)
  "Return accumulated content blocks in open order."
  (check-type accumulator assistant-stream-accumulator)
  (stream-block-assembler-blocks (assistant-stream-accumulator-assembler accumulator)))

(defun assistant-stream-accumulator-terminal-p (accumulator)
  "Return true when ACCUMULATOR reached a terminal state."
  (check-type accumulator assistant-stream-accumulator)
  (stream-block-assembler-terminal-p (assistant-stream-accumulator-assembler accumulator)))

(defun assistant-stream-accumulator-finish-reason (accumulator)
  "Return the finish reason recorded on ACCUMULATOR, or NIL."
  (check-type accumulator assistant-stream-accumulator)
  (stream-block-assembler-finish-reason
   (assistant-stream-accumulator-assembler accumulator)))

(defun assistant-stream-accumulator-usage (accumulator)
  "Return token usage collected by ACCUMULATOR."
  (check-type accumulator assistant-stream-accumulator)
  (stream-block-assembler-usage (assistant-stream-accumulator-assembler accumulator)))

(defun assistant-stream-accumulator-finish-error (accumulator)
  "Return the terminal stream error recorded on ACCUMULATOR, or NIL."
  (check-type accumulator assistant-stream-accumulator)
  (stream-block-assembler-finish-error
   (assistant-stream-accumulator-assembler accumulator)))

(defun assistant-stream-accumulator-finish (accumulator)
  "Validate terminal finish/unclosed blocks and return ACCUMULATOR."
  (check-type accumulator assistant-stream-accumulator)
  (stream-block-assembler-finish (assistant-stream-accumulator-assembler accumulator))
  accumulator)

(defun assistant-stream-accumulator-message (accumulator)
  "Build the assembled assistant MESSAGE from ACCUMULATOR."
  (check-type accumulator assistant-stream-accumulator)
  (assistant-stream-accumulator-finish accumulator)
  (let ((blocks (assistant-stream-accumulator-blocks accumulator)))
    (if blocks
        (make-assistant-message-from-blocks blocks)
        (make-assistant-message ""))))

(defun assistant-stream-accumulator-response (accumulator request &key model)
  "Build a COMPLETION-RESPONSE from ACCUMULATOR for REQUEST.

Signals the terminal finish error (or PROVIDER-RESPONSE-ERROR with code
:STREAM-FINISH-ERROR) for :ERROR finishes, and LLM-STREAM-CANCELLED for
:ABORTED finishes."
  (check-type accumulator assistant-stream-accumulator)
  (check-type request completion-request)
  (assistant-stream-accumulator-finish accumulator)
  (let ((finish-reason (assistant-stream-accumulator-finish-reason accumulator)))
    (cond
      ((eq finish-reason :error)
       (let ((finish-error (assistant-stream-accumulator-finish-error accumulator)))
         (if finish-error
             (error finish-error)
             (error 'provider-response-error
                    :provider-id nil
                    :code :stream-finish-error
                    :message "Stream finished with :ERROR and no error condition."))))
      ((eq finish-reason :aborted)
       (error 'llm-stream-cancelled
              :reason "Stream finished with reason :ABORTED."))
      (t
       (make-completion-response
        :message (assistant-stream-accumulator-message accumulator)
        :finish-reason finish-reason
        :model (or model (completion-request-model request))
        :usage (assistant-stream-accumulator-usage accumulator))))))

;;; Collector compatibility and accumulator collector

(defun collect-llm-stream (stream &key (close t))
  "Drain STREAM and return (values text finish-reason usage events).

TEXT concatenates every TEXT-DELTA. FINISH-REASON and USAGE come from the
terminal finish or usage event, or NIL when absent. EVENTS is chronological.
When CLOSE is true, LLM-STREAM-CLOSE is called even on error."
  (check-type stream llm-stream)
  (let ((accumulator (make-assistant-stream-accumulator)))
    (unwind-protect
         (loop for event = (llm-stream-next stream)
               while event
               do (assistant-stream-accumulate accumulator event))
      (when close
        (llm-stream-close stream)))
    (let ((pieces '()))
      (dolist (event (assistant-stream-accumulator-events accumulator))
        (when (typep event 'text-delta)
          (push (text-delta-text event) pieces)))
      (values (with-output-to-string (output)
                (dolist (piece (nreverse pieces))
                  (write-string piece output)))
              (assistant-stream-accumulator-finish-reason accumulator)
              (assistant-stream-accumulator-usage accumulator)
              (assistant-stream-accumulator-events accumulator)))))

(defun collect-llm-stream-accumulator (stream &key (close t))
  "Drain STREAM into an ASSISTANT-STREAM-ACCUMULATOR and return it.

When CLOSE is true, LLM-STREAM-CLOSE is called even on error. The stream is
allowed to end without a terminal finish; use
ASSISTANT-STREAM-ACCUMULATOR-FINISH to require one."
  (check-type stream llm-stream)
  (let ((accumulator (make-assistant-stream-accumulator)))
    (unwind-protect
         (loop for event = (llm-stream-next stream)
               while event
               do (assistant-stream-accumulate accumulator event))
      (when close
        (llm-stream-close stream)))
    accumulator))

;;; Legacy to v2 stream adapter

(defclass legacy-stream-v2-adapter (llm-stream)
  ((inner :initarg :inner
          :reader legacy-stream-v2-adapter-inner)
   (provider-id :initarg :provider-id
                :initform nil
                :reader legacy-stream-v2-adapter-provider-id)
   (pending :initform '()
            :accessor %legacy-stream-v2-adapter-pending)
   (legacy-open-p :initform nil
                  :accessor %legacy-stream-v2-adapter-legacy-open-p)
   (native-v2-p :initform nil
                :accessor %legacy-stream-v2-adapter-native-v2-p)
   (inner-done-p :initform nil
                 :accessor %legacy-stream-v2-adapter-inner-done-p)
   (closed-p :initform nil
             :accessor %legacy-stream-v2-adapter-closed-p))
  (:documentation "Adapts legacy text-delta/stream-finish streams to v2 block events.

Native v2 events pass through unchanged."))

(defun make-legacy-stream-v2-adapter (&key inner provider-id)
  "Wrap INNER stream as a v2 stream adapter."
  (check-type inner llm-stream)
  (make-instance 'legacy-stream-v2-adapter
                 :inner inner
                 :provider-id provider-id))

(defun %adapter-queue-pending (adapter events)
  (setf (%legacy-stream-v2-adapter-pending adapter)
        (append (%legacy-stream-v2-adapter-pending adapter) events))
  nil)

(defun %adapter-pop-pending (adapter)
  (let ((pending (%legacy-stream-v2-adapter-pending adapter)))
    (when pending
      (prog1 (car pending)
        (setf (%legacy-stream-v2-adapter-pending adapter) (cdr pending))))))

(defun %adapter-copy-text-delta (event block-index)
  (make-text-delta (text-delta-text event)
                   :block-index block-index
                   :index (stream-event-index event)
                   :elapsed-seconds (stream-event-elapsed-seconds event)))

(defmethod llm-stream-next ((adapter legacy-stream-v2-adapter))
  (when (%legacy-stream-v2-adapter-closed-p adapter)
    (return-from llm-stream-next nil))
  (or (%adapter-pop-pending adapter)
      (loop
        (when (%legacy-stream-v2-adapter-inner-done-p adapter)
          (return nil))
        (let ((event (llm-stream-next (legacy-stream-v2-adapter-inner adapter))))
          (when (null event)
            (setf (%legacy-stream-v2-adapter-inner-done-p adapter) t)
            (if (%legacy-stream-v2-adapter-legacy-open-p adapter)
                (progn
                  (setf (%legacy-stream-v2-adapter-legacy-open-p adapter) nil)
                  (return (make-block-end 0 :text)))
                (return nil)))
          (cond
            ((and (typep event 'text-delta)
                  (null (text-delta-block-index event)))
             (if (%legacy-stream-v2-adapter-legacy-open-p adapter)
                 (return (%adapter-copy-text-delta event 0))
                 (progn
                   (setf (%legacy-stream-v2-adapter-legacy-open-p adapter) t)
                   (%adapter-queue-pending
                    adapter
                    (list (%adapter-copy-text-delta event 0)))
                   (return (make-block-start 0 :text)))))
            ((typep event 'stream-finish)
             (when (%legacy-stream-v2-adapter-legacy-open-p adapter)
               (setf (%legacy-stream-v2-adapter-legacy-open-p adapter) nil)
               (let ((to-queue
                       (append
                        (when (and (not (%legacy-stream-v2-adapter-native-v2-p adapter))
                                   (stream-finish-usage event))
                          (list (make-usage-event (stream-finish-usage event))))
                        (list event))))
                 (%adapter-queue-pending adapter to-queue)
                 (return (make-block-end 0 :text))))
             (if (and (not (%legacy-stream-v2-adapter-native-v2-p adapter))
                      (stream-finish-usage event))
                 (progn
                   (%adapter-queue-pending adapter (list event))
                   (return (make-usage-event (stream-finish-usage event))))
                 (return event)))
            (t
             (setf (%legacy-stream-v2-adapter-native-v2-p adapter) t)
             (if (%legacy-stream-v2-adapter-legacy-open-p adapter)
                 (progn
                   (setf (%legacy-stream-v2-adapter-legacy-open-p adapter) nil)
                   (%adapter-queue-pending adapter (list event))
                   (return (make-block-end 0 :text)))
                 (return event))))))))

(defmethod llm-stream-close ((adapter legacy-stream-v2-adapter))
  (unless (%legacy-stream-v2-adapter-closed-p adapter)
    (setf (%legacy-stream-v2-adapter-closed-p adapter) t
          (%legacy-stream-v2-adapter-pending adapter) nil)
    (llm-stream-close (legacy-stream-v2-adapter-inner adapter)))
  nil)

(defmethod llm-stream-cancel ((adapter legacy-stream-v2-adapter))
  (unless (%legacy-stream-v2-adapter-closed-p adapter)
    (setf (%legacy-stream-v2-adapter-closed-p adapter) t
          (%legacy-stream-v2-adapter-pending adapter) nil)
    (llm-stream-cancel (legacy-stream-v2-adapter-inner adapter)))
  nil)

;;; Cancellable stream wrapper

(defclass cancellable-llm-stream (llm-stream)
  ((inner :initarg :inner
          :reader cancellable-llm-stream-inner)
   (token :initarg :token
          :initform nil
          :reader cancellable-llm-stream-token)
   (provider-id :initarg :provider-id
                :initform nil
                :reader cancellable-llm-stream-provider-id)
   (cancelled-p :initform nil
                :accessor %cancellable-llm-stream-cancelled-p)
   (closed-p :initform nil
             :accessor %cancellable-llm-stream-closed-p)
   (reason :initform "Stream was cancelled."
           :accessor %cancellable-llm-stream-reason))
  (:documentation "Stream wrapper that propagates cooperative cancellation tokens and closes the inner stream."))

(defun make-cancellable-llm-stream (&key inner token provider-id)
  "Wrap INNER stream so TOKEN cancellation cancels and closes it."
  (check-type inner llm-stream)
  (make-instance 'cancellable-llm-stream
                 :inner inner
                 :token token
                 :provider-id provider-id))

(defun %cancel-cancellable-stream (stream reason)
  (unless (%cancellable-llm-stream-cancelled-p stream)
    (setf (%cancellable-llm-stream-cancelled-p stream) t
          (%cancellable-llm-stream-reason stream) reason)
    (llm-stream-cancel (cancellable-llm-stream-inner stream)))
  nil)

(defun %maybe-cancel-cancellable-stream (stream)
  (when (llm-cancellation-requested-p (cancellable-llm-stream-token stream))
    (%cancel-cancellable-stream stream "Stream execution was cancelled.")
    (error 'llm-stream-cancelled
           :provider-id (cancellable-llm-stream-provider-id stream)
           :reason "Stream execution was cancelled."))
  nil)

(defmethod llm-stream-next ((stream cancellable-llm-stream))
  (when (%cancellable-llm-stream-closed-p stream)
    (return-from llm-stream-next nil))
  (when (%cancellable-llm-stream-cancelled-p stream)
    (error 'llm-stream-cancelled
           :provider-id (cancellable-llm-stream-provider-id stream)
           :reason (%cancellable-llm-stream-reason stream)))
  (%maybe-cancel-cancellable-stream stream)
  (let ((event (llm-stream-next (cancellable-llm-stream-inner stream))))
    (cond
      ((and (null event) (%cancellable-llm-stream-cancelled-p stream))
       (error 'llm-stream-cancelled
              :provider-id (cancellable-llm-stream-provider-id stream)
              :reason (%cancellable-llm-stream-reason stream)))
      ((null event) nil)
      (t
       (%maybe-cancel-cancellable-stream stream)
       event))))

(defmethod llm-stream-close ((stream cancellable-llm-stream))
  (unless (%cancellable-llm-stream-closed-p stream)
    (setf (%cancellable-llm-stream-closed-p stream) t)
    (llm-stream-close (cancellable-llm-stream-inner stream)))
  nil)

(defmethod llm-stream-cancel ((stream cancellable-llm-stream))
  (%cancel-cancellable-stream stream "Stream was cancelled explicitly."))

;;; Provider v2 adapter default method

(defmethod provider-stream-v2 ((provider llm-provider) request)
  (check-type request completion-request)
  (let ((stream (provider-stream provider request)))
    (unless (typep stream 'llm-stream)
      (error 'provider-response-error
             :provider-id (provider-id provider)
             :code :invalid-stream
             :message (format nil "Provider ~S returned ~S, which is not an LLM-STREAM."
                              (provider-id provider) stream)))
    (make-legacy-stream-v2-adapter :inner stream
                                   :provider-id (provider-id provider))))
