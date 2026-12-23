(in-package #:ailh-transport)

(defvar *http-configuration-error-condition* 'http-configuration-error
  "Condition class signaled when an HTTP request fails validation.")

(defun %now-seconds ()
  (platform-now))

(defun %invalid-http-value-p (value)
  (or (not (stringp value))
      (position #\Null value)
      (position #\Newline value)
      (position #\Return value)))

(defclass http-request ()
  ((method :initarg :method
           :initform :post
           :reader http-request-method)
   (url :initarg :url
        :reader http-request-url)
   (headers :initarg :headers
            :initform nil
            :reader http-request-headers)
   (body :initarg :body
         :initform nil
         :reader http-request-body)
   (timeout :initarg :timeout
            :initform 60
            :reader http-request-timeout)
   (idle-timeout :initarg :idle-timeout
                 :initform 30
                 :reader http-request-idle-timeout)
   (cancellation-token :initarg :cancellation-token
                       :initform nil
                       :reader http-request-cancellation-token)
   (provider-id :initarg :provider-id
                :initform nil
                :reader http-request-provider-id))
  (:documentation "Provider-neutral HTTP request value passed to an HTTP-TRANSPORT."))

(defmethod initialize-instance :after ((request http-request) &key)
  (let ((method (http-request-method request))
        (url (http-request-url request))
        (headers (http-request-headers request))
        (body (http-request-body request))
        (timeout (http-request-timeout request))
        (idle-timeout (http-request-idle-timeout request)))
    (unless (member method '(:get :head :post :put :patch :delete) :test #'eq)
      (error *http-configuration-error-condition*
             :reason (format nil "HTTP method must be :GET, :HEAD, :POST, :PUT, :PATCH, or :DELETE, got ~S."
                             method)))
    (unless (and (stringp url)
                 (plusp (length url))
                 (not (%invalid-http-value-p url))
                 (not (position #\Space url))
                 (not (position #\Tab url))
                 (or (uiop:string-prefix-p "http://" url)
                     (uiop:string-prefix-p "https://" url)))
      (error *http-configuration-error-condition*
             :reason "HTTP URL must be an absolute http:// or https:// string without control characters."))
    (unless (and (listp headers)
                 (every (lambda (entry)
                          (and (consp entry)
                               (stringp (car entry))
                               (plusp (length (car entry)))
                               (stringp (cdr entry))
                               (not (%invalid-http-value-p (car entry)))
                               (not (%invalid-http-value-p (cdr entry)))
                               (not (position #\: (car entry)))
                               (not (position #\Space (car entry)))
                               (not (position #\Tab (car entry)))))
                         headers))
      (error *http-configuration-error-condition*
             :reason "HTTP headers must be an alist of (name . string) without control characters."))
    (unless (or (null body) (stringp body))
      (error *http-configuration-error-condition*
             :reason "HTTP body must be NIL or a string."))
    (when (and body (position #\Null body))
      (error *http-configuration-error-condition*
             :reason "HTTP body must not contain NUL characters."))
    (dolist (limit (list timeout idle-timeout))
      (unless (or (null limit) (and (realp limit) (plusp limit)))
        (error *http-configuration-error-condition*
               :reason (format nil "HTTP timeout must be NIL or a positive real, got ~S."
                               limit))))
    (when (and timeout idle-timeout (> idle-timeout timeout))
      (error *http-configuration-error-condition*
             :reason "HTTP idle timeout must not exceed total timeout.")))
  (setf (slot-value request 'headers) (mapcar (lambda (entry)
                                                (cons (copy-seq (car entry))
                                                      (copy-seq (cdr entry))))
                                              (http-request-headers request))))

(defun make-http-request (&key (method :post) url headers body
                               (timeout 60) (idle-timeout 30)
                               cancellation-token provider-id
                               (error-condition *http-configuration-error-condition*))
  "Create and validate an HTTP-REQUEST."
  (let ((*http-configuration-error-condition* error-condition))
    (make-instance 'http-request
                   :method method
                   :url url
                   :headers headers
                   :body body
                   :timeout timeout
                   :idle-timeout idle-timeout
                   :cancellation-token cancellation-token
                   :provider-id provider-id)))

(defun http-header-value (headers name)
  "Return the value for header NAME from HEADERS alist, compared case-insensitively."
  (check-type headers list)
  (check-type name string)
  (let ((entry (assoc name headers :test #'string-equal)))
    (and entry (cdr entry))))

(defclass http-response ()
  ((status :initarg :status
           :reader http-response-status)
   (headers :initarg :headers
            :initform nil
            :reader http-response-headers)
   (body :initarg :body
         :initform ""
         :reader http-response-body)
   (url :initarg :url
        :initform nil
        :reader http-response-url))
  (:documentation "Buffered HTTP response returned by HTTP-TRANSPORT-SEND."))

(defun http-response-header (response name)
  "Return header NAME from HTTP RESPONSE, compared case-insensitively."
  (check-type response http-response)
  (http-header-value (http-response-headers response) name))

(defclass http-response-stream ()
  ((status :initarg :status
           :reader http-stream-status)
   (headers :initarg :headers
            :initform nil
            :reader http-stream-headers)
   (url :initarg :url
        :initform nil
        :reader http-stream-url))
  (:documentation "Opened HTTP response stream with status/headers available before body lines."))

(defun http-stream-header (stream name)
  "Return header NAME from HTTP STREAM, compared case-insensitively."
  (check-type stream http-response-stream)
  (http-header-value (http-stream-headers stream) name))

(defgeneric http-stream-next-line (stream)
  (:documentation "Return the next body line from HTTP response STREAM, or NIL at EOF.

Signals HTTP-TRANSPORT-ERROR on timeout, cancellation, protocol, or transfer failures."))

(defgeneric http-stream-close (stream)
  (:documentation "Close HTTP response STREAM and release process/temporary resources."))

(defgeneric http-stream-cancel (stream)
  (:documentation "Cooperatively cancel HTTP response STREAM and unblock pending reads."))

(defclass http-transport ()
  ()
  (:documentation "Protocol for concrete HTTP transports used by provider adapters."))

(defgeneric http-transport-send (transport request)
  (:documentation "Send REQUEST and return a buffered HTTP-RESPONSE."))

(defgeneric http-transport-open-stream (transport request)
  (:documentation "Open REQUEST as an HTTP-RESPONSE-STREAM, returning after headers are parsed."))

;;; Curl transport

(defclass curl-http-transport (http-transport)
  ((executable :initarg :executable
               :initform "/usr/bin/curl"
               :reader curl-http-transport-executable))
  (:documentation "HTTP/HTTPS transport implemented by invoking curl as an isolated subprocess.

Credentials and request headers are passed through curl's stdin config, never
on the command line or in logs."))

(defun make-curl-http-transport (&key (executable "/usr/bin/curl"))
  "Create a curl-backed HTTP transport using EXECUTABLE."
  (unless (and (stringp executable) (plusp (length executable)))
    (error *http-configuration-error-condition*
           :reason "Curl executable must be a non-empty path string."))
  (make-instance 'curl-http-transport :executable executable))

(defstruct (line-reader
            (:constructor %make-line-reader (stream mutex queue tail closed-p error thread)))
  stream
  mutex
  queue
  tail
  closed-p
  error
  thread)

(defun %start-line-reader (stream)
  (let* ((mutex (make-lock :name "http-line-reader"))
         (reader (%make-line-reader stream mutex nil nil nil nil nil)))
    (setf (line-reader-thread reader)
          (spawn-thread
           (lambda ()
             (unwind-protect
                  (handler-case
                      (loop for line = (read-line stream nil nil)
                            while line
                            do (when (and (plusp (length line))
                                          (char= (char line (1- (length line))) #\Return))
                                 (setf line (subseq line 0 (1- (length line)))))
                               (with-lock ((line-reader-mutex reader))
                                 (let ((cell (list line)))
                                   (if (line-reader-tail reader)
                                       (setf (cdr (line-reader-tail reader)) cell
                                             (line-reader-tail reader) cell)
                                       (setf (line-reader-queue reader) cell
                                             (line-reader-tail reader) cell)))))
                    (error (condition)
                      (with-lock ((line-reader-mutex reader))
                        (setf (line-reader-error reader) condition))))
               (with-lock ((line-reader-mutex reader))
                 (setf (line-reader-closed-p reader) t))))
           :name "http-line-reader"))
    reader))

(defun line-reader-pop (reader)
  (with-lock ((line-reader-mutex reader))
    (let ((queue (line-reader-queue reader)))
      (if queue
          (let ((line (car queue)))
            (setf (line-reader-queue reader) (cdr queue))
            (when (null (line-reader-queue reader))
              (setf (line-reader-tail reader) nil))
            (values line t (line-reader-closed-p reader) (line-reader-error reader)))
          (values nil nil (line-reader-closed-p reader) (line-reader-error reader))))))

(defun curl-config-quote (value)
  "Quote VALUE for safe use in a curl configuration file."
  (with-output-to-string (output)
    (write-char #\" output)
    (loop for char across value
          do (case char
               (#\" (write-string "\\\"" output))
               (#\\ (write-string "\\\\" output))
               (#\Newline (write-string "\\n" output))
               (#\Return (write-string "\\r" output))
               (#\Tab (write-string "\\t" output))
               (otherwise (write-char char output))))
    (write-char #\" output)))

(defun %make-http-temp-directory ()
  (loop for attempt from 0 below 10000
        for directory = (merge-pathnames
                         (format nil "ailisp-harness-http-~D-~D/"
                                 (platform-universal-time) (random 1000000000))
                         (uiop:temporary-directory))
        unless (probe-file directory)
          do (handler-case
                 (progn
                   (platform-make-private-directory (current-platform)
                                                    (namestring directory))
                   (return directory))
               (error () nil))
        finally (error 'http-transport-error
                        :kind :connection
                        :message "Could not allocate a temporary HTTP directory.")))

(defun %write-utf8-file (path text)
  (with-open-file (stream path
                          :direction :output
                          :if-exists :supersede
                          :if-does-not-exist :create
                          :external-format :utf-8)
    (write-string text stream))
  (ailh-kernel:with-cleanup-errors-ignored
       (platform-set-private-file-mode (current-platform)
                                                (namestring path)))
  path)

(defun %read-file-safe (path)
  (handler-case
      (when (probe-file path)
        (with-open-file (stream path :direction :input :external-format :utf-8)
          (let ((text (with-output-to-string (output)
                        (loop for char = (read-char stream nil nil)
                              while char
                              do (write-char char output)))))
            (if (> (length text) 1200)
                (subseq text 0 1200)
                text))))
    (error () nil)))

(defun %curl-config-for-request (request body-path)
  (let ((lines (list "silent"
                     "show-error"
                     "no-buffer"
                     "include"
                     "http1.1"
                     (format nil "noproxy = ~A"
                             (curl-config-quote "localhost,127.0.0.1,::1"))
                     (format nil "request = ~A"
                             (curl-config-quote
                              (string-upcase (symbol-name (http-request-method request)))))
                     (format nil "url = ~A"
                             (curl-config-quote (http-request-url request))))))
    (dolist (header (http-request-headers request))
      (setf lines
            (append lines
                    (list (format nil "header = ~A"
                                  (curl-config-quote
                                   (format nil "~A: ~A" (car header) (cdr header))))))))
    (setf lines (append lines (list (format nil "header = ~A" (curl-config-quote "Expect:")))))
    (when body-path
      (setf lines
            (append lines
                    (list (format nil "data-binary = ~A"
                                  (curl-config-quote
                                   (format nil "@~A" (namestring body-path))))))))
    (with-output-to-string (output)
      (dolist (line lines)
        (write-string line output)
        (write-char #\Newline output)))))

(defun %terminate-process (process)
  (when process
    (terminate-process-tree process)
    (ailh-kernel:with-cleanup-errors-ignored
       (ailh-platform:host-process-close process)))
  nil)

(defun %curl-exit-kind (exit-code)
  (cond
    ((null exit-code) :connection)
    ((= exit-code 28) :timeout)
    ((= exit-code 3) :invalid-url)
    ((member exit-code '(35 51 58 59 60 77)) :tls-error)
    ((= exit-code 52) :protocol)
    ((member exit-code '(18 55 56)) :partial-transfer)
    ((member exit-code '(6 7)) :connection)
    (t :curl-error)))

(defun %curl-transport-error (stream exit-code &optional stderr-text)
  (let ((kind (%curl-exit-kind exit-code)))
    (error 'http-transport-error
           :kind kind
           :exit-code exit-code
           :url (http-stream-url stream)
           :message (or (and stderr-text
                             (plusp (length (string-trim '(#\Space #\Tab #\Newline #\Return)
                                                         stderr-text)))
                             (string-trim '(#\Space #\Tab #\Newline #\Return) stderr-text))
                        (format nil "curl exited with code ~D." exit-code)))))

(defclass curl-http-stream (http-response-stream)
  ((process :initarg :process
            :reader %curl-http-stream-process)
   (output-stream :initarg :output-stream
                  :reader %curl-http-stream-output)
   (error-path :initarg :error-path
               :reader %curl-http-stream-error-path)
   (body-path :initarg :body-path
              :initform nil
              :reader %curl-http-stream-body-path)
   (temp-directory :initarg :temp-directory
                   :initform nil
                   :reader %curl-http-stream-temp-directory)
   (reader :initarg :reader
           :reader %curl-http-stream-reader)
   (start-time :initarg :start-time
               :reader %curl-http-stream-start-time)
   (timeout :initarg :timeout
            :reader %curl-http-stream-timeout)
   (idle-timeout :initarg :idle-timeout
                 :reader %curl-http-stream-idle-timeout)
   (cancellation-token :initarg :cancellation-token
                       :reader %curl-http-stream-cancellation-token)
   (closed-p :initform nil
             :accessor %curl-http-stream-closed-p)
   (cancel-requested-p :initform nil
                       :accessor %curl-http-stream-cancel-requested-p)
   (exited-p :initform nil
             :accessor %curl-http-stream-exited-p)))

(defun %curl-stream-exit-code (stream)
  (let ((process (%curl-http-stream-process stream)))
    (when (and (not (%curl-http-stream-exited-p stream))
               process
               (not (ailh-platform:host-process-alive-p process)))
      (setf (%curl-http-stream-exited-p stream) t))
    (when (%curl-http-stream-exited-p stream)
      (or (ailh-kernel:with-best-effort-value (nil)
       (ailh-platform:host-process-exit-code process))
          -1))))

(defun %curl-stream-wait-for-exit (stream)
  (let ((process (%curl-http-stream-process stream)))
    (when (and process (not (%curl-http-stream-exited-p stream)))
      (loop repeat 20
            while (ailh-platform:host-process-alive-p process)
            do (platform-sleep 0.01))
      (when (not (ailh-platform:host-process-alive-p process))
        (setf (%curl-http-stream-exited-p stream) t))))
  (%curl-stream-exit-code stream))

(defun %curl-stream-cleanup-files (stream)
  (let ((error-path (%curl-http-stream-error-path stream))
        (body-path (%curl-http-stream-body-path stream))
        (temp-directory (%curl-http-stream-temp-directory stream)))
    (when error-path
      (ailh-kernel:with-cleanup-errors-ignored
       (delete-file error-path)))
    (when body-path
      (ailh-kernel:with-cleanup-errors-ignored
       (delete-file body-path)))
    (when temp-directory
      (ailh-kernel:with-cleanup-errors-ignored
       (platform-remove-directory (current-platform)
                                                (namestring temp-directory)))))
  nil)

(defun %close-curl-stream (stream &key (kill t))
  (unless (%curl-http-stream-closed-p stream)
    (setf (%curl-http-stream-closed-p stream) t)
    (when kill
      (%terminate-process (%curl-http-stream-process stream)))
    (let ((output (%curl-http-stream-output stream)))
      (when output
        (ailh-kernel:with-cleanup-errors-ignored
       (close output))))
    (let ((thread (line-reader-thread (%curl-http-stream-reader stream))))
      (when (and thread (thread-alive-p thread))
        (handler-case
            (join-thread thread :timeout 0.5)
          (error () nil))))
    (%curl-stream-cleanup-files stream))
  nil)

(defmethod http-stream-close ((stream curl-http-stream))
  (%close-curl-stream stream :kill t))

(defmethod http-stream-cancel ((stream curl-http-stream))
  (setf (%curl-http-stream-cancel-requested-p stream) t)
  (when (%curl-http-stream-process stream)
    (%terminate-process (%curl-http-stream-process stream)))
  nil)

(defun %curl-stream-timeout-error (stream kind message)
  (when (%curl-http-stream-process stream)
    (%terminate-process (%curl-http-stream-process stream)))
  (error 'http-transport-error
         :kind kind
         :url (http-stream-url stream)
         :message message))

(defun %curl-stream-next-raw-line (stream)
  (when (%curl-http-stream-closed-p stream)
    (return-from %curl-stream-next-raw-line nil))
  (when (%curl-http-stream-cancel-requested-p stream)
    (error 'http-transport-error
           :kind :cancelled
           :url (http-stream-url stream)
           :message "HTTP request was cancelled."))
  (let* ((start (%curl-http-stream-start-time stream))
         (timeout (%curl-http-stream-timeout stream))
         (idle-timeout (%curl-http-stream-idle-timeout stream))
         (total-deadline
           (and timeout
                (make-platform-deadline
                 (max 0 (- timeout (- (platform-now) start))))))
         (idle-deadline (and idle-timeout (make-platform-deadline idle-timeout)))
         (token (%curl-http-stream-cancellation-token stream))
         (reader (%curl-http-stream-reader stream)))
    (loop
      (when (and token (transport-cancellation-requested-p token))
        (setf (%curl-http-stream-cancel-requested-p stream) t)
        (http-stream-cancel stream)
        (error 'http-transport-error
               :kind :cancelled
               :url (http-stream-url stream)
               :message "HTTP request was cancelled."))
      (when (%curl-http-stream-cancel-requested-p stream)
        (error 'http-transport-error
               :kind :cancelled
               :url (http-stream-url stream)
               :message "HTTP request was cancelled."))
      (multiple-value-bind (line found closed reader-error)
          (line-reader-pop reader)
        (cond
          (found
           (return line))
          (closed
           (when reader-error
             (error 'http-transport-error
                    :kind :connection
                    :url (http-stream-url stream)
                    :message (format nil "HTTP stream read failed: ~A" reader-error)))
           (let ((exit-code (%curl-stream-wait-for-exit stream)))
             (cond
               ((null exit-code) (return nil))
               ((zerop exit-code) (return nil))
               (t
                (%curl-transport-error
                 stream exit-code
                 (%read-file-safe (%curl-http-stream-error-path stream)))))))
          (t
           (when (and idle-deadline (deadline-expired-p idle-deadline))
             (%curl-stream-timeout-error
              stream :idle-timeout
              (format nil "HTTP stream was idle for ~As." idle-timeout)))
           (when (and total-deadline (deadline-expired-p total-deadline))
             (%curl-stream-timeout-error
              stream :total-timeout
              (format nil "HTTP request exceeded total timeout ~As." timeout)))
           (platform-sleep 0.01)))))))

(defmethod http-stream-next-line ((stream curl-http-stream))
  (%curl-stream-next-raw-line stream))

(defun parse-http-status-line (line)
  "Parse an HTTP status LINE into status and reason values."
  (let ((trimmed (string-trim '(#\Space #\Tab) line)))
    (unless (uiop:string-prefix-p "HTTP/" trimmed)
      (error 'http-transport-error
             :kind :protocol
             :message (format nil "Malformed HTTP status line ~S." trimmed)))
    (let* ((parts (remove "" (uiop:split-string trimmed :separator '(#\Space #\Tab))
                          :test #'string=)))
      (when (< (length parts) 2)
        (error 'http-transport-error
               :kind :protocol
               :message (format nil "Malformed HTTP status line ~S." trimmed)))
      (let ((status (parse-integer (second parts) :junk-allowed t)))
        (unless (and status (<= 100 status 599))
          (error 'http-transport-error
                 :kind :protocol
                 :message (format nil "Malformed HTTP status code in ~S." trimmed)))
        status))))

(defun parse-http-header-line (line)
  "Parse one HTTP header LINE into a name/value pair."
  (let ((colon (position #\: line)))
    (unless colon
      (error 'http-transport-error
             :kind :protocol
             :message "Malformed HTTP response header line."))
    (let ((name (string-trim '(#\Space #\Tab) (subseq line 0 colon)))
          (value (string-trim '(#\Space #\Tab) (subseq line (1+ colon)))))
      (when (zerop (length name))
        (error 'http-transport-error
               :kind :protocol
               :message "Empty HTTP response header name."))
      (cons name value))))

(defun %read-http-response-head (stream)
  (loop
    (let ((line (%curl-stream-next-raw-line stream)))
      (when (null line)
        (error 'http-transport-error
               :kind :protocol
               :url (http-stream-url stream)
               :message "Server closed connection before sending HTTP response headers."))
      (when (zerop (length (string-trim '(#\Space #\Tab #\Return) line)))
        (return))
      (let ((status (parse-http-status-line line)))
        (let ((headers '()))
          (loop
            (let ((header-line (%curl-stream-next-raw-line stream)))
              (when (null header-line)
                (error 'http-transport-error
                       :kind :protocol
                       :url (http-stream-url stream)
                       :message "Server closed connection while sending HTTP response headers."))
              (when (zerop (length (string-trim '(#\Space #\Tab #\Return) header-line)))
                (return))
              (push (parse-http-header-line header-line) headers)))
          (unless (<= 100 status 199)
            (setf (slot-value stream 'status) status
                  (slot-value stream 'headers) (nreverse headers))
            (return status)))))))

(defmethod http-transport-open-stream ((transport curl-http-transport) request)
  (check-type request http-request)
  (let ((executable (curl-http-transport-executable transport)))
    (unless (and (stringp executable) (probe-file executable))
      (error 'http-transport-unavailable
             :reason (format nil "curl executable ~S is not available for HTTP transport."
                             executable))))
  (let* ((temp-directory (%make-http-temp-directory))
         (body-path (when (http-request-body request)
                      (merge-pathnames "body.txt" temp-directory)))
         (error-path (merge-pathnames "stderr.txt" temp-directory))
         (process nil)
         (input-stream nil)
         (output-stream nil)
         (stream nil))
    (handler-case
        (progn
          (when body-path
            (%write-utf8-file body-path (http-request-body request)))
          (setf process
                (ailh-platform:run-host-program
                 (curl-http-transport-executable transport)
                 (list "--config" "-")
                 :wait nil
                 :search nil
                 :input :stream
                 :output :stream
                 :error error-path))
          (setf input-stream (ailh-platform:host-process-input process)
                output-stream (ailh-platform:host-process-output process))
          (let ((config (%curl-config-for-request request body-path)))
            (write-string config input-stream)
            (finish-output input-stream))
          (close input-stream)
          (setf input-stream nil)
          (let ((reader (%start-line-reader output-stream)))
            (setf stream
                  (make-instance 'curl-http-stream
                                 :status nil
                                 :headers nil
                                 :url (http-request-url request)
                                 :process process
                                 :output-stream output-stream
                                 :error-path error-path
                                 :body-path body-path
                                 :temp-directory temp-directory
                                 :reader reader
                                 :start-time (%now-seconds)
                                 :timeout (http-request-timeout request)
                                 :idle-timeout (http-request-idle-timeout request)
                                 :cancellation-token (http-request-cancellation-token request))))
          (handler-case
              (progn
                (%read-http-response-head stream)
                stream)
            (error (condition)
              (%close-curl-stream stream :kill t)
              (error condition))))
      (error (condition)
        (when input-stream (ailh-kernel:with-cleanup-errors-ignored
       (close input-stream)))
        (when process (%terminate-process process))
        (when output-stream (ailh-kernel:with-cleanup-errors-ignored
       (close output-stream)))
        (when error-path (ailh-kernel:with-cleanup-errors-ignored
       (delete-file error-path)))
        (when body-path (ailh-kernel:with-cleanup-errors-ignored
       (delete-file body-path)))
        (when temp-directory
          (ailh-kernel:with-cleanup-errors-ignored
       (platform-remove-directory (current-platform)
                                                    (namestring temp-directory))))
        (if (typep condition 'transport-error)
            (error condition)
            (error 'http-transport-error
                   :kind :connection
                   :url (http-request-url request)
                   :message (format nil "Could not start HTTP transport: ~A" condition)))))))

(defun join-response-lines (lines)
  "Join HTTP response LINES into a single string."
  (with-output-to-string (output)
    (loop for line in lines
          for first = t then nil
          do (unless first (write-char #\Newline output))
             (write-string line output))))

(defmethod http-transport-send ((transport curl-http-transport) request)
  (check-type request http-request)
  (let ((stream (http-transport-open-stream transport request)))
    (unwind-protect
         (let ((lines '()))
           (loop for line = (http-stream-next-line stream)
                 while line
                 do (push line lines))
           (make-instance 'http-response
                          :status (http-stream-status stream)
                          :headers (http-stream-headers stream)
                          :body (join-response-lines (nreverse lines))
                          :url (http-stream-url stream)))
      (http-stream-close stream))))

(defun redact-secret (text secret)
  "Return TEXT with every occurrence of SECRET replaced by [REDACTED]."
  (cond
    ((not (stringp text)) text)
    ((or (null secret) (zerop (length secret))) text)
    (t
     (let ((redacted (with-output-to-string (output)
                       (let ((start 0)
                             (length (length text))
                             (secret-length (length secret)))
                         (loop
                           (let ((found (search secret text :start2 start)))
                             (if (null found)
                                 (progn
                                   (write-string text output :start start :end length)
                                   (return))
                                 (progn
                                   (write-string text output :start start :end found)
                                   (write-string "[REDACTED]" output)
                                   (setf start (+ found secret-length))))))))))
       redacted))))

(defun redact-secrets (text secrets)
  "Return a copy of TEXT with credential-like secret values redacted."
  (let ((result text))
    (dolist (secret secrets result)
      (when secret
        (setf result (redact-secret result secret))))))
