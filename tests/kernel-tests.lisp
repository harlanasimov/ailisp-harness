(in-package #:lisp-harness.tests)

(in-suite :lisp-harness.kernel)

(defclass <recording-plugin> (<plugin>)
  ((events :initarg :events
           :initform nil
           :reader recording-plugin-events)
   (fail-on :initarg :fail-on
            :initform nil
            :reader recording-plugin-fail-on)
   (published-key :initarg :published-key
                  :initform nil
                  :reader recording-plugin-published-key)))

(defun make-recording-plugin (id &key depends-on events fail-on published-key)
  (make-instance '<recording-plugin>
                 :id id
                 :depends-on depends-on
                 :events events
                 :fail-on fail-on
                 :published-key published-key))

(defun make-event-log ()
  (make-array 0 :adjustable t :fill-pointer 0))

(defun record-event (plugin event)
  (let ((events (recording-plugin-events plugin)))
    (unless (null events)
      (vector-push-extend (cons (plugin-id plugin) event) events))))

(defmethod plugin-initialize ((plugin <recording-plugin>) context)
  (declare (ignore context))
  (record-event plugin :initialize)
  (when (eq (recording-plugin-fail-on plugin) :initialize)
    (error "Synthetic initialize failure for ~S." (plugin-id plugin)))
  plugin)

(defmethod plugin-start ((plugin <recording-plugin>) context)
  (record-event plugin :start)
  (when (eq (recording-plugin-fail-on plugin) :start)
    (error "Synthetic start failure for ~S." (plugin-id plugin)))
  (when (recording-plugin-published-key plugin)
    (context-set context (recording-plugin-published-key plugin) :started))
  plugin)

(defmethod plugin-stop ((plugin <recording-plugin>) context)
  (record-event plugin :stop)
  (when (recording-plugin-published-key plugin)
    (context-remove context (recording-plugin-published-key plugin)))
  (when (eq (recording-plugin-fail-on plugin) :stop)
    (error "Synthetic stop failure for ~S." (plugin-id plugin)))
  plugin)

(test registration-preserves-order-and-defaults
  (let* ((kernel (make-kernel))
         (alpha (make-recording-plugin :alpha))
         (beta (make-recording-plugin :beta)))
    (is (eq alpha (kernel-register-plugin kernel alpha)))
    (is (eq beta (kernel-register-plugin kernel beta)))
    (is (equal '(:alpha :beta) (mapcar #'plugin-id (kernel-plugins kernel))))
    (is (eq alpha (kernel-find-plugin kernel :alpha)))
    (is (null (kernel-find-plugin kernel :missing)))
    (is (eq :registered (plugin-status alpha)))
    (is (string= "ALPHA" (plugin-name alpha)))
    (is (string= "0.1.0" (plugin-version alpha)))
    (is (null (plugin-depends-on alpha)))))

(test duplicate-plugin-id-is-rejected
  (let ((kernel (make-kernel)))
    (kernel-register-plugin kernel (make-recording-plugin :alpha))
    (signals duplicate-plugin
      (kernel-register-plugin kernel (make-recording-plugin :alpha)))))

(test plugin-instance-cannot-be-registered-twice
  (let ((plugin (make-recording-plugin :alpha)))
    (kernel-register-plugin (make-kernel) plugin)
    (signals invalid-plugin-status
      (kernel-register-plugin (make-kernel) plugin))))

