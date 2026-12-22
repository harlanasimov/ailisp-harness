(in-package #:ailh-platform)

#+sbcl
(eval-when (:compile-toplevel :load-toplevel :execute)
  (require :sb-posix))

(defclass native-clock (clock) ()
  (:documentation "Platform clock backed by the native host clock."))

(defmethod clock-now ((clock native-clock))
  (declare (ignore clock))
  (/ (float (get-internal-real-time) 1.0d0)
     internal-time-units-per-second))

(defmethod clock-wall-time ((clock native-clock))
  (declare (ignore clock))
  (get-universal-time))

(defmethod clock-sleep ((clock native-clock) seconds)
  (declare (ignore clock))
  (sleep seconds))

(defclass native-platform (platform) ()
  (:documentation "Platform implementation backed by native host primitives."))

(defun make-native-clock ()
  "Create a native clock backed by the host implementation."
  (make-instance 'native-clock))

(defun make-native-platform ()
  "Create a native platform backed by the host implementation."
  (make-instance 'native-platform :clock (make-native-clock)))

(defparameter *native-platform* (make-native-platform)
  "Default native platform implementation.")

#+sbcl
(defmethod platform-call-with-timeout ((platform native-platform) timeout function)
  (if (null timeout)
      (funcall function)
      (handler-case
          (sb-ext:with-timeout timeout
            (funcall function))
        (sb-ext:timeout ()
          (error 'platform-timeout :timeout-seconds timeout)))))

#-sbcl
(defmethod platform-call-with-timeout ((platform native-platform) timeout function)
  (declare (ignore platform timeout))
  (funcall function))

(defclass native-lock (platform-lock)
  ((name :initarg :name :initform nil :reader %native-lock-name)
   #+sb-thread (mutex :initarg :mutex :reader %native-lock-mutex)))

#+sb-thread
(defmethod platform-make-lock ((platform native-platform) &key name)
  (declare (ignore platform))
  (make-instance 'native-lock
                 :name name
                 :mutex (sb-thread:make-mutex :name (or name "platform-lock"))))

#-sb-thread
(defmethod platform-make-lock ((platform native-platform) &key name)
  (declare (ignore platform))
  (make-instance 'native-lock :name name))

#+sb-thread
(defmethod call-with-platform-lock ((lock native-lock) function)
  (sb-thread:with-mutex ((%native-lock-mutex lock))
    (funcall function)))

#-sb-thread
(defmethod call-with-platform-lock ((lock native-lock) function)
  (declare (ignore lock))
  (funcall function))

(defclass native-atomic (platform-atomic)
  ((lock :initarg :lock :reader %native-atomic-lock)
   (value :initarg :value :accessor %native-atomic-value)))

(defmethod platform-make-atomic ((platform native-platform) &key initial-value)
  (make-instance 'native-atomic
                 :lock (platform-make-lock platform :name "platform-atomic")
                 :value initial-value))

(defmethod atomic-value ((atomic native-atomic))
  (call-with-platform-lock (%native-atomic-lock atomic)
    (lambda () (%native-atomic-value atomic))))

(defmethod (setf atomic-value) (value (atomic native-atomic))
  (call-with-platform-lock (%native-atomic-lock atomic)
    (lambda () (setf (%native-atomic-value atomic) value)))
  value)

(defmethod atomic-swap ((atomic native-atomic) new-value)
  (call-with-platform-lock (%native-atomic-lock atomic)
    (lambda ()
      (let ((previous (%native-atomic-value atomic)))
        (setf (%native-atomic-value atomic) new-value)
        previous))))

(defmethod atomic-compare-and-swap ((atomic native-atomic) expected new-value)
  (call-with-platform-lock (%native-atomic-lock atomic)
    (lambda ()
      (let ((previous (%native-atomic-value atomic)))
        (if (eql previous expected)
            (progn (setf (%native-atomic-value atomic) new-value)
                   (values previous t))
            (values previous nil))))))

(defclass native-thread (platform-thread)
  ((thread :initarg :thread :reader %native-thread-thread)))

#+sb-thread
(defmethod platform-spawn ((platform native-platform) function &key name)
  (unless (functionp function)
    (invalid-platform-argument (format nil "Worker function must be callable, got ~S." function)))
  (make-instance 'native-thread
                 :thread (sb-thread:make-thread function :name (or name "platform-worker"))))

#-sb-thread
(defmethod platform-spawn ((platform native-platform) function &key name)
  (declare (ignore platform))
  (let ((thread (make-instance 'native-thread)))
    (funcall function)
    thread))

#+sb-thread
(defmethod platform-join ((platform native-platform) (thread native-thread) &key timeout)
  (declare (ignore platform))
  (let ((raw (%native-thread-thread thread)))
    (if timeout
        (handler-case
            (sb-ext:with-timeout timeout
              (sb-thread:join-thread raw))
          (sb-ext:timeout ()
            (error 'platform-timeout :timeout-seconds timeout)))
        (sb-thread:join-thread raw))))

#-sb-thread
(defmethod platform-join ((platform native-platform) (thread native-thread) &key timeout)
  (declare (ignore platform thread timeout))
  nil)

#+sb-thread
(defmethod platform-thread-alive ((platform native-platform) (thread native-thread))
  (declare (ignore platform))
  (sb-thread:thread-alive-p (%native-thread-thread thread)))

#-sb-thread
(defmethod platform-thread-alive ((platform native-platform) (thread native-thread))
  (declare (ignore platform thread))
  nil)

(defmethod platform-supports-threading-p ((platform native-platform))
  #+sb-thread t
  #-sb-thread nil)

#+sbcl
(defun %signal-number (signal)
  (case signal
    (:term sb-posix:sigterm)
    (:kill sb-posix:sigkill)
    (:int sb-posix:sigint)
    (otherwise
     (invalid-platform-argument
      (format nil "Unsupported process signal ~S." signal)))))

#+sbcl
(defmethod platform-process-kill ((platform native-platform) pid signal)
  (declare (ignore platform))
  (unless (and (integerp pid) (plusp pid))
    (invalid-platform-argument (format nil "Process id must be a positive integer, got ~S." pid)))
  (handler-case
      (progn
        (sb-posix:kill pid (%signal-number signal))
        t)
    (sb-posix:syscall-error () nil)))

#-sbcl
(defmethod platform-process-kill ((platform native-platform) pid signal)
  (declare (ignore platform pid signal))
  (error 'platform-unavailable
         :operation :process-kill
         :reason "Process signaling requires SBCL POSIX bindings."))

#+sbcl
(defmethod platform-process-alive-p ((platform native-platform) pid)
  (declare (ignore platform))
  (and (integerp pid)
       (plusp pid)
       (handler-case
           (progn (sb-posix:kill pid 0) t)
         (sb-posix:syscall-error () nil))))

#-sbcl
(defmethod platform-process-alive-p ((platform native-platform) pid)
  (declare (ignore platform pid))
  nil)

#+sbcl
(defmethod platform-sync-stream ((platform native-platform) stream)
  (declare (ignore platform))
  (finish-output stream)
  (sb-posix:fsync (sb-sys:fd-stream-fd stream)))

#-sbcl
(defmethod platform-sync-stream ((platform native-platform) stream)
  (declare (ignore platform))
  (finish-output stream))

#+sbcl
(defmethod platform-sync-file ((platform native-platform) path)
  (declare (ignore platform))
  (let ((fd (sb-posix:open (namestring path) sb-posix:o-rdonly)))
    (unwind-protect
         (sb-posix:fsync fd)
      (sb-posix:close fd))))

#-sbcl
(defmethod platform-sync-file ((platform native-platform) path)
  (declare (ignore platform path))
  (error 'platform-unavailable :operation :sync-file
         :reason "File syncing requires SBCL POSIX bindings."))

#+sbcl
(defmethod platform-sync-directory ((platform native-platform) path)
  (declare (ignore platform))
  (let ((fd (sb-posix:open (namestring path) sb-posix:o-rdonly)))
    (unwind-protect
         (sb-posix:fsync fd)
      (sb-posix:close fd))))

#-sbcl
(defmethod platform-sync-directory ((platform native-platform) path)
  (declare (ignore platform path))
  (error 'platform-unavailable :operation :sync-directory
         :reason "Directory syncing requires SBCL POSIX bindings."))

#+sbcl
(defmethod platform-make-private-directory ((platform native-platform) path)
  (declare (ignore platform))
  (sb-posix:mkdir (namestring path) #o700))

#-sbcl
(defmethod platform-make-private-directory ((platform native-platform) path)
  (declare (ignore platform path))
  (error 'platform-unavailable :operation :make-private-directory
         :reason "Private directory creation requires SBCL POSIX bindings."))

#+sbcl
(defmethod platform-set-private-file-mode ((platform native-platform) path)
  (declare (ignore platform))
  (sb-posix:chmod (namestring path) #o600))

#-sbcl
(defmethod platform-set-private-file-mode ((platform native-platform) path)
  (declare (ignore platform path))
  (error 'platform-unavailable :operation :set-private-file-mode
         :reason "File mode changes require SBCL POSIX bindings."))

#+sbcl
(defmethod platform-remove-directory ((platform native-platform) path)
  (declare (ignore platform))
  (sb-posix:rmdir (namestring path)))

#-sbcl
(defmethod platform-remove-directory ((platform native-platform) path)
  (declare (ignore platform path))
  (error 'platform-unavailable :operation :remove-directory
         :reason "Directory removal requires SBCL POSIX bindings."))

#+sbcl
(defmethod platform-file-kind ((platform native-platform) path)
  (declare (ignore platform))
  (handler-case
      (let ((mode (sb-posix:stat-mode (sb-posix:lstat path))))
        (cond
          ((sb-posix:s-isdir mode) :directory)
          ((sb-posix:s-islnk mode) :symlink)
          ((sb-posix:s-isreg mode) :regular)
          (t :other)))
    (sb-posix:syscall-error () nil)))

#-sbcl
(defmethod platform-file-kind ((platform native-platform) path)
  (declare (ignore platform path))
  nil)
