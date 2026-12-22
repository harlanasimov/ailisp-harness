(in-package #:ailh-tests)

(defclass mock-http-server ()
  ((listener :initarg :listener :reader %mock-listener)
   (port :initarg :port :reader mock-server-port)
   (handler :initarg :handler :reader %mock-handler)
   (requests :initform nil :accessor %mock-requests)
   (mutex :initform (sb-thread:make-mutex :name "mock-server") :reader %mock-mutex)
   (connections :initform nil :accessor %mock-connections)
   (stopped-p :initform nil :accessor %mock-stopped-p)
   (thread :initform nil :accessor %mock-thread)))

(defun %mock-read-line (stream)
  (let ((line (read-line stream nil nil)))
    (when (and line (plusp (length line))
               (char= (char line (1- (length line))) #\Return))
      (setf line (subseq line 0 (1- (length line)))))
    line))

(defun %mock-read-request (stream)
  (let ((request-line (%mock-read-line stream)))
    (when (or (null request-line) (zerop (length request-line)))
      (return-from %mock-read-request nil))
    (let* ((parts (remove "" (uiop:split-string request-line :separator '(#\Space))
                          :test #'string=))
           (method (first parts))
           (path (second parts))
           (headers '()))
      (loop
        (let ((line (%mock-read-line stream)))
          (when (or (null line) (zerop (length line)))
            (return))
          (let ((colon (position #\: line)))
            (when colon
              (push (cons (string-trim '(#\Space #\Tab) (subseq line 0 colon))
                          (string-trim '(#\Space #\Tab) (subseq line (1+ colon))))
                    headers)))))
      (setf headers (nreverse headers))
      (let* ((length-header (http-header-value headers "content-length"))
             (length (if length-header (parse-integer length-header) 0))
             (body (if (plusp length)
                       (let ((buffer (make-string length))
                             (position 0))
                         (loop while (< position length)
                               for read = (read-sequence buffer stream :start position)
                               do (when (zerop read) (return))
                                  (incf position read))
                         (subseq buffer 0 position))
                       "")))
        (list :method method :path path :headers headers :body body)))))

(defun %mock-serve-connection (server connection)
  (unwind-protect
       (handler-case
           (let ((stream (sb-bsd-sockets:socket-make-stream
                          connection
                          :input t
                          :output t
                          :buffering :full
                          :external-format :utf-8)))
             (unwind-protect
                  (let ((request (%mock-read-request stream)))
                    (when request
                      (sb-thread:with-mutex ((%mock-mutex server))
                        (setf (%mock-requests server)
                              (append (%mock-requests server) (list request))))
                      (funcall (%mock-handler server) request stream)))
               (ignore-errors (finish-output stream))
               (ignore-errors (close stream))))
         (error () nil))
    (sb-thread:with-mutex ((%mock-mutex server))
      (setf (%mock-connections server)
            (remove connection (%mock-connections server))))
    (ignore-errors (sb-bsd-sockets:socket-close connection))))

(defun start-mock-server (handler)
  (let* ((listener (make-instance 'sb-bsd-sockets:inet-socket
                                  :type :stream
                                  :protocol :tcp)))
    (sb-bsd-sockets:socket-bind listener #(127 0 0 1) 0)
    (sb-bsd-sockets:socket-listen listener 16)
    (multiple-value-bind (address port) (sb-bsd-sockets:socket-name listener)
      (declare (ignore address))
      (let ((server (make-instance 'mock-http-server
                                   :listener listener
                                   :port port
                                   :handler handler)))
        (setf (%mock-thread server)
              (sb-thread:make-thread
               (lambda ()
                 (loop until (%mock-stopped-p server)
                       do (handler-case
                              (when (sb-sys:wait-until-fd-usable
                                     (sb-bsd-sockets:socket-file-descriptor listener)
                                     :input 0.05)
                                (let ((connection (sb-bsd-sockets:socket-accept listener)))
                                  (unless (%mock-stopped-p server)
                                    (sb-thread:with-mutex ((%mock-mutex server))
                                      (setf (%mock-connections server)
                                            (cons connection (%mock-connections server))))
                                    (sb-thread:make-thread
                                     (lambda ()
                                       (%mock-serve-connection server connection))
                                     :name "mock-http-connection"))))
                            (error () nil))))
               :name "mock-http-accept"))
        server))))

(defun stop-mock-server (server)
  (setf (%mock-stopped-p server) t)
  (ignore-errors (sb-bsd-sockets:socket-close (%mock-listener server)))
  (let ((thread (%mock-thread server)))
    (when (and thread (sb-thread:thread-alive-p thread))
      (handler-case
          (sb-ext:with-timeout 1
            (sb-thread:join-thread thread))
        (error () nil))))
  (let ((connections nil))
    (sb-thread:with-mutex ((%mock-mutex server))
      (setf connections (%mock-connections server)
            (%mock-connections server) nil))
    (dolist (connection connections)
      (ignore-errors (sb-bsd-sockets:socket-close connection))))
  server)

(defmacro with-mock-server ((var handler) &body body)
  `(let ((,var (start-mock-server ,handler)))
     (unwind-protect
          (progn ,@body)
       (stop-mock-server ,var))))

(defun mock-server-requests (server)
  (sb-thread:with-mutex ((%mock-mutex server))
    (copy-list (%mock-requests server))))

(defun mock-server-url (server &optional path)
  (format nil "http://127.0.0.1:~D~A" (mock-server-port server) (or path "")))

(defun mock-status-text (status)
  (case status
    (200 "OK")
    (201 "Created")
    (400 "Bad Request")
    (401 "Unauthorized")
    (403 "Forbidden")
    (404 "Not Found")
    (413 "Payload Too Large")
    (429 "Too Many Requests")
    (500 "Internal Server Error")
    (503 "Service Unavailable")
    (otherwise "Status")))

(defun mock-write-response (stream &key (status 200) headers body)
  (format stream "HTTP/1.1 ~D ~A~C~C" status (mock-status-text status) #\Return #\Newline)
  (let ((all-headers (append headers
                             (list (cons "Content-Length"
                                         (format nil "~D" (length (or body ""))))
                                   (cons "Connection" "close")))))
    (dolist (header all-headers)
      (format stream "~A: ~A~C~C" (car header) (cdr header) #\Return #\Newline)))
  (format stream "~C~C" #\Return #\Newline)
  (when body
    (write-string body stream))
  (finish-output stream))

(defun mock-write-sse-headers (stream &key (status 200) headers)
  (format stream "HTTP/1.1 ~D ~A~C~C" status (mock-status-text status) #\Return #\Newline)
  (let ((all-headers (append headers
                             (list (cons "Content-Type" "text/event-stream")
                                   (cons "Cache-Control" "no-cache")
                                   (cons "Connection" "close")))))
    (dolist (header all-headers)
      (format stream "~A: ~A~C~C" (car header) (cdr header) #\Return #\Newline)))
  (format stream "~C~C" #\Return #\Newline)
  (finish-output stream))

(defun mock-sse-event (stream data &key event)
  (when event
    (format stream "event: ~A~C~C" event #\Return #\Newline))
  (dolist (line (uiop:split-string data :separator '(#\Newline)))
    (format stream "data: ~A~C~C" line #\Return #\Newline))
  (format stream "~C~C" #\Return #\Newline)
  (finish-output stream))

(defun mock-sse-comment (stream text)
  (format stream ": ~A~C~C~C~C" text #\Return #\Newline #\Return #\Newline)
  (finish-output stream))
