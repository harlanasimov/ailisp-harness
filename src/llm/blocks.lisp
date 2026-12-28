(in-package #:ailh-llm)

(defgeneric content-block-kind (block)
  (:documentation "Return the stable keyword kind of content BLOCK."))

(defgeneric content-block-text (block)
  (:documentation "Return the textual content of BLOCK, or NIL when not textual."))

(defclass content-block ()
  ((metadata :initarg :metadata
             :initform nil
             :reader %content-block-metadata)
   (extensions :initarg :extensions
               :initform nil
               :reader %content-block-extensions))
  (:documentation "Base class for provider-neutral content parts."))

(defmethod initialize-instance :after ((block content-block) &key)
  (let ((metadata (%content-block-metadata block))
        (extensions (%content-block-extensions block)))
    (unless (or (null metadata)
                (and (listp metadata) (evenp (length metadata))))
      (%invalid-content-block
       (format nil "Content block metadata must be NIL or a property list, got ~S."
               metadata)))
    (unless (or (null extensions)
                (and (listp extensions) (evenp (length extensions))))
      (%invalid-content-block
       (format nil "Content block extensions must be NIL or a property list, got ~S."
               extensions)))
    (setf (slot-value block 'metadata) (copy-tree metadata)
          (slot-value block 'extensions) (copy-tree extensions))))

(defun content-block-metadata (block)
  "Return a fresh copy of BLOCK's metadata property list."
  (check-type block content-block)
  (copy-tree (%content-block-metadata block)))

(defun content-block-extensions (block)
  "Return a fresh copy of BLOCK's provider extension property list."
  (check-type block content-block)
  (copy-tree (%content-block-extensions block)))

(defclass text-block (content-block)
  ((text :initarg :text
         :reader text-block-text))
  (:documentation "A completed text content block."))

(defclass reasoning-block (content-block)
  ((text :initarg :text
         :reader reasoning-block-text))
  (:documentation "A completed reasoning content block."))

(defclass image-block (content-block)
  ((uri :initarg :uri
        :reader image-block-uri)
   (media-type :initarg :media-type
               :initform nil
               :reader image-block-media-type)
   (alt-text :initarg :alt-text
             :initform nil
             :reader image-block-alt-text)
   (data :initarg :data
         :initform nil
         :reader image-block-data))
  (:documentation "An image content block referenced by URI with optional inline base64 DATA."))

(defclass file-block (content-block)
  ((uri :initarg :uri
        :reader file-block-uri)
   (media-type :initarg :media-type
               :initform nil
               :reader file-block-media-type)
   (name :initarg :name
         :initform nil
         :reader file-block-name)
   (size :initarg :size
         :initform nil
         :reader file-block-size)
   (digest :initarg :digest
           :initform nil
           :reader file-block-digest)
   (data :initarg :data
         :initform nil
         :reader file-block-data))
  (:documentation "A file content block referenced by URI or locator with optional inline base64 DATA."))

(defparameter +audio-block-modes+
  '(:input :output :transcription :perception :speech-generation :text-audio)
  "Supported audio content modes from RFC-0006.")

(defclass audio-block (content-block)
  ((uri :initarg :uri
        :reader audio-block-uri)
   (media-type :initarg :media-type
               :initform nil
               :reader audio-block-media-type)
   (format :initarg :format
           :initform nil
           :reader audio-block-format)
   (mode :initarg :mode
         :initform :input
         :reader audio-block-mode)
   (transcript :initarg :transcript
               :initform nil
               :reader audio-block-transcript)
   (duration :initarg :duration
             :initform nil
             :reader audio-block-duration)
   (speaker-id :initarg :speaker-id
               :initform nil
               :reader audio-block-speaker-id)
   (data :initarg :data
         :initform nil
         :reader audio-block-data))
  (:documentation "An audio input, output, transcription, or generated-speech content block."))

(defclass video-frame ()
  ((timestamp :initarg :timestamp
              :reader video-frame-timestamp)
   (image :initarg :image
          :reader video-frame-image)
   (metadata :initarg :metadata
             :initform nil
             :reader %video-frame-metadata))
  (:documentation "One timestamped image frame within a VIDEO-BLOCK."))

(defclass video-block (content-block)
  ((frames :initarg :frames
           :reader %video-block-frames)
   (duration :initarg :duration
             :initform nil
             :reader video-block-duration)
   (uri :initarg :uri
        :initform nil
        :reader video-block-uri))
  (:documentation "A video content block represented as ordered timestamped image frames."))

(defclass document-block (content-block)
  ((uri :initarg :uri
        :reader document-block-uri)
   (media-type :initarg :media-type
               :initform nil
               :reader document-block-media-type)
   (filename :initarg :filename
             :initform nil
             :reader document-block-filename)
   (size :initarg :size
         :initform nil
         :reader document-block-size)
   (digest :initarg :digest
           :initform nil
           :reader document-block-digest)
   (text-extraction :initarg :text-extraction
                    :initform nil
                    :reader document-block-text-extraction)
   (data :initarg :data
         :initform nil
         :reader document-block-data))
  (:documentation "A document content block with original source/reference or extracted text."))

(defclass json-block (content-block)
  ((value :initarg :value
          :reader %json-block-value)
   (schema :initarg :schema
           :initform nil
           :reader %json-block-schema))
  (:documentation "Structured JSON content block with optional JSON schema metadata."))

(defclass refusal-block (content-block)
  ((text :initarg :text
         :reader refusal-block-text))
  (:documentation "A model refusal content block."))

(defclass untrusted-text-block (content-block)
  ((text :initarg :text
         :reader untrusted-text-block-text)
   (source :initarg :source
           :initform nil
           :reader untrusted-text-block-source))
  (:documentation "External untrusted text kept distinct from trusted instructions."))

(defclass tool-result-block (content-block)
  ((tool-call-id :initarg :tool-call-id
                 :reader tool-result-block-tool-call-id)
   (name :initarg :name
         :initform nil
         :reader tool-result-block-name)
   (content :initarg :content
            :reader tool-result-block-content)
   (is-error :initarg :is-error
             :initform nil
             :reader tool-result-block-error-p))
  (:documentation "A tool-result content block correlated with a tool-call id."))

(defclass tool-call-block (content-block)
  ((tool-call :initarg :tool-call
              :reader tool-call-block-tool-call))
  (:documentation "A completed tool-call content block."))

(defun %invalid-content-block (reason)
  (error 'invalid-llm-message
         :reason (format nil "Invalid content block: ~A" reason)))

(defun %validate-optional-string (value description &key non-empty)
  (unless (or (null value)
              (and (stringp value)
                   (or (not non-empty) (plusp (length value)))))
    (%invalid-content-block
     (format nil "~A must be ~:[a string or NIL~;a non-empty string~], got ~S."
             description non-empty value)))
  value)

(defun %content-proper-list-p (value)
  (handler-case
      (progn (length value) t)
    (error () nil)))

(defun %validate-optional-plist (value description)
  (unless (or (null value)
              (and (%content-proper-list-p value)
                   (evenp (length value))))
    (%invalid-content-block
     (format nil "~A must be NIL or a property list, got ~S." description value)))
  value)

(defun %validate-optional-duration (value description)
  (unless (or (null value)
              (and (realp value) (>= value 0)))
    (%invalid-content-block
     (format nil "~A must be NIL or a non-negative real, got ~S." description value)))
  value)

(defun %json-safe-content-value-p (value &optional (depth 0))
  (when (> depth 32)
    (return-from %json-safe-content-value-p nil))
  (cond
    ((or (null value) (eq value t) (stringp value)
         (realp value) (symbolp value))
     t)
    ((%content-proper-list-p value)
     (every (lambda (item)
              (%json-safe-content-value-p item (1+ depth)))
            value))
    ((and (vectorp value) (not (stringp value)))
     (every (lambda (item)
              (%json-safe-content-value-p item (1+ depth)))
            value))
    (t nil)))

(defun %copy-json-safe-value (value)
  (cond
    ((or (null value) (eq value t) (stringp value)
         (realp value) (symbolp value))
     value)
    ((%content-proper-list-p value)
     (mapcar #'%copy-json-safe-value value))
    ((and (vectorp value) (not (stringp value)))
     (map 'vector #'%copy-json-safe-value value))
    (t value)))

(defun %valid-tool-result-content-p (content)
  (or (stringp content)
      (and (%content-proper-list-p content)
           (every (lambda (block) (typep block 'content-block)) content))))

(defun make-text-block (text &key metadata extensions)
  "Create a TEXT-BLOCK containing TEXT."
  (unless (stringp text)
    (%invalid-content-block (format nil "Text block text must be a string, got ~S." text)))
  (make-instance 'text-block :text text :metadata metadata :extensions extensions))

(defun make-reasoning-block (text &key metadata extensions)
  "Create a REASONING-BLOCK containing TEXT."
  (unless (stringp text)
    (%invalid-content-block (format nil "Reasoning block text must be a string, got ~S." text)))
  (make-instance 'reasoning-block :text text :metadata metadata :extensions extensions))

(defun make-image-block (uri &key media-type alt-text data metadata extensions)
  "Create an IMAGE-BLOCK for URI with optional base64 DATA."
  (%validate-optional-string media-type "Image media type")
  (%validate-optional-string alt-text "Image alt text")
  (%validate-optional-string data "Image data" :non-empty t)
  (unless (and (stringp uri) (plusp (length uri)))
    (%invalid-content-block (format nil "Image URI must be a non-empty string, got ~S." uri)))
  (make-instance 'image-block
                 :uri uri
                 :media-type media-type
                 :alt-text alt-text
                 :data data
                 :metadata metadata
                 :extensions extensions))

(defun make-file-block (uri &key media-type name size digest data metadata extensions)
  "Create a FILE-BLOCK for URI with optional base64 DATA."
  (%validate-optional-string media-type "File media type")
  (%validate-optional-string name "File name")
  (%validate-optional-string digest "File digest")
  (%validate-optional-string data "File data" :non-empty t)
  (unless (and (stringp uri) (plusp (length uri)))
    (%invalid-content-block (format nil "File URI must be a non-empty string, got ~S." uri)))
  (unless (or (null size) (and (integerp size) (>= size 0)))
    (%invalid-content-block (format nil "File size must be NIL or a non-negative integer, got ~S."
                                    size)))
  (make-instance 'file-block
                 :uri uri
                 :media-type media-type
                 :name name
                 :size size
                 :digest digest
                 :data data
                 :metadata metadata
                 :extensions extensions))

(defun make-audio-block (uri &key media-type format (mode :input) transcript
                                    duration speaker-id data metadata extensions)
  "Create an AUDIO-BLOCK for URI with optional inline base64 DATA."
  (%validate-optional-string media-type "Audio media type")
  (%validate-optional-string format "Audio format")
  (%validate-optional-string transcript "Audio transcript")
  (%validate-optional-string speaker-id "Audio speaker id")
  (%validate-optional-string data "Audio data" :non-empty t)
  (%validate-optional-duration duration "Audio duration")
  (unless (member mode +audio-block-modes+ :test #'eq)
    (%invalid-content-block
     (format nil "Audio mode must be one of ~S, got ~S."
             +audio-block-modes+ mode)))
  (unless (and (stringp uri) (plusp (length uri)))
    (%invalid-content-block (format nil "Audio URI must be a non-empty string, got ~S." uri)))
  (make-instance 'audio-block
                 :uri uri
                 :media-type media-type
                 :format format
                 :mode mode
                 :transcript transcript
                 :duration duration
                 :speaker-id speaker-id
                 :data data
                 :metadata metadata
                 :extensions extensions))

(defun make-video-frame (timestamp image &key metadata)
  "Create a VIDEO-FRAME at TIMESTAMP containing IMAGE."
  (%validate-optional-duration timestamp "Video frame timestamp")
  (when (null timestamp)
    (%invalid-content-block "Video frame timestamp must be a non-negative real."))
  (unless (typep image 'image-block)
    (%invalid-content-block
     (format nil "Video frame image must be an IMAGE-BLOCK, got ~S." image)))
  (%validate-optional-plist metadata "Video frame metadata")
  (make-instance 'video-frame
                 :timestamp timestamp
                 :image image
                 :metadata (copy-tree metadata)))

(defun video-frame-metadata (frame)
  "Return a fresh copy of FRAME's metadata property list."
  (check-type frame video-frame)
  (copy-tree (%video-frame-metadata frame)))

(defun make-video-block (frames &key duration uri metadata extensions)
  "Create a VIDEO-BLOCK from ordered timestamped FRAMES."
  (unless (and (listp frames)
               (not (null frames))
               (%content-proper-list-p frames)
               (every (lambda (frame) (typep frame 'video-frame)) frames))
    (%invalid-content-block
     "Video frames must be a non-empty proper list of VIDEO-FRAME instances."))
  (%validate-optional-duration duration "Video duration")
  (%validate-optional-string uri "Video URI" :non-empty t)
  (make-instance 'video-block
                 :frames (copy-list frames)
                 :duration duration
                 :uri uri
                 :metadata metadata
                 :extensions extensions))

(defun video-block-frames (block)
  "Return a fresh list of BLOCK's video frames."
  (check-type block video-block)
  (copy-list (%video-block-frames block)))

(defun make-document-block (uri &key media-type filename name size digest
                                  text-extraction data metadata extensions)
  "Create a DOCUMENT-BLOCK for URI with optional extracted text or DATA."
  (%validate-optional-string media-type "Document media type")
  (%validate-optional-string filename "Document filename")
  (%validate-optional-string name "Document name")
  (%validate-optional-string digest "Document digest")
  (when (and filename name (not (string= filename name)))
    (%invalid-content-block "Specify either :FILENAME or :NAME consistently, not both."))
  (let ((effective-filename (or filename name)))
    (%validate-optional-string effective-filename "Document filename")
    (%validate-optional-string text-extraction "Document text extraction")
    (%validate-optional-string data "Document data" :non-empty t)
    (unless (and (stringp uri) (plusp (length uri)))
      (%invalid-content-block
       (format nil "Document URI must be a non-empty string, got ~S." uri)))
    (unless (or (null size) (and (integerp size) (>= size 0)))
      (%invalid-content-block
       (format nil "Document size must be NIL or a non-negative integer, got ~S." size)))
    (make-instance 'document-block
                   :uri uri
                   :media-type media-type
                   :filename effective-filename
                   :size size
                   :digest digest
                   :text-extraction text-extraction
                   :data data
                   :metadata metadata
                   :extensions extensions)))

(defun make-json-block (value &key schema metadata extensions)
  "Create a JSON-BLOCK containing structured VALUE and optional SCHEMA."
  (unless (%json-safe-content-value-p value)
    (%invalid-content-block
     "JSON block value must be serializable JSON-like data."))
  (unless (or (null schema) (%json-safe-content-value-p schema))
    (%invalid-content-block
     "JSON block schema must be NIL or serializable JSON-like data."))
  (make-instance 'json-block
                 :value (%copy-json-safe-value value)
                 :schema (%copy-json-safe-value schema)
                 :metadata metadata
                 :extensions extensions))

(defun json-block-value (block)
  "Return a fresh copy of BLOCK's structured JSON value."
  (check-type block json-block)
  (%copy-json-safe-value (%json-block-value block)))

(defun json-block-schema (block)
  "Return a fresh copy of BLOCK's optional JSON schema metadata."
  (check-type block json-block)
  (%copy-json-safe-value (%json-block-schema block)))

(defun make-refusal-block (text &key metadata extensions)
  "Create a REFUSAL-BLOCK containing TEXT."
  (unless (stringp text)
    (%invalid-content-block (format nil "Refusal block text must be a string, got ~S." text)))
  (make-instance 'refusal-block :text text :metadata metadata :extensions extensions))

(defun make-untrusted-text-block (text &key source metadata extensions)
  "Create an UNTRUSTED-TEXT-BLOCK containing TEXT and optional SOURCE."
  (unless (stringp text)
    (%invalid-content-block
     (format nil "Untrusted text block text must be a string, got ~S." text)))
  (%validate-optional-string source "Untrusted text source" :non-empty t)
  (make-instance 'untrusted-text-block :text text :source source
                                          :metadata metadata :extensions extensions))

(defun make-tool-result-block (&key tool-call-id name content is-error metadata
                                    extensions)
  "Create a TOOL-RESULT-BLOCK correlated with TOOL-CALL-ID."
  (unless (and (stringp tool-call-id) (plusp (length tool-call-id)))
    (%invalid-content-block
     (format nil "Tool result tool-call-id must be a non-empty string, got ~S."
             tool-call-id)))
  (unless (or (null name) (symbolp name))
    (%invalid-content-block
     (format nil "Tool result name must be NIL or a symbol, got ~S." name)))
  (unless (%valid-tool-result-content-p content)
    (%invalid-content-block
     "Tool result content must be a string or a proper list of content blocks."))
  (unless (member is-error '(t nil))
    (%invalid-content-block
     (format nil "Tool result is-error must be T or NIL, got ~S." is-error)))
  (%validate-optional-plist metadata "Tool result metadata")
  (make-instance 'tool-result-block
                 :tool-call-id tool-call-id
                 :name name
                 :content (if (stringp content) content (copy-list content))
                 :is-error is-error
                 :metadata (copy-tree metadata)
                 :extensions extensions))

(defun tool-result-block-metadata (block)
  "Return a fresh copy of BLOCK's metadata."
  (check-type block tool-result-block)
  (content-block-metadata block))

(defun make-tool-call-block (&key tool-call id name arguments metadata extensions)
  "Create a TOOL-CALL-BLOCK from TOOL-CALL or ID/NAME/ARGUMENTS."
  (let ((call (cond
                (tool-call
                 (unless (typep tool-call 'tool-call)
                   (%invalid-content-block
                    (format nil "Tool call block requires a TOOL-CALL, got ~S." tool-call)))
                 (when (or id name arguments)
                   (%invalid-content-block
                    "Specify either :TOOL-CALL or :ID/:NAME/:ARGUMENTS, not both."))
                 tool-call)
                (t
                 (handler-case
                     (make-tool-call :id id :name name :arguments arguments)
                   (error (condition)
                     (%invalid-content-block (princ-to-string condition))))))))
    (make-instance 'tool-call-block :tool-call call
                                       :metadata metadata
                                       :extensions extensions)))

(defmethod content-block-kind ((block text-block))
  (declare (ignore block))
  :text)

(defmethod content-block-kind ((block reasoning-block))
  (declare (ignore block))
  :reasoning)

(defmethod content-block-kind ((block image-block))
  (declare (ignore block))
  :image)

(defmethod content-block-kind ((block file-block))
  (declare (ignore block))
  :file)

(defmethod content-block-kind ((block audio-block))
  (declare (ignore block))
  :audio)

(defmethod content-block-kind ((block video-block))
  (declare (ignore block))
  :video)

(defmethod content-block-kind ((block document-block))
  (declare (ignore block))
  :document)

(defmethod content-block-kind ((block json-block))
  (declare (ignore block))
  :json)

(defmethod content-block-kind ((block refusal-block))
  (declare (ignore block))
  :refusal)

(defmethod content-block-kind ((block untrusted-text-block))
  (declare (ignore block))
  :untrusted-text)

(defmethod content-block-kind ((block tool-result-block))
  (declare (ignore block))
  :tool-result)

(defmethod content-block-kind ((block tool-call-block))
  (declare (ignore block))
  :tool-call)

(defmethod content-block-text ((block text-block))
  (text-block-text block))

(defmethod content-block-text ((block reasoning-block))
  (reasoning-block-text block))

(defmethod content-block-text ((block audio-block))
  (audio-block-transcript block))

(defmethod content-block-text ((block document-block))
  (document-block-text-extraction block))

(defmethod content-block-text ((block refusal-block))
  (refusal-block-text block))

(defmethod content-block-text ((block untrusted-text-block))
  (untrusted-text-block-text block))

(defmethod content-block-text ((block tool-result-block))
  (let ((content (tool-result-block-content block)))
    (if (stringp content)
        content
        (with-output-to-string (output)
          (dolist (nested content)
            (let ((text (content-block-text nested)))
              (when text (write-string text output))))))))

(defmethod content-block-text ((block content-block))
  (declare (ignore block))
  nil)

(defun copy-content-block (block)
  "Return a fresh copy of BLOCK including metadata and extensions."
  (check-type block content-block)
  (let ((meta (content-block-metadata block))
        (ext (content-block-extensions block)))
    (flet ((with-meta (initargs)
             (append initargs (list :metadata meta :extensions ext))))
      (cond
        ((typep block 'text-block)
         (apply #'make-text-block (text-block-text block) (with-meta nil)))
        ((typep block 'reasoning-block)
         (apply #'make-reasoning-block (reasoning-block-text block) (with-meta nil)))
        ((typep block 'image-block)
         (apply #'make-image-block (image-block-uri block)
                (with-meta (list :media-type (image-block-media-type block)
                                 :alt-text (image-block-alt-text block)
                                 :data (image-block-data block)))))
        ((typep block 'file-block)
         (apply #'make-file-block (file-block-uri block)
                (with-meta (list :media-type (file-block-media-type block)
                                 :name (file-block-name block)
                                 :size (file-block-size block)
                                 :digest (file-block-digest block)
                                 :data (file-block-data block)))))
        ((typep block 'audio-block)
         (apply #'make-audio-block (audio-block-uri block)
                (with-meta (list :media-type (audio-block-media-type block)
                                 :format (audio-block-format block)
                                 :mode (audio-block-mode block)
                                 :transcript (audio-block-transcript block)
                                 :duration (audio-block-duration block)
                                 :speaker-id (audio-block-speaker-id block)
                                 :data (audio-block-data block)))))
        ((typep block 'video-block)
         (apply #'make-video-block
                (mapcar (lambda (frame)
                          (make-video-frame (video-frame-timestamp frame)
                                            (copy-content-block (video-frame-image frame))
                                            :metadata (video-frame-metadata frame)))
                        (video-block-frames block))
                (with-meta (list :duration (video-block-duration block)
                                 :uri (video-block-uri block)))))
        ((typep block 'document-block)
         (apply #'make-document-block (document-block-uri block)
                (with-meta (list :media-type (document-block-media-type block)
                                 :filename (document-block-filename block)
                                 :size (document-block-size block)
                                 :digest (document-block-digest block)
                                 :text-extraction (document-block-text-extraction block)
                                 :data (document-block-data block)))))
        ((typep block 'json-block)
         (apply #'make-json-block (json-block-value block)
                (with-meta (list :schema (json-block-schema block)))))
        ((typep block 'refusal-block)
         (apply #'make-refusal-block (refusal-block-text block) (with-meta nil)))
        ((typep block 'untrusted-text-block)
         (apply #'make-untrusted-text-block (untrusted-text-block-text block)
                (with-meta (list :source (untrusted-text-block-source block)))))
        ((typep block 'tool-result-block)
         (let ((content (tool-result-block-content block)))
           (apply #'make-tool-result-block
                  (with-meta (list :tool-call-id (tool-result-block-tool-call-id block)
                                   :name (tool-result-block-name block)
                                   :content (if (stringp content)
                                                content
                                                (mapcar #'copy-content-block content))
                                   :is-error (tool-result-block-error-p block))))))
        ((typep block 'tool-call-block)
         (let ((call (tool-call-block-tool-call block)))
           (apply #'make-tool-call-block
                  (with-meta (list :tool-call
                                   (make-tool-call :id (tool-call-id call)
                                                   :name (tool-call-name call)
                                                   :arguments (copy-list (tool-call-arguments call))))))))
        (t
         (%invalid-content-block (format nil "Unsupported content block ~S." block)))))))
