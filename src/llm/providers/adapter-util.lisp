(in-package #:ailh-llm-providers)

(defun %json-null-p (value)
  (json-null-p value))

(defun %json-key-to-symbol (key)
  (json-key-to-keyword key))

(defun %json-object-to-plist (object provider &key tool-definition)
  "Convert JSON OBJECT to a property list with symbol keys.

When TOOL-DEFINITION is supplied, top-level keys matching parameter names use
the parameter's exact symbol."
  (check-type object json-object)
  (let ((plist '())
        (seen-key-strings '())
        (seen-symbols '()))
    (dolist (entry (json-object-entries object) (nreverse plist))
      (let* ((key (car entry))
             (symbol (or (and tool-definition
                              (loop for parameter in (tool-definition-parameters tool-definition)
                                    when (string-equal key (symbol-name (tool-parameter-name parameter)))
                                      return (tool-parameter-name parameter)))
                         (%json-key-to-symbol key))))
        (when (or (member key seen-key-strings :test #'string=)
                  (member symbol seen-symbols :test #'eq))
          (error 'provider-response-error
                 :provider-id (provider-id provider)
                 :kind :response
                 :code :malformed-tool-arguments
                 :message (format nil "Duplicate tool argument key ~S." key)))
        (push key seen-key-strings)
        (push symbol seen-symbols)
        (push symbol plist)
        (push (%json-value-to-lisp (cdr entry) provider) plist)))))

(defun %json-value-to-lisp (value provider)
  (cond
    ((json-object-p value) (%json-object-to-plist value provider))
    ((json-array-p value)
     (mapcar (lambda (item) (%json-value-to-lisp item provider))
             (json-array-items value)))
    ((eq value :true) t)
    ((eq value :false) nil)
    ((eq value :null) nil)
    (t value)))

(defun %lisp-value-to-json (value)
  (lisp-value-to-json
   value
   :key-function (lambda (key) (json-key-to-string key :underscore-p nil))
   :symbol-function #'symbol-name
   :true-value :true
   :nil-value :null
   :preserve-json-keywords-p t))

(defun %tool-arguments-to-json (arguments)
  (if (null arguments)
      (make-json-object nil)
      (progn
        (unless (and (listp arguments) (evenp (length arguments))
                     (loop for (key nil) on arguments by #'cddr always (symbolp key)))
          (error 'invalid-provider-config
                 :reason "Tool call arguments must be a property list with symbol keys."))
        (make-json-object
         (loop for (key value) on arguments by #'cddr
               collect (cons (string-downcase (symbol-name key))
                             (%lisp-value-to-json value)))))))

(defun %tool-definition-wire-name (definition)
  (string-downcase (symbol-name (tool-definition-id definition))))

(defun %find-tool-definition (request name-string)
  (when (and (stringp name-string) (plusp (length name-string)))
    (find name-string (completion-request-tools request)
          :key (lambda (definition)
                 (symbol-name (tool-definition-id definition)))
          :test #'string-equal)))

(defun %tool-name-symbol (request name-string &optional provider)
  (unless (and (stringp name-string) (plusp (length name-string)))
    (if provider
        (error 'provider-response-error
               :provider-id (provider-id provider)
               :kind :response
               :code :malformed-tool-call
               :message "Provider tool call name must be a non-empty string.")
        (error 'invalid-provider-config
               :reason "Tool call name must be a non-empty string.")))
  (let ((definition (%find-tool-definition request name-string)))
    (if definition
        (tool-definition-id definition)
        (intern (string-upcase name-string) :keyword))))

(defun %tool-arguments-from-json-string (text provider request tool-name &key (allow-empty t))
  (let ((trimmed (string-trim '(#\Space #\Tab #\Newline #\Return) (or text ""))))
    (when (and (zerop (length trimmed)) allow-empty)
      (return-from %tool-arguments-from-json-string nil))
    (when (zerop (length trimmed))
      (error 'provider-response-error
             :provider-id (provider-id provider)
             :kind :response
             :code :malformed-tool-arguments
             :message "Tool call arguments JSON must not be empty."))
    (let ((decoded (handler-case (json-decode trimmed)
                     (json-error (condition)
                       (error 'provider-response-error
                              :provider-id (provider-id provider)
                              :kind :response
                              :code :malformed-tool-arguments
                              :message (format nil "Malformed tool call arguments JSON: ~A"
                                               (json-error-message condition)))))))
      (unless (json-object-p decoded)
        (error 'provider-response-error
               :provider-id (provider-id provider)
               :kind :response
               :code :malformed-tool-arguments
               :message "Tool call arguments JSON must decode to an object."))
      (let ((definition (find tool-name (completion-request-tools request)
                              :key #'tool-definition-id :test #'eq)))
        (handler-case (%json-object-to-plist decoded provider :tool-definition definition)
          (provider-response-error (condition) (error condition))
          (error (condition)
            (error 'provider-response-error
                   :provider-id (provider-id provider)
                   :kind :response
                   :code :malformed-tool-arguments
                   :message (format nil "Could not convert tool call arguments: ~A" condition))))))))

(defun %tool-parameter-json-schema (parameter)
  (let* ((type (tool-parameter-type parameter))
         (json-type (cond
                      ((member type '(:integer integer) :test #'eq) "integer")
                      ((member type '(:number float real rational double-float single-float) :test #'eq) "number")
                      ((member type '(:string string) :test #'eq) "string")
                      ((member type '(:boolean boolean) :test #'eq) "boolean")
                      ((member type '(:object hash-table) :test #'eq) "object")
                      ((member type '(:array list vector) :test #'eq) "array")
                      (t nil)))
         (entries (list (cons "description" (or (tool-parameter-description parameter) "")))))
    (when json-type
      (push (cons "type" json-type) entries))
    (when (tool-parameter-default-supplied-p parameter)
      (push (cons "default" (%lisp-value-to-json (tool-parameter-default parameter))) entries))
    (make-json-object (nreverse entries))))

(defun %tool-definition-json-schema (definition)
  (let ((properties (loop for parameter in (tool-definition-parameters definition)
                          collect (cons (string-downcase (symbol-name (tool-parameter-name parameter)))
                                        (%tool-parameter-json-schema parameter))))
        (required (loop for parameter in (tool-definition-parameters definition)
                        when (tool-parameter-required-p parameter)
                          collect (string-downcase (symbol-name (tool-parameter-name parameter))))))
    (make-json-object
     (append (list (cons "type" "object")
                   (cons "properties" (make-json-object properties)))
             (when required
               (list (cons "required" (make-json-array required))))))))

(defun %message-text-for-wire (message)
  (or (message-content message) ""))

(defun %unsupported-content-block-error (provider block)
  (error 'provider-invalid-request-error
         :provider-id (provider-id provider)
         :kind :invalid-request
         :code :unsupported-content-block
         :message (format nil "Provider ~S does not support ~S content blocks."
                          (provider-id provider)
                          (content-block-kind block))))

(defun %json-block-wire-text (block)
  (json-encode (%lisp-value-to-json (json-block-value block))))

(defun %message-block-text-for-wire (provider message)
  "Flatten text-like MESSAGE blocks for wire fields that only accept text.

Unsupported multimodal blocks fail closed instead of being silently dropped."
  (if (message-content-blocks message)
      (with-output-to-string (output)
        (dolist (block (message-content-blocks message))
          (cond
            ((or (typep block 'text-block)
                 (typep block 'refusal-block)
                 (typep block 'untrusted-text-block))
             (write-string (content-block-text block) output))
            ((typep block 'document-block)
             (let ((text (document-block-text-extraction block)))
               (unless text
                 (%unsupported-content-block-error provider block))
               (write-string text output)))
            ((typep block 'audio-block)
             (let ((text (audio-block-transcript block)))
               (unless text
                 (%unsupported-content-block-error provider block))
               (write-string text output)))
            ((typep block 'json-block)
             (write-string (%json-block-wire-text block) output))
            ((typep block 'tool-result-block)
             (write-string (content-block-text block) output))
            (t
             (%unsupported-content-block-error provider block)))))
      (or (message-content message) "")))

(defun %require-tool-call-id (message provider)
  (let ((id (message-tool-call-id message)))
    (unless (and (stringp id) (plusp (length id)))
      (error 'provider-invalid-request-error
             :provider-id (provider-id provider)
             :kind :invalid-request
             :code :missing-tool-call-id
             :message "Tool result message requires a non-empty tool call id."))
    id))
