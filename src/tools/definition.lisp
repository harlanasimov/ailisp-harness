(in-package #:lisp-harness.tools)

(defun %plist-has-key-p (plist key)
  (loop for (candidate nil) on plist by #'cddr
        thereis (eq candidate key)))

(defun tool-definition-find-parameter (definition name)
  "Return the <TOOL-PARAMETER> named NAME in DEFINITION, or NIL."
  (check-type definition <tool-definition>)
  (find name (tool-definition-parameters definition)
        :key #'tool-parameter-name
        :test #'eq))

(defun validate-tool-arguments (definition arguments)
  "Validate ARGUMENTS against DEFINITION and return a normalized property list.

Unknown and duplicate keys, missing required arguments, and values failing the
parameter type signal INVALID-TOOL-ARGUMENTS. Defaults are applied and the
result is ordered by the definition's parameter order."
  (check-type definition <tool-definition>)
  (flet ((invalid (reason)
           (error 'invalid-tool-arguments
                  :tool-id (tool-definition-id definition)
                  :arguments arguments
                  :reason reason)))
    (unless (and (listp arguments) (evenp (length arguments)))
      (invalid (format nil "Arguments must be a property list, got ~S." arguments)))
    (let ((seen '()))
      (loop for (key nil) on arguments by #'cddr
            do (unless (and key (symbolp key))
                 (invalid (format nil "Argument key ~S must be a non-nil symbol." key)))
               (when (member key seen :test #'eq)
                 (invalid (format nil "Duplicate argument key ~S." key)))
               (push key seen))
      (dolist (key seen)
        (unless (tool-definition-find-parameter definition key)
          (invalid (format nil "Unknown argument key ~S." key)))))
    (let ((normalized '()))
      (dolist (parameter (tool-definition-parameters definition) (nreverse normalized))
        (let* ((name (tool-parameter-name parameter))
               (present (%plist-has-key-p arguments name)))
          (cond
            (present
             (let ((value (getf arguments name)))
               (unless (typep value (tool-parameter-type parameter))
                 (invalid (format nil "Argument ~S must satisfy type ~S, got ~S."
                                  name (tool-parameter-type parameter) value)))
               (push name normalized)
               (push value normalized)))
            ((tool-parameter-default-supplied-p parameter)
             (push name normalized)
             (push (tool-parameter-default parameter) normalized))
            ((tool-parameter-required-p parameter)
             (invalid (format nil "Missing required argument ~S." name)))
            (t nil)))))))


(defun validate-tool-output (definition result &optional execution-context)
  "Validate RESULT against DEFINITION's output type and optional validator.

Returns RESULT when valid; signals INVALID-TOOL-OUTPUT fail-closed when the
type check fails or the validator returns NIL or signals an error."
  (check-type definition <tool-definition>)
  (flet ((invalid (reason)
           (error 'invalid-tool-output
                  :tool-id (tool-definition-id definition)
                  :result result
                  :reason reason)))
    (handler-case
        (unless (typep result (tool-definition-output-type definition))
          (invalid (format nil "Result ~S does not satisfy output type ~S."
                           result (tool-definition-output-type definition))))
      (invalid-tool-output (condition) (error condition))
      (error (condition)
        (invalid (format nil "Output type check failed: ~A" condition))))
    (let ((validator (tool-definition-output-validator definition)))
      (when validator
        (handler-case
            (let ((valid (funcall validator result execution-context)))
              (unless valid
                (invalid "Output validator rejected the result.")))
          (invalid-tool-output (condition) (error condition))
          (error (condition)
            (invalid (format nil "Output validator failed: ~A" condition))))))
    result))

(defun project-tool-output (definition result &optional execution-context)
  "Validate RESULT and return model-visible content using DEFINITION's projector.

Defaults to returning strings unchanged and formatting other values with ~A."
  (check-type definition <tool-definition>)
  (validate-tool-output definition result execution-context)
  (let ((projector (tool-definition-content-projector definition)))
    (if projector
        (handler-case
            (let ((content (funcall projector result execution-context)))
              (unless (stringp content)
                (error 'invalid-tool-output
                       :tool-id (tool-definition-id definition)
                       :result result
                       :reason (format nil "Content projector returned ~S, expected a string."
                                       content)))
              content)
          (invalid-tool-output (condition) (error condition))
          (error (condition)
            (error 'invalid-tool-output
                   :tool-id (tool-definition-id definition)
                   :result result
                   :reason (format nil "Content projector failed: ~A" condition))))
        (if (stringp result)
            result
            (format nil "~A" result)))))
