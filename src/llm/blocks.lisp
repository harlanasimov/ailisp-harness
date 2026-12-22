(in-package #:lisp-harness.llm)

(defgeneric content-block-kind (block)
  (:documentation "Return the stable keyword kind of content BLOCK."))

(defgeneric content-block-text (block)
  (:documentation "Return the textual content of BLOCK, or NIL when not textual."))

(defclass <content-block> ()
  ()
  (:documentation "Base class for provider-neutral assistant content blocks."))

(defclass <text-block> (<content-block>)
  ((text :initarg :text
         :reader text-block-text))
  (:documentation "A completed text content block."))

(defclass <reasoning-block> (<content-block>)
  ((text :initarg :text
         :reader reasoning-block-text))
  (:documentation "A completed reasoning content block."))

(defclass <image-block> (<content-block>)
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

(defclass <file-block> (<content-block>)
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

(defclass <tool-call-block> (<content-block>)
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

(defun make-text-block (text)
  "Create a <TEXT-BLOCK> containing TEXT."
  (unless (stringp text)
    (%invalid-content-block (format nil "Text block text must be a string, got ~S." text)))
  (make-instance '<text-block> :text text))

(defun make-reasoning-block (text)
  "Create a <REASONING-BLOCK> containing TEXT."
  (unless (stringp text)
    (%invalid-content-block (format nil "Reasoning block text must be a string, got ~S." text)))
  (make-instance '<reasoning-block> :text text))

(defun make-image-block (uri &key media-type alt-text data)
  "Create an <IMAGE-BLOCK> for URI with optional base64 DATA."
  (%validate-optional-string media-type "Image media type")
  (%validate-optional-string alt-text "Image alt text")
  (%validate-optional-string data "Image data" :non-empty t)
  (unless (and (stringp uri) (plusp (length uri)))
    (%invalid-content-block (format nil "Image URI must be a non-empty string, got ~S." uri)))
  (make-instance '<image-block>
                 :uri uri
                 :media-type media-type
                 :alt-text alt-text
                 :data data))

(defun make-file-block (uri &key media-type name size digest data)
  "Create a <FILE-BLOCK> for URI with optional base64 DATA."
  (%validate-optional-string media-type "File media type")
  (%validate-optional-string name "File name")
  (%validate-optional-string digest "File digest")
  (%validate-optional-string data "File data" :non-empty t)
  (unless (and (stringp uri) (plusp (length uri)))
    (%invalid-content-block (format nil "File URI must be a non-empty string, got ~S." uri)))
  (unless (or (null size) (and (integerp size) (>= size 0)))
    (%invalid-content-block (format nil "File size must be NIL or a non-negative integer, got ~S."
                                    size)))
  (make-instance '<file-block>
                 :uri uri
                 :media-type media-type
                 :name name
                 :size size
                 :digest digest
                 :data data))

(defun make-tool-call-block (&key tool-call id name arguments)
  "Create a <TOOL-CALL-BLOCK> from TOOL-CALL or ID/NAME/ARGUMENTS."
  (let ((call (cond
                (tool-call
                 (unless (typep tool-call '<tool-call>)
                   (%invalid-content-block
                    (format nil "Tool call block requires a <TOOL-CALL>, got ~S." tool-call)))
                 (when (or id name arguments)
                   (%invalid-content-block
                    "Specify either :TOOL-CALL or :ID/:NAME/:ARGUMENTS, not both."))
                 tool-call)
                (t
                 (handler-case
                     (make-tool-call :id id :name name :arguments arguments)
                   (error (condition)
                     (%invalid-content-block (princ-to-string condition))))))))
    (make-instance '<tool-call-block> :tool-call call)))

(defmethod content-block-kind ((block <text-block>))
  (declare (ignore block))
  :text)

(defmethod content-block-kind ((block <reasoning-block>))
  (declare (ignore block))
  :reasoning)

(defmethod content-block-kind ((block <image-block>))
  (declare (ignore block))
  :image)

(defmethod content-block-kind ((block <file-block>))
  (declare (ignore block))
  :file)

(defmethod content-block-kind ((block <tool-call-block>))
  (declare (ignore block))
  :tool-call)

(defmethod content-block-text ((block <text-block>))
  (text-block-text block))

(defmethod content-block-text ((block <reasoning-block>))
  (reasoning-block-text block))

(defmethod content-block-text ((block <content-block>))
  (declare (ignore block))
  nil)

(defun copy-content-block (block)
  "Return a fresh copy of BLOCK."
  (check-type block <content-block>)
  (cond
    ((typep block '<text-block>) (make-text-block (text-block-text block)))
    ((typep block '<reasoning-block>) (make-reasoning-block (reasoning-block-text block)))
    ((typep block '<image-block>)
     (make-image-block (image-block-uri block)
                       :media-type (image-block-media-type block)
                       :alt-text (image-block-alt-text block)
                       :data (image-block-data block)))
    ((typep block '<file-block>)
     (make-file-block (file-block-uri block)
                      :media-type (file-block-media-type block)
                      :name (file-block-name block)
                      :size (file-block-size block)
                      :digest (file-block-digest block)
                      :data (file-block-data block)))
    ((typep block '<tool-call-block>)
     (let ((call (tool-call-block-tool-call block)))
       (make-tool-call-block
        :tool-call (make-tool-call :id (tool-call-id call)
                                   :name (tool-call-name call)
                                   :arguments (copy-list (tool-call-arguments call))))))
    (t
     (%invalid-content-block (format nil "Unsupported content block ~S." block)))))
