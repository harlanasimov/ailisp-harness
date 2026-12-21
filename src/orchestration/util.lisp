(in-package #:lisp-harness.orchestration)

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

(defun %validate-symbol-list (values description condition-maker)
  (unless (and (%proper-list-p values)
               (every (lambda (value) (and value (symbolp value))) values))
    (funcall condition-maker
             (format nil "~A must be a list of non-nil symbols, got ~S."
                      description values)))
  (copy-list values))

(defun %read-utf8-file (pathname)
  (with-open-file (stream pathname :direction :input :external-format :utf-8)
    (with-output-to-string (output)
      (loop for character = (read-char stream nil nil)
            while character
            do (write-char character output)))))

(defun %string-trim-whitespace (string)
  (string-trim '(#\Space #\Tab #\Newline #\Return) string))


(defun %append-orchestration-event (target event &key flush)
  "Append EVENT to a <SESSION-LOG> or write <SESSION-HANDLE> TARGET."
  (cond
    ((typep target '<session-handle>)
     (session-handle-append-event target event)
     (when flush
       (session-handle-flush target))
     event)
    ((typep target '<session-log>)
     (session-log-append target event))
    (t
     (error 'invalid-orchestration-target
            :reason (format nil "Expected a <SESSION-LOG> or <SESSION-HANDLE>, got ~S."
                            target)))))

(defun %orchestration-log-events (target)
  "Return chronological events from a <SESSION-LOG> or <SESSION-HANDLE> TARGET."
  (cond
    ((typep target '<session-handle>)
     (session-log-events (session-handle-log target)))
    ((typep target '<session-log>)
     (session-log-events target))
    (t
     (error 'invalid-orchestration-target
            :reason (format nil "Expected a <SESSION-LOG> or <SESSION-HANDLE>, got ~S."
                            target)))))

(defun %append-extension (target kind data &key source flush)
  "Append an extension event KIND/DATA to TARGET and return the event."
  (%append-orchestration-event
   target
   (make-extension-event :kind kind :data data :source source)
   :flush flush))

(defun %extension-events (target &key kind)
  "Return extension events from TARGET, optionally filtered by KIND."
  (remove-if-not
   (lambda (event)
     (and (typep event '<extension-event>)
          (or (null kind) (eq kind (extension-event-kind event)))))
   (%orchestration-log-events target)))

(defun %copy-extension-data (event)
  (copy-tree (extension-event-data event)))
