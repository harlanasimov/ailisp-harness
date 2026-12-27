(in-package #:ailh-orchestration)

;;; Managed Kernel Fiber execution for orchestration callbacks

(defun %orchestration-context-candidate (context)
  (cond
    ((typep context 'context) context)
    ((listp context)
     (let ((candidate (or (getf context :kernel-context)
                          (getf context :context))))
       (and (typep candidate 'context) candidate)))
    (t nil)))

(defun %orchestration-fiber-context (context)
  (let ((candidate (%orchestration-context-candidate context)))
    (or (and candidate
             (not (context-disposed-p candidate))
             candidate)
        (current-context)
        (and (current-fiber) (fiber-context (current-fiber)))
        (and (current-kernel) (kernel-context (current-kernel)))
        (make-context))))

(defun %orchestration-fiber-cancellation-token (context cancellation-token)
  (or cancellation-token
      (and (listp context) (getf context :cancellation-token))
      (let ((candidate (%orchestration-context-candidate context)))
        (and candidate
             (not (context-disposed-p candidate))
             (context-cancellation-token candidate)))))

(defun %make-orchestration-fiber (function &key context cancellation-token
                                              name metadata)
  "Create (but do not start) a managed Kernel Fiber for orchestration work."
  (let* ((base-context (%orchestration-fiber-context context))
         (kernel (context-kernel base-context))
         (supervisor (and kernel (kernel-fiber-supervisor kernel)))
         (parent-token
           (%orchestration-fiber-cancellation-token context cancellation-token))
         (fiber-token
           (and parent-token (make-cancellation-token :parent parent-token))))
    (make-fiber :name (or name "orchestration-task")
                :supervisor supervisor
                :context base-context
                :cancellation-token fiber-token
                :metadata (copy-tree metadata)
                :function function)))

(defun call-with-orchestration-fibers (functions &key context cancellation-token
                                                   name metadata)
  "Execute zero-argument FUNCTIONS concurrently in managed Kernel Fibers.

Returns their results in input order. Runs sequentially when threading is
unavailable, when only one function is supplied, or when the shared
cancellation token is already cancelled."
  (unless (listp functions)
    (error 'invalid-orchestration-scheduler
           :reason (format nil "Orchestration fiber functions must be a list, got ~S."
                           functions)))
  (let* ((base-context (%orchestration-fiber-context context))
         (token (%orchestration-fiber-cancellation-token context cancellation-token))
         (pre-cancelled-p (and token (cancellation-token-cancelled-p token))))
    (if (or (not (platform-threading-supported-p))
            (<= (length functions) 1)
            pre-cancelled-p)
        (mapcar #'funcall functions)
        (let ((fibers
                (mapcar
                 (lambda (function)
                   (let ((fiber
                           (%make-orchestration-fiber
                            function
                            :context base-context
                            :cancellation-token token
                            :name (or name "orchestration-task")
                            :metadata metadata)))
                     (fiber-start fiber)
                     fiber))
                 functions)))
          (unwind-protect
               (mapcar (lambda (fiber)
                         (fiber-join fiber :signal-errors t))
                       fibers)
            (dolist (fiber fibers)
              (unless (fiber-completed-p fiber)
                (fiber-cancel fiber))))))))
