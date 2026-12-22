(in-package #:ailh-platform)

#+sbcl
(eval-when (:compile-toplevel :load-toplevel :execute)
  (require :sb-posix))

(defclass native-runtime-adapter (runtime-adapter)
  ()
  (:documentation "Native SBCL-backed host runtime adapter."))

(defun make-native-runtime-adapter ()
  "Create a native host runtime adapter."
  (make-instance 'native-runtime-adapter))

(defparameter *native-runtime-adapter* (make-native-runtime-adapter)
  "Shared native host runtime adapter instance.")

(setf *runtime-adapter* *native-runtime-adapter*)

#+sbcl
(defun %native-signal-number (signal)
  (case signal
    (:term sb-posix:sigterm)
    (:kill sb-posix:sigkill)
    (:int sb-posix:sigint)
    (otherwise
     (invalid-platform-argument
      (format nil "Unsupported process signal ~S." signal)))))

#+sbcl
(defun %native-interrupt-number (signal)
  (case signal
    (:sigint sb-unix:sigint)
    (otherwise
     (invalid-platform-argument
      (format nil "Unsupported interrupt signal ~S." signal)))))

#+sbcl
(defun %native-run-program-options (options)
  (let ((result (list :wait (getf options :wait)
                      :search (getf options :search))))
    (dolist (key '(:input :output :error :directory :environment :pty :external-format))
      (let ((value (getf options key))
            (sb-key (case key
                      (:environment :env)
                      (otherwise key))))
        (when value
          (setf result (append result (list sb-key value))))))
    result))

(defmethod runtime-adapter-implementation-name ((adapter native-runtime-adapter))
  (declare (ignore adapter))
  #+sbcl :sbcl
  #-sbcl :portable)

(defmethod runtime-adapter-threading-supported-p ((adapter native-runtime-adapter))
  (declare (ignore adapter))
  #+sb-thread t
  #-sb-thread nil)

(defmethod runtime-adapter-program-supported-p ((adapter native-runtime-adapter))
  (declare (ignore adapter))
  #+sbcl t
  #-sbcl nil)

(defmethod runtime-adapter-call-with-timeout ((adapter native-runtime-adapter)
                                              timeout function)
  (declare (ignore adapter))
  #+sbcl
  (if (null timeout)
      (funcall function)
      (handler-case
          (sb-ext:with-timeout timeout
            (funcall function))
        (sb-ext:timeout ()
          (error 'platform-timeout :timeout-seconds timeout))))
  #-sbcl
  (declare (ignore timeout))
  #-sbcl (funcall function))

(defmethod runtime-adapter-string-to-octets ((adapter native-runtime-adapter) string)
  (declare (ignore adapter))
  #+sbcl
  (sb-ext:string-to-octets string :external-format :utf-8)
  #-sbcl
  (map '(vector (unsigned-byte 8)) #'char-code string))

(defmethod runtime-adapter-octets-to-string ((adapter native-runtime-adapter) octets)
  (declare (ignore adapter))
  #+sbcl
  (sb-ext:octets-to-string octets :external-format :utf-8)
  #-sbcl
  (map 'string #'code-char octets))

(defmethod runtime-adapter-getenv ((adapter native-runtime-adapter) name)
  (declare (ignore adapter))
  #+sbcl
  (sb-ext:posix-getenv name)
  #-sbcl
  (let ((function (find-symbol "GETENV" "UIOP")))
    (and function (funcall function name))))

(defmethod runtime-adapter-finite-float-p ((adapter native-runtime-adapter) value)
  (declare (ignore adapter))
  #+sbcl
  (not (or (sb-ext:float-nan-p value)
           (sb-ext:float-infinity-p value)))
  #-sbcl
  (declare (ignore value))
  #-sbcl t)

(defmethod runtime-adapter-command-line-arguments ((adapter native-runtime-adapter))
  (declare (ignore adapter))
  #+sbcl
  (copy-list sb-ext:*posix-argv*)
  #-sbcl
  (let ((function (find-symbol "COMMAND-LINE-ARGUMENTS" "UIOP")))
    (and function (copy-list (funcall function)))))

(defmethod runtime-adapter-runtime-pathname ((adapter native-runtime-adapter))
  (declare (ignore adapter))
  #+sbcl sb-ext:*runtime-pathname*
  #-sbcl nil)

(defmethod runtime-adapter-core-pathname ((adapter native-runtime-adapter))
  (declare (ignore adapter))
  #+sbcl sb-ext:*core-pathname*
  #-sbcl nil)

(defmethod runtime-adapter-make-mutex ((adapter native-runtime-adapter) name)
  (declare (ignore adapter))
  #+sb-thread
  (sb-thread:make-mutex :name (or name "runtime-mutex"))
  #-sb-thread
  (declare (ignore name))
  #-sb-thread nil)

(defmethod runtime-adapter-call-with-mutex ((adapter native-runtime-adapter)
                                            mutex function)
  (declare (ignore adapter))
  #+sb-thread
  (if mutex
      (sb-thread:with-mutex (mutex)
        (funcall function))
      (funcall function))
  #-sb-thread
  (declare (ignore mutex))
  #-sb-thread (funcall function))

(defmethod runtime-adapter-make-thread ((adapter native-runtime-adapter)
                                        function name)
  (declare (ignore adapter))
  #+sb-thread
  (sb-thread:make-thread function :name (or name "runtime-worker"))
  #-sb-thread
  (declare (ignore name))
  #-sb-thread
  (progn
    (funcall function)
    :synchronous-thread))

(defmethod runtime-adapter-join-thread ((adapter native-runtime-adapter)
                                        thread timeout)
  (declare (ignore adapter))
  #+sb-thread
  (if timeout
      (handler-case
          (sb-ext:with-timeout timeout
            (sb-thread:join-thread thread))
        (sb-ext:timeout ()
          (error 'platform-timeout :timeout-seconds timeout)))
      (sb-thread:join-thread thread))
  #-sb-thread
  (declare (ignore thread timeout))
  #-sb-thread nil)

(defmethod runtime-adapter-thread-alive-p ((adapter native-runtime-adapter) thread)
  (declare (ignore adapter))
  #+sb-thread
  (sb-thread:thread-alive-p thread)
  #-sb-thread
  (declare (ignore thread))
  #-sb-thread nil)

(defmethod runtime-adapter-run-program ((adapter native-runtime-adapter)
                                        program arguments options)
  (declare (ignore adapter))
  #+sbcl
  (apply #'sb-ext:run-program program arguments
         (%native-run-program-options options))
  #-sbcl
  (declare (ignore program arguments options))
  #-sbcl
  (error 'platform-unavailable
         :operation :run-program
         :reason "External programs require SBCL on a POSIX host."))

(defmethod runtime-adapter-process-alive-p ((adapter native-runtime-adapter) process)
  (declare (ignore adapter))
  #+sbcl
  (sb-ext:process-alive-p process)
  #-sbcl
  (declare (ignore process))
  #-sbcl nil)

(defmethod runtime-adapter-process-pid ((adapter native-runtime-adapter) process)
  (declare (ignore adapter))
  #+sbcl
  (sb-ext:process-pid process)
  #-sbcl
  (declare (ignore process))
  #-sbcl nil)

(defmethod runtime-adapter-process-exit-code ((adapter native-runtime-adapter) process)
  (declare (ignore adapter))
  #+sbcl
  (sb-ext:process-exit-code process)
  #-sbcl
  (declare (ignore process))
  #-sbcl nil)

(defmethod runtime-adapter-process-kill ((adapter native-runtime-adapter)
                                         process signal)
  (declare (ignore adapter))
  #+sbcl
  (sb-ext:process-kill process (%native-signal-number signal))
  #-sbcl
  (declare (ignore process signal))
  #-sbcl nil)

(defmethod runtime-adapter-process-wait ((adapter native-runtime-adapter)
                                         process timeout)
  (declare (ignore adapter))
  #+sbcl
  (sb-ext:process-wait process timeout)
  #-sbcl
  (declare (ignore process timeout))
  #-sbcl nil)

(defmethod runtime-adapter-process-close ((adapter native-runtime-adapter) process)
  (declare (ignore adapter))
  #+sbcl
  (sb-ext:process-close process)
  #-sbcl
  (declare (ignore process))
  #-sbcl nil)

(defmethod runtime-adapter-process-input ((adapter native-runtime-adapter) process)
  (declare (ignore adapter))
  #+sbcl
  (sb-ext:process-input process)
  #-sbcl
  (declare (ignore process))
  #-sbcl nil)

(defmethod runtime-adapter-process-output ((adapter native-runtime-adapter) process)
  (declare (ignore adapter))
  #+sbcl
  (sb-ext:process-output process)
  #-sbcl
  (declare (ignore process))
  #-sbcl nil)

(defmethod runtime-adapter-process-pty ((adapter native-runtime-adapter) process)
  (declare (ignore adapter))
  #+sbcl
  (sb-ext:process-pty process)
  #-sbcl
  (declare (ignore process))
  #-sbcl nil)

(defmethod runtime-adapter-kill-pid ((adapter native-runtime-adapter) pid signal)
  (declare (ignore adapter))
  #+sbcl
  (handler-case
      (progn
        (sb-posix:kill pid (%native-signal-number signal))
        t)
    (sb-posix:syscall-error () nil))
  #-sbcl
  (declare (ignore pid signal))
  #-sbcl
  (error 'platform-unavailable
         :operation :process-kill
         :reason "Process signaling requires SBCL POSIX bindings."))

(defmethod runtime-adapter-pid-alive-p ((adapter native-runtime-adapter) pid)
  (declare (ignore adapter))
  #+sbcl
  (handler-case
      (progn (sb-posix:kill pid 0) t)
    (sb-posix:syscall-error () nil))
  #-sbcl
  (declare (ignore pid))
  #-sbcl nil)

(defmethod runtime-adapter-stream-file-descriptor ((adapter native-runtime-adapter)
                                                   stream)
  (declare (ignore adapter))
  #+sbcl
  (handler-case
      (sb-sys:fd-stream-fd stream)
    (error () nil))
  #-sbcl
  (declare (ignore stream))
  #-sbcl nil)

(defmethod runtime-adapter-wait-until-fd-usable ((adapter native-runtime-adapter)
                                                 fd direction timeout)
  (declare (ignore adapter))
  #+sbcl
  (handler-case
      (and (sb-sys:wait-until-fd-usable fd direction timeout) t)
    (error () nil))
  #-sbcl
  (declare (ignore fd direction timeout))
  #-sbcl nil)

(defmethod runtime-adapter-sync-stream ((adapter native-runtime-adapter) stream)
  (declare (ignore adapter))
  #+sbcl
  (progn
    (finish-output stream)
    (sb-posix:fsync (sb-sys:fd-stream-fd stream)))
  #-sbcl
  (finish-output stream))

#+sbcl
(defun %native-sync-path (path)
  (let ((fd (sb-posix:open (namestring path) sb-posix:o-rdonly)))
    (unwind-protect
         (sb-posix:fsync fd)
      (sb-posix:close fd))))

(defmethod runtime-adapter-sync-file ((adapter native-runtime-adapter) path)
  (declare (ignore adapter))
  #+sbcl
  (%native-sync-path path)
  #-sbcl
  (declare (ignore path))
  #-sbcl
  (error 'platform-unavailable :operation :sync-file
         :reason "File syncing requires SBCL POSIX bindings."))

(defmethod runtime-adapter-sync-directory ((adapter native-runtime-adapter) path)
  (declare (ignore adapter))
  #+sbcl
  (%native-sync-path path)
  #-sbcl
  (declare (ignore path))
  #-sbcl
  (error 'platform-unavailable :operation :sync-directory
         :reason "Directory syncing requires SBCL POSIX bindings."))

(defmethod runtime-adapter-make-private-directory ((adapter native-runtime-adapter)
                                                   path)
  (declare (ignore adapter))
  #+sbcl
  (sb-posix:mkdir (namestring path) #o700)
  #-sbcl
  (declare (ignore path))
  #-sbcl
  (error 'platform-unavailable :operation :make-private-directory
         :reason "Private directory creation requires SBCL POSIX bindings."))

(defmethod runtime-adapter-set-private-file-mode ((adapter native-runtime-adapter)
                                                  path)
  (declare (ignore adapter))
  #+sbcl
  (sb-posix:chmod (namestring path) #o600)
  #-sbcl
  (declare (ignore path))
  #-sbcl
  (error 'platform-unavailable :operation :set-private-file-mode
         :reason "File mode changes require SBCL POSIX bindings."))

(defmethod runtime-adapter-remove-directory ((adapter native-runtime-adapter) path)
  (declare (ignore adapter))
  #+sbcl
  (sb-posix:rmdir (namestring path))
  #-sbcl
  (declare (ignore path))
  #-sbcl
  (error 'platform-unavailable :operation :remove-directory
         :reason "Directory removal requires SBCL POSIX bindings."))

(defmethod runtime-adapter-file-kind ((adapter native-runtime-adapter) path)
  (declare (ignore adapter))
  #+sbcl
  (handler-case
      (let ((mode (sb-posix:stat-mode (sb-posix:lstat (namestring path)))))
        (cond
          ((sb-posix:s-isdir mode) :directory)
          ((sb-posix:s-islnk mode) :symlink)
          ((sb-posix:s-isreg mode) :regular)
          (t :other)))
    (sb-posix:syscall-error () nil))
  #-sbcl
  (declare (ignore path))
  #-sbcl nil)

(defmethod runtime-adapter-call-with-interrupt-handler ((adapter native-runtime-adapter)
                                                        signal handler function)
  (declare (ignore adapter))
  #+sbcl
  (if (null signal)
      (funcall function)
      (let ((installed-p nil)
            (signal-number (%native-interrupt-number signal)))
        (unwind-protect
             (progn
               (handler-case
                   (progn
                     (sb-sys:enable-interrupt signal-number handler)
                     (setf installed-p t))
                 (error () nil))
               (funcall function))
          (when installed-p
            ;; Restoring the default handler must not mask the original condition.
            (handler-case
                (sb-sys:enable-interrupt signal-number :default)
              (error () nil))))))
  #-sbcl
  (declare (ignore signal handler))
  #-sbcl (funcall function))

#+sbcl
(defmethod runtime-adapter-save-image ((adapter native-runtime-adapter) path options)
  (declare (ignore adapter))
  (let ((arguments nil))
    (when (getf options :toplevel)
      (setf arguments (append arguments (list :toplevel (getf options :toplevel)))))
    (when (getf options :executable)
      (setf arguments (append arguments (list :executable t))))
    (when (getf options :purify)
      (setf arguments (append arguments (list :purify t))))
    (apply #'sb-ext:save-lisp-and-die path arguments)))

#-sbcl
(defmethod runtime-adapter-save-image ((adapter native-runtime-adapter) path options)
  (declare (ignore adapter path options))
  (error 'platform-unavailable
         :operation :save-image
         :reason "Saving executable images requires SBCL."))
