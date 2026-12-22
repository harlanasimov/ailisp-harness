(in-package #:lisp-harness.llm)

(defparameter +content-block-types+
  '(:text :reasoning :image :file :audio :video :document :json
    :refusal :untrusted-text :tool-result :tool-call)
  "Closed set of content block types supported by the v2 stream protocol.")

(defun stream-event-kind (event)
  "Return the stable keyword kind for stream EVENT."
  (check-type event <stream-event>)
  (cond
    ((typep event '<block-start>) :block-start)
    ((typep event '<block-end>) :block-end)
    ((typep event '<text-delta>) :text-delta)
    ((typep event '<reasoning-delta>) :reasoning-delta)
    ((typep event '<tool-call-delta>) :tool-call-delta)
    ((typep event '<usage-event>) :usage)
    ((typep event '<stream-finish>) :stream-finish)
    (t :stream-event)))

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

(defclass <block-start> (<stream-event>)
  ((block-index :initarg :block-index
                :reader block-start-block-index)
   (block-type :initarg :block-type
               :reader block-start-block-type)
   (metadata :initarg :metadata
             :initform nil
             :reader block-start-metadata))
  (:documentation "Opens a numbered content block in a v2 stream."))

(defun make-block-start (block-index block-type &key metadata index elapsed-seconds)
  "Create a <BLOCK-START> event for BLOCK-INDEX and BLOCK-TYPE."
  (%check-block-index block-index "Block start index")
  (%check-block-type block-type "Block start type")
  (unless (or (null metadata)
              (and (listp metadata) (evenp (length metadata))))
    (error 'invalid-stream-event
           :reason (format nil "Block start metadata must be NIL or a property list, got ~S."
                           metadata)))
  (make-instance '<block-start>
                 :block-index block-index
                 :block-type block-type
                 :metadata (copy-list metadata)
                 :index index
                 :elapsed-seconds elapsed-seconds))

(defclass <block-end> (<stream-event>)
  ((block-index :initarg :block-index
                :reader block-end-block-index)
   (block-type :initarg :block-type
               :reader block-end-block-type)
   (content-block :initarg :content-block
                  :initform nil
                  :reader block-end-content-block))
  (:documentation "Closes a numbered content block, optionally supplying its final content block."))

(defun make-block-end (block-index block-type &key content-block index elapsed-seconds)
  "Create a <BLOCK-END> event for BLOCK-INDEX and BLOCK-TYPE."
  (%check-block-index block-index "Block end index")
  (%check-block-type block-type "Block end type")
  (when content-block
    (unless (typep content-block '<content-block>)
      (error 'invalid-stream-event
             :reason (format nil "Block end content must be a <CONTENT-BLOCK> or NIL, got ~S."
                             content-block)))
    (unless (eq (content-block-kind content-block) block-type)
      (error 'invalid-stream-event
             :reason (format nil "Block end content kind ~S does not match block type ~S."
                             (content-block-kind content-block) block-type))))
  (make-instance '<block-end>
                 :block-index block-index
                 :block-type block-type
                 :content-block content-block
                 :index index
                 :elapsed-seconds elapsed-seconds))

(defclass <reasoning-delta> (<stream-event>)
  ((text :initarg :text
         :reader reasoning-delta-text)
   (block-index :initarg :block-index
                :initform 0
                :reader reasoning-delta-block-index))
  (:documentation "A chunk of reasoning text within a reasoning block."))

(defun make-reasoning-delta (text &key (block-index 0) index elapsed-seconds)
  "Create a <REASONING-DELTA> event containing TEXT."
  (unless (stringp text)
    (error 'invalid-stream-event
           :reason (format nil "Reasoning delta must be a string, got ~S." text)))
  (%check-block-index block-index "Reasoning delta block index")
  (make-instance '<reasoning-delta>
                 :text text
                 :block-index block-index
                 :index index
                 :elapsed-seconds elapsed-seconds))

(defun %valid-tool-arguments-plist-p (value)
  (and (listp value)
       (evenp (length value))
       (loop for (key nil) on value by #'cddr
             always (and key (symbolp key)))))

(defclass <tool-call-delta> (<stream-event>)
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
  (:documentation "An incremental tool-call update within a tool-call block.

TOOL-CALL-ID and TOOL-CALL-NAME may be supplied once; ARGUMENTS-DELTA is a
property list fragment merged into the accumulating tool-call arguments."))

(defun make-tool-call-delta (&key (block-index 0) tool-call-id tool-call-name
                                   arguments-delta index elapsed-seconds)
  "Create a <TOOL-CALL-DELTA> event."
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
  (make-instance '<tool-call-delta>
                 :block-index block-index
                 :tool-call-id tool-call-id
                 :tool-call-name tool-call-name
                 :arguments-delta (copy-list arguments-delta)
                 :index index
                 :elapsed-seconds elapsed-seconds))

(defclass <usage-event> (<stream-event>)
  ((usage :initarg :usage
          :reader usage-event-usage))
  (:documentation "A token usage update or terminal usage chunk in a stream."))

(defun make-usage-event (usage &key index elapsed-seconds)
  "Create a <USAGE-EVENT> carrying USAGE."
  (unless (typep usage '<token-usage>)
    (error 'invalid-stream-event
           :reason (format nil "Usage event requires a <TOKEN-USAGE>, got ~S." usage)))
  (make-instance '<usage-event>
                 :usage usage
                 :index index
                 :elapsed-seconds elapsed-seconds))
