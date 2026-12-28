(in-package #:ailh-agent-runtime)

;;; Context governance events

(defun %validate-sequence-reference-list (value description)
  (unless (and (%proper-list-value-p value)
               (every (lambda (item) (and (integerp item) (plusp item))) value))
    (%invalid-event (format nil "~A must be a list of positive sequence integers, got ~S."
                            description value)))
  (unless (= (length value) (length (remove-duplicates value)))
    (%invalid-event (format nil "~A must not contain duplicate sequences." description)))
  (copy-list value))

(defun %validate-event-metadata-plist (value description)
  (unless (and (%proper-list-value-p value) (evenp (length value)))
    (%invalid-event (format nil "~A must be a proper property list, got ~S."
                            description value)))
  (copy-list value))

(defclass compaction-event (session-event)
  ((strategy :initarg :strategy
             :initform :region
             :reader compaction-event-strategy)
   (reason :initarg :reason
           :initform "Context compacted."
           :reader compaction-event-reason)
   (start-sequence :initarg :start-sequence
                   :initform nil
                   :reader compaction-event-start-sequence)
   (end-sequence :initarg :end-sequence
                 :initform nil
                 :reader compaction-event-end-sequence)
   (summary :initarg :summary
            :initform nil
            :reader compaction-event-summary)
   (pruned-sequences :initarg :pruned-sequences
                     :initform nil
                     :reader compaction-event-pruned-sequences)
   (artifact-references :initarg :artifact-references
                        :initform nil
                        :reader compaction-event-artifact-references)
   (metadata :initarg :metadata
             :initform nil
             :reader compaction-event-metadata))
  (:documentation "Log-only record of context compaction.

A compaction event never alters prior log facts. Projections use its range,
summary message, and pruned tool-result sequences to derive compacted model
history while retaining the originals for replay and inspection."))

(defmethod session-event-type ((event compaction-event))
  (declare (ignore event))
  :compaction)

(defmethod initialize-instance :after ((event compaction-event) &key)
  (let ((strategy (compaction-event-strategy event))
        (reason (compaction-event-reason event))
        (start (compaction-event-start-sequence event))
        (end (compaction-event-end-sequence event))
        (summary (compaction-event-summary event))
        (pruned (compaction-event-pruned-sequences event))
        (references (compaction-event-artifact-references event)))
    (unless (member strategy '(:region :prune :overflow :manual) :test #'eq)
      (%invalid-event (format nil "Compaction strategy must be :REGION, :PRUNE, :OVERFLOW, or :MANUAL, got ~S."
                              strategy)))
    (unless (and (stringp reason) (plusp (length reason)))
      (%invalid-event "Compaction reason must be a non-empty string."))
    (unless (or (and (null start) (null end))
                (and (integerp start) (plusp start)
                     (integerp end) (>= end start)))
      (%invalid-event (format nil "Compaction range must be NIL/NIL or positive START <= END, got ~S/~S."
                              start end)))
    (when (and start (null (compaction-event-pruned-sequences event))
               (null summary))
      (%invalid-event "Compaction range requires a summary message or pruned sequences."))
    (when (null start)
      (unless (and (%proper-list-value-p pruned) pruned)
        (%invalid-event "Compaction without a range requires at least one pruned sequence.")))
    (when summary
      (unless (typep summary 'message)
        (%invalid-event (format nil "Compaction summary must be NIL or a MESSAGE, got ~S."
                                summary)))
      (unless (member (message-role summary) '(:system :developer :user) :test #'eq)
        (%invalid-event (format nil "Compaction summary role must be :SYSTEM, :DEVELOPER, or :USER, got ~S."
                                (message-role summary)))))
    (setf (slot-value event 'pruned-sequences)
          (%validate-sequence-reference-list pruned "Compaction pruned sequences")
          (slot-value event 'artifact-references)
          (progn
            (unless (%proper-list-value-p references)
              (%invalid-event "Compaction artifact references must be a proper list."))
            (copy-list references))
          (slot-value event 'metadata)
          (%validate-event-metadata-plist (compaction-event-metadata event)
                                          "Compaction metadata"))))

(defun make-compaction-event (&key (strategy :region) reason
                                    start-sequence end-sequence summary
                                    pruned-sequences artifact-references metadata
                                    turn step (sequence 0))
  "Create a COMPACTION-EVENT."
  (make-instance 'compaction-event
                 :sequence sequence
                 :turn turn
                 :step step
                 :strategy strategy
                 :reason reason
                 :start-sequence start-sequence
                 :end-sequence end-sequence
                 :summary summary
                 :pruned-sequences pruned-sequences
                 :artifact-references artifact-references
                 :metadata metadata))

(defclass artifact-event (session-event)
  ((artifact-id :initarg :artifact-id
                :reader artifact-event-artifact-id)
   (kind :initarg :kind
         :initform :artifact
         :reader artifact-event-kind)
   (locator :initarg :locator
            :reader artifact-event-locator)
   (media-type :initarg :media-type
               :initform "text/plain"
               :reader artifact-event-media-type)
   (size :initarg :size
         :reader artifact-event-size)
   (digest :initarg :digest
           :reader artifact-event-digest)
   (source-sequence :initarg :source-sequence
                    :initform nil
                    :reader artifact-event-source-sequence)
   (metadata :initarg :metadata
             :initform nil
             :reader artifact-event-metadata))
  (:documentation "Durable reference to immutable content attached to a session.

Artifact payload bytes live in a content store; the event records the opaque
locator, digest, capacity, and optional source event sequence for replay and
retrieval guidance."))

(defmethod session-event-type ((event artifact-event))
  (declare (ignore event))
  :artifact)

(defmethod initialize-instance :after ((event artifact-event) &key)
  (let ((id (artifact-event-artifact-id event))
        (kind (artifact-event-kind event))
        (locator (artifact-event-locator event))
        (media-type (artifact-event-media-type event))
        (size (artifact-event-size event))
        (digest (artifact-event-digest event))
        (source (artifact-event-source-sequence event)))
    (unless (and (stringp id) (plusp (length id)))
      (%invalid-event "Artifact event requires a non-empty artifact id."))
    (unless (and kind (symbolp kind))
      (%invalid-event "Artifact event requires a non-nil symbol kind."))
    (unless (and (stringp locator) (plusp (length locator)))
      (%invalid-event "Artifact event requires a non-empty locator."))
    (unless (and (stringp media-type) (plusp (length media-type)))
      (%invalid-event "Artifact event media type must be a non-empty string."))
    (unless (and (integerp size) (>= size 0))
      (%invalid-event (format nil "Artifact event size must be a non-negative integer, got ~S."
                              size)))
    (unless (and (stringp digest) (plusp (length digest)))
      (%invalid-event "Artifact event requires a non-empty digest."))
    (unless (or (null source) (and (integerp source) (plusp source)))
      (%invalid-event (format nil "Artifact source sequence must be NIL or a positive integer, got ~S."
                              source)))
    (setf (slot-value event 'metadata)
          (%validate-event-metadata-plist (artifact-event-metadata event)
                                          "Artifact event metadata"))))

(defun make-artifact-event (&key artifact-id (kind :artifact) locator
                                  (media-type "text/plain") size digest
                                  source-sequence metadata turn step (sequence 0))
  "Create an ARTIFACT-EVENT."
  (make-instance 'artifact-event
                 :sequence sequence
                 :turn turn
                 :step step
                 :artifact-id artifact-id
                 :kind kind
                 :locator locator
                 :media-type media-type
                 :size size
                 :digest digest
                 :source-sequence source-sequence
                 :metadata metadata))

(defclass instruction-event (session-event)
  ((source :initarg :source
           :reader instruction-event-source)
   (digest :initarg :digest
           :reader instruction-event-digest)
   (message :initarg :message
            :reader instruction-event-message)
   (truncated-p :initarg :truncated-p
                :initform nil
                :reader instruction-event-truncated-p)
   (supersedes :initarg :supersedes
               :initform nil
               :reader instruction-event-supersedes)
   (metadata :initarg :metadata
             :initform nil
             :reader instruction-event-metadata))
  (:documentation "Durable sourced instruction message loaded from workspace files.

SUPERSEDES lists prior instruction-event sequences replaced after file edits."))

(defmethod session-event-type ((event instruction-event))
  (declare (ignore event))
  :instruction)

(defmethod initialize-instance :after ((event instruction-event) &key)
  (let ((source (instruction-event-source event))
        (digest (instruction-event-digest event))
        (message (instruction-event-message event))
        (truncated (instruction-event-truncated-p event)))
    (unless (and (stringp source) (plusp (length source)))
      (%invalid-event "Instruction event requires a non-empty source string."))
    (unless (and (stringp digest) (plusp (length digest)))
      (%invalid-event "Instruction event requires a non-empty digest string."))
    (unless (typep message 'message)
      (%invalid-event (format nil "Instruction event requires a MESSAGE, got ~S."
                              message)))
    (unless (member (message-role message) '(:system :developer :user) :test #'eq)
      (%invalid-event (format nil "Instruction message role must be :SYSTEM, :DEVELOPER, or :USER, got ~S."
                              (message-role message))))
    (unless (member truncated '(t nil))
      (%invalid-event (format nil "Instruction truncated flag must be T or NIL, got ~S."
                              truncated)))
    (setf (slot-value event 'supersedes)
          (%validate-sequence-reference-list (instruction-event-supersedes event)
                                             "Instruction supersedes")
          (slot-value event 'metadata)
          (%validate-event-metadata-plist (instruction-event-metadata event)
                                          "Instruction metadata"))))

(defun make-instruction-event (&key source digest message (truncated-p nil)
                                    supersedes metadata turn step (sequence 0))
  "Create an INSTRUCTION-EVENT."
  (make-instance 'instruction-event
                 :sequence sequence
                 :turn turn
                 :step step
                 :source source
                 :digest digest
                 :message message
                 :truncated-p truncated-p
                 :supersedes supersedes
                 :metadata metadata))

;;; Generic durable extension/domain events

(defun %valid-extension-value-p (value &optional (depth 0))
  (and (<= depth 32)
       (cond
         ((or (null value) (eq value t) (symbolp value)) t)
         ((stringp value) t)
         ((realp value) t)
         ((consp value)
          (and (listp (cdr (last value)))
               (every (lambda (item) (%valid-extension-value-p item (1+ depth)))
                      value)))
         (t nil))))

(defclass extension-event (session-event)
  ((kind :initarg :kind
         :reader extension-event-kind)
   (data :initarg :data
         :initform nil
         :reader %extension-event-data)
   (source :initarg :source
           :initform nil
           :reader extension-event-source))
  (:documentation "Generic durable event carrying a namespaced extension KIND and safe data.

Orchestration subsystems (skills catalog, tasks, planning, background jobs,
workflows, subagent lifecycle) use extension events for deterministic durable
projections without coupling the agent log to domain classes."))

(defmethod session-event-type ((event extension-event))
  (declare (ignore event))
  :extension)

(defmethod initialize-instance :after ((event extension-event) &key)
  (let ((kind (extension-event-kind event))
        (data (slot-value event 'data))
        (source (extension-event-source event)))
    (unless (and kind (symbolp kind))
      (%invalid-event (format nil "Extension event kind must be a non-nil symbol, got ~S."
                              kind)))
    (unless (%valid-extension-value-p data)
      (%invalid-event (format nil "Extension event data must be a safe serializable datum, got ~S."
                              data)))
    (unless (or (null source) (stringp source) (symbolp source))
      (%invalid-event (format nil "Extension event source must be NIL, a string, or symbol, got ~S."
                              source)))
    (setf (slot-value event 'data) (copy-tree data)
          (slot-value event 'source)
          (if (stringp source) (copy-seq source) source))))

(defun extension-event-p (event)
  "Return true when EVENT is an EXTENSION-EVENT."
  (typep event 'extension-event))

(defun extension-event-data (event)
  "Return a fresh copy of EVENT's safe data datum."
  (check-type event extension-event)
  (copy-tree (%extension-event-data event)))

(defun make-extension-event (&key kind data source turn step (sequence 0))
  "Create an EXTENSION-EVENT."
  (make-instance 'extension-event
                 :sequence sequence
                 :turn turn
                 :step step
                 :kind kind
                 :data data
                 :source source))
