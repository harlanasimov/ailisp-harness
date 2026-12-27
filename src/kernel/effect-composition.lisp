(in-package #:ailh-kernel)

(defun effect-retry-eligible-p (effect handler)
  "Return true when EFFECT may be retried under HANDLER's declared retry policy.

External side effects are never retryable by default: they require an explicit
:IDEMPOTENT-P T declaration in the handler's retry policy. Pure effects may be
retried when the policy declares :RETRYABLE-P T."
  (check-type effect effect)
  (check-type handler effect-handler)
  (let* ((policy (effect-handler-retry-policy handler))
         (retryable-p (and (getf policy :retryable-p) t))
         (idempotent-p (and (getf policy :idempotent-p) t)))
    (and retryable-p
         (or (eq (effect-side-effect effect) :pure)
             idempotent-p))))

(defun submit-effects-in-sequence (pipeline effects &key context (stop-on-failure t))
  "Submit EFFECTS sequentially through PIPELINE and return results in order.

Each Effect executes through SUBMIT-EFFECT. When STOP-ON-FAILURE is true,
execution stops after the first non-succeeded Effect."
  (check-type pipeline effect-pipeline)
  (unless (listp effects)
    (error 'invalid-effect
           :reason (format nil "Effect sequence must be a list, got ~S." effects)))
  (dolist (effect effects)
    (check-type effect effect))
  (let ((results '()))
    (dolist (effect effects (nreverse results))
      (let ((result (submit-effect pipeline effect :context context)))
        (push result results)
        (when (and stop-on-failure (not (effect-result-succeeded-p result)))
          (return (nreverse results)))))))

(defun %effect-composition-base-context (pipeline context)
  (or context
      (let ((kernel (%effect-pipeline-kernel pipeline)))
        (and kernel (kernel-context kernel)))
      (context-child nil)))

(defun %effect-composition-supervisor (kernel)
  (or (and kernel (kernel-fiber-supervisor kernel))
      (make-fiber-supervisor
       :id (%next-object-id "effect-composition-supervisor"))))

(defun submit-effects-in-parallel (pipeline effects &key context timeout)
  "Submit EFFECTS in parallel managed Fibers and return results in input order.

TIMEOUT bounds the shared wait; timed-out Fibers are cancelled and yield NIL in
their result position. Each Effect still executes through SUBMIT-EFFECT."
  (check-type pipeline effect-pipeline)
  (unless (or (null timeout)
              (and (realp timeout) (>= timeout 0)))
    (error 'invalid-effect
           :reason (format nil
                           "Effect composition timeout must be NIL or a non-negative real, got ~S."
                           timeout)))
  (unless (listp effects)
    (error 'invalid-effect
           :reason (format nil "Effect parallel batch must be a list, got ~S." effects)))
  (dolist (effect effects)
    (check-type effect effect))
  (if (null effects)
      '()
      (let* ((kernel (%effect-pipeline-kernel pipeline))
             (base-context (%effect-composition-base-context pipeline context))
             (supervisor (%effect-composition-supervisor kernel))
             (deadline (and timeout
                            (ailh-platform:make-platform-deadline timeout)))
             (fibers
               (mapcar
                (lambda (effect)
                  (make-fiber
                   :name "effect-composition"
                   :supervisor supervisor
                   :context base-context
                   :function (lambda () (submit-effect pipeline effect))))
                effects)))
        (dolist (fiber fibers)
          (fiber-start fiber))
        (unwind-protect
             (mapcar
              (lambda (fiber)
                (let ((remaining (and deadline
                                      (ailh-platform:deadline-remaining deadline))))
                  (cond
                    ((and deadline (<= remaining 0))
                     (fiber-cancel fiber "Effect composition timed out.")
                     nil)
                    (t
                     (handler-case
                         (fiber-join fiber :timeout remaining :signal-errors t)
                       (ailh-platform:platform-timeout ()
                         (fiber-cancel fiber
                                       "Effect composition timed out.")
                         nil)
                       (fiber-cancelled () nil))))))
              fibers)
          (dolist (fiber fibers)
            (unless (fiber-completed-p fiber)
              (fiber-cancel fiber "Effect composition cancelled.")))))))
