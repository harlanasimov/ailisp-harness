(in-package #:ailh-workflow)

;;; Workflow-local safe-data, event, and validation helpers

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

(defun %plist-p (object)
  (and (%proper-list-p object) (evenp (length object))))

(defun %plist-has-key-p (plist key)
  (loop for (candidate nil) on plist by #'cddr
        thereis (eq candidate key)))

(defun %validate-metadata (metadata condition-maker)
  (unless (%plist-p metadata)
    (funcall condition-maker
             (format nil "Metadata must be a property list, got ~S." metadata)))
  (loop for (key nil) on metadata by #'cddr
        do (unless (and key (symbolp key))
             (funcall condition-maker
                      (format nil "Metadata key ~S must be a non-nil symbol." key))))
  metadata)

(defun %string-trim-whitespace (string)
  (string-trim '(#\Space #\Tab #\Newline #\Return) string))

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

(defun %orchestration-non-empty-string-p (value)
  (and (stringp value) (plusp (length value))))

(defun %orchestration-digest (value)
  "Return a deterministic 64-bit FNV-1a hexadecimal digest for VALUE."
  (let ((*print-readably* t)
        (*print-pretty* nil)
        (*print-circle* nil)
        (*print-length* nil)
        (*print-level* nil)
        (hash #xcbf29ce484222325)
        (prime #x100000001b3)
        (mask #xffffffffffffffff))
    (loop for character across (prin1-to-string value)
          do (setf hash (logand mask (logxor hash (char-code character)))
                   hash (logand mask (* hash prime))))
    (format nil "~16,'0X" hash)))

(defun %safe-data-p (value)
  (cond
    ((null value) t)
    ((or (keywordp value) (eq value t)) t)
    ((and (symbolp value) value) t)
    ((stringp value) t)
    ((realp value) (and (not (complexp value))
                        (ailh-platform:finite-real-number-p value)))
    ((consp value)
     (let ((slow value) (fast value))
       (loop
         (cond ((null fast) (return t))
               ((not (consp fast)) (return nil)))
         (unless (%safe-data-p (car fast)) (return nil))
         (setf fast (cdr fast))
         (cond ((null fast) (return t))
               ((not (consp fast)) (return nil)))
         (unless (%safe-data-p (car fast)) (return nil))
         (setf fast (cdr fast) slow (cdr slow))
         (when (eq slow fast) (return nil)))))
    (t nil)))

(defun %copy-data (value)
  "Return a deep copy of safe Lisp data VALUE."
  (cond
    ((null value) nil)
    ((stringp value) (copy-seq value))
    ((consp value) (cons (%copy-data (car value)) (%copy-data (cdr value))))
    (t value)))

(defun %normalize-callable (value description condition-maker)
  (cond
    ((null value) nil)
    ((functionp value) value)
    ((and (symbolp value) (fboundp value)) (symbol-function value))
    (t (funcall condition-maker
                (format nil "~A must be NIL, a function, or an fbound symbol, got ~S."
                        description value)))))

(defun %require-safe-data (value description condition-maker)
  (unless (%safe-data-p value)
    (funcall condition-maker
             (format nil "~A must contain only safe Lisp data, got ~S." description value)))
  (%copy-data value))

(defun %workflow-fiber-context ()
  (or (current-context)
      (and (current-fiber) (fiber-context (current-fiber)))
      (and (current-kernel) (kernel-context (current-kernel)))
      (make-context)))

(defun %call-with-workflow-fibers (functions &key (name "workflow-version-activity"))
  "Run zero-argument FUNCTIONS concurrently in managed Kernel Fibers."
  (if (or (not (platform-threading-supported-p))
          (<= (length functions) 1))
      (mapcar #'funcall functions)
      (let* ((context (%workflow-fiber-context))
             (kernel (context-kernel context))
             (supervisor (and kernel (kernel-fiber-supervisor kernel)))
             (fibers
               (mapcar
                (lambda (function)
                  (let ((fiber (make-fiber :name name
                                           :supervisor supervisor
                                           :context context
                                           :function function)))
                    (fiber-start fiber)
                    fiber))
                functions)))
        (unwind-protect
             (mapcar (lambda (fiber)
                       (fiber-join fiber :signal-errors t))
                     fibers)
          (dolist (fiber fibers)
            (unless (fiber-completed-p fiber)
              (fiber-cancel fiber)))))))

(defun workflow-task-terminal-state-p (status)
  "Return true when STATUS is terminal for an RFC-0010 Task."
  (task-terminal-state-p status))
