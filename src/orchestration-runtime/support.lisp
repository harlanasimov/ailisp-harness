(in-package #:ailh-orchestration-runtime)

;;; Shared helpers for the product adapter over orchestration primitives.

(define-condition invalid-orchestration-target (orchestration-error)
  ((reason :initarg :reason
           :reader invalid-orchestration-target-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid orchestration target: ~A"
                     (invalid-orchestration-target-reason condition))))
  (:documentation "Signaled when a product orchestration helper receives an invalid target."))

(defun %proper-list-p (object)
  (let ((slow object)
        (fast object))
    (loop
      (cond
        ((null fast) (return t))
        ((not (consp fast)) (return nil)))
      (setf fast (cdr fast))
      (cond
        ((null fast) (return t))
        ((not (consp fast)) (return nil)))
      (setf fast (cdr fast)
            slow (cdr slow))
      (when (eq slow fast)
        (return nil)))))

(defun %plist-has-key-p (plist key)
  (loop for (candidate nil) on plist by #'cddr
        thereis (eq candidate key)))

(defun %product-symbol-name (value)
  (cond
    ((stringp value) value)
    ((symbolp value) (symbol-name value))
    (t (princ-to-string value))))

(defun %product-name-string (value)
  (string-upcase (%product-symbol-name value)))

(defun %product-keyword-id (value)
  (cond
    ((null value) nil)
    ((keywordp value) value)
    ((symbolp value) (intern (string-upcase (symbol-name value)) :keyword))
    ((stringp value)
     (let ((trimmed (string-trim '(#\Space #\Tab #\Return #\Newline)
                                 (string-left-trim ":" value))))
       (unless (plusp (length trimmed))
         (error 'invalid-orchestration-target :reason "Identifier string is empty."))
       (intern (string-upcase trimmed) :keyword)))
    (t (error 'invalid-orchestration-target
              :reason (format nil "Identifier must be a string or symbol, got ~S."
                              value)))))

(defun %product-parse-status (value)
  (cond
    ((keywordp value) value)
    ((stringp value)
     (intern (string-upcase (substitute #\- #\_ (string-trim '(#\Space #\Tab) value)))
             :keyword))
    ((symbolp value) (intern (string-upcase (symbol-name value)) :keyword))
    (t nil)))

(defun %product-render-condition (condition)
  (and condition (format nil "~A" condition)))

(defun %product-entry-path (directory id suffix)
  (merge-pathnames
   (format nil "~A/~A" id suffix)
   (uiop:ensure-directory-pathname directory)))

(defun %orchestration-log-events (target)
  "Return chronological events from a SESSION-LOG or SESSION-HANDLE TARGET."
  (cond
    ((typep target 'session-handle)
     (session-log-events (session-handle-log target)))
    ((typep target 'session-log)
     (session-log-events target))
    (t
     (error 'invalid-orchestration-target
            :reason (format nil "Expected a SESSION-LOG or SESSION-HANDLE, got ~S."
                            target)))))

(defun %append-extension (target kind data &key source flush)
  "Append an extension event KIND/DATA to TARGET and return the event."
  (let ((event (make-extension-event :kind kind :data data :source source)))
    (cond
      ((typep target 'session-handle)
       (session-handle-append-event target event)
       (when flush
         (session-handle-flush target))
       event)
      ((typep target 'session-log)
       (session-log-append target event))
      (t
       (error 'invalid-orchestration-target
              :reason (format nil "Expected a SESSION-LOG or SESSION-HANDLE, got ~S."
                              target))))))

(defun %extension-events (target &key kind)
  "Return extension events from TARGET, optionally filtered by KIND."
  (remove-if-not
   (lambda (event)
     (and (typep event 'extension-event)
          (or (null kind) (eq kind (extension-event-kind event)))))
   (%orchestration-log-events target)))

(defun %copy-extension-data (event)
  (copy-tree (extension-event-data event)))

(defun %execution-agent (execution-context)
  (and execution-context (tool-execution-context-agent execution-context)))

(defun %execution-target (execution-context)
  (let* ((agent (%execution-agent execution-context))
         (log (and agent (agent-event-log agent))))
    (unless log
      (error 'invalid-orchestration-target
             :reason "Orchestration tool requires an agent session event log."))
    log))

(defun %execution-agent-provider (execution-context)
  (let ((agent (%execution-agent execution-context)))
    (and agent (agent-provider-id agent))))

(defun %execution-agent-model (execution-context)
  (let ((agent (%execution-agent execution-context)))
    (and agent (agent-model agent))))

(defun %call-with-target (execution-context function)
  (funcall function (%execution-target execution-context)))
