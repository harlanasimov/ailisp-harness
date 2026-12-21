(in-package #:lisp-harness.integrations)

(defparameter +integration-max-message-bytes+ (* 8 1024 1024)
  "Hard bound for one external JSON-RPC message/frame.")

(defclass <integration-process> ()
  ((command :initarg :command :reader integration-process-command)
   (arguments :initarg :arguments :initform '()
              :reader integration-process-arguments)
   (working-directory :initarg :working-directory
                      :reader integration-process-working-directory)
   (environment :initarg :environment
                :reader integration-process-environment)
   (process :initarg :process :accessor %integration-process-handle)
   (input :initarg :input :accessor %integration-process-input)
   (output :initarg :output :accessor %integration-process-output)
   (error-path :initarg :error-path :reader %integration-process-error-path)
   (closed-p :initform nil :accessor integration-process-closed-p))
  (:documentation "Interactive subprocess with byte pipes for MCP stdio or LSP transports."))

(defun %unique-integration-error-path ()
  (loop for attempt from 0 below 1000
        for path = (merge-pathnames
                    (format nil "lisp-harness-integration-~D-~D-~D.err"
                            (get-universal-time) (random 1000000000) attempt)
                    (uiop:temporary-directory))
        unless (probe-file path) return path
        finally (return (merge-pathnames
                         (format nil "lisp-harness-integration-~D.err"
                                 (get-universal-time))
                         (uiop:temporary-directory)))))

#+sbcl
(defun start-integration-process (&key command arguments working-directory environment)
  "Launch an interactive external process and return an <INTEGRATION-PROCESS>.

COMMAND must be an absolute existing file; no shell is invoked. ARGUMENTS are
explicit strings. WORKING-DIRECTORY must be an existing absolute directory.
ENVIRONMENT is an alist of (KEYWORD . STRING) entries; when omitted it defaults
to LANG=C. The child's stderr is captured to a private temporary file."
  (let ((command (and command (stringp command) command))
        (args (%validate-string-list arguments "Process arguments" :allow-empty t))
        (directory (%canonical-directory working-directory "Process working directory"))
        (environment (%normalize-environment environment))
        (error-path (%unique-integration-error-path)))
    (unless command
      (error 'invalid-integration-config
             :reason "External process :COMMAND must be a non-empty string."))
    (let ((command-path (handler-case
                            (let ((pathname (pathname command)))
                              (unless (eq :absolute (first (pathname-directory pathname)))
                                (error 'invalid-integration-config
                                       :reason (format nil "External process command must be absolute: ~S." command)))
                              (let* ((probe (probe-file pathname))
                                     (true (and probe (truename probe))))
                                (unless (and true (pathname-name true))
                                  (error 'invalid-integration-config
                                         :reason (format nil "External process command does not exist: ~S." command)))
                                (namestring true)))
                          (invalid-integration-config (condition) (error condition))
                          (error (condition)
                            (error 'invalid-integration-config
                                   :reason (format nil "Invalid external process command ~S: ~A"
                                                   command condition))))))
      (handler-case
          (let ((process
                  (sb-ext:run-program command-path args
                                      :wait nil
                                      :search nil
                                      :input :stream
                                      :output :stream
                                      :error error-path
                                      :directory (namestring directory)
                                      :env environment)))
            (make-instance '<integration-process>
                           :command command-path
                           :arguments args
                           :working-directory directory
                           :environment environment
                           :process process
                           :input (sb-ext:process-input process)
                           :output (sb-ext:process-output process)
                           :error-path error-path))
        (error (condition)
          (when (probe-file error-path)
            (ignore-errors (delete-file error-path)))
          (error 'integration-error
                 :reason (format nil "Could not launch external process ~S: ~A"
                                 command-path condition)))))))

#-sbcl
(defun start-integration-process (&key command arguments working-directory environment)
  (declare (ignore command arguments working-directory environment))
  (error 'integration-error
         :reason "Interactive external MCP/LSP processes require SBCL."))

(defun %process-wait-readable (process deadline cancellation-token
                               timeout-condition cancel-condition)
  (declare (ignore timeout-condition cancel-condition))
  (loop
    (when (%cancellation-requested-p cancellation-token)
      (return :cancelled))
    (when (%deadline-expired-p deadline)
      (return :timeout))
    (let* ((output (%integration-process-output process))
           (fd (handler-case (sb-sys:fd-stream-fd output)
                 (error () nil))))
      (when (null fd)
        (return :eof))
      (when (handler-case (listen output) (error () nil))
        (return :ready))
      (let ((ready (handler-case
                       (sb-sys:wait-until-fd-usable fd :input 0.05)
                     (error () nil))))
        (when ready
          (return :ready))))))

(defun %process-read-byte (process &key deadline cancellation-token
                                      (timeout-condition 'integration-timeout)
                                      (cancel-condition 'integration-cancelled))
  (loop
    (let ((status (%process-wait-readable process deadline cancellation-token
                                          timeout-condition cancel-condition)))
      (cond
        ((eq status :cancelled)
         (error cancel-condition
                :reason "External request was cancelled."))
        ((eq status :timeout)
         (error timeout-condition
                :reason "External request timed out."))
        ((eq status :eof)
         (return :eof))
        (t
         (handler-case
             (let ((byte (read-byte (%integration-process-output process) nil :eof)))
               (if (eq byte :eof)
                   (return :eof)
                   (return byte)))
           (error (condition)
             (error 'integration-error
                    :reason (format nil "Could not read external process output: ~A"
                                    condition)))))))))

(defun %process-decode-utf8 (octets)
  (handler-case
      (sb-ext:octets-to-string octets :external-format :utf-8)
    (error (condition)
      (error 'data-validation-error
             :reason (format nil "External message is not valid UTF-8: ~A" condition)))))

(defun %process-vector->list (vector end)
  (let ((result (make-array end :element-type '(unsigned-byte 8))))
    (replace result vector :end1 end)
    result))

(defun %process-read-line (process &key deadline cancellation-token
                                     (timeout-condition 'integration-timeout)
                                     (cancel-condition 'integration-cancelled)
                                     (max-bytes +integration-max-message-bytes+))
  "Read one LF-delimited UTF-8 line from PROCESS.

Return NIL at clean EOF; signal conditions for timeout/cancel or malformed
oversized data."
  (let ((bytes (make-array 0 :element-type '(unsigned-byte 8)
                             :adjustable t :fill-pointer 0)))
    (loop
      (let ((byte (%process-read-byte process
                                      :deadline deadline
                                      :cancellation-token cancellation-token
                                      :timeout-condition timeout-condition
                                      :cancel-condition cancel-condition)))
        (cond
          ((eq byte :eof)
           (if (zerop (fill-pointer bytes))
               (return nil)
               (let ((end (fill-pointer bytes)))
                 (when (and (plusp end) (= (aref bytes (1- end)) 13))
                   (decf end))
                 (return (%process-decode-utf8 (%process-vector->list bytes end))))))
          ((= byte 10)
           (let ((end (fill-pointer bytes)))
             (when (and (plusp end) (= (aref bytes (1- end)) 13))
               (decf end))
             (return (%process-decode-utf8 (%process-vector->list bytes end)))))
          (t
           (vector-push-extend byte bytes)
           (when (> (fill-pointer bytes) max-bytes)
             (error 'integration-payload-too-large
                    :reason (format nil "External line exceeds ~D bytes." max-bytes)))))))))

(defun %process-read-exact (process count &key deadline cancellation-token
                                           (timeout-condition 'integration-timeout)
                                           (cancel-condition 'integration-cancelled))
  (let ((bytes (make-array count :element-type '(unsigned-byte 8))))
    (loop for index from 0 below count
          do (let ((byte (%process-read-byte process
                                             :deadline deadline
                                             :cancellation-token cancellation-token
                                             :timeout-condition timeout-condition
                                             :cancel-condition cancel-condition)))
               (when (eq byte :eof)
                 (error 'data-validation-error
                        :reason "Unexpected end of external process stream."))
               (setf (aref bytes index) byte)))
    bytes))

(defun %process-write-bytes (process bytes &key deadline cancellation-token
                                            (timeout-condition 'integration-timeout)
                                            (cancel-condition 'integration-cancelled))
  (when (%cancellation-requested-p cancellation-token)
    (error cancel-condition :reason "External request was cancelled."))
  (when (%deadline-expired-p deadline)
    (error timeout-condition :reason "External request timed out."))
  (handler-case
      (let ((stream (%integration-process-input process)))
        (loop for byte across bytes
              do (write-byte byte stream))
        (finish-output stream))
    (error (condition)
      (error 'integration-error
             :reason (format nil "Could not write to external process: ~A" condition)))))

(defun %string->octets (text)
  (sb-ext:string-to-octets text :external-format :utf-8))

(defun %process-write-line (process text &key deadline cancellation-token
                                          (timeout-condition 'integration-timeout)
                                          (cancel-condition 'integration-cancelled))
  (%process-write-bytes process (%string->octets (format nil "~A~%" text))
                        :deadline deadline
                        :cancellation-token cancellation-token
                        :timeout-condition timeout-condition
                        :cancel-condition cancel-condition))

(defun %process-read-lsp-message (process &key deadline cancellation-token
                                             (timeout-condition 'integration-timeout)
                                             (cancel-condition 'integration-cancelled))
  "Read one Content-Length framed UTF-8 LSP JSON message from PROCESS.

Return NIL at clean EOF before headers."
  (let ((content-length nil)
        (header-bytes 0))
    (loop
      (let ((line (%process-read-line process
                                      :deadline deadline
                                      :cancellation-token cancellation-token
                                      :timeout-condition timeout-condition
                                      :cancel-condition cancel-condition
                                      :max-bytes (* 64 1024))))
        (when (null line)
          (if (null content-length)
              (return-from %process-read-lsp-message nil)
              (error 'data-validation-error
                     :reason "Unexpected EOF while reading LSP headers.")))
        (incf header-bytes (length line))
        (when (> header-bytes (* 64 1024))
          (error 'integration-payload-too-large
                 :reason "LSP header block exceeds 64 KiB."))
        (cond
          ((string= line "")
           (return))
          (t
           (let ((colon (position #\: line)))
             (when colon
               (let ((name (string-trim '(#\Space #\Tab)
                                        (subseq line 0 colon)))
                     (value (string-trim '(#\Space #\Tab)
                                         (subseq line (1+ colon)))))
                 (when (string-equal name "Content-Length")
                   (let ((parsed (handler-case (parse-integer value)
                                   (error () nil))))
                     (unless parsed
                       (error 'data-validation-error
                              :reason (format nil "Invalid LSP Content-Length ~S." value)))
                     (when content-length
                       (error 'data-validation-error
                              :reason "Duplicate LSP Content-Length header."))
                     (setf content-length parsed))))))))))
    (unless content-length
      (error 'data-validation-error
             :reason "LSP message is missing Content-Length header."))
    (when (> content-length +integration-max-message-bytes+)
      (error 'integration-payload-too-large
             :reason (format nil "LSP message of ~D bytes exceeds the integration limit."
                             content-length)))
    (let* ((bytes (%process-read-exact process content-length
                                       :deadline deadline
                                       :cancellation-token cancellation-token
                                       :timeout-condition timeout-condition
                                       :cancel-condition cancel-condition)))
      (%process-decode-utf8 bytes))))

(defun %process-write-lsp-message (process text &key deadline cancellation-token
                                             (timeout-condition 'integration-timeout)
                                             (cancel-condition 'integration-cancelled))
  (let* ((body (%string->octets text))
         (header (%string->octets
                  (format nil "Content-Length: ~D~C~C~C~C"
                          (length body) #\Return #\Newline #\Return #\Newline))))
    (%process-write-bytes process header
                          :deadline deadline
                          :cancellation-token cancellation-token
                          :timeout-condition timeout-condition
                          :cancel-condition cancel-condition)
    (%process-write-bytes process body
                          :deadline deadline
                          :cancellation-token cancellation-token
                          :timeout-condition timeout-condition
                          :cancel-condition cancel-condition)))

(defun integration-process-stderr (process &key (limit 4096))
  "Return up to LIMIT characters from PROCESS's captured stderr file."
  (let ((path (%integration-process-error-path process)))
    (if (probe-file path)
        (handler-case
            (with-open-file (stream path :direction :input :external-format :utf-8)
              (let ((text (make-string-output-stream)))
                (loop for char = (read-char stream nil nil)
                      while char
                      do (write-char char text))
                (let ((value (get-output-stream-string text)))
                  (subseq value 0 (min limit (length value))))))
          (error () ""))
        "")))

(defun integration-process-alive-p (process)
  (let ((handle (%integration-process-handle process)))
    (and handle (sb-ext:process-alive-p handle))))

(defun integration-process-close (process)
  "Close PROCESS streams and terminate the child if still alive."
  (check-type process <integration-process>)
  (unless (integration-process-closed-p process)
    (let ((handle (%integration-process-handle process)))
      (ignore-errors (close (%integration-process-input process)))
      (when (and handle (sb-ext:process-alive-p handle))
        (loop repeat 10
              while (sb-ext:process-alive-p handle)
              do (sleep 0.01))
        (when (sb-ext:process-alive-p handle)
          (ignore-errors (sb-ext:process-kill handle 15))
          (loop repeat 10
                while (sb-ext:process-alive-p handle)
                do (sleep 0.01))
          (when (sb-ext:process-alive-p handle)
            (ignore-errors (sb-ext:process-kill handle 9)))))
      (ignore-errors (close (%integration-process-output process)))
      (when handle
        (ignore-errors (sb-ext:process-close handle)))
      (let ((path (%integration-process-error-path process)))
        (when (probe-file path)
          (ignore-errors (delete-file path))))
      (setf (integration-process-closed-p process) t)))
  process)
