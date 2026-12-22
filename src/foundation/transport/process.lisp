(in-package #:ailh-transport)

(defparameter +transport-max-message-bytes+ (* 8 1024 1024)
  "Hard bound for one external line/Content-Length frame.")

(defparameter +transport-max-lsp-header-bytes+ (* 64 1024)
  "Hard bound for a Content-Length header block.")

(defgeneric transport-cancellation-requested-p (token)
  (:documentation "Return true when TOKEN requests cooperative cancellation.

NIL means not cancelled; function tokens are called with no arguments."))

(defmethod transport-cancellation-requested-p ((token null))
  (declare (ignore token))
  nil)

(defmethod transport-cancellation-requested-p ((token function))
  (not (null (funcall token))))

(defmethod transport-cancellation-requested-p ((token t))
  (declare (ignore token))
  nil)

(defclass transport-process ()
  ((command :initarg :command :reader transport-process-command)
   (arguments :initarg :arguments :initform '()
              :reader transport-process-arguments)
   (working-directory :initarg :working-directory
                      :reader transport-process-working-directory)
   (environment :initarg :environment
                :reader transport-process-environment)
   (process :initarg :process :accessor %transport-process-handle)
   (input :initarg :input :accessor %transport-process-input)
   (output :initarg :output :accessor %transport-process-output)
   (error-path :initarg :error-path :reader %transport-process-error-path)
   (closed-p :initform nil :accessor transport-process-closed-p))
  (:documentation "Subprocess with byte pipes and a private captured-stderr file."))

(defun %transport-invalid-config (control &rest arguments)
  (error 'transport-invalid-config
         :reason (apply #'format nil control arguments)))

(defun %proper-list-p (object)
  (let ((slow object) (fast object))
    (loop
      (cond ((null fast) (return t))
            ((not (consp fast)) (return nil)))
      (setf fast (cdr fast))
      (cond ((null fast) (return t))
            ((not (consp fast)) (return nil)))
      (setf fast (cdr fast) slow (cdr slow))
      (when (eq slow fast) (return nil)))))

(defun %validate-config-string-list (value context)
  (let ((items (cond ((null value) '())
                     ((stringp value) nil)
                     ((%proper-list-p value) value)
                     (t nil))))
    (when (null items)
      (if (null value)
          (setf items '())
          (%transport-invalid-config "~A must be a list of strings, got ~S."
                                     context value)))
    (dolist (item items)
      (unless (and (stringp item)
                   (not (position #\Null item)))
        (%transport-invalid-config "~A entries must be strings without NUL, got ~S."
                                   context item)))
    items))

(defun %validate-working-directory (designator)
  (unless (or (stringp designator) (pathnamep designator))
    (%transport-invalid-config "Process working directory must be a string or pathname, got ~S."
                               designator))
  (handler-case
      (let ((pathname (uiop:ensure-directory-pathname designator)))
        (unless (eq :absolute (first (pathname-directory pathname)))
          (%transport-invalid-config "Process working directory must be an absolute directory path, got ~S."
                                     designator))
        (let ((true (truename pathname)))
          (when (pathname-name true)
            (%transport-invalid-config "Process working directory must be a directory: ~S." designator))
          (uiop:ensure-directory-pathname true)))
    (transport-invalid-config (condition) (error condition))
    (error (condition)
      (%transport-invalid-config "Process working directory is not an existing directory ~S: ~A"
                                 designator condition))))

(defun %validate-process-command (command)
  (unless (and (stringp command) (plusp (length command)))
    (%transport-invalid-config "External process :COMMAND must be a non-empty string."))
  (handler-case
      (let ((pathname (pathname command)))
        (unless (eq :absolute (first (pathname-directory pathname)))
          (%transport-invalid-config "External process command must be absolute: ~S." command))
        (let* ((probe (probe-file pathname))
               (true (and probe (truename probe))))
          (unless (and true (pathname-name true))
            (%transport-invalid-config "External process command does not exist: ~S." command))
          (namestring true)))
    (transport-invalid-config (condition) (error condition))
    (error (condition)
      (%transport-invalid-config "Invalid external process command ~S: ~A" command condition))))

(defun %normalize-process-environment (environment)
  (let ((entries (or environment (list (cons :lang "C")))))
    (unless (listp entries)
      (%transport-invalid-config "Process :ENVIRONMENT must be an alist of (KEYWORD . STRING)."))
    (dolist (entry entries)
      (unless (and (consp entry)
                   (keywordp (car entry))
                   (stringp (cdr entry))
                   (not (position #\Null (cdr entry))))
        (%transport-invalid-config "Invalid environment entry ~S (expected (KEYWORD . STRING))."
                                   entry)))
    entries))

(defun %unique-process-error-path ()
  (loop for attempt from 0 below 1000
        for path = (merge-pathnames
                    (format nil "ailisp-harness-transport-~D-~D-~D.err"
                            (platform-universal-time) (random 1000000000) attempt)
                    (uiop:temporary-directory))
        unless (probe-file path) return path
        finally (return (merge-pathnames
                         (format nil "ailisp-harness-transport-~D.err"
                                 (platform-universal-time))
                         (uiop:temporary-directory)))))

(defun start-transport-process (&key command arguments working-directory environment)
  "Launch an interactive external process and return a TRANSPORT-PROCESS.

COMMAND must be an absolute existing file; no shell is invoked. ARGUMENTS are
explicit strings. WORKING-DIRECTORY must be an existing absolute directory.
ENVIRONMENT defaults to LANG=C. The child's stderr is captured to a private
temporary file."
  (let* ((command-path (%validate-process-command command))
         (args (%validate-config-string-list arguments "Process arguments"))
         (directory (%validate-working-directory working-directory))
         (environment (%normalize-process-environment environment))
         (error-path (%unique-process-error-path)))
    (handler-case
        (let ((process
                (ailh-platform:run-host-program
                 command-path args
                 :wait nil
                 :search nil
                 :input :stream
                 :output :stream
                 :error error-path
                 :directory (namestring directory)
                 :environment environment)))
          (make-instance 'transport-process
                         :command command-path
                         :arguments args
                         :working-directory directory
                         :environment environment
                         :process process
                         :input (ailh-platform:host-process-input process)
                         :output (ailh-platform:host-process-output process)
                         :error-path error-path))
      (transport-invalid-config (condition) (error condition))
      (error (condition)
        (when (probe-file error-path)
          (ailh-kernel:with-cleanup-errors-ignored
       (delete-file error-path)))
        (error 'transport-error
               :reason (format nil "Could not launch external process ~S: ~A"
                               command-path condition))))))

(defun %process-tree-pids (root-pid)
  (handler-case
      (let ((output (uiop:run-program (list "/bin/ps" "-A" "-o" "pid=,ppid=")
                                      :force-shell nil :output :string
                                      :ignore-error-status t))
            (children (make-hash-table :test #'eql))
            (result '())
            (queue '()))
        (dolist (line (uiop:split-string output :separator '(#\Newline)))
          (let* ((trimmed (string-trim '(#\Space #\Tab #\Return) line))
                 (tokens (remove "" (uiop:split-string trimmed :separator '(#\Space #\Tab))
                                 :test #'string=)))
            (when (>= (length tokens) 2)
              (let ((child (parse-integer (first tokens) :junk-allowed t))
                    (parent (parse-integer (second tokens) :junk-allowed t)))
                (when (and child parent)
                  (push child (gethash parent children)))))))
        (setf queue (copy-list (gethash root-pid children)))
        (loop while queue
              for pid = (pop queue)
              do (push pid result)
                 (dolist (child (gethash pid children))
                   (setf queue (append queue (list child)))))
        (nreverse result))
    (error () nil)))

(defun terminate-process-tree (process &key (grace 0.1) (kill-grace 0.2))
  "Terminate PROCESS and its descendants with SIGTERM then SIGKILL."
  (declare (ignore grace kill-grace))
  (when process
    (let ((root-pid (ailh-kernel:with-best-effort-value (nil)
       (ailh-platform:host-process-pid process))))
      (when root-pid
        (dolist (pid (reverse (%process-tree-pids root-pid)))
          (ailh-kernel:with-cleanup-errors-ignored
       (platform-process-kill (current-platform) pid :term))))
      (when (ailh-platform:host-process-alive-p process)
        (ailh-kernel:with-cleanup-errors-ignored
       (ailh-platform:host-process-kill process :term))
        (loop repeat 10
              while (ailh-platform:host-process-alive-p process)
              do (platform-sleep 0.01))
        (when (ailh-platform:host-process-alive-p process)
          (when root-pid
            (dolist (pid (reverse (%process-tree-pids root-pid)))
              (ailh-kernel:with-cleanup-errors-ignored
       (platform-process-kill (current-platform) pid :kill))))
          (ailh-kernel:with-cleanup-errors-ignored
       (ailh-platform:host-process-kill process :kill))
          (loop repeat 20
                while (ailh-platform:host-process-alive-p process)
                do (platform-sleep 0.01))))
    (ailh-kernel:with-cleanup-errors-ignored
       (ailh-platform:host-process-wait process 0.2))))
  nil)

(defun transport-process-stderr (process &key (limit 4096))
  "Return up to LIMIT characters from PROCESS's captured stderr file."
  (let ((path (%transport-process-error-path process)))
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

(defun transport-process-alive-p (process)
  "Return true when transport PROCESS is alive."
  (let ((handle (%transport-process-handle process)))
    (and handle (ailh-platform:host-process-alive-p handle))))

(defun transport-process-close (process)
  "Close PROCESS streams and terminate the child tree if still alive."
  (unless (transport-process-closed-p process)
    (let ((handle (%transport-process-handle process)))
      (ailh-kernel:with-cleanup-errors-ignored
       (close (%transport-process-input process)))
      (when handle
        (when (ailh-platform:host-process-alive-p handle)
          (loop repeat 10
                while (ailh-platform:host-process-alive-p handle)
                do (platform-sleep 0.01))
          (when (ailh-platform:host-process-alive-p handle)
            (terminate-process-tree handle)))
        (ailh-kernel:with-cleanup-errors-ignored
       (close (%transport-process-output process)))
        (ailh-kernel:with-cleanup-errors-ignored
       (ailh-platform:host-process-close handle)))
      (let ((path (%transport-process-error-path process)))
        (when (probe-file path)
          (ailh-kernel:with-cleanup-errors-ignored
       (delete-file path))))
      (setf (transport-process-closed-p process) t)))
  process)

(defun %cancelled-p (token predicate)
  (and token predicate (funcall predicate token)))

(defun %wait-readable (process deadline cancellation-token cancellation-predicate)
  (loop
    (when (%cancelled-p cancellation-token cancellation-predicate)
      (return :cancelled))
    (when (and deadline (deadline-expired-p deadline))
      (return :timeout))
    (let* ((output (%transport-process-output process))
           (fd (handler-case (ailh-platform:stream-file-descriptor output)
                 (error () nil))))
      (when (null fd)
        (return :eof))
      (when (handler-case (listen output) (error () nil))
        (return :ready))
      (let ((ready (handler-case
                       (ailh-platform:wait-until-file-descriptor-usable fd :input 0.05)
                     (error () nil))))
        (when ready
          (return :ready))))))

(defun %read-byte (process &key deadline cancellation-token cancellation-predicate
                                (timeout-condition 'transport-timeout)
                                (cancel-condition 'transport-cancelled)
                                (transport-condition 'transport-error))
  (loop
    (let ((status (%wait-readable process deadline cancellation-token cancellation-predicate)))
      (cond
        ((eq status :cancelled)
         (error cancel-condition :reason "External request was cancelled."))
        ((eq status :timeout)
         (error timeout-condition :reason "External request timed out."))
        ((eq status :eof)
         (return :eof))
        (t
         (handler-case
             (let ((byte (read-byte (%transport-process-output process) nil :eof)))
               (if (eq byte :eof)
                   (return :eof)
                   (return byte)))
           (error (condition)
             (error transport-condition
                    :reason (format nil "Could not read external process output: ~A"
                                    condition)))))))))

(defun %decode-utf8 (octets protocol-condition)
  (handler-case
      (ailh-platform:utf8-octets-to-string octets)
    (error (condition)
      (error protocol-condition
             :reason (format nil "External message is not valid UTF-8: ~A" condition)))))

(defun %vector-to-list (vector end)
  (let ((result (make-array end :element-type '(unsigned-byte 8))))
    (replace result vector :end1 end)
    result))

(defun transport-read-line (process &key deadline cancellation-token
                                      (cancellation-predicate #'transport-cancellation-requested-p)
                                      (timeout-condition 'transport-timeout)
                                      (cancel-condition 'transport-cancelled)
                                      (protocol-condition 'transport-protocol-error)
                                      (transport-condition 'transport-error)
                                      (payload-condition 'transport-payload-too-large)
                                      (max-bytes +transport-max-message-bytes+))
  "Read one LF-delimited UTF-8 line from PROCESS.

Return NIL at clean EOF; signal conditions for timeout/cancel or oversized data."
  (let ((bytes (make-array 0 :element-type '(unsigned-byte 8)
                             :adjustable t :fill-pointer 0)))
    (loop
      (let ((byte (%read-byte process
                              :deadline deadline
                              :cancellation-token cancellation-token
                              :cancellation-predicate cancellation-predicate
                              :timeout-condition timeout-condition
                              :cancel-condition cancel-condition
                              :transport-condition transport-condition)))
        (cond
          ((eq byte :eof)
           (if (zerop (fill-pointer bytes))
               (return nil)
               (let ((end (fill-pointer bytes)))
                 (when (and (plusp end) (= (aref bytes (1- end)) 13))
                   (decf end))
                 (return (%decode-utf8 (%vector-to-list bytes end) protocol-condition)))))
          ((= byte 10)
           (let ((end (fill-pointer bytes)))
             (when (and (plusp end) (= (aref bytes (1- end)) 13))
               (decf end))
             (return (%decode-utf8 (%vector-to-list bytes end) protocol-condition))))
          (t
           (vector-push-extend byte bytes)
           (when (> (fill-pointer bytes) max-bytes)
             (error payload-condition
                    :reason (format nil "External line exceeds ~D bytes." max-bytes)))))))))

(defun transport-read-exact (process count &key deadline cancellation-token
                                            (cancellation-predicate #'transport-cancellation-requested-p)
                                            (timeout-condition 'transport-timeout)
                                            (cancel-condition 'transport-cancelled)
                                            (protocol-condition 'transport-protocol-error)
                                            (transport-condition 'transport-error))
  "Read exactly COUNT bytes from transport STREAM, or return NIL on EOF."
  (let ((bytes (make-array count :element-type '(unsigned-byte 8))))
    (loop for index from 0 below count
          do (let ((byte (%read-byte process
                                     :deadline deadline
                                     :cancellation-token cancellation-token
                                     :cancellation-predicate cancellation-predicate
                                     :timeout-condition timeout-condition
                                     :cancel-condition cancel-condition
                                     :transport-condition transport-condition)))
               (when (eq byte :eof)
                 (error protocol-condition
                        :reason "Unexpected end of external process stream."))
               (setf (aref bytes index) byte)))
    bytes))

(defun transport-write-bytes (process bytes &key deadline cancellation-token
                                             (cancellation-predicate #'transport-cancellation-requested-p)
                                             (timeout-condition 'transport-timeout)
                                             (cancel-condition 'transport-cancelled)
                                             (transport-condition 'transport-error))
  "Write BYTES to transport STREAM with deadline and cancellation checks."
  (when (%cancelled-p cancellation-token cancellation-predicate)
    (error cancel-condition :reason "External request was cancelled."))
  (when (and deadline (deadline-expired-p deadline))
    (error timeout-condition :reason "External request timed out."))
  (handler-case
      (let ((stream (%transport-process-input process)))
        (loop for byte across bytes
              do (write-byte byte stream))
        (finish-output stream))
    (error (condition)
      (error transport-condition
             :reason (format nil "Could not write to external process: ~A" condition)))))

(defun %string-to-octets (text)
  (ailh-platform:utf8-string-to-octets text))

(defun transport-write-line (process text &key deadline cancellation-token
                                          (cancellation-predicate #'transport-cancellation-requested-p)
                                          (timeout-condition 'transport-timeout)
                                          (cancel-condition 'transport-cancelled)
                                          (transport-condition 'transport-error))
  "Write TEXT followed by a newline to transport PROCESS."
  (transport-write-bytes process (%string-to-octets (format nil "~A~%" text))
                         :deadline deadline
                         :cancellation-token cancellation-token
                         :cancellation-predicate cancellation-predicate
                         :timeout-condition timeout-condition
                         :cancel-condition cancel-condition
                         :transport-condition transport-condition))

(defun transport-read-content-length-message (process &key deadline cancellation-token
                                                       (cancellation-predicate #'transport-cancellation-requested-p)
                                                       (timeout-condition 'transport-timeout)
                                                       (cancel-condition 'transport-cancelled)
                                                       (protocol-condition 'transport-protocol-error)
                                                       (transport-condition 'transport-error)
                                                       (payload-condition 'transport-payload-too-large)
                                                       (max-message-bytes +transport-max-message-bytes+)
                                                       (max-header-bytes +transport-max-lsp-header-bytes+))
  "Read one Content-Length framed UTF-8 message from PROCESS.

Return NIL at clean EOF before headers."
  (let ((content-length nil)
        (header-bytes 0))
    (loop
      (let ((line (transport-read-line process
                                       :deadline deadline
                                       :cancellation-token cancellation-token
                                       :cancellation-predicate cancellation-predicate
                                       :timeout-condition timeout-condition
                                       :cancel-condition cancel-condition
                                       :protocol-condition protocol-condition
                                       :transport-condition transport-condition
                                       :payload-condition payload-condition
                                       :max-bytes max-header-bytes)))
        (when (null line)
          (if (null content-length)
              (return-from transport-read-content-length-message nil)
              (error protocol-condition
                     :reason "Unexpected EOF while reading framed headers.")))
        (incf header-bytes (length line))
        (when (> header-bytes max-header-bytes)
          (error payload-condition
                 :reason "Content-Length header block exceeds configured limit."))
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
                       (error protocol-condition
                              :reason (format nil "Invalid Content-Length ~S." value)))
                     (when content-length
                       (error protocol-condition
                              :reason "Duplicate Content-Length header."))
                     (setf content-length parsed))))))))))
    (unless content-length
      (error protocol-condition
             :reason "Message is missing Content-Length header."))
    (when (> content-length max-message-bytes)
      (error payload-condition
             :reason (format nil "Message of ~D bytes exceeds the transport limit."
                             content-length)))
    (let* ((bytes (transport-read-exact process content-length
                                        :deadline deadline
                                        :cancellation-token cancellation-token
                                        :cancellation-predicate cancellation-predicate
                                        :timeout-condition timeout-condition
                                        :cancel-condition cancel-condition
                                        :protocol-condition protocol-condition
                                        :transport-condition transport-condition)))
      (%decode-utf8 bytes protocol-condition))))

(defun transport-write-content-length-message (process text &key deadline cancellation-token
                                                         (cancellation-predicate #'transport-cancellation-requested-p)
                                                         (timeout-condition 'transport-timeout)
                                                         (cancel-condition 'transport-cancelled)
                                                         (transport-condition 'transport-error))
  "Write a Content-Length framed message BODY to transport STREAM."
  (let* ((body (%string-to-octets text))
         (header (%string-to-octets
                  (format nil "Content-Length: ~D~C~C~C~C"
                          (length body) #\Return #\Newline #\Return #\Newline))))
    (transport-write-bytes process header
                           :deadline deadline
                           :cancellation-token cancellation-token
                           :cancellation-predicate cancellation-predicate
                           :timeout-condition timeout-condition
                           :cancel-condition cancel-condition
                           :transport-condition transport-condition)
    (transport-write-bytes process body
                           :deadline deadline
                           :cancellation-token cancellation-token
                           :cancellation-predicate cancellation-predicate
                           :timeout-condition timeout-condition
                           :cancel-condition cancel-condition
                           :transport-condition transport-condition)))
