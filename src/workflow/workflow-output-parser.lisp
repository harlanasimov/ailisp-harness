(in-package #:ailh-workflow)

;;; RFC-0021 declarative and safe workflow output parsing

(defparameter +workflow-output-parser-types+
  '(:text :string :json :sexp :lines :integer :keyword :number :boolean
    :json-object :json-array)
  "Built-in safe output parser types accepted as declarative specs.")

(defparameter +workflow-output-parser-spec-keys+
  '(:type :parser :key-function :max-depth :separator :strip-empty-p)
  "Allowed keys in a declarative output-parser property list.")

(defun workflow-output-parser-spec-p (value)
  "Return true when VALUE is a declarative output-parser specification."
  (cond
    ((keywordp value) (member value +workflow-output-parser-types+ :test #'eq))
    ((%plist-p value)
     (let ((type (or (getf value :type) (getf value :parser))))
       (and (keywordp type)
            (member type +workflow-output-parser-types+ :test #'eq)
            (loop for (key nil) on value by #'cddr
                  always (member key +workflow-output-parser-spec-keys+ :test #'eq)))))
    (t nil)))

(defun normalize-workflow-output-parser (parser)
  "Normalize PARSER to NIL, a callable, or a validated declarative spec."
  (cond
    ((null parser) nil)
    ((functionp parser) parser)
    ((and (symbolp parser) (fboundp parser)) (symbol-function parser))
    ((workflow-output-parser-spec-p parser) (copy-tree parser))
    ((symbolp parser)
     (error 'invalid-workflow-step
            :reason (format nil "Output parser symbol ~S is not a valid parser type or function."
                            parser)))
    (t
     (error 'invalid-workflow-step
            :reason (format nil "Output parser must be NIL, a function, or a declarative parser spec, got ~S."
                            parser)))))

(defun workflow-output-parser-spec (parser)
  "Return a portable representation of PARSER for hashes and persistence."
  (cond
    ((null parser) nil)
    ((functionp parser) :custom)
    ((and (symbolp parser) (fboundp parser)) :custom)
    ((workflow-output-parser-spec-p parser) (copy-tree parser))
    (t :custom)))

(defun %workflow-parser-type-and-options (parser)
  (cond
    ((keywordp parser) (values parser nil))
    ((%plist-p parser)
     (let ((type (or (getf parser :type) (getf parser :parser))))
       (values type (copy-list parser))))
    (t (values nil nil))))

(defun %workflow-parser-key-function (options)
  (case (getf options :key-function :keyword)
    (:string #'ailh-json:json-key-to-string)
    (otherwise #'ailh-json:json-key-to-keyword)))

(defun %workflow-safe-read-output (output)
  (unless (stringp output)
    (error 'invalid-workflow-execution
           :reason (format nil "S-expression output parser requires a string, got ~S." output)))
  (when (> (length output) (* 1024 1024))
    (error 'invalid-workflow-execution
           :reason "S-expression output exceeds the 1 MiB parser bound."))
  (with-standard-io-syntax
    (with-input-from-string (stream output)
      (let ((*read-eval* nil)
            (*readtable* (copy-readtable nil))
            (eof (gensym "EOF")))
        (let ((form (read stream nil eof)))
          (when (eq form eof)
            (error 'invalid-workflow-execution
                   :reason "S-expression output parser received empty output."))
          (unless (eq (read stream nil eof) eof)
            (error 'invalid-workflow-execution
                   :reason "S-expression output parser rejected trailing data."))
          form)))))

(defun parse-workflow-output (parser activity output)
  "Parse OUTPUT for ACTIVITY using PARSER (callable or declarative spec)."
  (let ((parser (cond
                  ((null parser) nil)
                  ((functionp parser) parser)
                  ((and (symbolp parser) (fboundp parser)) (symbol-function parser))
                  ((workflow-output-parser-spec-p parser) parser)
                  (t (normalize-workflow-output-parser parser)))))
    (cond
      ((null parser) nil)
      ((functionp parser) (funcall parser activity output))
      (t
       (multiple-value-bind (type options)
           (%workflow-parser-type-and-options parser)
         (case type
           ((:text :string) output)
           (:lines
            (let* ((separator (getf options :separator #\Newline))
                   (strip (getf options :strip-empty-p t))
                   (lines (uiop:split-string
                           (or output "")
                           :separator (if (listp separator)
                                          separator
                                          (list separator)))))
              (if strip
                  (remove-if (lambda (line) (zerop (length line))) lines)
                  lines)))
           (:json
            (ailh-json:json-value-to-lisp
             (ailh-json:json-decode (or output ""))
             :key-function (%workflow-parser-key-function options)
             :max-depth (getf options :max-depth 64)))
           (:json-object
            (let* ((value (ailh-json:json-decode (or output "")))
                   (converted (ailh-json:json-value-to-lisp
                               value
                               :key-function (%workflow-parser-key-function options)
                               :max-depth (getf options :max-depth 64))))
              (unless (ailh-json:json-object-p value)
                (error 'invalid-workflow-execution
                       :reason "JSON output is not an object."))
              converted))
           (:json-array
            (let* ((value (ailh-json:json-decode (or output "")))
                   (converted (ailh-json:json-value-to-lisp
                               value
                               :key-function (%workflow-parser-key-function options)
                               :max-depth (getf options :max-depth 64))))
              (unless (ailh-json:json-array-p value)
                (error 'invalid-workflow-execution
                       :reason "JSON output is not an array."))
              converted))
           (:sexp (%workflow-safe-read-output output))
           (:integer (parse-integer (string-trim '(#\Space #\Tab #\Newline #\Return)
                                                 (or output ""))))
           (:number
            (let* ((text (string-trim '(#\Space #\Tab #\Newline #\Return)
                                      (or output "")))
                   (value (handler-case (%workflow-safe-read-output text)
                            (error (condition)
                              (error 'invalid-workflow-execution
                                     :reason (format nil "Number output parser rejected ~S: ~A"
                                                     output condition))))))
              (unless (and (realp value) (not (complexp value)))
                (error 'invalid-workflow-execution
                       :reason (format nil "Number output parser rejected ~S." output)))
              value))
           (:boolean
            (let ((normalized (string-downcase
                               (string-trim '(#\Space #\Tab #\Newline #\Return)
                                            (or output "")))))
              (cond
                ((member normalized '("true" "t" "yes" "1") :test #'string=) t)
                ((member normalized '("false" "nil" "no" "0") :test #'string=) nil)
                (t (error 'invalid-workflow-execution
                          :reason (format nil "Boolean output parser rejected ~S."
                                          output))))))
           (:keyword
            (intern (string-upcase
                     (string-trim '(#\Space #\Tab #\Newline #\Return)
                                  (string-left-trim ":" (or output ""))))
                    :keyword))
           (otherwise
            (error 'invalid-workflow-execution
                   :reason (format nil "Unknown output parser type ~S." type)))))))))
