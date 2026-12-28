(in-package #:ailh-llm)

(defparameter +content-block-types+
  '(:text :reasoning :image :file :audio :video :document :json
    :refusal :untrusted-text :tool-result :tool-call)
  "Closed set of content block types supported by the stream protocol.")

(defun stream-event-kind (event)
  "Return the stable keyword kind for stream EVENT."
  (check-type event stream-event)
  (cond
    ((typep event 'stream-start) :stream-start)
    ((typep event 'message-start) :message-start)
    ((typep event 'content-start) :content-start)
    ((typep event 'content-end) :content-end)
    ((typep event 'text-delta) :text-delta)
    ((typep event 'reasoning-delta) :reasoning-delta)
    ((typep event 'tool-call-start) :tool-call-start)
    ((typep event 'tool-call-delta) :tool-call-delta)
    ((typep event 'tool-call-complete) :tool-call-complete)
    ((typep event 'audio-delta) :audio-delta)
    ((typep event 'audio-transcript-delta) :audio-transcript-delta)
    ((typep event 'video-frame-event) :video-frame)
    ((typep event 'message-end) :message-end)
    ((typep event 'usage-update) :usage-update)
    ((typep event 'stream-error-event) :stream-error)
    ((typep event 'stream-cancelled) :stream-cancelled)
    ((typep event 'stream-end) :stream-end)
    ((typep event 'block-start) :block-start)
    ((typep event 'block-end) :block-end)
    ((typep event 'usage-event) :usage)
    ((typep event 'stream-finish) :stream-finish)
    (t :stream-event)))

(defclass stream-start (stream-event)
  ((provider-id :initarg :provider-id
                :initform nil
                :reader stream-start-provider-id)
   (model :initarg :model
          :initform nil
          :reader stream-start-model))
  (:documentation "RFC-0006 STREAM-START event emitted when a provider stream is established."))

(defun make-stream-start (&key provider-id model request-id sequence timestamp metadata
                              index elapsed-seconds)
  "Create a STREAM-START event."
  (unless (or (null provider-id) (and (symbolp provider-id) provider-id))
    (error 'invalid-stream-event
           :reason (format nil "Stream-start provider-id must be NIL or a non-nil symbol, got ~S."
                           provider-id)))
  (unless (or (null model) (and (stringp model) (plusp (length model))))
    (error 'invalid-stream-event
           :reason (format nil "Stream-start model must be NIL or a non-empty string, got ~S."
                           model)))
  (make-instance 'stream-start
                 :provider-id provider-id :model model
                 :request-id request-id :sequence sequence
                 :timestamp timestamp :metadata metadata
                 :index index :elapsed-seconds elapsed-seconds))

(defclass message-start (stream-event)
  ((message-id :initarg :message-id
               :initform nil
               :reader message-start-message-id)
   (role :initarg :role
         :initform :assistant
         :reader message-start-role))
  (:documentation "RFC-0006 MESSAGE-START event."))

(defun make-message-start (&key message-id (role :assistant) request-id sequence timestamp
                                metadata index elapsed-seconds)
  "Create a MESSAGE-START event."
  (unless (member role '(:system :developer :user :assistant :tool) :test #'eq)
    (error 'invalid-stream-event
           :reason (format nil "Message-start role is invalid: ~S." role)))
  (unless (or (null message-id)
              (and (stringp message-id) (plusp (length message-id))))
    (error 'invalid-stream-event
           :reason (format nil "Message-start id must be NIL or a non-empty string, got ~S."
                           message-id)))
  (make-instance 'message-start
                 :message-id message-id :role role
                 :request-id request-id :sequence sequence
                 :timestamp timestamp :metadata metadata
                 :index index :elapsed-seconds elapsed-seconds))

(defun %check-block-index (value description)
  (unless (and (integerp value) (>= value 0))
    (error 'invalid-stream-event
           :reason (format nil "~A must be a non-negative integer, got ~S."
                           description value)))
  value)

(defun %check-block-type (value description)
  (unless (member value +content-block-types+ :test #'eq)
    (error 'invalid-stream-event
           :reason (format nil "~A must be one of ~S, got ~S."
                           description +content-block-types+ value)))
  value)

(defclass block-start (stream-event)
  ((block-index :initarg :block-index
                :reader block-start-block-index)
   (block-type :initarg :block-type
               :reader block-start-block-type))
  (:documentation "Opens a numbered content block in a stream."))

(defun block-start-metadata (event)
  "Return a fresh copy of BLOCK-START event metadata."
  (check-type event block-start)
  (stream-event-metadata event))

(defclass content-start (block-start)
  ()
  (:documentation "RFC-0006 CONTENT-START event (block protocol alias)."))

(defun make-content-start (content-index content-type &key metadata request-id sequence
                                                      timestamp index elapsed-seconds)
  "Create an RFC-0006 CONTENT-START event."
  (%check-block-index content-index "Content start index")
  (%check-block-type content-type "Content start type")
  (unless (or (null metadata)
              (and (listp metadata) (evenp (length metadata))))
    (error 'invalid-stream-event
           :reason (format nil "Content start metadata must be NIL or a property list, got ~S."
                           metadata)))
  (make-instance 'content-start
                 :block-index content-index
                 :block-type content-type
                 :metadata metadata
                 :request-id request-id :sequence sequence
                 :timestamp timestamp
                 :index index
                 :elapsed-seconds elapsed-seconds))

(defun make-block-start (block-index block-type &key metadata request-id sequence timestamp
                                                   index elapsed-seconds)
  "Create a BLOCK-START event for BLOCK-INDEX and BLOCK-TYPE."
  (%check-block-index block-index "Block start index")
  (%check-block-type block-type "Block start type")
  (unless (or (null metadata)
              (and (listp metadata) (evenp (length metadata))))
    (error 'invalid-stream-event
           :reason (format nil "Block start metadata must be NIL or a property list, got ~S."
                           metadata)))
  (make-instance 'content-start
                 :block-index block-index
                 :block-type block-type
                 :metadata (copy-list metadata)
                 :request-id request-id :sequence sequence
                 :timestamp timestamp
                 :index index
                 :elapsed-seconds elapsed-seconds))

(defclass block-end (stream-event)
  ((block-index :initarg :block-index
                :reader block-end-block-index)
   (block-type :initarg :block-type
               :reader block-end-block-type)
   (content-block :initarg :content-block
                  :initform nil
                  :reader block-end-content-block))
  (:documentation "Closes a numbered content block, optionally supplying its final content block."))

(defclass content-end (block-end)
  ()
  (:documentation "RFC-0006 CONTENT-END event (block protocol alias)."))

(defun make-content-end (content-index content-type &key content-block metadata request-id
                                                      sequence timestamp index elapsed-seconds)
  "Create an RFC-0006 CONTENT-END event."
  (declare (ignore metadata))
  (%check-block-index content-index "Content end index")
  (%check-block-type content-type "Content end type")
  (when content-block
    (unless (typep content-block 'content-block)
      (error 'invalid-stream-event
             :reason (format nil "Content end content must be a CONTENT-BLOCK or NIL, got ~S."
                             content-block)))
    (unless (eq (content-block-kind content-block) content-type)
      (error 'invalid-stream-event
             :reason (format nil "Content end content kind ~S does not match content type ~S."
                             (content-block-kind content-block) content-type))))
  (make-instance 'content-end
                 :block-index content-index
                 :block-type content-type
                 :content-block content-block
                 :request-id request-id :sequence sequence
                 :timestamp timestamp
                 :index index
                 :elapsed-seconds elapsed-seconds))

(defun make-block-end (block-index block-type &key content-block request-id sequence timestamp
                                                    index elapsed-seconds)
  "Create a BLOCK-END event for BLOCK-INDEX and BLOCK-TYPE."
  (%check-block-index block-index "Block end index")
  (%check-block-type block-type "Block end type")
  (when content-block
    (unless (typep content-block 'content-block)
      (error 'invalid-stream-event
             :reason (format nil "Block end content must be a CONTENT-BLOCK or NIL, got ~S."
                             content-block)))
    (unless (eq (content-block-kind content-block) block-type)
      (error 'invalid-stream-event
             :reason (format nil "Block end content kind ~S does not match block type ~S."
                             (content-block-kind content-block) block-type))))
  (make-instance 'content-end
                 :block-index block-index
                 :block-type block-type
                 :content-block content-block
                 :request-id request-id :sequence sequence
                 :timestamp timestamp
                 :index index
                 :elapsed-seconds elapsed-seconds))

(defclass reasoning-delta (stream-event)
  ((text :initarg :text
         :reader reasoning-delta-text)
   (block-index :initarg :block-index
                :initform 0
                :reader reasoning-delta-block-index))
  (:documentation "A chunk of reasoning text within a reasoning block."))

(defun make-reasoning-delta (text &key (block-index 0) request-id sequence timestamp
                                  metadata index elapsed-seconds)
  "Create a REASONING-DELTA event containing TEXT."
  (unless (stringp text)
    (error 'invalid-stream-event
           :reason (format nil "Reasoning delta must be a string, got ~S." text)))
  (%check-block-index block-index "Reasoning delta block index")
  (make-instance 'reasoning-delta
                 :text text
                 :block-index block-index
                 :request-id request-id :sequence sequence
                 :timestamp timestamp :metadata metadata
                 :index index
                 :elapsed-seconds elapsed-seconds))

(defun %valid-tool-arguments-plist-p (value)
  (and (listp value)
       (evenp (length value))
       (loop for (key nil) on value by #'cddr
             always (and key (symbolp key)))))

(defclass tool-call-delta-event (stream-event)
  ((block-index :initarg :block-index
                :reader tool-call-delta-block-index)
   (tool-call-id :initarg :tool-call-id
                 :initform nil
                 :reader tool-call-delta-tool-call-id)
   (tool-call-name :initarg :tool-call-name
                   :initform nil
                   :reader tool-call-delta-tool-call-name)
   (arguments-delta :initarg :arguments-delta
                    :initform nil
                    :reader tool-call-delta-arguments-delta))
  (:documentation "RFC-0006 TOOL-CALL-DELTA event.

TOOL-CALL-ID and TOOL-CALL-NAME may be supplied once; ARGUMENTS-DELTA is a
property list fragment merged into the accumulating tool-call arguments."))

(defclass tool-call-delta (tool-call-delta-event)
  ()
  (:documentation "Alias/subclass of TOOL-CALL-DELTA-EVENT used by the block protocol."))

(defun event-tool-call-id (event) (tool-call-delta-tool-call-id event))
(defun event-tool-name (event) (tool-call-delta-tool-call-name event))
(defun event-arguments-delta (event) (tool-call-delta-arguments-delta event))
(defun event-text (event)
  (etypecase event
    (text-delta (text-delta-text event))
    (reasoning-delta (reasoning-delta-text event))))

(defun make-tool-call-delta (&key (block-index 0) tool-call-id tool-call-name
                                   arguments-delta request-id sequence timestamp
                                   metadata index elapsed-seconds)
  "Create a TOOL-CALL-DELTA event."
  (%check-block-index block-index "Tool call delta block index")
  (unless (or (null tool-call-id)
              (and (stringp tool-call-id) (plusp (length tool-call-id))))
    (error 'invalid-stream-event
           :reason (format nil "Tool call delta id must be NIL or a non-empty string, got ~S."
                           tool-call-id)))
  (unless (or (null tool-call-name)
              (and (symbolp tool-call-name) (not (null tool-call-name))))
    (error 'invalid-stream-event
           :reason (format nil "Tool call delta name must be NIL or a non-nil symbol, got ~S."
                           tool-call-name)))
  (unless (or (null arguments-delta)
              (%valid-tool-arguments-plist-p arguments-delta))
    (error 'invalid-stream-event
           :reason (format nil "Tool call delta arguments must be NIL or a property list with symbol keys, got ~S."
                           arguments-delta)))
  (make-instance 'tool-call-delta
                 :block-index block-index
                 :tool-call-id tool-call-id
                 :tool-call-name tool-call-name
                 :arguments-delta (copy-list arguments-delta)
                 :request-id request-id :sequence sequence
                 :timestamp timestamp :metadata metadata
                 :index index
                 :elapsed-seconds elapsed-seconds))

(defclass usage-update-event (stream-event)
  ((usage :initarg :usage
          :reader usage-event-usage))
  (:documentation "RFC-0006 USAGE-UPDATE event class."))

(defclass usage-event (usage-update-event)
  ()
  (:documentation "A token usage update or terminal usage chunk in a stream."))

(defclass usage-update (usage-event)
  ()
  (:documentation "Concrete RFC-0006 USAGE-UPDATE event returned by MAKE-USAGE-EVENT."))

(defun event-usage (event) (usage-event-usage event))

(defun make-usage-event (usage &key request-id sequence timestamp metadata index elapsed-seconds)
  "Create a USAGE-EVENT carrying USAGE."
  (unless (typep usage 'token-usage)
    (error 'invalid-stream-event
           :reason (format nil "Usage event requires a TOKEN-USAGE, got ~S." usage)))
  (make-instance 'usage-update
                 :usage usage
                 :request-id request-id :sequence sequence
                 :timestamp timestamp :metadata metadata
                 :index index
                 :elapsed-seconds elapsed-seconds))

(defun make-usage-update (usage &rest keys)
  "Create an RFC-0006 USAGE-UPDATE event."
  (apply #'make-usage-event usage keys))


(defclass tool-call-start (stream-event)
  ((content-index :initarg :content-index
                  :initform 0
                  :reader tool-call-start-content-index)
   (tool-call-id :initarg :tool-call-id
                 :reader tool-call-start-tool-call-id)
   (name :initarg :name
         :reader tool-call-start-name))
  (:documentation "RFC-0006 TOOL-CALL-START event."))

(defun make-tool-call-start (tool-call-id name &key (content-index 0) request-id sequence
                                                         timestamp metadata index elapsed-seconds)
  "Create a TOOL-CALL-START event."
  (%check-block-index content-index "Tool call start content index")
  (unless (and (stringp tool-call-id) (plusp (length tool-call-id)))
    (error 'invalid-stream-event
           :reason (format nil "Tool call start id must be a non-empty string, got ~S."
                           tool-call-id)))
  (unless (and (symbolp name) name)
    (error 'invalid-stream-event
           :reason (format nil "Tool call start name must be a non-nil symbol, got ~S." name)))
  (make-instance 'tool-call-start
                 :content-index content-index :tool-call-id tool-call-id :name name
                 :request-id request-id :sequence sequence :timestamp timestamp
                 :metadata metadata :index index :elapsed-seconds elapsed-seconds))

(defclass tool-call-complete (stream-event)
  ((content-index :initarg :content-index
                  :initform 0
                  :reader tool-call-complete-content-index)
   (tool-call :initarg :tool-call
              :reader tool-call-complete-tool-call))
  (:documentation "RFC-0006 TOOL-CALL-COMPLETE event carrying the assembled tool call."))

(defun make-tool-call-complete (tool-call &key (content-index 0) request-id sequence
                                               timestamp metadata index elapsed-seconds)
  "Create a TOOL-CALL-COMPLETE event."
  (%check-block-index content-index "Tool call complete content index")
  (unless (typep tool-call 'tool-call)
    (error 'invalid-stream-event
           :reason (format nil "Tool call complete requires a TOOL-CALL, got ~S." tool-call)))
  (make-instance 'tool-call-complete
                 :content-index content-index :tool-call tool-call
                 :request-id request-id :sequence sequence :timestamp timestamp
                 :metadata metadata :index index :elapsed-seconds elapsed-seconds))

(defclass audio-delta (stream-event)
  ((content-index :initarg :content-index
                  :initform 0
                  :reader audio-delta-content-index)
   (audio :initarg :audio
          :reader audio-delta-audio)
   (mime-type :initarg :mime-type
              :initform nil
              :reader audio-delta-mime-type))
  (:documentation "RFC-0006 AUDIO-DELTA event."))

(defun make-audio-delta (audio &key (content-index 0) mime-type request-id sequence
                                   timestamp metadata index elapsed-seconds)
  "Create an AUDIO-DELTA event."
  (%check-block-index content-index "Audio delta content index")
  (unless (stringp audio)
    (error 'invalid-stream-event
           :reason (format nil "Audio delta data must be a string, got ~S." audio)))
  (when (and mime-type (not (and (stringp mime-type) (plusp (length mime-type)))))
    (error 'invalid-stream-event
           :reason (format nil "Audio delta mime-type must be NIL or a non-empty string, got ~S."
                           mime-type)))
  (make-instance 'audio-delta
                 :content-index content-index :audio audio :mime-type mime-type
                 :request-id request-id :sequence sequence :timestamp timestamp
                 :metadata metadata :index index :elapsed-seconds elapsed-seconds))

(defclass audio-transcript-delta (stream-event)
  ((content-index :initarg :content-index
                  :initform 0
                  :reader audio-transcript-delta-content-index)
   (text :initarg :text
         :reader audio-transcript-delta-text))
  (:documentation "RFC-0006 AUDIO-TRANSCRIPT-DELTA event."))

(defun make-audio-transcript-delta (text &key (content-index 0) request-id sequence
                                          timestamp metadata index elapsed-seconds)
  "Create an AUDIO-TRANSCRIPT-DELTA event."
  (%check-block-index content-index "Audio transcript delta content index")
  (unless (stringp text)
    (error 'invalid-stream-event
           :reason (format nil "Audio transcript delta must be a string, got ~S." text)))
  (make-instance 'audio-transcript-delta
                 :content-index content-index :text text
                 :request-id request-id :sequence sequence :timestamp timestamp
                 :metadata metadata :index index :elapsed-seconds elapsed-seconds))

(defclass video-frame-event (stream-event)
  ((content-index :initarg :content-index
                  :initform 0
                  :reader video-frame-event-content-index)
   (frame :initarg :frame
          :reader video-frame-event-frame))
  (:documentation "RFC-0006 VIDEO-FRAME stream event."))

(defun make-video-frame-event (frame &key (content-index 0) request-id sequence
                                     timestamp metadata index elapsed-seconds)
  "Create a VIDEO-FRAME stream event carrying FRAME."
  (%check-block-index content-index "Video frame event content index")
  (unless (typep frame 'video-frame)
    (error 'invalid-stream-event
           :reason (format nil "Video frame event requires a VIDEO-FRAME, got ~S." frame)))
  (make-instance 'video-frame-event
                 :content-index content-index :frame frame
                 :request-id request-id :sequence sequence :timestamp timestamp
                 :metadata metadata :index index :elapsed-seconds elapsed-seconds))

(defclass message-end (stream-event)
  ((message-id :initarg :message-id
               :initform nil
               :reader message-end-message-id)
   (finish-reason :initarg :finish-reason
                  :initform nil
                  :reader message-end-finish-reason))
  (:documentation "RFC-0006 MESSAGE-END event."))

(defun make-message-end (&key message-id finish-reason request-id sequence timestamp
                              metadata index elapsed-seconds)
  "Create a MESSAGE-END event."
  (unless (or (null finish-reason)
              (member finish-reason +model-finish-reasons+ :test #'eq))
    (error 'invalid-stream-event
           :reason (format nil "Message-end finish reason must be NIL or one of ~S, got ~S."
                           +model-finish-reasons+ finish-reason)))
  (make-instance 'message-end
                 :message-id message-id :finish-reason finish-reason
                 :request-id request-id :sequence sequence :timestamp timestamp
                 :metadata metadata :index index :elapsed-seconds elapsed-seconds))
