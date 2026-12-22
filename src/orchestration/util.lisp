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
                        (or (not (floatp value))
                            (not (or (sb-ext:float-nan-p value)
                                     (sb-ext:float-infinity-p value))))))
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

(defun %schema-type-matches-p (value type)
  (case type
    ((:any :*) t)
    ((:null nil) (null value))
    ((:string) (stringp value))
    ((:number :real) (and (numberp value) (realp value)))
    ((:integer) (integerp value))
    ((:boolean) (or (eq value t) (null value)))
    ((:symbol) (symbolp value))
    ((:keyword) (keywordp value))
    ((:list :proper-list) (%proper-list-p value))
    ((:array) (or (listp value) (vectorp value)))
    ((:object :plist) (%plist-p value))
    ((:cons) (consp value))
    (otherwise nil)))

(defun %validate-value-schema (value schema condition-maker description)
  "Validate VALUE against the declarative SCHEMA subset used by orchestration APIs."
  (cond
    ((null schema) t)
    ((functionp schema)
     (unless (funcall schema value)
       (funcall condition-maker
                (format nil "~A failed schema validation." description))))
    ((%plist-p schema)
     (let ((type (getf schema :type :any)))
       (unless (%schema-type-matches-p value type)
         (funcall condition-maker
                  (format nil "~A must have schema type ~S, got ~S."
                          description type value)))
       (when (%plist-has-key-p schema :enum)
         (let ((allowed (getf schema :enum)))
           (unless (and (%proper-list-p allowed)
                        (member value allowed :test #'equal))
             (funcall condition-maker
                      (format nil "~A must be one of ~S, got ~S."
                              description allowed value)))))
       (when (and (member type '(:object :plist))
                  (%plist-p value))
         (let ((required (getf schema :required)))
           (when required
             (unless (%proper-list-p required)
               (funcall condition-maker
                        (format nil "~A schema :required must be a proper list." description)))
             (dolist (key required)
               (unless (%plist-has-key-p value key)
                 (funcall condition-maker
                          (format nil "~A is missing required key ~S." description key)))))
           (let ((properties (getf schema :properties)))
             (when properties
               (unless (%plist-p properties)
                 (funcall condition-maker
                          (format nil "~A schema :properties must be a plist." description)))
               (loop for (key sub-schema) on properties by #'cddr
                     do (when (%plist-has-key-p value key)
                          (%validate-value-schema
                           (getf value key) sub-schema condition-maker
                           (format nil "~A key ~S" description key))))))))
       (when (and (member type '(:array :list :proper-list))
                  (%proper-list-p value))
         (let ((item-schema (getf schema :items)))
           (when item-schema
             (loop for item in value
                   for index from 0
                   do (%validate-value-schema
                       item item-schema condition-maker
                       (format nil "~A item ~D" description index))))))))
    (t
     (funcall condition-maker
              (format nil "~A schema must be NIL, a function, or a plist, got ~S."
                      description schema))))
  value)
