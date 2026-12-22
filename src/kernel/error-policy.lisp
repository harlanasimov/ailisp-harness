(in-package #:ailh-kernel)

(defmacro %with-best-effort-restart (restart-name report value &body body)
  (let ((condition (gensym "CONDITION")))
    `(restart-case
         (handler-bind ((error
                         (lambda (,condition)
                           (declare (ignore ,condition))
                           (invoke-restart ',restart-name))))
           ,@body)
       (,restart-name (&optional ignored-condition)
         :report (lambda (stream) (format stream "~A" ,report))
         (declare (ignore ignored-condition))
         ,value))))

(defmacro with-cleanup-errors-ignored (&body body)
  "Execute BODY as best-effort cleanup, returning NIL if an error is signaled.

This is the sanctioned wrapper for cleanup operations such as closing streams,
terminating processes, deleting temporary files, and disposing resources. While
BODY runs, the :IGNORE-CLEANUP-ERROR restart is active."
  `(%with-best-effort-restart :ignore-cleanup-error
       "Ignore cleanup error and continue."
       nil
     ,@body))

(defmacro with-best-effort-value ((&optional default) &body body)
  "Execute BODY and return DEFAULT when an error is signaled.

Use this for best-effort probes where absence of a value is equivalent to
failure, such as optional metadata or diagnostic extraction. While BODY runs,
the :USE-BEST-EFFORT-VALUE restart is active."
  (let ((fallback (gensym "FALLBACK")))
    `(let ((,fallback ,default))
       (%with-best-effort-restart :use-best-effort-value
           "Use the fallback value and continue."
           ,fallback
         ,@body))))