(test kernel-start-and-stop-run-lifecycle-in-order
  (let* ((kernel (make-kernel))
         (events (make-event-log))
         (plugin (make-recording-plugin :alpha :events events)))
    (kernel-register-plugin kernel plugin)
    (is (eq kernel (kernel-start kernel)))
    (is (kernel-running-p kernel))
    (is (eq :running (kernel-state kernel)))
    (is (eq :started (plugin-status plugin)))
    (is (eq kernel (kernel-stop kernel)))
    (is (not (kernel-running-p kernel)))
    (is (eq :stopped (kernel-state kernel)))
    (is (eq :stopped (plugin-status plugin)))
    (is (equal '((:alpha . :initialize) (:alpha . :start) (:alpha . :stop))
               (coerce events 'list)))))

(test kernel-passes-context-to-plugins
  (let* ((context (make-context))
         (kernel (make-kernel :context context))
         (plugin (make-recording-plugin :alpha :published-key :alpha/service)))
    (is (eq context (kernel-context kernel)))
    (kernel-register-plugin kernel plugin)
    (kernel-start kernel)
    (is (eq :started (context-get context :alpha/service)))
    (kernel-stop kernel)
    (is (not (context-has-p context :alpha/service)))))

(test dependencies-start-first-and-stop-last
  (let* ((kernel (make-kernel))
         (events (make-event-log))
         (consumer (make-recording-plugin :consumer
                                          :depends-on '(:provider)
                                          :events events))
         (provider (make-recording-plugin :provider :events events)))
    (kernel-register-plugin kernel consumer)
    (kernel-register-plugin kernel provider)
    (kernel-start kernel)
    (is (equal '((:provider . :initialize)
                 (:provider . :start)
                 (:consumer . :initialize)
                 (:consumer . :start))
               (coerce events 'list)))
    (setf (fill-pointer events) 0)
    (kernel-stop kernel)
    (is (equal '((:consumer . :stop) (:provider . :stop))
               (coerce events 'list)))))

(test missing-dependency-is-rejected-without-state-change
  (let* ((kernel (make-kernel))
         (plugin (make-recording-plugin :consumer :depends-on '(:missing))))
    (kernel-register-plugin kernel plugin)
    (handler-case
        (progn
          (kernel-start kernel)
          (fail "Expected PLUGIN-DEPENDENCY-ERROR to be signaled."))
      (plugin-dependency-error (condition)
        (is (eq :missing (plugin-dependency-error-dependency condition)))
        (is (eq :created (kernel-state kernel)))
        (is (eq :registered (plugin-status plugin)))))))

(test dependency-cycle-is-rejected
  (let ((kernel (make-kernel)))
    (kernel-register-plugin kernel
                            (make-recording-plugin :alpha :depends-on '(:beta)))
    (kernel-register-plugin kernel
                            (make-recording-plugin :beta :depends-on '(:alpha)))
    (handler-case
        (progn
          (kernel-start kernel)
          (fail "Expected PLUGIN-DEPENDENCY-CYCLE to be signaled."))
      (plugin-dependency-cycle (condition)
        (is (same-elements-p '(:alpha :beta)
                             (plugin-dependency-cycle-plugin-ids condition)))
        (is (eq :created (kernel-state kernel)))))))

(test failed-start-rolls-back-earlier-plugins
  (let* ((kernel (make-kernel))
         (events (make-event-log))
         (alpha (make-recording-plugin :alpha
                                       :events events
                                       :published-key :alpha/service))
         (beta (make-recording-plugin :beta
                                      :events events
                                      :fail-on :start))
         (gamma (make-recording-plugin :gamma :events events)))
    (kernel-register-plugin kernel alpha)
    (kernel-register-plugin kernel beta)
    (kernel-register-plugin kernel gamma)
    (signals error (kernel-start kernel))
    (is (eq :stopped (kernel-state kernel)))
    (is (eq :stopped (plugin-status alpha)))
    (is (eq :failed (plugin-status beta)))
    (is (eq :registered (plugin-status gamma)))
    (is (not (context-has-p (kernel-context kernel) :alpha/service)))
    (is (equal '((:alpha . :initialize)
                 (:alpha . :start)
                 (:beta . :initialize)
                 (:beta . :start)
                 (:alpha . :stop))
               (coerce events 'list)))))

(test stop-failure-stops-remaining-plugins-and-signals
  (let* ((kernel (make-kernel))
         (events (make-event-log))
         (alpha (make-recording-plugin :alpha :events events))
         (beta (make-recording-plugin :beta :events events :fail-on :stop)))
    (kernel-register-plugin kernel alpha)
    (kernel-register-plugin kernel beta)
    (kernel-start kernel)
    (setf (fill-pointer events) 0)
    (handler-case
        (progn
          (kernel-stop kernel)
          (fail "Expected KERNEL-STOP-ERROR to be signaled."))
      (kernel-stop-error (condition)
        (is (= 1 (length (kernel-stop-error-errors condition))))
        (is (eq :stopped (kernel-state kernel)))
        (is (eq :stopped (plugin-status alpha)))
        (is (eq :started (plugin-status beta)))
        (is (equal '((:beta . :stop) (:alpha . :stop))
                   (coerce events 'list)))))))

(test kernel-state-guards
  (let* ((kernel (make-kernel))
         (plugin (make-recording-plugin :alpha)))
    (kernel-register-plugin kernel plugin)
    (kernel-start kernel)
    (signals invalid-kernel-state
      (kernel-register-plugin kernel (make-recording-plugin :beta)))
    (signals invalid-kernel-state (kernel-start kernel))
    (kernel-stop kernel)
    (signals invalid-kernel-state (kernel-stop kernel))
    (signals invalid-kernel-state (kernel-start kernel))))

(test kernel-stop-before-start
  (let ((kernel (make-kernel)))
    (is (eq kernel (kernel-stop kernel)))
    (is (eq :stopped (kernel-state kernel)))))
