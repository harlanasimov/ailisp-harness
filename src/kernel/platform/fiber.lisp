(in-package #:ailh-platform)

(defclass platform-fiber ()
  ((id :initarg :id
       :reader platform-fiber-id)
   (name :initarg :name
         :initform nil
         :reader platform-fiber-name)
   (platform :initarg :platform
             :reader platform-fiber-platform)
   (function :initarg :function
             :reader %platform-fiber-function)
   (cancellation-token :initarg :cancellation-token
                       :reader platform-fiber-cancellation-token)
   (scheduler :initarg :scheduler
              :reader platform-fiber-scheduler)
   (metadata :initarg :metadata
             :initform nil
             :reader platform-fiber-metadata)
   (on-complete :initarg :on-complete
                :initform nil
                :reader %platform-fiber-on-complete)
   (lock :initarg :lock
         :reader %platform-fiber-lock)
   (status :initform :created
           :accessor %platform-fiber-status-slot)
   (result :initform nil
           :accessor %platform-fiber-result-slot)
   (error :initform nil
           :accessor %platform-fiber-error-slot)
   (task :initform nil
         :accessor %platform-fiber-task))
  (:documentation "Platform-level execution handle backing a kernel Fiber.

The platform implementation owns scheduling and cancellation mechanics; the
kernel owns Context, Scope, supervision, and lifecycle policy."))

(defun make-platform-fiber (platform function
                            &key id name cancellation-token metadata on-complete)
  "Create a platform fiber for FUNCTION on PLATFORM.

The fiber uses PLATFORM's scheduler and CANCELLATION-TOKEN. Starting the fiber
submits one scheduler task; fake platforms execute synchronously, native
platforms use workers."
  (check-type platform platform)
  (unless (functionp function)
    (invalid-platform-argument
     (format nil "Fiber function must be callable, got ~S." function)))
  (check-type cancellation-token (or null cancellation-token))
  (check-type on-complete (or null function))
  (let ((token (or cancellation-token
                   (make-cancellation-token :platform platform))))
    (make-instance 'platform-fiber
                   :id (or id (format nil "platform-fiber-~D" (get-universal-time)))
                   :name name
                   :platform platform
                   :function function
                   :cancellation-token token
                   :metadata metadata
                   :on-complete on-complete
                   :scheduler (make-platform-scheduler platform :name (or name "platform-fiber"))
                   :lock (platform-make-lock platform :name "platform-fiber"))))

(defun platform-fiber-status (fiber)
  "Return FIBER's execution status keyword."
  (check-type fiber platform-fiber)
  (call-with-platform-lock (%platform-fiber-lock fiber)
    (lambda () (%platform-fiber-status-slot fiber))))

(defun platform-fiber-cancelled-p (fiber)
  "Return true when FIBER has been cancelled or observed cancellation."
  (check-type fiber platform-fiber)
  (or (cancellation-token-cancelled-p
       (platform-fiber-cancellation-token fiber))
      (eq (platform-fiber-status fiber) :cancelled)))

(defun platform-fiber-result (fiber)
  "Return FIBER's result value, or NIL."
  (check-type fiber platform-fiber)
  (call-with-platform-lock (%platform-fiber-lock fiber)
    (lambda () (%platform-fiber-result-slot fiber))))

(defun platform-fiber-error (fiber)
  "Return FIBER's execution condition, or NIL."
  (check-type fiber platform-fiber)
  (call-with-platform-lock (%platform-fiber-lock fiber)
    (lambda () (%platform-fiber-error-slot fiber))))

(defun %platform-fiber-finish (fiber status result error)
  (call-with-platform-lock (%platform-fiber-lock fiber)
    (lambda ()
      (setf (%platform-fiber-status-slot fiber) status
            (%platform-fiber-result-slot fiber) result
            (%platform-fiber-error-slot fiber) error)))
  (let ((callback (%platform-fiber-on-complete fiber)))
    (when callback
      (handler-case
          (funcall callback fiber status result error)
        (error () nil))))
  fiber)

(defun %platform-fiber-task-function (fiber)
  (lambda ()
    (let ((token (platform-fiber-cancellation-token fiber))
          (result nil)
          (condition nil))
      (handler-case
          (if (cancellation-token-cancelled-p token)
              (setf condition
                    (make-condition 'platform-cancelled
                                    :token token
                                    :cancellation-reason
                                    (or (cancellation-token-reason token)
                                        "Fiber was cancelled.")))
              (setf result (funcall (%platform-fiber-function fiber))))
        (error (error-condition)
          (setf condition error-condition)))
      (cond
        (condition
         (if (or (typep condition 'platform-cancelled)
                 (cancellation-token-cancelled-p token))
             (%platform-fiber-finish fiber :cancelled nil condition)
             (%platform-fiber-finish fiber :failed nil condition)))
        ((cancellation-token-cancelled-p token)
         (%platform-fiber-finish fiber :cancelled result
                                 (make-condition 'platform-cancelled
                                                 :token token
                                                 :cancellation-reason
                                                 (or (cancellation-token-reason token)
                                                     "Fiber was cancelled."))))
        (t
         (%platform-fiber-finish fiber :completed result nil)))
      result)))

(defun platform-fiber-start (fiber)
  "Start FIBER and return FIBER.

Starting an already-started or cancelled fiber is a no-op. On platforms
without threading the scheduler task runs synchronously."
  (check-type fiber platform-fiber)
  (let ((status (platform-fiber-status fiber)))
    (when (or (eq status :running)
              (eq status :completed)
              (eq status :failed)
              (eq status :cancelled))
      (return-from platform-fiber-start fiber))
    (if (cancellation-token-cancelled-p
         (platform-fiber-cancellation-token fiber))
        (let ((condition
                (make-condition 'platform-cancelled
                                :token (platform-fiber-cancellation-token fiber)
                                :cancellation-reason
                                (or (cancellation-token-reason
                                     (platform-fiber-cancellation-token fiber))
                                    "Fiber was cancelled."))))
          (%platform-fiber-finish fiber :cancelled nil condition))
        (progn
          (call-with-platform-lock (%platform-fiber-lock fiber)
            (lambda ()
              (when (eq (%platform-fiber-status-slot fiber) :created)
                (setf (%platform-fiber-status-slot fiber) :running))))
          (let* ((scheduler (platform-fiber-scheduler fiber))
                 (task (scheduler-submit
                        scheduler
                        (%platform-fiber-task-function fiber)
                        :name (or (platform-fiber-name fiber) "platform-fiber")
                        :cancellation-token
                        (platform-fiber-cancellation-token fiber))))
            (call-with-platform-lock (%platform-fiber-lock fiber)
              (lambda () (setf (%platform-fiber-task fiber) task)))
            (unless (platform-supports-threading-p (platform-fiber-platform fiber))
              (scheduler-run-once scheduler)))))
    fiber))

(defun platform-fiber-join (fiber &key timeout)
  "Wait for FIBER to finish and return its result value.

When TIMEOUT expires before the fiber reaches a terminal status, signals
PLATFORM-TIMEOUT instead of returning a partial result."
  (check-type fiber platform-fiber)
  (let ((status (platform-fiber-status fiber)))
    (when (eq status :created)
      (if (cancellation-token-cancelled-p
           (platform-fiber-cancellation-token fiber))
          (platform-fiber-cancel fiber)
          (platform-fiber-start fiber))))
  (scheduler-wait (platform-fiber-scheduler fiber) :timeout timeout)
  (when (and timeout
             (not (member (platform-fiber-status fiber)
                          '(:completed :failed :cancelled)
                          :test #'eq)))
    (error 'platform-timeout :timeout-seconds timeout))
  (platform-fiber-result fiber))

(defun platform-fiber-cancel (fiber &optional reason)
  "Request cancellation of FIBER and propagate to descendant tokens."
  (check-type fiber platform-fiber)
  (cancel-cancellation-token (platform-fiber-cancellation-token fiber) reason)
  (when (eq (platform-fiber-status fiber) :created)
    (let ((condition
            (make-condition 'platform-cancelled
                            :token (platform-fiber-cancellation-token fiber)
                            :cancellation-reason
                            (or reason
                                (cancellation-token-reason
                                 (platform-fiber-cancellation-token fiber))
                                "Fiber was cancelled."))))
      (%platform-fiber-finish fiber :cancelled nil condition)))
  fiber)