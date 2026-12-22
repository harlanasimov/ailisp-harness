(in-package #:ailh.integrations)

(defun %mcp-ensure-initialized (client)
  (unless (%mcp-client-initialized-p-slot client)
    (mcp-client-initialize client))
  client)

(defun %mcp-initialize-params (client)
  (let* ((config (%mcp-client-config client))
         (capabilities
           (append
            (list (cons "roots" (make-json-object (list (cons "listChanged" :true))))
                  (cons "resources" (make-json-object
                                     (list (cons "subscribe" :true)
                                           (cons "listChanged" :true))))
                  (cons "prompts" (make-json-object (list (cons "listChanged" :true)))))
            (when (and (eq (mcp-server-config-sampling-policy config) :allow)
                       (%mcp-client-sampling-handler client))
              (list (cons "sampling" (make-json-object nil))))
            (when (eq (mcp-server-config-elicitation-policy config) :ask)
              (list (cons "elicitation" (make-json-object nil)))))))
    (make-json-object
     (list (cons "protocolVersion" +mcp-protocol-version+)
           (cons "capabilities" (make-json-object capabilities))
           (cons "clientInfo"
                 (make-json-object
                  (list (cons "name" "ailisp-harness")
                        (cons "version" +ailisp-harness-version+))))))))

(defun %mcp-capabilities->data (capabilities)
  (when capabilities
    (%json-object capabilities "MCP initialize capabilities")
    (loop for (key . value) in (json-object-entries capabilities)
          append (list (intern (string-upcase key) :keyword)
                       (if (and (json-object-p value)
                                (null (json-object-entries value)))
                           t
                           (%json->data value))))))

(defun mcp-client-initialize (client)
  "Initialize CLIENT, negotiate the protocol version, and send initialized."
  (check-type client <mcp-client>)
  (%with-mcp-client-lock (client)
    (when (%mcp-client-initialized-p-slot client)
      (return-from mcp-client-initialize client))
    (let ((result (%mcp-request-unlocked
                   client "initialize" (%mcp-initialize-params client))))
      (%with-mcp-errors (client)
        (let* ((object (%json-object result "MCP initialize result"))
               (version (%json-string (%json-object-required object "protocolVersion"
                                                             "MCP initialize result")
                                      "MCP protocolVersion"))
               (server-info (%json-object-optional object "serverInfo" nil))
               (capabilities (%json-object-optional object "capabilities" nil))
               (instructions (json-object-get object "instructions" nil)))
          (unless (member version +mcp-supported-protocol-versions+ :test #'string=)
            (error 'mcp-negotiation-error
                   :server-id (%mcp-server-id client)
                   :reason (format nil "Unsupported MCP protocol version ~S (supported: ~{~A~^, ~})."
                                   version +mcp-supported-protocol-versions+)))
          (when (and server-info (not (json-object-p server-info)))
            (%data-error "MCP initialize serverInfo must be a JSON object."))
          (when (and capabilities (not (json-object-p capabilities)))
            (%data-error "MCP initialize capabilities must be a JSON object."))
          (when (and instructions (not (stringp instructions)))
            (%data-error "MCP initialize instructions must be a string."))
          (setf (mcp-client-protocol-version client) version
                (mcp-client-server-info client) (%json->data server-info)
                (mcp-client-capabilities client) (%mcp-capabilities->data capabilities)
                (mcp-client-instructions client) instructions)
          (%mcp-send-notification client "notifications/initialized" (%mcp-empty-object))
          (setf (%mcp-client-initialized-p-slot client) t)))))
  client)

(defun %mcp-list-pages (client method result-key parser
                        &key cancellation-token timeout)
  (let ((cursor nil)
        (pages 0)
        (items '())
        (seen 0))
    (loop
      (let* ((params (if cursor
                         (make-json-object (list (cons "cursor" cursor)))
                         (%mcp-empty-object)))
             (result (%json-object (mcp-client-request client method params
                                                       :cancellation-token cancellation-token
                                                       :timeout timeout)
                                   (format nil "MCP ~A result" method)))
             (array (%mcp-json-object-array result result-key
                                            (format nil "MCP ~A result" method))))
        (dolist (item (json-array-items array))
          (incf seen)
          (when (> seen 1000)
            (error 'mcp-protocol-error
                   :server-id (%mcp-server-id client)
                   :reason "MCP pagination exceeded 1000 items."))
          (push (funcall parser item) items))
        (incf pages)
        (let ((next (json-object-get result "nextCursor" nil)))
          (cond
            ((and next (stringp next) (plusp (length next)))
             (when (>= pages 32)
               (error 'mcp-protocol-error
                      :server-id (%mcp-server-id client)
                      :reason "MCP pagination exceeded 32 pages."))
             (setf cursor next))
            ((and next (not (null next)))
             (%data-error "MCP nextCursor must be a string."))
            (t (return (nreverse items)))))))))

(defun %mcp-parse-resource (object)
  (%json-object object "MCP resource")
  (let ((uri (%json-string (%json-object-required object "uri" "MCP resource")
                           "MCP resource uri"))
        (name (json-object-get object "name" nil))
        (description (json-object-get object "description" nil))
        (mime-type (json-object-get object "mimeType" nil)))
    (when (and name (not (stringp name)))
      (%data-error "MCP resource name must be a string."))
    (when (and description (not (stringp description)))
      (%data-error "MCP resource description must be a string."))
    (when (and mime-type (not (stringp mime-type)))
      (%data-error "MCP resource mimeType must be a string."))
    (list :uri uri :name name :description description :mime-type mime-type)))

(defun mcp-client-list-tools (client)
  "Discover all tools from CLIENT with pagination and schema validation."
  (check-type client <mcp-client>)
  (%mcp-ensure-initialized client)
  (%with-mcp-errors (client)
    (let ((tools
            (%mcp-list-pages
             client "tools/list" "tools"
             (lambda (object)
               (%parse-remote-tool (%mcp-server-id client) object)))))
      (setf (%mcp-client-tools-cache client) tools)
      tools)))

(defun %mcp-parse-tool-result (client tool-name result)
  (let* ((object (%json-object result (format nil "MCP tool ~A result" tool-name)))
         (is-error (let ((flag (json-object-get object "isError" :false)))
                     (cond
                       ((or (eq flag :true) (eq flag t)) t)
                       ((or (eq flag :false) (eq flag nil) (eq flag :null)) nil)
                       (t (%data-error "MCP tool result isError must be boolean.")))))
         (content-array (%mcp-json-object-array
                         object "content" (format nil "MCP tool ~A result" tool-name)))
         (parts '())
         (total-bytes 0))
    (flet ((push-part (text)
             (incf total-bytes (%utf8-length text))
             (when (> total-bytes +integration-max-result-bytes+)
               (error 'mcp-payload-too-large
                      :reason (format nil "MCP tool ~A output exceeds ~D bytes."
                                      tool-name +integration-max-result-bytes+)))
             (push text parts)))
      (dolist (item (json-array-items content-array))
        (%json-object item "MCP content item")
        (let ((type (%json-string (%json-object-required item "type" "MCP content item")
                                  "MCP content type")))
          (cond
            ((string= type "text")
             (push-part (%json-string (%json-object-required item "text" "MCP text content")
                                      "MCP text content" :allow-empty t)))
            ((string= type "resource")
             (let* ((resource (%json-object (%json-object-required item "resource" "MCP resource content")
                                             "MCP resource content"))
                    (uri (%json-string (%json-object-required resource "uri" "MCP resource")
                                       "MCP resource uri"))
                    (text (json-object-get resource "text" nil))
                    (blob (json-object-get resource "blob" nil)))
               (cond
                 ((stringp text) (push-part (format nil "[resource ~A]~%~A" uri text)))
                 ((stringp blob)
                  (push-part (format nil "[resource ~A: binary ~D base64 bytes]" uri (length blob))))
                 (t (%data-error "MCP resource content requires text or blob.")))))
            ((string= type "resource_link")
             (let ((uri (%json-string (%json-object-required item "uri" "MCP resource link")
                                      "MCP resource link uri"))
                   (name (json-object-get item "name" nil)))
               (push-part (format nil "[resource link ~A~@[ (~A)~]]"
                                  uri (and (stringp name) name)))))
            ((or (string= type "image") (string= type "audio"))
             (let ((mime (json-object-get item "mimeType" "application/octet-stream"))
                   (data (json-object-get item "data" nil)))
               (push-part (format nil "[~A ~A: ~D base64 characters]"
                                  type (if (stringp mime) mime "application/octet-stream")
                                  (if (stringp data) (length data) 0)))))
            (t
             (push-part (format nil "[unsupported MCP content type ~A]" type)))))))
    (when is-error
      (let ((text (if parts (format nil "~{~A~^~%~}" (nreverse parts)) "MCP tool reported an error.")))
        (error 'mcp-tool-error
               :server-id (%mcp-server-id client)
               :tool-name tool-name
               :reason (subseq text 0 (min 1024 (length text))))))
    (cond
      (parts (format nil "~{~A~^~%~}" (nreverse parts)))
      ((json-object-has-key-p object "structuredContent")
       (let ((text (%encode-json (json-object-get object "structuredContent"))))
         (%ensure-payload-size text +integration-max-result-bytes+
                               (format nil "MCP tool ~A output" tool-name))
         text))
      (t ""))))

(defun mcp-client-call-tool (client tool-name arguments
                                     &key cancellation-token timeout)
  "Call MCP TOOL-NAME with JSON ARGUMENTS and return projected text content."
  (check-type client <mcp-client>)
  (unless (and (stringp tool-name) (plusp (length tool-name)))
    (error 'mcp-protocol-error
           :server-id (%mcp-server-id client)
           :reason "MCP tool name must be a non-empty string."))
  (%mcp-ensure-initialized client)
  (let* ((arguments (%mcp-coerce-object arguments "MCP tool arguments"))
         (params (make-json-object
                  (list (cons "name" tool-name)
                        (cons "arguments" arguments)))))
    (let ((result (mcp-client-request client "tools/call" params
                                      :cancellation-token cancellation-token
                                      :timeout timeout)))
      (%with-mcp-errors (client)
        (%mcp-parse-tool-result client tool-name result)))))

(defun mcp-client-list-resources (client &key cancellation-token timeout)
  "List MCP resources from CLIENT, with pagination and validation."
  (check-type client <mcp-client>)
  (%mcp-ensure-initialized client)
  (%mcp-list-pages client "resources/list" "resources" #'%mcp-parse-resource
                   :cancellation-token cancellation-token
                   :timeout timeout))

(defun mcp-client-read-resource (client uri &key cancellation-token timeout)
  "Read MCP resource URI and return its textual content."
  (check-type client <mcp-client>)
  (unless (and (stringp uri) (plusp (length uri)))
    (error 'mcp-protocol-error
           :server-id (%mcp-server-id client)
           :reason "MCP resource URI must be a non-empty string."))
  (%mcp-ensure-initialized client)
  (%with-mcp-errors (client)
    (let* ((params (make-json-object (list (cons "uri" uri))))
           (result (%json-object (mcp-client-request client "resources/read" params
                                                     :cancellation-token cancellation-token
                                                     :timeout timeout)
                                 "MCP resources/read result"))
           (contents (%mcp-json-object-array result "contents" "MCP resources/read result"))
           (parts '())
           (total-bytes 0))
      (dolist (item (json-array-items contents))
        (%json-object item "MCP resource content")
        (let ((item-uri (json-object-get item "uri" uri))
              (text (json-object-get item "text" nil))
              (blob (json-object-get item "blob" nil)))
          (when (and item-uri (not (stringp item-uri)))
            (%data-error "MCP resource content uri must be a string."))
          (let ((part
                  (cond
                    ((stringp text)
                     (format nil "[resource ~A]~%~A" (or item-uri uri) text))
                    ((stringp blob)
                     (format nil "[resource ~A: binary ~D base64 bytes]" (or item-uri uri) (length blob)))
                    (t (%data-error "MCP resource content requires text or blob.")))))
            (incf total-bytes (%utf8-length part))
            (when (> total-bytes +integration-max-result-bytes+)
              (error 'mcp-payload-too-large
                     :reason (format nil "MCP resource ~A exceeds ~D bytes."
                                     uri +integration-max-result-bytes+)))
            (push part parts))))
      (format nil "~{~A~^~%~}" (nreverse parts)))))


(defun mcp-client-notifications (client)
  "Return queued server notifications in chronological order without clearing them."
  (check-type client <mcp-client>)
  (%with-mcp-client-lock (client)
    (reverse (copy-list (%mcp-client-notification-queue client)))))

(defun mcp-client-clear-notifications (client)
  "Clear CLIENT's queued server notifications and return CLIENT."
  (check-type client <mcp-client>)
  (%with-mcp-client-lock (client)
    (setf (%mcp-client-notification-queue client) '()))
  client)

(defun mcp-client-poll-notifications (client &key cancellation-token timeout)
  "Drain and return queued notifications.

For stdio, a positive TIMEOUT sends a bounded MCP ping request to flush
pending input before collecting notifications; timeout/JSON-RPC method errors
are swallowed so polling remains best effort."
  (check-type client <mcp-client>)
  (let ((effective-timeout (or timeout 0)))
    (unless (and (realp effective-timeout)
                 (<= 0 effective-timeout)
                 (<= effective-timeout +integration-default-timeout+))
      (error 'mcp-protocol-error
             :server-id (%mcp-server-id client)
             :reason "MCP notification poll timeout must be a real in [0, default timeout]."))
    (when (and (plusp effective-timeout)
               (eq (mcp-server-config-transport (%mcp-client-config client)) :stdio))
      (%mcp-ensure-initialized client)
      (handler-case
          (%with-mcp-client-lock (client)
            (%mcp-request-unlocked client "ping" (%mcp-empty-object)
                                   :cancellation-token cancellation-token
                                   :timeout effective-timeout))
        (mcp-timeout () nil)
        (mcp-json-rpc-error () nil)))
    (%with-mcp-client-lock (client)
      (%mcp-take-notifications-unlocked client))))

(defun mcp-client-subscribe-resource (client uri &key cancellation-token timeout)
  "Subscribe to updates for resource URI on CLIENT."
  (check-type client <mcp-client>)
  (unless (and (stringp uri) (plusp (length uri)))
    (error 'mcp-protocol-error
           :server-id (%mcp-server-id client)
           :reason "MCP resource URI must be a non-empty string."))
  (%mcp-ensure-initialized client)
  (%with-mcp-errors (client)
    (mcp-client-request client "resources/subscribe"
                        (make-json-object (list (cons "uri" uri)))
                        :cancellation-token cancellation-token
                        :timeout timeout)
    (list :uri uri :subscribed t)))

(defun mcp-client-unsubscribe-resource (client uri &key cancellation-token timeout)
  "Unsubscribe from updates for resource URI on CLIENT."
  (check-type client <mcp-client>)
  (unless (and (stringp uri) (plusp (length uri)))
    (error 'mcp-protocol-error
           :server-id (%mcp-server-id client)
           :reason "MCP resource URI must be a non-empty string."))
  (%mcp-ensure-initialized client)
  (%with-mcp-errors (client)
    (mcp-client-request client "resources/unsubscribe"
                        (make-json-object (list (cons "uri" uri)))
                        :cancellation-token cancellation-token
                        :timeout timeout)
    (list :uri uri :subscribed nil)))

(defun %mcp-parse-prompt-argument (object)
  (%json-object object "MCP prompt argument")
  (let ((name (%json-string (%json-object-required object "name" "MCP prompt argument")
                            "MCP prompt argument name"))
        (description (json-object-get object "description" nil))
        (required (json-object-get object "required" nil)))
    (when (and description (not (stringp description)))
      (%data-error "MCP prompt argument description must be a string."))
    (when (and required (not (member required '(:true :false t nil) :test #'eq)))
      (%data-error "MCP prompt argument required must be boolean."))
    (list :name name
          :description description
          :required-p (%json-boolean-true-p required))))

(defun %mcp-parse-prompt (object)
  (%json-object object "MCP prompt")
  (let ((name (%json-string (%json-object-required object "name" "MCP prompt")
                            "MCP prompt name"))
        (description (json-object-get object "description" nil))
        (arguments (json-object-get object "arguments" nil)))
    (when (> (length name) 128)
      (%data-error "MCP prompt name exceeds 128 characters."))
    (when (and description (not (stringp description)))
      (%data-error "MCP prompt description must be a string."))
    (when arguments
      (%json-array arguments "MCP prompt arguments")
      (when (> (length (json-array-items arguments)) 100)
        (%data-error "MCP prompt has more than 100 arguments.")))
    (list :name name
          :description description
          :arguments (if arguments
                         (mapcar #'%mcp-parse-prompt-argument
                                 (json-array-items arguments))
                         '()))))

(defun mcp-client-list-prompts (client &key cancellation-token timeout)
  "List MCP prompt templates exposed by CLIENT with pagination and validation."
  (check-type client <mcp-client>)
  (%mcp-ensure-initialized client)
  (%with-mcp-errors (client)
    (%mcp-list-pages client "prompts/list" "prompts" #'%mcp-parse-prompt
                     :cancellation-token cancellation-token
                     :timeout timeout)))

(defun %mcp-prompt-arguments-object (arguments)
  (let ((object
          (cond
            ((null arguments) (%mcp-empty-object))
            ((json-object-p arguments) arguments)
            ((and (listp arguments)
                  (every (lambda (entry)
                           (and (consp entry)
                                (stringp (car entry))
                                (stringp (cdr entry))))
                         arguments))
             (make-json-object
              (loop for (key . value) in arguments
                    collect (cons key value))))
            ((and (listp arguments) (evenp (length arguments)))
             (%mcp-coerce-object arguments "MCP prompt arguments"))
            (t (%data-error "MCP prompt arguments must be an object or plist.")))))
    (unless (json-object-p object)
      (%data-error "MCP prompt arguments must be a JSON object."))
    (dolist (entry (json-object-entries object))
      (unless (and (stringp (car entry)) (stringp (cdr entry)))
        (%data-error "MCP prompt argument ~S must be a string." (car entry))))
    object))

(defun %mcp-project-prompt-item (item)
  (%json-object item "MCP prompt content item")
  (let ((type (%json-string (%json-object-required item "type" "MCP prompt content item")
                            "MCP prompt content type")))
    (cond
      ((string= type "text")
       (%json-string (%json-object-required item "text" "MCP prompt text content")
                     "MCP prompt text content" :allow-empty t))
      ((string= type "resource")
       (let* ((resource (%json-object (%json-object-required item "resource"
                                                             "MCP prompt resource content")
                                      "MCP prompt resource content"))
              (uri (%json-string (%json-object-required resource "uri" "MCP prompt resource")
                                 "MCP prompt resource uri"))
              (text (json-object-get resource "text" nil))
              (blob (json-object-get resource "blob" nil)))
         (cond
           ((stringp text) (format nil "[resource ~A]~%~A" uri text))
           ((stringp blob) (format nil "[resource ~A: binary ~D base64 bytes]" uri (length blob)))
           (t (%data-error "MCP prompt resource content requires text or blob.")))))
      ((string= type "resource_link")
       (let ((uri (%json-string (%json-object-required item "uri" "MCP prompt resource link")
                                "MCP prompt resource link uri"))
             (name (json-object-get item "name" nil)))
         (format nil "[resource link ~A~@[ (~A)~]]"
                 uri (and (stringp name) name))))
      ((or (string= type "image") (string= type "audio"))
       (let ((mime (json-object-get item "mimeType" "application/octet-stream"))
             (data (json-object-get item "data" nil)))
         (format nil "[~A ~A: ~D base64 characters]"
                 type (if (stringp mime) mime "application/octet-stream")
                 (if (stringp data) (length data) 0))))
      (t (format nil "[unsupported MCP content type ~A]" type)))))

(defun %mcp-prompt-content-text (content context)
  (cond
    ((json-object-p content) (%mcp-project-prompt-item content))
    ((json-array-p content)
     (format nil "~{~A~^~%~}"
             (loop for item in (json-array-items content)
                   collect (%mcp-project-prompt-item item))))
    ((stringp content) content)
    (t (%data-error "~A must be a string, content object, or array." context))))

(defun %mcp-project-prompt-result (prompt-name result)
  (let* ((object (%json-object result (format nil "MCP prompt ~A result" prompt-name)))
         (description (json-object-get object "description" nil))
         (messages (%mcp-json-object-array object "messages"
                                          (format nil "MCP prompt ~A result" prompt-name)))
         (parts '())
         (total 0))
    (when (and description (not (stringp description)))
      (%data-error "MCP prompt description must be a string."))
    (when description
      (let ((header (format nil "Prompt ~A: ~A" prompt-name description)))
        (incf total (%utf8-length header))
        (push header parts)))
    (dolist (item (json-array-items messages))
      (let* ((message (%json-object item "MCP prompt message"))
             (role (%json-string (%json-object-required message "role" "MCP prompt message")
                                 "MCP prompt message role"))
             (content (%mcp-prompt-content-text
                       (json-object-get message "content" nil)
                       "MCP prompt message content")))
        (unless (member role '("user" "assistant") :test #'string=)
          (%data-error "MCP prompt message role must be user or assistant."))
        (let ((text (format nil "[~A]~%~A" role content)))
          (incf total (%utf8-length text))
          (when (> total +integration-max-result-bytes+)
            (error 'mcp-payload-too-large
                   :reason (format nil "MCP prompt ~A output exceeds ~D bytes."
                                   prompt-name +integration-max-result-bytes+)))
          (push text parts))))
    (format nil "~{~A~^~%~%~}" (nreverse parts))))

(defun mcp-client-get-prompt (client name &key arguments cancellation-token timeout)
  "Fetch MCP prompt template NAME with string ARGUMENTS and return projected text."
  (check-type client <mcp-client>)
  (unless (and (stringp name) (plusp (length name)))
    (error 'mcp-protocol-error
           :server-id (%mcp-server-id client)
           :reason "MCP prompt name must be a non-empty string."))
  (%mcp-ensure-initialized client)
  (let ((args-object (%mcp-prompt-arguments-object arguments)))
    (%with-mcp-errors (client)
      (let* ((params (make-json-object
                      (list (cons "name" name)
                            (cons "arguments" args-object))))
             (result (mcp-client-request client "prompts/get" params
                                         :cancellation-token cancellation-token
                                         :timeout timeout)))
        (%mcp-project-prompt-result name result)))))
