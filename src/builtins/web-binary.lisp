(in-package #:ailh-builtins)

;;; Binary-safe transports for web_fetch (PDF and other non-text responses)

(defmethod web-transport-fetch-bytes ((transport web-transport) request)
  (check-type request web-request)
  (%coerce-web-response (web-transport-fetch transport request)))

(defun %web-parse-curl-headers (text)
  (let ((status nil)
        (headers nil))
    (dolist (line (%web-split-lines text))
      (cond
        ((uiop:string-prefix-p "HTTP/" line)
         (let* ((parts (uiop:split-string line :separator " "))
                (code (handler-case
                          (parse-integer (or (second parts) "") :junk-allowed t)
                        (error () nil))))
           (setf status (or code 0)
                 headers nil)))
        ((and status (plusp (length line)))
         (let ((colon (position #\: line)))
           (when colon
             (push (cons (string-trim '(#\Space #\Tab) (subseq line 0 colon))
                         (string-trim '(#\Space #\Tab) (subseq line (1+ colon))))
                   headers))))))
    (values (or status 0) (nreverse headers))))

(defun %curl-bytes-arguments (request body-path header-path
                              output-path connect-timeout max-time)
  (let ((arguments
          (list "--silent" "--show-error" "--http1.1"
                "--noproxy" "localhost,127.0.0.1,::1"
                "--request" (string-upcase (symbol-name (web-request-method request)))
                "--url" (web-request-url request)
                "--dump-header" (namestring header-path)
                "--output" (namestring output-path)
                "--connect-timeout" connect-timeout
                "--max-time" max-time
                "--header" "Expect:")))
    (when body-path
      (setf arguments (append arguments
                              (list "--data-binary"
                                    (format nil "@~A" (namestring body-path))))))
    (dolist (header (web-request-headers request))
      (setf arguments (append arguments
                              (list "--header"
                                    (format nil "~A: ~A" (car header) (cdr header))))))
    arguments))

(defmethod web-transport-fetch-bytes ((transport curl-web-transport) request)
  (check-type request web-request)
  (let* ((url (web-request-url request))
         (body (web-request-body request))
         (timeout (web-request-timeout request))
         (max-bytes (web-request-max-bytes request))
         (token (web-request-cancellation-token request))
         (executable (curl-web-transport-executable transport))
         (directory (%web-make-private-temp-directory))
         (header-path (merge-pathnames "headers.txt" directory))
         (output-path (merge-pathnames "body.bin" directory))
         (error-path (merge-pathnames "stderr.txt" directory))
         (request-body-path (when body (merge-pathnames "request.txt" directory)))
         (process nil))
    (when (and token (handler-case (tool-cancellation-requested-p token)
                        (error () t)))
      (error 'tool-execution-cancelled
             :reason "Web request was cancelled before launch."))
    (unwind-protect
         (handler-case
             (progn
               (when request-body-path
                 (%web-write-file-text request-body-path body))
               (let* ((connect-timeout (format nil "~D" (max 1 (floor timeout))))
                      (max-time (format nil "~,3F" (coerce timeout 'double-float)))
                      (arguments
                        (%curl-bytes-arguments request request-body-path
                                               header-path output-path
                                               connect-timeout max-time)))
                 (setf process
                       (ailh-platform:run-host-program
                        executable arguments
                        :wait nil
                        :search nil
                        :input nil
                        :output nil
                        :error (namestring error-path))))
               (let ((wait-result
                       (%web-wait-process
                        process
                        :timeout timeout
                        :cancellation-token token
                        :poll-function
                        (lambda ()
                          (when (> (%web-file-size output-path) max-bytes)
                            :stop)))))
                 (when (and (integerp wait-result) (not (zerop wait-result)))
                   (let ((message (nth-value 0 (%web-read-file-text error-path 4096))))
                     (if (member wait-result '(28 7) :test #'=)
                         (error 'tool-timeout-error
                                :timeout timeout
                                :reason "Web request exceeded its timeout.")
                         (%builtin-error "Curl failed with exit code ~D: ~A"
                                         wait-result
                                         (string-trim '(#\Space #\Tab #\Newline) message)))))
                 (multiple-value-bind (status headers)
                     (let ((header-text
                             (if (probe-file header-path)
                                 (nth-value 0 (%web-read-file-text header-path 262144))
                                 "")))
                       (%web-parse-curl-headers header-text))
                   (multiple-value-bind (bytes truncated-p)
                       (%web-read-file-bytes output-path max-bytes)
                     (when (= status 0)
                       (let ((message (nth-value 0 (%web-read-file-text error-path 4096))))
                         (%builtin-error "Curl returned no HTTP status for ~A: ~A"
                                         url
                                         (string-trim '(#\Space #\Tab #\Newline) message))))
                     (when (and (eq wait-result :stopped)
                                (<= (%web-file-size output-path) max-bytes))
                       (setf truncated-p t))
                     (make-web-response
                      :status status
                      :headers headers
                      :body-bytes bytes
                      :url url
                      :truncated-p truncated-p)))))
           (tool-execution-cancelled (condition) (error condition))
           (tool-timeout-error (condition) (error condition))
           (builtin-tool-error (condition) (error condition))
           (error (condition)
             (%builtin-error "Curl failed for ~A: ~A" url condition)))
      (when process
        (handler-case (ailh-platform:host-process-close process)
          (error () nil)))
      (%web-delete-directory-quietly directory))))
