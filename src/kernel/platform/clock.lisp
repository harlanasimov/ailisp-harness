(in-package #:ailh-platform)

(defclass deadline ()
  ((clock :initarg :clock
          :reader deadline-clock)
   (expires-at :initarg :expires-at
               :reader deadline-expires-at))
  (:documentation "A point in time measured on a specific CLOCK."))

(defun make-deadline (seconds &optional (clock (platform-clock (current-platform))))
  "Create a deadline at EXPIRES-AT on CLOCK."
  (unless (and (realp seconds) (>= seconds 0))
    (invalid-platform-argument
     (format nil "Deadline seconds must be a non-negative real, got ~S." seconds)))
  (make-instance 'deadline
                 :clock clock
                 :expires-at (+ (clock-now clock) seconds)))

(defun make-platform-deadline (seconds &optional (platform (current-platform)))
  "Create a deadline SECONDS from now on PLATFORM's clock."
  (make-deadline seconds (platform-clock platform)))

(defun deadline-expired-p (deadline &optional (now nil now-supplied-p))
  "Return true when DEADLINE has expired at NOW or the deadline clock."
  (check-type deadline deadline)
  (let ((current (if now-supplied-p now (clock-now (deadline-clock deadline)))))
    (>= current (deadline-expires-at deadline))))

(defun deadline-remaining (deadline &optional (now nil now-supplied-p))
  "Return remaining seconds before DEADLINE, or NIL when unbounded."
  (check-type deadline deadline)
  (let ((current (if now-supplied-p now (clock-now (deadline-clock deadline)))))
    (max 0 (- (deadline-expires-at deadline) current))))

(defmethod initialize-instance :after ((platform platform) &key)
  (unless (typep (platform-clock platform) 'clock)
    (invalid-platform-argument
     (format nil "Platform requires a CLOCK, got ~S." (platform-clock platform)))))

(defun platform-now (&optional (platform (current-platform)))
  "Return the current monotonic time from the current platform."
  (clock-now (platform-clock platform)))

(defun platform-monotonic-seconds (&optional (platform (current-platform)))
  "Return monotonic seconds from the current platform."
  (platform-now platform))

(defun platform-universal-time (&optional (platform (current-platform)))
  "Return CL universal time from the current platform."
  (clock-wall-time (platform-clock platform)))

(defun platform-sleep (seconds &optional (platform (current-platform)))
  "Sleep SECONDS using the current platform."
  (unless (and (realp seconds) (>= seconds 0))
    (invalid-platform-argument
     (format nil "Sleep seconds must be a non-negative real, got ~S." seconds)))
  (clock-sleep (platform-clock platform) seconds)
  nil)

(defun call-with-platform-timeout (timeout function &optional (platform (current-platform)))
  "Call FUNCTION, enforcing TIMEOUT seconds when non-NIL on PLATFORM."
  (unless (or (null timeout) (and (realp timeout) (> timeout 0)))
    (invalid-platform-argument
     (format nil "Timeout must be NIL or a positive real, got ~S." timeout)))
  (check-type function function)
  (platform-call-with-timeout platform timeout function))
