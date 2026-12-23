(in-package #:ailh-integrations)

(defun %mcp-send-notification (client method &optional params
                                      cancellation-token deadline)
  (let ((params (or params (%mcp-empty-object))))
    (%with-mcp-errors (client)
      (ecase (mcp-server-config-transport (%mcp-client-config client))
        (:stdio
         (let ((message (make-json-object
                         (list (cons "jsonrpc" "2.0")
                               (cons "method" method)
                               (cons "params" params)))))
           (%mcp-stdio-write-object client message
                                    :deadline deadline
                                    :cancellation-token cancellation-token)))
        (:http
         (%mcp-http-notify client method params
                           :cancellation-token cancellation-token
                           :deadline deadline))))))

(defun %mcp-request-unlocked (client method params
                                     &key cancellation-token timeout)
  (mcp-client-connect client)
  (let* ((deadline (%mcp-current-deadline client timeout))
         (params (%mcp-coerce-object params (format nil "MCP ~A params" method)))
         (request-id (incf (%mcp-client-next-id client))))
    (%with-mcp-errors (client)
      (ecase (mcp-server-config-transport (%mcp-client-config client))
        (:stdio
         (%mcp-stdio-request client method params request-id
                             :deadline deadline
                             :cancellation-token cancellation-token))
        (:http
         (%mcp-http-request client method params request-id
                            :deadline deadline
                            :cancellation-token cancellation-token
                            :timeout timeout))))))

(defun mcp-client-request (client method params &key cancellation-token timeout)
  "Send one JSON-RPC request and return its decoded result value."
  (check-type client mcp-client)
  (call-with-telemetry-span
   "mcp.request" :client
   (lambda ()
     (unless (and (stringp method) (plusp (length method)))
       (error 'mcp-protocol-error
              :server-id (%mcp-server-id client)
              :reason "MCP method must be a non-empty string."))
     (%with-mcp-client-lock (client)
       (%mcp-request-unlocked client method params
                              :cancellation-token cancellation-token
                              :timeout timeout)))
   :attributes (list :mcp.server.id (%mcp-server-id client)
                     :mcp.method method)))

(defun mcp-client-set-roots (client roots &key cancellation-token timeout)
  "Replace CLIENT's MCP roots, notify the server when initialized, and return the new roots."
  (check-type client mcp-client)
  (let ((normalized (%normalize-mcp-roots roots)))
    (%with-mcp-client-lock (client)
      (setf (%mcp-client-roots-slot client) normalized)
      (when (%mcp-client-initialized-p-slot client)
        (%mcp-send-notification client "notifications/roots/list_changed"
                                (%mcp-empty-object)
                                cancellation-token
                                (%deadline-from-timeout
                                 (or timeout
                                     (mcp-server-config-timeout
                                      (%mcp-client-config client)))))))
    normalized))
