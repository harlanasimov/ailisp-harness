(in-package #:ailh-tests)

(in-suite :ailh-context)

(test context-carries-structured-execution-metadata
  (let* ((root (make-context :runtime-id "runtime-1"
                             :execution-id "exec-1"
                             :plugin-id :alpha
                             :trace-id "trace-1"
                             :correlation-id "corr-1"
                             :span-id "span-1"))
         (child (context-child root :execution-id "exec-2" :plugin-id :beta))
         (isolated (make-context :parent root :isolated t)))
    (is (stringp (context-id root)))
    (is (string= "runtime-1" (context-runtime-id root)))
    (is (string= "exec-1" (context-execution-id root)))
    (is (eq :alpha (context-plugin-id root)))
    (is (equal '(:trace-id "trace-1" :correlation-id "corr-1" :span-id "span-1")
               (context-trace-metadata root)))
    (is (string= "exec-2" (context-execution-id child)))
    (is (eq :beta (context-plugin-id child)))
    (is (string= "trace-1" (context-trace-id child)))
    (is (null (context-trace-id isolated)))
    (is (null (context-execution-id isolated)))
    (is (context-isolated-p isolated))
    (is (equal "runtime-1"
               (getf (context-metadata root) :runtime-id)))))

(test context-child-cancellation-propagates-and-disposes
  (let* ((root (make-context))
         (child (context-child root))
         (grandchild (context-child child)))
    (is (not (context-cancelled-p root)))
    (cancel-cancellation-token (context-cancellation-token root) "stop root")
    (is (context-cancelled-p root))
    (is (context-cancelled-p child))
    (is (context-cancelled-p grandchild))
    (is (string= "stop root"
                 (cancellation-token-reason (context-cancellation-token child))))
    (context-dispose child)
    (is (context-disposed-p child))
    (is (context-disposed-p grandchild))
    (is (not (context-disposed-p root)))
    (is (not (member child (context-children root) :test #'eq)))
    (context-dispose root)
    (is (context-disposed-p root))))

(test context-rejects-disposed-child-creation
  (let ((root (make-context)))
    (context-dispose root)
    (signals context-disposed (make-context :parent root))
    (signals context-disposed (context-cancel root))))

(test context-with-context-disposes-and-restores-parent
  (let* ((root (make-context :trace-id "parent-trace"))
         (events '()))
    (with-context (child :parent root :execution-id "child-exec")
      (push (list :inside (context-trace-id child) (context-execution-id child))
            events))
    (is (equal '((:inside "parent-trace" "child-exec")) events))
    (is (string= "parent-trace" (context-trace-id root)))))
