(in-package #:lisp-harness.execution)

;;; Persistent terminal / PTY sessions

(defun terminal-pty-supported-p ()
  "Return true when the current SBCL host supports PTY child processes."
  #+(and sbcl (not win32)) t
  #-(and sbcl (not win32)) nil)

(defun %make-lock (name)
  (make-lock :name name))

(defmacro %with-terminal-lock ((lock) &body body)
  `(with-lock (,lock)
     ,@body))

(defun %terminal-tool-id (execution-context)
  (or (let ((definition (tool-execution-context-definition execution-context)))
        (and definition (tool-definition-id definition)))
      :terminal))

(defun %terminal-cancelled-p (execution-context)
  (let ((token (and execution-context
                    (tool-execution-context-cancellation-token execution-context))))
    (and token
         (handler-case
             (not (null (tool-cancellation-requested-p token)))
           (error () t)))))

(defun %utf8-char-width (character)
  (let ((code (char-code character)))
    (cond ((< code 128) 1)
          ((< code 2048) 2)
          ((< code 65536) 3)
          (t 4))))

(defclass <terminal-session> ()
  ((id :initarg :id :reader terminal-session-id)
   (mode :initarg :mode :reader terminal-session-mode)
   (shell :initarg :shell :reader terminal-session-shell)
   (working-directory :initarg :working-directory
                      :reader terminal-session-working-directory)
   (process :initarg :process :accessor %terminal-session-process)
   (input-stream :initarg :input-stream :accessor %terminal-session-input)
   (output-stream :initarg :output-stream :accessor %terminal-session-output)
   (reader-thread :initform nil :accessor %terminal-session-reader)
   (lock :initform (%make-lock "terminal-session")
         :reader %terminal-session-lock)
   (pending :initform (make-array 64 :element-type 'character
                                     :adjustable t :fill-pointer 0)
            :accessor %terminal-session-pending)
   (pending-bytes :initform 0 :accessor %terminal-session-pending-bytes)
   (pending-truncated :initform nil :accessor %terminal-session-pending-truncated)
   (total-bytes :initform 0 :accessor %terminal-session-total-bytes)
   (exited-p :initform nil :accessor %terminal-session-exited-p)
   (exit-code :initform nil :accessor %terminal-session-exit-code)
   (closed-p :initform nil :accessor %terminal-session-closed-p)
   (created-at :initarg :created-at :reader terminal-session-created-at))
  (:documentation "One live persistent shell session over PTY or pipes."))

(defun %terminal-session-alive-p (session)
  (let ((process (%terminal-session-process session)))
    #+sbcl
    (and process (not (%terminal-session-closed-p session))
         (sb-ext:process-alive-p process))
    #-sbcl
    (declare (ignore process))
    #-sbcl nil))

(defun %terminal-session-summary (session)
  (let ((alive (%terminal-session-alive-p session)))
    (list :session-id (terminal-session-id session)
          :mode (terminal-session-mode session)
          :shell (namestring (terminal-session-shell session))
          :working-directory (namestring
                              (uiop:ensure-directory-pathname
                               (terminal-session-working-directory session)))
          :alive-p alive
          :exit-code (or (%terminal-session-exit-code session) :null)
          :closed-p (%terminal-session-closed-p session)
          :created-at (terminal-session-created-at session)
          :received-bytes (%terminal-session-total-bytes session))))

(defun %terminal-append-output (session character max-buffer-bytes)
  (let ((width (%utf8-char-width character)))
    (%with-terminal-lock ((%terminal-session-lock session))
      (incf (%terminal-session-total-bytes session) width)
      (let ((pending (%terminal-session-pending session)))
        (loop while (> (+ (%terminal-session-pending-bytes session) width)
                       max-buffer-bytes)
              do (when (zerop (length pending))
                   (return))
                 (let ((removed (char pending 0)))
                   (decf (%terminal-session-pending-bytes session)
                         (%utf8-char-width removed))
                   (setf pending
                         (make-array (max 64 (1- (length pending)))
                                     :element-type 'character
                                     :adjustable t
                                     :fill-pointer (1- (length pending))
                                     :initial-contents
                                     (subseq pending 1)))
                   (setf (%terminal-session-pending session) pending
                         (%terminal-session-pending-truncated session) t)))
        (vector-push-extend character pending)
        (incf (%terminal-session-pending-bytes session) width)))))

(defun %terminal-drain-output (session)
  (%with-terminal-lock ((%terminal-session-lock session))
    (let ((truncated (%terminal-session-pending-truncated session))
          (pending (%terminal-session-pending session)))
      (let ((text (copy-seq pending)))
        (setf (fill-pointer pending) 0
              (%terminal-session-pending-bytes session) 0
              (%terminal-session-pending-truncated session) nil)
        (values text truncated)))))

(defun %terminal-start-reader (session max-buffer-bytes)
  (when (platform-threading-supported-p)
    (let ((stream (%terminal-session-output session)))
      (setf (%terminal-session-reader session)
            (spawn-thread
             (lambda ()
               (handler-case
                   (loop for character = (read-char stream nil nil)
                         while character
                         do (%terminal-append-output session character max-buffer-bytes))
                 (error () nil))
               (%with-terminal-lock ((%terminal-session-lock session))
                 (setf (%terminal-session-exited-p session) t)))
             :name (format nil "terminal-~A" (terminal-session-id session)))))))

(defun %terminal-close-process (session)
  #+sbcl
  (let ((process (%terminal-session-process session)))
    (when process
      (ignore-errors (terminate-tool-process process))
      (ignore-errors (sb-ext:process-close process))))
  #-sbcl
  (declare (ignore session))
  #-sbcl nil)

(defun %terminal-session-close (session)
  (unless (%terminal-session-closed-p session)
    (let ((input (%terminal-session-input session)))
      (when (and input (not (%terminal-session-exited-p session)))
        (ignore-errors
         (write-string "exit" input)
         (write-char #\Newline input)
         (finish-output input))))
    (platform-sleep 0.03)
    (setf (%terminal-session-closed-p session) t
          (%terminal-session-exited-p session) t)
    (%terminal-close-process session)
    (let ((reader (%terminal-session-reader session)))
      (when reader
        (ignore-errors (join-thread reader :timeout 0.5))))
    #+sbcl
    (let ((process (%terminal-session-process session)))
      (when process
        (ignore-errors (setf (%terminal-session-exit-code session)
                             (sb-ext:process-exit-code process))))))
  session)

(defclass <terminal-manager> ()
  ((config :initarg :config :reader terminal-manager-config)
   (shell :initarg :shell :initform nil :reader terminal-manager-shell)
   (sessions :initform (make-hash-table :test #'equal)
             :reader %terminal-manager-sessions)
   (order :initform '() :accessor %terminal-manager-order)
   (counter :initform 0 :accessor %terminal-manager-counter)
   (lock :initform (%make-lock "terminal-manager")
         :reader %terminal-manager-lock)
   (closed-p :initform nil :accessor %terminal-manager-closed-p))
  (:documentation "Runtime-owned registry of persistent terminal sessions."))

(defun make-terminal-manager (&key config shell-executable)
  "Create a <TERMINAL-MANAGER> for CONFIG and optional shell override."
  (let* ((effective-config (or config (make-terminal-config)))
         (shell (resolve-shell-executable
                 (or (terminal-config-shell effective-config)
                     shell-executable))))
    (check-type effective-config <terminal-config>)
    (make-instance '<terminal-manager>
                   :config effective-config
                   :shell shell)))

(defun %terminal-manager-find (manager session-id)
  (unless (and (stringp session-id) (plusp (length session-id)))
    (error 'terminal-error :reason "Terminal session id must be a non-empty string."))
  (or (gethash session-id (%terminal-manager-sessions manager))
      (error 'terminal-not-found :session-id session-id)))

(defun %resolve-terminal-mode (manager requested)
  (let ((mode (cond
                ((null requested) (terminal-config-default-mode
                                   (terminal-manager-config manager)))
                ((keywordp requested) requested)
                ((and (stringp requested) (plusp (length requested)))
                 (intern (string-upcase (substitute #\- #\_ requested)) :keyword))
                (t (error 'terminal-error
                          :reason (format nil "Invalid terminal mode ~S." requested))))))
    (unless (member mode '(:auto :pty :pipe) :test #'eq)
      (error 'terminal-error
             :reason (format nil "Terminal mode must be AUTO, PTY, or PIPE, got ~S."
                             requested)))
    (if (eq mode :auto)
        (if (terminal-pty-supported-p) :pty :pipe)
        mode)))

#+sbcl
(defun %terminal-spawn-process (execution-context manager mode directory)
  (let ((shell (terminal-manager-shell manager)))
    (unless shell
      (error 'terminal-unavailable :reason "No shell executable is available for terminals."))
    (let* ((prepared (prepare-tool-process execution-context
                                           (namestring shell) nil
                                           :directory directory))
           (program (getf prepared :program))
           (arguments (getf prepared :arguments))
           (environment (getf prepared :environment)))
      (handler-case
          (if (eq mode :pty)
              (let ((process (sb-ext:run-program program arguments
                                                 :wait nil :search nil :pty t
                                                 :directory (namestring directory)
                                                 :env environment
                                                 :external-format :utf-8)))
                (values process (sb-ext:process-pty process)
                              (sb-ext:process-pty process)))
              (let ((process (sb-ext:run-program program arguments
                                                 :wait nil :search nil
                                                 :input :stream :output :stream
                                                 :error :output
                                                 :directory (namestring directory)
                                                 :env environment
                                                 :external-format :utf-8)))
                (values process
                        (sb-ext:process-input process)
                        (sb-ext:process-output process))))
        (error (condition)
          (error 'terminal-error
                 :reason (format nil "Could not start terminal shell: ~A" condition)))))))

#-sbcl
(defun %terminal-spawn-process (execution-context manager mode directory)
  (declare (ignore execution-context manager mode directory))
  (error 'terminal-unavailable
         :reason "Persistent terminal sessions require SBCL on a POSIX host."))

(defun %terminal-manager-open-body (manager execution-context
                                     &key working-directory mode)
  "Open a persistent shell session and return its summary plist."
  (check-type manager <terminal-manager>)
  (check-type execution-context <tool-execution-context>)
  (unless (terminal-config-enabled-p (terminal-manager-config manager))
    (error 'terminal-error :reason "Persistent terminal tools are disabled by configuration."))
  (when (%terminal-manager-closed-p manager)
    (error 'terminal-error :reason "Terminal manager is closed."))
  (let ((effective-mode (%resolve-terminal-mode manager mode)))
    (when (and (eq effective-mode :pty) (not (terminal-pty-supported-p)))
      (error 'terminal-unavailable
             :reason "PTY terminal mode is not supported on this host."))
    (unless (and working-directory (pathnamep working-directory))
      (error 'terminal-error :reason "A working directory pathname is required."))
    (let ((true-directory
            (handler-case
                (let ((true (truename working-directory)))
                  (if (and true (null (pathname-name true)))
                      (uiop:ensure-directory-pathname true)
                      (error 'terminal-error
                             :reason (format nil "Terminal working directory is not a directory: ~A"
                                             working-directory))))
              (terminal-error (condition) (error condition))
              (error (condition)
                (error 'terminal-error
                       :reason (format nil "Invalid terminal working directory ~A: ~A"
                                       working-directory condition))))))
      (%with-terminal-lock ((%terminal-manager-lock manager))
        (when (>= (hash-table-count (%terminal-manager-sessions manager))
                  (terminal-config-max-sessions (terminal-manager-config manager)))
          (error 'terminal-limit-exceeded
                 :reason (format nil "Terminal session limit ~D reached."
                                 (terminal-config-max-sessions
                                  (terminal-manager-config manager)))))
        (incf (%terminal-manager-counter manager)))
      (let* ((id (format nil "term-~D" (%terminal-manager-counter manager)))
             (created-at (platform-universal-time))
             (session nil))
        (multiple-value-bind (process input-stream output-stream)
            (%terminal-spawn-process execution-context manager effective-mode
                                     true-directory)
          (setf session
                (make-instance '<terminal-session>
                               :id id
                               :mode effective-mode
                               :shell (terminal-manager-shell manager)
                               :working-directory true-directory
                               :process process
                               :input-stream input-stream
                               :output-stream output-stream
                               :created-at created-at))
          (when (%terminal-cancelled-p execution-context)
            (%terminal-session-close session)
            (error 'tool-execution-cancelled
                   :tool-id (%terminal-tool-id execution-context)
                   :reason "Terminal open was cancelled."))
          (%terminal-start-reader session
                                  (terminal-config-max-buffer-bytes
                                   (terminal-manager-config manager)))
          (platform-sleep 0.02)
          (when (eq effective-mode :pipe)
            (unless (%terminal-session-alive-p session)
              (let ((output (%terminal-drain-output session)))
                (%terminal-session-close session)
                (error 'terminal-error
                       :reason (format nil "Terminal shell exited during startup: ~A"
                                       output)))))
          (%with-terminal-lock ((%terminal-manager-lock manager))
            (when (%terminal-manager-closed-p manager)
              (%terminal-session-close session)
              (error 'terminal-error :reason "Terminal manager is closed."))
            (setf (gethash id (%terminal-manager-sessions manager)) session
                  (%terminal-manager-order manager)
                  (append (%terminal-manager-order manager) (list id))))
          (%terminal-session-summary session))))))

(defun %terminal-wait-ms (execution-context wait-ms)
  (let ((remaining (max 0 (or wait-ms 0))))
    (loop while (plusp remaining)
          do (when (%terminal-cancelled-p execution-context)
               (error 'tool-execution-cancelled
                      :tool-id (%terminal-tool-id execution-context)
                      :reason "Terminal wait was cancelled."))
             (let ((slice (min 20 remaining)))
               (platform-sleep (/ slice 1000.0))
               (decf remaining slice)))))

(defun %terminal-truncate-output (text max-bytes)
  (if (<= (loop for character across text sum (%utf8-char-width character))
          max-bytes)
      (values text nil)
      (values
       (with-output-to-string (output)
         (let ((used 0))
           (loop for character across text
                 for width = (%utf8-char-width character)
                 do (if (> (+ used width) max-bytes)
                        (return)
                        (progn
                          (write-char character output)
                          (incf used))))))
       t)))

(defun %terminal-bounded-output (manager session)
  (multiple-value-bind (output pending-truncated)
      (%terminal-drain-output session)
    (multiple-value-bind (bounded truncated)
        (%terminal-truncate-output
         output
         (terminal-config-max-output-bytes (terminal-manager-config manager)))
      (values bounded (or pending-truncated truncated)))))

(defun %terminal-manager-send-body (manager execution-context session-id input
                                     &key (newline t) (wait-ms 200))
  (check-type manager <terminal-manager>)
  (check-type execution-context <tool-execution-context>)
  (unless (stringp input)
    (error 'terminal-error :reason "Terminal input must be a string."))
  (when (position #\Null input)
    (error 'terminal-error :reason "Terminal input must not contain NUL characters."))
  (unless (and (integerp wait-ms) (<= 0 wait-ms) (<= wait-ms 60000))
    (error 'terminal-error
           :reason (format nil "Terminal wait-ms must be 0..60000, got ~S." wait-ms)))
  (let ((session (%terminal-manager-find manager session-id)))
    (when (%terminal-session-closed-p session)
      (error 'terminal-closed :reason (format nil "Terminal session ~A is closed." session-id)))
    (unless (%terminal-session-alive-p session)
      (error 'terminal-closed :reason (format nil "Terminal session ~A has exited." session-id)))
    (let ((stream (%terminal-session-input session)))
      (handler-case
          (progn
            (write-string input stream)
            (when (and newline
                       (or (zerop (length input))
                           (not (char= (char input (1- (length input))) #\Newline))))
              (write-char #\Newline stream))
            (finish-output stream))
        (error (condition)
          (error 'terminal-error
                 :reason (format nil "Could not write terminal input: ~A" condition)))))
    (%terminal-wait-ms execution-context wait-ms)
    (multiple-value-bind (output truncated)
        (%terminal-bounded-output manager session)
      (append (%terminal-session-summary session)
              (list :output output
                    :output-truncated-p truncated)))))

(defun %terminal-manager-read-body (manager execution-context session-id
                                     &key (wait-ms 0))
  (check-type manager <terminal-manager>)
  (check-type execution-context <tool-execution-context>)
  (unless (and (integerp wait-ms) (<= 0 wait-ms) (<= wait-ms 60000))
    (error 'terminal-error
           :reason (format nil "Terminal wait-ms must be 0..60000, got ~S." wait-ms)))
  (let ((session (%terminal-manager-find manager session-id)))
    (%terminal-wait-ms execution-context wait-ms)
    (multiple-value-bind (output truncated)
        (%terminal-bounded-output manager session)
      (append (%terminal-session-summary session)
              (list :output output
                    :output-truncated-p truncated)))))

(defun %terminal-manager-close-body (manager session-id)
  (check-type manager <terminal-manager>)
  (let ((session nil))
    (%with-terminal-lock ((%terminal-manager-lock manager))
      (setf session (%terminal-manager-find manager session-id))
      (remhash session-id (%terminal-manager-sessions manager))
      (setf (%terminal-manager-order manager)
            (remove session-id (%terminal-manager-order manager)
                    :test #'string=)))
    (%terminal-session-close session)
    (append (%terminal-session-summary session)
            (list :closed-p t))))

(defun terminal-manager-list (manager)
  (check-type manager <terminal-manager>)
  (%with-terminal-lock ((%terminal-manager-lock manager))
    (loop for id in (%terminal-manager-order manager)
          for session = (gethash id (%terminal-manager-sessions manager))
          when session collect (%terminal-session-summary session))))

(defun terminal-manager-summary (manager)
  (check-type manager <terminal-manager>)
  (list :config (terminal-config-effective-plist (terminal-manager-config manager))
        :shell (and (terminal-manager-shell manager)
                    (namestring (terminal-manager-shell manager)))
        :active-count (hash-table-count (%terminal-manager-sessions manager))
        :sessions (terminal-manager-list manager)
        :closed-p (%terminal-manager-closed-p manager)))

(defun terminal-manager-close-all (manager)
  "Close all live terminal sessions and mark MANAGER closed."
  (check-type manager <terminal-manager>)
  (let ((sessions '()))
    (%with-terminal-lock ((%terminal-manager-lock manager))
      (setf sessions
            (loop for id in (%terminal-manager-order manager)
                  for session = (gethash id (%terminal-manager-sessions manager))
                  when session collect session))
      (clrhash (%terminal-manager-sessions manager))
      (setf (%terminal-manager-order manager) '()
            (%terminal-manager-closed-p manager) t))
    (dolist (session sessions)
      (ignore-errors (%terminal-session-close session)))
    (length sessions)))


;;; Telemetry-instrumented terminal facade operations

(defun %terminal-telemetry-attributes (manager operation &key session-id mode)
  (append (list :execution.kind "terminal"
                :execution.operation operation
                :terminal.shell (and (terminal-manager-shell manager)
                                     (namestring (terminal-manager-shell manager))))
          (when session-id (list :terminal.session_id session-id))
          (when mode (list :terminal.mode (%execution-action-name mode)))))

(defun terminal-manager-open (manager execution-context
                              &key working-directory mode)
  (call-with-telemetry-span
   "execution.terminal.open" :execution
   (lambda ()
     (prog1 (%terminal-manager-open-body manager execution-context
                                          :working-directory working-directory
                                          :mode mode)
       (%execution-record-metric
        "execution.operations" (list :execution.kind "terminal"
                                     :execution.operation "open"))))
   :attributes (%terminal-telemetry-attributes manager "open" :mode mode)))

(defun terminal-manager-send (manager execution-context session-id input
                              &key (newline t) (wait-ms 200))
  (call-with-telemetry-span
   "execution.terminal.send" :execution
   (lambda ()
     (prog1 (%terminal-manager-send-body manager execution-context session-id
                                          input :newline newline
                                          :wait-ms wait-ms)
       (%execution-record-metric
        "execution.operations" (list :execution.kind "terminal"
                                     :execution.operation "send"))))
   :attributes (%terminal-telemetry-attributes manager "send"
                                               :session-id session-id)))

(defun terminal-manager-read (manager execution-context session-id
                              &key (wait-ms 0))
  (call-with-telemetry-span
   "execution.terminal.read" :execution
   (lambda ()
     (prog1 (%terminal-manager-read-body manager execution-context session-id
                                          :wait-ms wait-ms)
       (%execution-record-metric
        "execution.operations" (list :execution.kind "terminal"
                                     :execution.operation "read"))))
   :attributes (%terminal-telemetry-attributes manager "read"
                                               :session-id session-id)))

(defun terminal-manager-close (manager session-id)
  (call-with-telemetry-span
   "execution.terminal.close" :execution
   (lambda ()
     (prog1 (%terminal-manager-close-body manager session-id)
       (%execution-record-metric
        "execution.operations" (list :execution.kind "terminal"
                                     :execution.operation "close"))))
   :attributes (%terminal-telemetry-attributes manager "close"
                                               :session-id session-id)))
