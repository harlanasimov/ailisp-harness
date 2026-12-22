(in-package #:ailh-platform)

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

(defmethod platform-call-with-timeout ((platform native-platform) timeout function)
  (declare (ignore platform))
  (call-with-runtime-timeout timeout function))

(defclass native-lock (platform-lock)
  ((name :initarg :name :initform nil :reader %native-lock-name)
   (adapter :initarg :adapter :reader %native-lock-adapter)
   (mutex :initarg :mutex :reader %native-lock-mutex)))

(defmethod platform-make-lock ((platform native-platform) &key name)
  (declare (ignore platform))
  (let ((adapter (current-runtime-adapter)))
    (make-instance 'native-lock
                   :name name
                   :adapter adapter
                   :mutex (runtime-adapter-make-mutex
                           adapter (or name "platform-lock")))))

(defmethod call-with-platform-lock ((lock native-lock) function)
  (runtime-adapter-call-with-mutex
   (%native-lock-adapter lock) (%native-lock-mutex lock) function))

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
  ((adapter :initarg :adapter :reader %native-thread-adapter)
   (thread :initarg :thread :reader %native-thread-thread)))

(defmethod platform-spawn ((platform native-platform) function &key name)
  (declare (ignore platform))
  (unless (functionp function)
    (invalid-platform-argument (format nil "Worker function must be callable, got ~S." function)))
  (let ((adapter (current-runtime-adapter)))
    (make-instance 'native-thread
                   :adapter adapter
                   :thread (runtime-adapter-make-thread
                            adapter function (or name "platform-worker")))))

(defmethod platform-join ((platform native-platform) (thread native-thread) &key timeout)
  (declare (ignore platform))
  (runtime-adapter-join-thread
   (%native-thread-adapter thread) (%native-thread-thread thread) timeout))

(defmethod platform-thread-alive ((platform native-platform) (thread native-thread))
  (declare (ignore platform))
  (runtime-adapter-thread-alive-p
   (%native-thread-adapter thread) (%native-thread-thread thread)))

(defmethod platform-supports-threading-p ((platform native-platform))
  (declare (ignore platform))
  (runtime-threading-supported-p))

(defmethod platform-process-kill ((platform native-platform) pid signal)
  (declare (ignore platform))
  (unless (and (integerp pid) (plusp pid))
    (invalid-platform-argument (format nil "Process id must be a positive integer, got ~S." pid)))
  (runtime-adapter-kill-pid (current-runtime-adapter) pid signal))

(defmethod platform-process-alive-p ((platform native-platform) pid)
  (declare (ignore platform))
  (and (integerp pid)
       (plusp pid)
       (runtime-adapter-pid-alive-p (current-runtime-adapter) pid)))

(defmethod platform-sync-stream ((platform native-platform) stream)
  (declare (ignore platform))
  (runtime-adapter-sync-stream (current-runtime-adapter) stream))

(defmethod platform-sync-file ((platform native-platform) path)
  (declare (ignore platform))
  (runtime-adapter-sync-file (current-runtime-adapter) path))

(defmethod platform-sync-directory ((platform native-platform) path)
  (declare (ignore platform))
  (runtime-adapter-sync-directory (current-runtime-adapter) path))

(defmethod platform-make-private-directory ((platform native-platform) path)
  (declare (ignore platform))
  (runtime-adapter-make-private-directory (current-runtime-adapter) path))

(defmethod platform-set-private-file-mode ((platform native-platform) path)
  (declare (ignore platform))
  (runtime-adapter-set-private-file-mode (current-runtime-adapter) path))

(defmethod platform-remove-directory ((platform native-platform) path)
  (declare (ignore platform))
  (runtime-adapter-remove-directory (current-runtime-adapter) path))

(defmethod platform-file-kind ((platform native-platform) path)
  (declare (ignore platform))
  (runtime-adapter-file-kind (current-runtime-adapter) path))
