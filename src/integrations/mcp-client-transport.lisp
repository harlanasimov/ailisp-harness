(in-package #:ailh-integrations)

(defun %mcp-stdio-request (client method params request-id
                                  &key deadline cancellation-token)
  (let ((request (make-json-object
                  (list (cons "jsonrpc" "2.0")
                        (cons "id" request-id)
                        (cons "method" method)
                        (cons "params" params)))))
    (handler-case
        (progn
          (%mcp-stdio-write-object client request
                                   :deadline deadline
                                   :cancellation-token cancellation-token)
          (loop
            (let ((message (%mcp-stdio-read-object
                            client :deadline deadline
                                   :cancellation-token cancellation-token)))
              (let ((method (json-object-get message "method" nil))
                    (message-id (json-object-get message "id" :null)))
                (cond
                  ((and (stringp method) (not (%json-null-p message-id)))
                   (%mcp-handle-server-request-unlocked client message deadline cancellation-token))
                  (method
                   (%mcp-record-notification-unlocked client message))
                  ((and (not (%json-null-p message-id))
                        (%mcp-json-id-equal-p message-id request-id))
                   (return (%mcp-response-error client message request-id)))
                  (t
                   ;; Response for an older/cancelled request: skip.
                   nil))))))
      (mcp-cancelled (condition)
        (ailh-kernel:with-cleanup-errors-ignored
       (%mcp-stdio-write-object
           client
           (make-json-object
            (list (cons "jsonrpc" "2.0")
                  (cons "method" "notifications/cancelled")
                  (cons "params"
                        (make-json-object
                         (list (cons "requestId" request-id)
                               (cons "reason" "cancelled by client")))))))
           :deadline (%deadline-from-timeout 0.2))
        (error condition))
      (mcp-timeout (condition)
        (ailh-kernel:with-cleanup-errors-ignored
       (%mcp-stdio-write-object
           client
           (make-json-object
            (list (cons "jsonrpc" "2.0")
                  (cons "method" "notifications/cancelled")
                  (cons "params"
                        (make-json-object
                         (list (cons "requestId" request-id)
                               (cons "reason" "request timed out")))))))
           :deadline (%deadline-from-timeout 0.2))
        (error condition)))))

(defun %mcp-http-headers (client)
  (let* ((config (%mcp-client-config client))
         (provider (%mcp-client-authorization-provider client))
         (auth-headers (and provider (mcp-authorization-headers provider))))
    (append (mcp-server-config-headers config)
            auth-headers
            (list (cons "Content-Type" "application/json")
                  (cons "Accept" "application/json, text/event-stream")
                  (cons "MCP-Protocol-Version"
                        (or (mcp-client-protocol-version client)
                            +mcp-protocol-version+))))))

(defun %mcp-sse-data-events (body)
  (let ((events '())
        (data-lines '())
        (lines (uiop:split-string body :separator '(#\Newline))))
    (flet ((flush-event ()
             (when data-lines
               (let ((data (format nil "~{~A~^~%~}" (nreverse data-lines))))
                 (push data events)
                 (setf data-lines '())))))
      (dolist (raw-line lines)
        (let ((line (string-right-trim '(#\Return) raw-line)))
          (cond
            ((string= line "")
             (flush-event))
            ((uiop:string-prefix-p "data:" line)
             (let ((value (subseq line 5)))
               (when (and (plusp (length value))
                          (char= (char value 0) #\Space))
                 (setf value (subseq value 1)))
               (push value data-lines)))
            (t nil))))
      (flush-event))
    (nreverse events)))

(defun %mcp-inspect-http-message (client message)
  "Record notifications and reject unsupported server-initiated HTTP requests.
Return true when MESSAGE is a response (no method)."
  (let ((method (json-object-get message "method" nil))
        (message-id (json-object-get message "id" :null)))
    (cond
      ((and (stringp method) (not (%json-null-p message-id)))
       (error 'mcp-protocol-error
              :server-id (%mcp-server-id client)
              :reason "MCP server-initiated requests over HTTP are not supported; use stdio for elicitation/sampling/roots callbacks."))
      (method
       (%mcp-record-notification-unlocked client message)
       nil)
      (t t))))

(defun %mcp-parse-http-body (client body content-type request-id)
  (cond
    ((and content-type
          (search "text/event-stream" (string-downcase content-type)))
     (let ((responses '()))
       (dolist (data (%mcp-sse-data-events body))
         (unless (zerop (length (string-trim '(#\Space #\Tab #\Newline #\Return) data)))
           (let ((decoded (%decode-json data)))
             (%mcp-validate-jsonrpc-envelope decoded "MCP SSE message")
             (when (%mcp-inspect-http-message client decoded)
               (push decoded responses)))))
       (or (find-if (lambda (message)
                      (and (json-object-has-key-p message "id")
                           (%mcp-json-id-equal-p (json-object-get message "id")
                                                 request-id)))
                    responses)
           (error 'mcp-protocol-error
                  :server-id (%mcp-server-id client)
                  :reason "MCP SSE response did not contain the request response."))))
    (t
     (let ((decoded (%decode-json body)))
       (%mcp-validate-jsonrpc-envelope decoded "MCP HTTP response")
       (%mcp-inspect-http-message client decoded)
       (unless (and (json-object-has-key-p decoded "id")
                    (%mcp-json-id-equal-p (json-object-get decoded "id")
                                          request-id))
         (%data-error "MCP HTTP response id does not match request ~S." request-id))
       decoded))))

(defun %mcp-http-send-once (client body timeout cancellation-token deadline)
  (let* ((config (%mcp-client-config client))
         (request (make-http-request
                   :method :post
                   :url (mcp-server-config-url config)
                   :headers (%mcp-http-headers client)
                   :body body
                   :timeout timeout
                   :idle-timeout timeout
                   :cancellation-token cancellation-token)))
    (handler-case
        (http-transport-send (%mcp-client-http-transport client) request)
      (http-transport-error (condition)
        (cond
          ((%cancellation-requested-p cancellation-token)
           (error 'mcp-cancelled :reason "MCP HTTP request was cancelled."))
          ((%deadline-expired-p deadline)
           (error 'mcp-timeout :reason "MCP HTTP request timed out."))
          (t
           (error 'mcp-transport-error
                  :server-id (%mcp-server-id client)
                  :reason (princ-to-string condition)))))
      (error (condition)
        (if (or (typep condition 'mcp-error)
                (typep condition 'data-validation-error)
                (typep condition 'integration-error))
            (error condition)
            (error 'mcp-transport-error
                   :server-id (%mcp-server-id client)
                   :reason (princ-to-string condition)))))))

(defun %mcp-http-post (client payload &key cancellation-token deadline request-id timeout)
  (let* ((config (%mcp-client-config client))
         (body (%encode-json payload))
         (effective-timeout (or timeout
                                (mcp-server-config-timeout config)
                                +integration-default-timeout+))
         (provider (%mcp-client-authorization-provider client))
         (response nil))
    (%ensure-payload-size body +integration-max-result-bytes+ "MCP HTTP request")
    (setf response (%mcp-http-send-once client body effective-timeout
                                        cancellation-token deadline))
    (when (and (= (http-response-status response) 401) provider)
      (mcp-authorization-invalidate provider)
      (setf response (%mcp-http-send-once client body effective-timeout
                                          cancellation-token deadline)))
    (when (%cancellation-requested-p cancellation-token)
      (error 'mcp-cancelled :reason "MCP HTTP request was cancelled."))
    (when (%deadline-expired-p deadline)
      (error 'mcp-timeout :reason "MCP HTTP request timed out."))
    (let ((status (http-response-status response)))
      (unless (<= 200 status 299)
        (let ((response-body (or (http-response-body response) "")))
          (error 'mcp-transport-error
                 :server-id (%mcp-server-id client)
                 :reason (format nil "MCP HTTP server returned status ~D: ~A"
                                 status
                                 (subseq response-body 0
                                         (min 512 (length response-body)))))))
      (if (null request-id)
          :accepted
          (let* ((raw-body (or (http-response-body response) ""))
                 (content-type (http-response-header response "Content-Type")))
            (when (or (zerop (length raw-body))
                      (> (%utf8-length raw-body) +integration-max-result-bytes+))
              (error 'mcp-protocol-error
                     :server-id (%mcp-server-id client)
                     :reason "MCP HTTP response body is empty or exceeds the integration limit."))
            (%mcp-parse-http-body client raw-body content-type request-id))))))

(defun %mcp-http-request (client method params request-id
                                 &key deadline cancellation-token timeout)
  (let ((payload (make-json-object
                  (list (cons "jsonrpc" "2.0")
                        (cons "id" request-id)
                        (cons "method" method)
                        (cons "params" params)))))
    (let ((object (%mcp-http-post client payload
                                  :cancellation-token cancellation-token
                                  :deadline deadline
                                  :request-id request-id
                                  :timeout timeout)))
      (%mcp-response-error client object request-id))))

(defun %mcp-http-notify (client method params &key cancellation-token deadline timeout)
  (let ((payload (make-json-object
                  (list (cons "jsonrpc" "2.0")
                        (cons "method" method)
                        (cons "params" params)))))
    (%mcp-http-post client payload
                    :cancellation-token cancellation-token
                    :deadline deadline
                    :request-id nil
                    :timeout timeout)))
