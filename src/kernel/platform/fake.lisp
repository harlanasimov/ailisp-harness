(in-package #:ailh-platform)

(defclass fake-clock (clock)
  ((now :initarg :now
        :initform 0.0d0
        :accessor %fake-clock-now)
   (universal-time :initarg :universal-time
                   :initform 0
                   :accessor %fake-clock-universal-time)
   (sleeps :initform '()
           :accessor %fake-clock-sleeps))
  (:documentation "Deterministic clock implementation with controllable time and sleep records."))

(defun make-fake-clock (&key (now 0.0d0) (universal-time 0))
  "Create a deterministic fake clock initialized to NOW."
  (unless (and (realp now) (>= now 0))
    (invalid-platform-argument (format nil "Fake clock time must be non-negative, got ~S." now)))
  (unless (and (integerp universal-time) (>= universal-time 0))
    (invalid-platform-argument
     (format nil "Fake clock universal time must be non-negative, got ~S." universal-time)))
  (make-instance 'fake-clock :now (float now 1.0d0) :universal-time universal-time))

(defmethod clock-now ((clock fake-clock))
  (%fake-clock-now clock))

(defmethod clock-wall-time ((clock fake-clock))
  (%fake-clock-universal-time clock))

(defmethod clock-sleep ((clock fake-clock) seconds)
  (incf (%fake-clock-now clock) (float seconds 1.0d0))
  (incf (%fake-clock-universal-time clock) (round seconds))
  (push seconds (%fake-clock-sleeps clock))
  nil)

(defun fake-clock-advance (clock seconds)
  "Advance fake CLOCK by SECONDS."
  (check-type clock fake-clock)
  (unless (and (realp seconds) (>= seconds 0))
    (invalid-platform-argument
     (format nil "Clock advance must be a non-negative real, got ~S." seconds)))
  (incf (%fake-clock-now clock) (float seconds 1.0d0))
  (incf (%fake-clock-universal-time clock) (round seconds))
  (%fake-clock-now clock))

(defun fake-clock-now (clock)
  "Return the current monotonic time of fake CLOCK."
  (check-type clock fake-clock)
  (%fake-clock-now clock))

(defun fake-clock-sleeps (clock)
  "Return the recorded sleep requests for fake CLOCK."
  (check-type clock fake-clock)
  (reverse (copy-list (%fake-clock-sleeps clock))))

(defclass fake-platform (platform)
  ((spawn-count :initform 0 :accessor %fake-platform-spawn-count)
   (timeout-function :initarg :timeout-function
                     :initform nil
                     :accessor fake-platform-timeout-function))
  (:documentation "Deterministic fake platform implementation for offline tests."))

(defun make-fake-platform (&key (now 0.0d0) (universal-time 0) timeout-function)
  "Create a deterministic fake platform with injectable behavior."
  (make-instance 'fake-platform
                 :clock (make-fake-clock :now now :universal-time universal-time)
                 :timeout-function timeout-function))

(defun fake-platform-spawn-count (platform)
  "Return the number of workers spawned by fake PLATFORM."
  (check-type platform fake-platform)
  (%fake-platform-spawn-count platform))

(defmethod platform-call-with-timeout ((platform fake-platform) timeout function)
  (let ((handler (fake-platform-timeout-function platform)))
    (if (and timeout handler)
        (funcall handler timeout function)
        (funcall function))))

(defclass fake-lock (platform-lock)
  ((name :initarg :name :initform nil :reader %fake-lock-name)
   (acquisitions :initform 0 :accessor %fake-lock-acquisitions)))

(defmethod platform-make-lock ((platform fake-platform) &key name)
  (declare (ignore platform))
  (make-instance 'fake-lock :name name))

(defmethod call-with-platform-lock ((lock fake-lock) function)
  (incf (%fake-lock-acquisitions lock))
  (funcall function))

(defclass fake-atomic (platform-atomic)
  ((value :initarg :value :accessor %fake-atomic-value)))

(defmethod platform-make-atomic ((platform fake-platform) &key initial-value)
  (declare (ignore platform))
  (make-instance 'fake-atomic :value initial-value))

(defmethod atomic-value ((atomic fake-atomic))
  (%fake-atomic-value atomic))

(defmethod (setf atomic-value) (value (atomic fake-atomic))
  (setf (%fake-atomic-value atomic) value))

(defmethod atomic-swap ((atomic fake-atomic) new-value)
  (let ((previous (%fake-atomic-value atomic)))
    (setf (%fake-atomic-value atomic) new-value)
    previous))

(defmethod atomic-compare-and-swap ((atomic fake-atomic) expected new-value)
  (let ((previous (%fake-atomic-value atomic)))
    (if (eql previous expected)
        (progn (setf (%fake-atomic-value atomic) new-value)
               (values previous t))
        (values previous nil))))

(defclass fake-thread (platform-thread)
  ((result :initarg :result :initform nil :reader %fake-thread-result)
   (error :initarg :error :initform nil :reader %fake-thread-error)))

(defmethod platform-spawn ((platform fake-platform) function &key name)
  (declare (ignore name))
  (unless (functionp function)
    (invalid-platform-argument (format nil "Worker function must be callable, got ~S." function)))
  (incf (%fake-platform-spawn-count platform))
  (let ((result nil)
        (error nil))
    (handler-case
        (setf result (funcall function))
      (error (condition)
        (setf error condition)))
    (make-instance 'fake-thread :result result :error error)))

(defmethod platform-join ((platform fake-platform) (thread fake-thread) &key timeout)
  (declare (ignore platform timeout))
  (let ((error (%fake-thread-error thread)))
    (if error
        (error error)
        (%fake-thread-result thread))))

(defmethod platform-thread-alive ((platform fake-platform) (thread fake-thread))
  (declare (ignore platform thread))
  nil)

(defmethod platform-supports-threading-p ((platform fake-platform))
  (declare (ignore platform))
  nil)

(defmethod platform-process-kill ((platform fake-platform) pid signal)
  (declare (ignore platform pid signal))
  (error 'platform-unavailable
         :operation :process-kill
         :reason "Fake platform does not execute process signals."))

(defmethod platform-process-alive-p ((platform fake-platform) pid)
  (declare (ignore platform pid))
  nil)

(defmethod platform-sync-stream ((platform fake-platform) stream)
  (declare (ignore platform))
  (finish-output stream))

(defmethod platform-sync-file ((platform fake-platform) path)
  (declare (ignore platform))
  (platform-sync-file *native-platform* path))

(defmethod platform-sync-directory ((platform fake-platform) path)
  (declare (ignore platform))
  (platform-sync-directory *native-platform* path))

(defmethod platform-make-private-directory ((platform fake-platform) path)
  (declare (ignore platform))
  (platform-make-private-directory *native-platform* path))

(defmethod platform-set-private-file-mode ((platform fake-platform) path)
  (declare (ignore platform))
  (platform-set-private-file-mode *native-platform* path))

(defmethod platform-remove-directory ((platform fake-platform) path)
  (declare (ignore platform))
  (platform-remove-directory *native-platform* path))

(defmethod platform-file-kind ((platform fake-platform) path)
  (declare (ignore platform))
  (platform-file-kind *native-platform* path))
