(in-package #:ailh-kernel)

(defvar *current-fiber* nil
  "Dynamically bound fiber executing the current code path.")

(defparameter +default-fiber-failure-limit+ 100
  "Default maximum number of retained fiber failure reports.")

(defclass fiber-supervisor ()
  ((id :initarg :id
       :reader fiber-supervisor-id)
   (fibers :initform '()
           :accessor %fiber-supervisor-fibers)
   (failures :initform '()
             :accessor %fiber-supervisor-failures-slot)
   (failure-limit :initarg :failure-limit
                  :initform +default-fiber-failure-limit+
                  :reader fiber-supervisor-failure-limit)
   (on-failure :initarg :on-failure
               :initform nil
               :reader fiber-supervisor-on-failure)
   (lock :initform (make-lock :name "fiber-supervisor")
         :reader %fiber-supervisor-lock))
  (:documentation "Supervisor observing managed fibers and recording failures."))

(defun fiber-supervisor-p (object)
  "Return true when OBJECT is a FIBER-SUPERVISOR."
  (typep object 'fiber-supervisor))

(defun make-fiber-supervisor (&key id on-failure
                                   (failure-limit +default-fiber-failure-limit+))
  "Create and return a FIBER-SUPERVISOR.

ON-FAILURE, when supplied, is called with a failure-report plist for every
failed fiber and must not control execution directly. FAILURE-LIMIT bounds
retained reports (NIL disables the bound)."
  (check-type on-failure (or null function))
  (unless (or (null failure-limit)
              (and (integerp failure-limit) (plusp failure-limit)))
    (error 'invalid-fiber
           :reason (format nil
                           "Fiber failure limit must be NIL or a positive integer, got ~S."
                           failure-limit)))
  (make-instance 'fiber-supervisor
                 :id (or id (%next-object-id "fiber-supervisor"))
                 :failure-limit failure-limit
                 :on-failure on-failure))

(defun fiber-supervisor-fibers (supervisor)
  "Return FIBER-SUPERVISOR's active registered fibers in registration order."
  (check-type supervisor fiber-supervisor)
  (with-lock ((%fiber-supervisor-lock supervisor))
    (copy-list (%fiber-supervisor-fibers supervisor))))

(defun fiber-supervisor-failures (supervisor)
  "Return detached failure reports recorded by SUPERVISOR in chronological order."
  (check-type supervisor fiber-supervisor)
  (with-lock ((%fiber-supervisor-lock supervisor))
    (mapcar #'copy-list (reverse (copy-list (%fiber-supervisor-failures-slot supervisor))))))

(defun fiber-supervisor-clear-failures (supervisor)
  "Clear SUPERVISOR's recorded failures and return SUPERVISOR."
  (check-type supervisor fiber-supervisor)
  (with-lock ((%fiber-supervisor-lock supervisor))
    (setf (%fiber-supervisor-failures-slot supervisor) '()))
  supervisor)

(defun %fiber-supervisor-register (supervisor fiber)
  (with-lock ((%fiber-supervisor-lock supervisor))
    (unless (member fiber (%fiber-supervisor-fibers supervisor) :test #'eq)
      (setf (%fiber-supervisor-fibers supervisor)
            (append (%fiber-supervisor-fibers supervisor) (list fiber)))))
  fiber)

(defun %fiber-supervisor-unregister (supervisor fiber)
  (with-lock ((%fiber-supervisor-lock supervisor))
    (setf (%fiber-supervisor-fibers supervisor)
          (remove fiber (%fiber-supervisor-fibers supervisor) :test #'eq)))
  fiber)

(defun fiber-supervisor-report-failure (supervisor fiber condition)
  "Record and report FAILURE of FIBER to SUPERVISOR; return the report plist."
  (check-type supervisor fiber-supervisor)
  (check-type fiber fiber)
  (let* ((report
           (list :supervisor-id (fiber-supervisor-id supervisor)
                 :fiber-id (fiber-id fiber)
                 :fiber fiber
                 :parent-id (and (fiber-parent fiber) (fiber-id (fiber-parent fiber)))
                 :condition condition
                 :execution-metadata (fiber-execution-metadata fiber)
                 :timestamp (ailh-platform:platform-universal-time)))
         (callback (fiber-supervisor-on-failure supervisor)))
    (with-lock ((%fiber-supervisor-lock supervisor))
      (let ((failures
              (cons report (%fiber-supervisor-failures-slot supervisor)))
            (limit (fiber-supervisor-failure-limit supervisor)))
        (when (and limit (> (length failures) limit))
          (setf failures (subseq failures 0 limit)))
        (setf (%fiber-supervisor-failures-slot supervisor) failures)))
    (when callback
      (handler-case
          (funcall callback report)
        (error () nil)))
    report))

(defun fiber-supervisor-cancel (supervisor &optional reason)
  "Cancel every unfinished fiber registered with SUPERVISOR."
  (check-type supervisor fiber-supervisor)
  (dolist (fiber (fiber-supervisor-fibers supervisor))
    (unless (fiber-completed-p fiber)
      (fiber-cancel fiber (or reason "Supervisor cancelled fiber."))))
  supervisor)

(defclass fiber ()
  ((id :initarg :id
       :reader fiber-id)
   (name :initarg :name
         :initform nil
         :reader fiber-name)
   (function :initarg :function
             :reader %fiber-function)
   (parent :initarg :parent
           :initform nil
           :reader fiber-parent)
   (children :initform '()
             :accessor %fiber-children)
   (supervisor :initarg :supervisor
               :reader fiber-supervisor)
   (context :initarg :context
            :reader fiber-context)
   (scope :initarg :scope
          :reader fiber-scope)
   (context-owned-p :initarg :context-owned-p
                    :initform nil
                    :reader %fiber-context-owned-p)
   (scope-owned-p :initarg :scope-owned-p
                  :initform nil
                  :reader %fiber-scope-owned-p)
   (resource-owner :initarg :resource-owner
                   :reader fiber-resource-owner)
   (cancellation-token :initarg :cancellation-token
                       :reader fiber-cancellation-token)
   (metadata :initarg :metadata
             :initform nil
             :reader fiber-metadata)
   (platform :initarg :platform
             :reader fiber-platform)
   (platform-fiber :initarg :platform-fiber
                   :accessor %fiber-platform-fiber)
   (status :initform :created
           :accessor %fiber-status-slot)
   (result :initform nil
           :accessor %fiber-result-slot)
   (error :initform nil
           :accessor %fiber-error-slot)
   (lock :initform (make-lock :name "kernel-fiber")
         :reader %fiber-lock))
  (:documentation "Managed execution fiber with Context, Scope, cancellation, and supervision.

A Fiber is a bounded concurrent execution unit; its cleanup resources are owned
by its execution Scope through a resource owner, while the fiber itself owns
execution concurrency, cancellation, supervision reporting, and metadata."))

(defparameter +fiber-unset+ (gensym "FIBER-UNSET")
  "Sentinel distinguishing an omitted fiber keyword from explicit NIL.")

(defun %fiber-finalize (fiber status result error)
  (let ((report-failure-p nil)
        (scope nil)
        (context nil)
        (context-owned-p nil))
    (with-lock ((%fiber-lock fiber))
      (setf (%fiber-status-slot fiber) status
            (%fiber-result-slot fiber) result
            (%fiber-error-slot fiber) error
            report-failure-p (eq status :failed)
            scope (fiber-scope fiber)
            context (fiber-context fiber)
            context-owned-p (%fiber-context-owned-p fiber)))
    (when report-failure-p
      (fiber-supervisor-report-failure (fiber-supervisor fiber) fiber error))
    (when (and scope (%fiber-scope-owned-p fiber))
      (handler-case
          (scope-dispose scope :signal-errors nil)
        (error () nil)))
    (when (and context context-owned-p)
      (handler-case
          (context-dispose context)
        (error () nil)))
    (%fiber-supervisor-unregister (fiber-supervisor fiber) fiber)
    fiber))

(defun make-fiber (&key id name function (parent +fiber-unset+)
                        supervisor (context +fiber-unset+)
                        (scope +fiber-unset+)
                        cancellation-token metadata platform)
  "Create and return a managed FIBER without starting it.

FUNCTION is called with no arguments while CURRENT-FIBER and a resource owner
over the fiber's execution Scope are bound. PARENT defaults to CURRENT-FIBER.
CONTEXT and SCOPE, when supplied, act as parent Context/Scope for a new child
execution Context and Scope owned by the fiber. The fiber's cancellation token
is linked to its parent's token so cancellation propagates to descendants."
  (let* ((fn (cond
               ((functionp function) function)
               ((and function (symbolp function) (fboundp function))
                (symbol-function function))
               (t nil))))
    (unless fn
      (error 'invalid-fiber
             :reason (format nil "Fiber function must be a function or fbound symbol, got ~S."
                             function)))
    (let* ((effective-parent (if (eq parent +fiber-unset+)
                                  *current-fiber*
                                  parent))
           (resolved-platform (or platform (ailh-platform:current-platform)))
           (fiber-id (%next-object-id "fiber" id))
           (base-context
             (cond
               ((not (eq context +fiber-unset+)) context)
               (effective-parent (fiber-context effective-parent))
               (*current-kernel* (kernel-context *current-kernel*))
               (t nil)))
           (parent-token
             (or (and effective-parent (fiber-cancellation-token effective-parent))
                 (and base-context (context-cancellation-token base-context))))
           (token (or cancellation-token
                      (ailh-platform:make-cancellation-token
                       :platform resolved-platform
                       :parent parent-token)))
           (execution-context
             (make-context :parent base-context
                           :execution-id fiber-id
                           :plugin-id (or (and *current-plugin-id*)
                                          (and base-context
                                               (context-plugin-id base-context)))
                           :cancellation-token token
                           :active-scope nil))
           (parent-scope
             (cond
               ((not (eq scope +fiber-unset+)) scope)
               (effective-parent (fiber-scope effective-parent))
               (base-context (context-active-scope base-context))
               (t nil)))
           (execution-scope
             (if parent-scope
                 (make-scope :parent parent-scope
                             :name (format nil "fiber ~A" fiber-id)
                             :context execution-context)
                 (make-scope :name (format nil "fiber ~A" fiber-id)
                             :context execution-context)))
           (effective-supervisor
             (or supervisor
                 (and effective-parent (fiber-supervisor effective-parent))
                 (and *current-kernel* (kernel-fiber-supervisor *current-kernel*))
                 (make-fiber-supervisor :id (list :fiber-supervisor fiber-id))))
           (resource-owner
             (make-resource-owner :scope execution-scope
                                  :id fiber-id
                                  :kind :fiber
                                  :parent (and effective-parent
                                               (fiber-resource-owner effective-parent))))
           (fiber
             (make-instance 'fiber
                            :id fiber-id
                            :name name
                            :function fn
                            :parent effective-parent
                            :supervisor effective-supervisor
                            :context execution-context
                            :scope execution-scope
                            :context-owned-p t
                            :scope-owned-p t
                            :resource-owner resource-owner
                            :cancellation-token token
                            :metadata (copy-tree metadata)
                            :platform resolved-platform
                            :platform-fiber nil)))
      (setf (context-active-scope execution-context) execution-scope)
      (setf (%fiber-platform-fiber fiber)
            (ailh-platform:make-platform-fiber
             resolved-platform
             (lambda ()
               (let ((*current-fiber* fiber)
                     (*current-context* execution-context)
                     (*current-resource-owner* resource-owner))
                 (funcall fn)))
             :id fiber-id
             :name (or name (format nil "fiber-~A" fiber-id))
             :cancellation-token token
             :metadata metadata
             :on-complete (lambda (platform-fiber status result error)
                            (declare (ignore platform-fiber))
                            (%fiber-finalize fiber status result error))))
      (ailh-platform:cancellation-token-register-callback
       (scope-cancellation-token execution-scope)
       (lambda (token)
         (declare (ignore token))
         (ailh-platform:platform-fiber-cancel
          (%fiber-platform-fiber fiber)
          "Fiber execution scope was cancelled.")))
      (%fiber-supervisor-register effective-supervisor fiber)
      (when effective-parent
        (with-lock ((%fiber-lock effective-parent))
          (setf (%fiber-children effective-parent)
                (append (%fiber-children effective-parent) (list fiber)))))
      fiber)))

(defun current-fiber ()
  "Return the dynamically bound current fiber, or NIL."
  *current-fiber*)

(defun fiber-status (fiber)
  "Return FIBER's status: :CREATED, :RUNNING, :COMPLETED, :FAILED, or :CANCELLED."
  (check-type fiber fiber)
  (with-lock ((%fiber-lock fiber))
    (%fiber-status-slot fiber)))

(defun fiber-completed-p (fiber)
  "Return true when FIBER reached a terminal status."
  (check-type fiber fiber)
  (not (null (member (fiber-status fiber) '(:completed :failed :cancelled)
                     :test #'eq))))

(defun fiber-running-p (fiber)
  "Return true while FIBER is running."
  (check-type fiber fiber)
  (eq (fiber-status fiber) :running))

(defun fiber-failed-p (fiber)
  "Return true when FIBER failed."
  (check-type fiber fiber)
  (eq (fiber-status fiber) :failed))

(defun fiber-cancelled-p (fiber)
  "Return true when FIBER was cancelled or observed cancellation."
  (check-type fiber fiber)
  (or (eq (fiber-status fiber) :cancelled)
      (ailh-platform:cancellation-token-cancelled-p
       (fiber-cancellation-token fiber))))

(defun fiber-children (fiber)
  "Return FIBER's direct child fibers in creation order."
  (check-type fiber fiber)
  (with-lock ((%fiber-lock fiber))
    (copy-list (%fiber-children fiber))))

(defun fiber-result (fiber)
  "Return FIBER's result value, or NIL."
  (check-type fiber fiber)
  (with-lock ((%fiber-lock fiber))
    (%fiber-result-slot fiber)))

(defun fiber-condition (fiber)
  "Return FIBER's failure condition, or NIL."
  (check-type fiber fiber)
  (with-lock ((%fiber-lock fiber))
    (%fiber-error-slot fiber)))

(defun fiber-execution-metadata (fiber)
  "Return a detached execution metadata plist for FIBER."
  (check-type fiber fiber)
  (let ((context (fiber-context fiber)))
    (list :fiber-id (fiber-id fiber)
          :name (fiber-name fiber)
          :status (fiber-status fiber)
          :parent-id (and (fiber-parent fiber) (fiber-id (fiber-parent fiber)))
          :supervisor-id (and (fiber-supervisor fiber)
                              (fiber-supervisor-id (fiber-supervisor fiber)))
          :context-id (context-id context)
          :runtime-id (context-runtime-id context)
          :execution-id (context-execution-id context)
          :plugin-id (context-plugin-id context)
          :scope-id (scope-id (fiber-scope fiber))
          :trace-id (context-trace-id context)
          :correlation-id (context-correlation-id context)
          :cancelled-p (fiber-cancelled-p fiber)
          :metadata (copy-tree (fiber-metadata fiber)))))

(defun fiber-start (fiber)
  "Start FIBER and return FIBER."
  (check-type fiber fiber)
  (let ((status (fiber-status fiber)))
    (when (member status '(:running :completed :failed :cancelled) :test #'eq)
      (return-from fiber-start fiber))
    (with-lock ((%fiber-lock fiber))
      (when (eq (%fiber-status-slot fiber) :created)
        (setf (%fiber-status-slot fiber) :running)))
    (ailh-platform:platform-fiber-start (%fiber-platform-fiber fiber))
    fiber))

(defun fiber-join (fiber &key timeout (signal-errors t))
  "Wait for FIBER and return its result.

When FIBER failed or was cancelled and SIGNAL-ERRORS is true, signals the
recorded condition or FIBER-CANCELLED respectively."
  (check-type fiber fiber)
  (ailh-platform:platform-fiber-join (%fiber-platform-fiber fiber) :timeout timeout)
  (let ((status (fiber-status fiber))
        (error (fiber-condition fiber)))
    (cond
      ((eq status :failed)
       (if signal-errors
           (error error)
           nil))
      ((eq status :cancelled)
       (if signal-errors
           (error 'fiber-cancelled
                  :fiber fiber
                  :reason (or (and error (princ-to-string error))
                              (ailh-platform:cancellation-token-reason
                               (fiber-cancellation-token fiber))))
           nil))
      (t (fiber-result fiber)))))

(defun fiber-cancel (fiber &optional reason)
  "Cancel FIBER, propagate to child fibers, and return FIBER."
  (check-type fiber fiber)
  (ailh-platform:platform-fiber-cancel (%fiber-platform-fiber fiber) reason)
  (dolist (child (fiber-children fiber))
    (unless (fiber-completed-p child)
      (fiber-cancel child reason)))
  fiber)

(defun %validate-fiber-wait-timeout (timeout)
  (unless (or (null timeout) (and (realp timeout) (>= timeout 0)))
    (error 'invalid-fiber
           :reason (format nil
                           "Fiber wait timeout must be NIL or a non-negative real, got ~S."
                           timeout)))
  timeout)

(defun fiber-supervisor-wait (supervisor &key timeout)
  "Wait for active fibers observed by SUPERVISOR to finish.

TIMEOUT, when supplied, is a shared deadline for the wait. Failed or cancelled
fibers are not re-signaled here; their outcomes remain observable through the
fibers and supervisor failure records. Signals PLATFORM-TIMEOUT when the
deadline expires."
  (check-type supervisor fiber-supervisor)
  (%validate-fiber-wait-timeout timeout)
  (let ((deadline (and timeout
                       (ailh-platform:make-platform-deadline timeout))))
    (dolist (fiber (fiber-supervisor-fibers supervisor) supervisor)
      (unless (fiber-completed-p fiber)
        (let ((remaining (and deadline
                              (ailh-platform:deadline-remaining deadline))))
          (when (and deadline (<= remaining 0))
            (error 'ailh-platform:platform-timeout
                   :timeout-seconds timeout))
          (fiber-join fiber :timeout remaining :signal-errors nil))))))

(defun %fiber-supervisor-drain (supervisor timeout reason)
  "Cancel SUPERVISOR's active fibers and wait up to TIMEOUT seconds.

Returns a list of timeout conditions for any fibers that did not finish before
the deadline. Successful cancellation is not treated as an error."
  (fiber-supervisor-cancel supervisor reason)
  (let ((deadline (and timeout
                       (ailh-platform:make-platform-deadline timeout)))
        (errors '()))
    (dolist (fiber (fiber-supervisor-fibers supervisor)
                   (nreverse errors))
      (unless (fiber-completed-p fiber)
        (let ((remaining (and deadline
                              (ailh-platform:deadline-remaining deadline))))
          (if (and deadline (<= remaining 0))
              (push (make-condition 'ailh-platform:platform-timeout
                                    :timeout-seconds timeout)
                    errors)
              (handler-case
                  (fiber-join fiber :timeout remaining :signal-errors nil)
                (ailh-platform:platform-timeout (condition)
                  (push condition errors)))))))))
