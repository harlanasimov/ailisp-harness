(in-package #:lisp-harness.agent-lifecycle)

(defclass <agent-middleware> ()
  ((name :initarg :name :reader agent-middleware-name)
   (order :initarg :order :initform 0 :reader agent-middleware-order)
   (function :initarg :function :reader agent-middleware-function)
   (metadata :initarg :metadata :initform nil
             :reader agent-middleware-metadata))
  (:documentation "Ordered middleware wrapping an agent run execution.

FUNCTION accepts (CONTEXT NEXT) where NEXT is a zero-argument continuation."))

(defun make-agent-middleware (&key name function (order 0) metadata)
  "Create a validated <AGENT-MIDDLEWARE>."
  (unless (and name (symbolp name))
    (error 'invalid-agent-middleware
           :reason (format nil "Middleware name must be a non-nil symbol, got ~S." name)))
  (unless (functionp function)
    (error 'invalid-agent-middleware
           :reason (format nil "Middleware function must be a function, got ~S." function)))
  (unless (realp order)
    (error 'invalid-agent-middleware
           :reason (format nil "Middleware order must be a real, got ~S." order)))
  (unless (or (null metadata)
              (and (listp metadata) (evenp (length metadata))))
    (error 'invalid-agent-middleware
           :reason "Middleware metadata must be NIL or a property list."))
  (make-instance '<agent-middleware>
                 :name name :order order :function function
                 :metadata (copy-tree metadata)))

(defun normalize-agent-middleware (item)
  "Coerce ITEM into an <AGENT-MIDDLEWARE>."
  (cond
    ((typep item '<agent-middleware>) item)
    ((functionp item)
     (make-agent-middleware :name (intern (format nil "MIDDLEWARE-~A" (gensym "M-"))
                                          :keyword)
                            :function item))
    (t
     (error 'invalid-agent-middleware
            :reason (format nil "Middleware must be an <AGENT-MIDDLEWARE> or function, got ~S."
                            item)))))

(defun sort-agent-middleware (middlewares)
  "Return MIDDLEWARE sorted by order and name, preserving input order for ties."
  (let ((indexed (loop for item in middlewares
                       for normalized = (normalize-agent-middleware item)
                       for index from 0
                       collect (list :middleware normalized :index index))))
    (mapcar (lambda (entry) (getf entry :middleware))
            (sort indexed
                  (lambda (left right)
                    (let* ((a (getf left :middleware))
                           (b (getf right :middleware))
                           (oa (agent-middleware-order a))
                           (ob (agent-middleware-order b)))
                      (cond
                        ((< oa ob) t)
                        ((> oa ob) nil)
                        (t
                         (let ((na (symbol-name (agent-middleware-name a)))
                               (nb (symbol-name (agent-middleware-name b))))
                           (cond
                             ((string< na nb) t)
                             ((string> na nb) nil)
                             (t (< (getf left :index) (getf right :index)))))))))))))

(defun run-agent-middleware-chain (middlewares context thunk)
  "Run THUNK wrapped by MIDDLEWARES in deterministic sorted order.

Each middleware FUNCTION receives CONTEXT and NEXT; invoking NEXT calls the
next middleware or THUNK. Return THUNK's values."
  (let ((sorted (sort-agent-middleware middlewares)))
    (labels ((invoke (remaining)
               (if (null remaining)
                   (funcall thunk)
                   (let* ((middleware (car remaining))
                          (next (lambda () (invoke (cdr remaining)))))
                     (funcall (agent-middleware-function middleware)
                              context next)))))
      (invoke sorted))))
