(in-package #:lisp-harness.protocols)

;;; JSON-RPC 2.0 codec, error mapping, and minimal stdio client

(defparameter +json-rpc-version+ "2.0")
(setf (documentation '+json-rpc-version+ 'variable) "JSON-RPC protocol version string.")
(defconstant +json-rpc-parse-error-code+ -32700)
(defconstant +json-rpc-invalid-request-code+ -32600)
(defconstant +json-rpc-method-not-found-code+ -32601)
(defconstant +json-rpc-invalid-params-code+ -32602)
(defconstant +json-rpc-internal-error-code+ -32603)
(defconstant +json-rpc-server-error-code+ -32000)
(defconstant +json-rpc-not-found-code+ -32004)
(defconstant +json-rpc-auth-required-code+ -32001)

(defstruct (<json-rpc-message> (:constructor %make-json-rpc-message)
                               (:conc-name json-rpc-message-))
  kind
  id
  method
  params
  result
  error
  raw)

(defun %json-rpc-valid-id-p (id)
  (or (stringp id)
      (realp id)
      (and (keywordp id) (eq id :null))))

(defun parse-json-rpc-message (value)
  "Parse parsed JSON VALUE into a <JSON-RPC-MESSAGE>."
  (unless (json-object-p value)
    (error 'json-rpc-invalid-request
           :message "JSON-RPC message must be a JSON object."))
  (unless (and (json-object-has-key-p value "jsonrpc")
               (equal (json-object-get value "jsonrpc") +json-rpc-version+))
    (error 'json-rpc-invalid-request
           :message "JSON-RPC message must declare \"jsonrpc\": \"2.0\"."))
  (cond
    ((json-object-has-key-p value "method")
     (let ((method (json-object-get value "method")))
       (unless (and (stringp method) (plusp (length method)))
         (error 'json-rpc-invalid-request
                :message "JSON-RPC method must be a non-empty string."))
       (let ((params (when (json-object-has-key-p value "params")
                       (let ((raw (json-object-get value "params")))
                         (cond
                           ((member raw '(:null nil) :test #'eq) nil)
                           ((or (json-object-p raw) (json-array-p raw)) raw)
                           (t (error 'json-rpc-invalid-request
                                     :message "JSON-RPC params must be an object or array.")))))))
         (if (json-object-has-key-p value "id")
             (let ((id (json-object-get value "id")))
               (unless (%json-rpc-valid-id-p id)
                 (error 'json-rpc-invalid-request
                        :message "JSON-RPC id must be a string, number, or null."))
               (%make-json-rpc-message :kind :request
                                       :id id
                                       :method method
                                       :params params
                                       :raw value))
             (%make-json-rpc-message :kind :notification
                                     :method method
                                     :params params
                                     :raw value)))))
    ((or (json-object-has-key-p value "result")
         (json-object-has-key-p value "error"))
     (unless (json-object-has-key-p value "id")
       (error 'json-rpc-invalid-request
              :message "JSON-RPC response must include an id."))
     (let ((id (json-object-get value "id")))
       (unless (%json-rpc-valid-id-p id)
         (error 'json-rpc-invalid-request
                :message "JSON-RPC response id must be a string, number, or null."))
       (%make-json-rpc-message :kind :response
                               :id id
                               :result (when (json-object-has-key-p value "result")
                                         (json-object-get value "result"))
                               :error (when (json-object-has-key-p value "error")
                                        (json-object-get value "error"))
                               :raw value)))
    (t
     (error 'json-rpc-invalid-request
            :message "JSON-RPC message requires a method, result, or error."))))

(defun %json-rpc-id-value (id)
  (cond
    ((null id) :null)
    ((realp id) id)
    ((stringp id) id)
    ((eq id :null) :null)
    (t :null)))

(defun %json-rpc-params-pair (params supplied-p)
  (when supplied-p
    (list (cons "params" (if (or (json-object-p params) (json-array-p params))
                             params
                             (protocol-data->json params))))))

(defun %json-rpc-message-object (entries)
  (make-json-object entries))

(defun make-json-rpc-request (id method &optional params params-supplied-p)
  "Build a JSON-RPC 2.0 request object."
  (unless (and (stringp method) (plusp (length method)))
    (error 'json-rpc-invalid-params :message "Request method must be a non-empty string."))
  (unless (%json-rpc-valid-id-p id)
    (error 'json-rpc-invalid-params :message "Request id must be a string, number, or null."))
  (%json-rpc-message-object
   (append (list (cons "jsonrpc" +json-rpc-version+)
                 (cons "id" (%json-rpc-id-value id))
                 (cons "method" method))
           (%json-rpc-params-pair params params-supplied-p))))

(defun make-json-rpc-notification (method &optional params params-supplied-p)
  "Build a JSON-RPC 2.0 notification object (no id)."
  (unless (and (stringp method) (plusp (length method)))
    (error 'json-rpc-invalid-params :message "Notification method must be a non-empty string."))
  (%json-rpc-message-object
   (append (list (cons "jsonrpc" +json-rpc-version+)
                 (cons "method" method))
           (%json-rpc-params-pair params params-supplied-p))))

(defun make-json-rpc-result (id result)
  "Build a successful JSON-RPC response object."
  (%json-rpc-message-object
   (list (cons "jsonrpc" +json-rpc-version+)
         (cons "id" (%json-rpc-id-value id))
         (cons "result" (protocol-data->json result)))))

(defun make-json-rpc-error (id code message &key (data nil data-supplied-p))
  "Build a JSON-RPC error response object."
  (let* ((error-entries
           (append (list (cons "code" code)
                         (cons "message" (or message "JSON-RPC error.")))
                   (when data-supplied-p
                     (list (cons "data" (protocol-data->json data)))))))
    (%json-rpc-message-object
     (list (cons "jsonrpc" +json-rpc-version+)
           (cons "id" (%json-rpc-id-value id))
           (cons "error" (make-json-object error-entries))))))

(defun %control-code->json-rpc-code (code)
  (case code
    (:invalid-request +json-rpc-invalid-params-code+)
    (:unknown-method +json-rpc-method-not-found-code+)
    (:not-found +json-rpc-not-found-code+)
    (:unauthorized +json-rpc-auth-required-code+)
    (otherwise +json-rpc-server-error-code+)))

(defun condition->json-rpc-error (condition &optional id)
  "Convert CONDITION into a JSON-RPC error response object for ID."
  (cond
    ((typep condition 'json-rpc-error)
     (if (eq (json-rpc-error-data condition) nil)
         (make-json-rpc-error id
                              (json-rpc-error-code condition)
                              (json-rpc-error-message condition))
         (make-json-rpc-error id
                              (json-rpc-error-code condition)
                              (json-rpc-error-message condition)
                              :data (json-rpc-error-data condition))))
    ((typep condition 'protocol-control-error)
     (make-json-rpc-error
      id
      (%control-code->json-rpc-code (protocol-control-error-code condition))
      (protocol-control-error-message condition)
      :data (list :control-code
                  (string-downcase
                   (symbol-name (protocol-control-error-code condition)))
                  :details (protocol-control-error-details condition))))
    (t
     (make-json-rpc-error
      id
      +json-rpc-internal-error-code+
      "Internal protocol error."
      :data (list :condition-type (prin1-to-string (type-of condition)))))))

(defun json-rpc-encode-line (message)
  "Encode JSON-RPC MESSAGE object as one line of JSON."
  (json-encode message))

(defun json-rpc-write-message (stream message)
  "Write JSON-RPC MESSAGE as one JSON line to STREAM and flush it."
  (write-string (json-rpc-encode-line message) stream)
  (terpri stream)
  (force-output stream)
  message)

(defun json-rpc-read-message (stream)
  "Read one non-blank JSON-RPC message line from STREAM.

Returns (values message nil) or (values nil :eof). Malformed JSON and message
structures signal JSON-RPC conditions."
  (loop
    (let ((line (read-line stream nil :eof)))
      (when (eq line :eof)
        (return (values nil :eof)))
      (unless (string= (string-trim '(#\Space #\Tab #\Return) line) "")
        (let ((decoded
                (handler-case (json-decode line)
                  (invalid-json (condition)
                    (error 'json-rpc-parse-error
                           :message (format nil "Malformed JSON: ~A"
                                            (or (json-error-message condition)
                                                "parse error"))
                           :data (list :position (json-error-position condition)))))))
          (return (values (parse-json-rpc-message decoded) nil)))))))

(defun %json-rpc-response-error-to-condition (error-object)
  (unless (json-object-p error-object)
    (error 'json-rpc-invalid-request
           :message "JSON-RPC error must be an object."))
  (let* ((code (json-object-get error-object "code" +json-rpc-internal-error-code+))
         (message (json-object-get error-object "message" "JSON-RPC error."))
         (data (if (json-object-has-key-p error-object "data")
                   (json->protocol-data (json-object-get error-object "data"))
                   nil)))
    (make-condition 'json-rpc-error
                    :code (if (realp code) (truncate code) +json-rpc-internal-error-code+)
                    :message (if (stringp message) message "JSON-RPC error.")
                    :data data)))

(defun %json-rpc-response-result (response)
  (when (json-rpc-message-error response)
    (error (%json-rpc-response-error-to-condition
            (json-rpc-message-error response))))
  (json-rpc-message-result response))

(defun %json-rpc-response-id-equal-p (left right)
  (cond
    ((and (stringp left) (stringp right)) (string= left right))
    ((and (realp left) (realp right)) (= left right))
    ((and (keywordp left) (eq left :null)
          (keywordp right) (eq right :null)) t)
    ((and (null left) (null right)) t)
    (t nil)))

(defclass <json-rpc-client> ()
  ((input :initarg :input :reader %json-rpc-client-input)
   (output :initarg :output :reader %json-rpc-client-output)
   (next-id :initform 0 :accessor %json-rpc-client-next-id)
   (notifications :initform '() :accessor %json-rpc-client-notifications)))

(defun make-json-rpc-client (&key (input *standard-input*) (output *standard-output*))
  "Create a minimal line-oriented JSON-RPC client over INPUT/OUTPUT streams."
  (make-instance '<json-rpc-client> :input input :output output))

(defun json-rpc-client-notifications (client)
  "Return notifications received by CLIENT in reverse chronological order."
  (check-type client <json-rpc-client>)
  (reverse (copy-list (%json-rpc-client-notifications client))))

(defun json-rpc-client-clear-notifications (client)
  "Clear CLIENT's received notifications and return CLIENT."
  (check-type client <json-rpc-client>)
  (setf (%json-rpc-client-notifications client) '())
  client)

(defun json-rpc-client-notify (client method &optional params params-supplied-p)
  "Send a JSON-RPC notification from CLIENT."
  (check-type client <json-rpc-client>)
  (let ((message (make-json-rpc-notification method params params-supplied-p)))
    (json-rpc-write-message (%json-rpc-client-output client) message)
    message))

(defun json-rpc-client-request (client method &optional params params-supplied-p)
  "Write a JSON-RPC request from CLIENT and return its response id string."
  (check-type client <json-rpc-client>)
  (let* ((id (format nil "client-~D" (incf (%json-rpc-client-next-id client))))
         (message (make-json-rpc-request id method params params-supplied-p)))
    (json-rpc-write-message (%json-rpc-client-output client) message)
    id))

(defun json-rpc-client-read-response (client id)
  "Read messages from CLIENT until the response for ID arrives.

Notifications are stored for JSON-RPC-CLIENT-NOTIFICATIONS. Returns the
response message after signaling JSON-RPC-ERROR for error responses."
  (check-type client <json-rpc-client>)
  (loop
    (multiple-value-bind (message eof)
        (json-rpc-read-message (%json-rpc-client-input client))
      (when (eq eof :eof)
        (error 'json-rpc-error
               :code +json-rpc-internal-error-code+
               :message (format nil "EOF while waiting for response id ~A." id)))
      (case (json-rpc-message-kind message)
        (:notification
         (push message (%json-rpc-client-notifications client)))
        (:response
         (if (%json-rpc-response-id-equal-p (json-rpc-message-id message) id)
             (return
               (progn
                 (%json-rpc-response-result message)
                 message))
             (error 'json-rpc-invalid-request
                    :message (format nil "Unexpected response id ~S while waiting for ~S."
                                     (json-rpc-message-id message) id))))
        (otherwise
         (error 'json-rpc-invalid-request
                :message "Unexpected request received by JSON-RPC client."))))))

(defun json-rpc-client-call (client method &optional params params-supplied-p)
  "Send a JSON-RPC request and return its decoded result value.

Signals JSON-RPC-ERROR when the server returns an error response.
Notifications are retained by the client."
  (check-type client <json-rpc-client>)
  (let ((id (json-rpc-client-request client method params params-supplied-p)))
    (json-rpc-message-result (json-rpc-client-read-response client id))))
