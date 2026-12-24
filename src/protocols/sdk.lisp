(in-package #:ailh-protocols)

;;; SDK JSON-RPC 2.0 stdio endpoint over the control protocol

(defclass sdk-server ()
  ((adapter :initarg :adapter)
   (shutdown-p :initform nil :accessor %sdk-server-shutdown-p))
  (:documentation "Minimal JSON-RPC 2.0 stdio endpoint exposing the M16 control protocol."))

(defun make-sdk-server (&key host service bootstrap-host adapter)
  "Create an SDK JSON-RPC server from HOST, SERVICE, BOOTSTRAP-HOST, or ADAPTER."
  (when (> (count-if #'identity (list host service bootstrap-host adapter)) 1)
    (error 'protocol-adapter-error
           :reason "Specify only one of :HOST, :SERVICE, :BOOTSTRAP-HOST, or :ADAPTER."))
  (unless (or host service bootstrap-host adapter)
    (error 'protocol-adapter-error
           :reason "SDK server requires :HOST, :SERVICE, :BOOTSTRAP-HOST, or :ADAPTER."))
  (make-instance 'sdk-server
                 :adapter (or adapter
                              (make-control-adapter
                               :host (unless (or service bootstrap-host) host)
                               :service service
                               :bootstrap-host bootstrap-host))))

(defun %sdk-server-adapter (server)
  (check-type server sdk-server)
  (slot-value server 'adapter))

(defun %sdk-method-string (method)
  (string-downcase (symbol-name method)))

(defun %sdk-methods-json (adapter)
  (make-json-array
   (mapcar #'%sdk-method-string (control-adapter-methods adapter))))

(defun %sdk-features-json (adapter)
  (let ((features (getf (control-adapter-capabilities adapter) :features)))
    (make-json-array
     (mapcar (lambda (feature) (string-downcase (symbol-name feature)))
             features))))

(defun %sdk-initialize-result (server)
  (let* ((adapter (%sdk-server-adapter server))
         (protocol-version
           (application-service-control-protocol-version
            (control-adapter-service adapter))))
    (make-json-object
     (list (cons "protocolVersion" protocol-version)
           (cons "transport" "stdio-jsonrpc")
           (cons "serverInfo"
                 (make-json-object
                  (list (cons "name" "ailisp-harness")
                        (cons "title" "AILisp Harness")
                        (cons "version" +ailisp-harness-version+)
                        (cons "commit" +ailisp-harness-commit+))))
           (cons "capabilities"
                 (make-json-object
                  (list (cons "controlProtocolVersion" protocol-version)
                        (cons "controlCall" t)
                        (cons "directControlMethods" t)
                        (cons "methods" (%sdk-methods-json adapter))
                        (cons "features" (%sdk-features-json adapter))
                        (cons "authentication" "adapter-managed-host-token"))))))))

(defun %sdk-json-object-params (params context)
  "Convert JSON params to a control plist for CONTEXT."
  (cond
    ((member params '(:null nil) :test #'eq) nil)
    ((json-object-p params) (json-to-protocol-data params))
    ((json-array-p params)
     (error 'json-rpc-invalid-params
            :message (format nil "~A params must be a JSON object." context)))
    (t
     (error 'json-rpc-invalid-params
            :message (format nil "~A params must be a JSON object." context)))))

(defun %sdk-control-call (server params)
  (let ((plist (%sdk-json-object-params params "control/call")))
    (let ((method (getf plist :method)))
      (unless (and (stringp method) (plusp (length method)))
        (error 'json-rpc-invalid-params
               :message "control/call requires a non-empty string \"method\"."))
      (let ((target-params (getf plist :params)))
        (unless (or (null target-params) (listp target-params))
          (error 'json-rpc-invalid-params
                 :message "control/call \"params\" must be a JSON object."))
        (control-adapter-result (%sdk-server-adapter server)
                                method
                                target-params)))))

(defun %sdk-direct-control-method-p (server method)
  (let ((keyword (control-method-keyword method)))
    (and (member keyword (control-adapter-methods (%sdk-server-adapter server))
                 :test #'eq)
         keyword)))

(defun %sdk-dispatch (server method params)
  (cond
    ((string= method "initialize")
     (%sdk-initialize-result server))
    ((string= method "ping")
     (make-json-object (list (cons "pong" t))))
    ((string= method "shutdown")
     (setf (%sdk-server-shutdown-p server) t)
     (make-json-object nil))
    ((string= method "control/call")
     (%sdk-control-call server params))
    (t
     (let ((control-method (%sdk-direct-control-method-p server method)))
       (unless control-method
         (error 'json-rpc-method-not-found
                :message (format nil "Unknown SDK JSON-RPC method ~S." method)))
       (control-adapter-result (%sdk-server-adapter server)
                               control-method
                               (%sdk-json-object-params params method))))))

(defun %sdk-handle-decoded (server decoded)
  (let ((message (parse-json-rpc-message decoded)))
    (case (json-rpc-message-kind message)
      (:request
       (handler-case
           (make-json-rpc-result (json-rpc-message-id message)
                                 (%sdk-dispatch server
                                                (json-rpc-message-method message)
                                                (json-rpc-message-params message)))
         (error (condition)
           (condition-to-json-rpc-error condition (json-rpc-message-id message)))))
      (:notification
       (ailh-kernel:with-best-effort-value (nil)
       (%sdk-dispatch server
                        (json-rpc-message-method message)
                        (json-rpc-message-params message)))
       :no-response)
      (:response :no-response))))

(defun sdk-handle-line (server line)
  "Handle one JSON-RPC line for SERVER and return a response object or :NO-RESPONSE."
  (check-type server sdk-server)
  (handler-case
      (%sdk-handle-decoded server
                           (handler-case (json-decode line)
                             (invalid-json (condition)
                               (error 'json-rpc-parse-error
                                      :message (format nil "Malformed JSON: ~A"
                                                       (or (json-error-message condition)
                                                           "parse error"))
                                      :data (list :position (json-error-position condition))))))
    (json-rpc-error (condition)
      (condition-to-json-rpc-error condition :null))
    (error (condition)
      (condition-to-json-rpc-error condition :null))))

(defun sdk-serve-stream (server &key (input *standard-input*) (output *standard-output*))
  "Serve JSON-RPC 2.0 line-delimited requests for SERVER from INPUT to OUTPUT."
  (check-type server sdk-server)
  (loop
    (let ((line (read-line input nil :eof)))
      (when (eq line :eof)
        (return nil))
      (unless (string= (string-trim '(#\Space #\Tab #\Return) line) "")
        (let ((response (sdk-handle-line server line)))
          (unless (eq response :no-response)
            (json-rpc-write-message output response)))
        (when (%sdk-server-shutdown-p server)
          (return nil))))))
