(in-package #:lisp-harness.tools)

(defun %plist-has-key-p (plist key)
  (loop for (candidate nil) on plist by #'cddr
        thereis (eq candidate key)))

(defclass <tool-parameter> ()
  ((name :initarg :name
         :reader tool-parameter-name)
   (type :initarg :type
         :initform t
         :reader tool-parameter-type)
   (description :initarg :description
                :initform ""
                :reader tool-parameter-description)
   (required-p :initarg :required-p
               :initform nil
               :reader tool-parameter-required-p)
   (default :initarg :default
            :initform nil
            :reader tool-parameter-default)
   (default-supplied-p :initarg :default-supplied-p
                       :initform nil
                       :reader tool-parameter-default-supplied-p))
  (:documentation "Declaration of one named argument accepted by a tool."))

(defmethod initialize-instance :after ((parameter <tool-parameter>) &key)
  (flet ((invalid (reason)
           (error 'invalid-tool-parameter :reason reason)))
    (let ((name (tool-parameter-name parameter))
          (type (tool-parameter-type parameter))
          (description (tool-parameter-description parameter))
          (required-p (tool-parameter-required-p parameter))
          (default-supplied-p (tool-parameter-default-supplied-p parameter))
          (default (tool-parameter-default parameter)))
      (unless (and name (symbolp name))
        (invalid (format nil "Parameter name must be a non-nil symbol, got ~S." name)))
      (unless (stringp description)
        (invalid (format nil "Parameter description must be a string, got ~S." description)))
      (unless (member required-p '(t nil))
        (invalid (format nil "Parameter :REQUIRED-P must be T or NIL, got ~S." required-p)))
      (unless (member default-supplied-p '(t nil))
        (invalid (format nil "Parameter :DEFAULT-SUPPLIED-P must be T or NIL, got ~S."
                         default-supplied-p)))
      (when (and default-supplied-p (not (typep default type)))
        (invalid (format nil "Default value ~S for parameter ~S does not satisfy type ~S."
                         default name type))))))

(defun make-tool-parameter (&key name (type t) (description "") (required-p nil)
                                 (default nil default-supplied-p))
  "Create and validate a <TOOL-PARAMETER>."
  (make-instance '<tool-parameter>
                 :name name
                 :type type
                 :description description
                 :required-p required-p
                 :default default
                 :default-supplied-p default-supplied-p))

(defun %normalize-definition-callback (value description)
  (cond
    ((null value) nil)
    ((functionp value) value)
    ((and (symbolp value) (fboundp value)) (symbol-function value))
    (t
     (error 'invalid-tool-definition
            :reason (format nil "~A must be NIL, a function, or an fbound symbol, got ~S."
                            description value)))))

(defclass <tool-definition> ()
  ((id :initarg :id
       :reader tool-definition-id)
   (description :initarg :description
                :initform ""
                :reader tool-definition-description)
   (parameters :initarg :parameters
               :initform nil
               :reader tool-definition-parameters)
   (output-type :initarg :output-type
                :initform t
                :reader tool-definition-output-type)
   (output-validator :initarg :output-validator
                     :initform nil
                     :reader tool-definition-output-validator)
   (content-projector :initarg :content-projector
                      :initform nil
                      :reader tool-definition-content-projector)
   (timeout :initarg :timeout
            :initform nil
            :reader tool-definition-timeout)
   (host-mode :initarg :host-mode
              :initform :in-process
              :reader tool-definition-host-mode)
   (concurrency-safety :initarg :concurrency-safety
                       :initform :exclusive
                       :reader tool-definition-concurrency-safety)
   (side-effect-p :initarg :side-effect-p
                  :initform nil
                  :reader tool-definition-side-effect-p))
  (:documentation "Provider-independent metadata describing a tool.

A definition contains no executable code; execution is handled separately by a
<TOOL-EXECUTOR>. Optional output schema/projector, timeout, host mode,
concurrency safety, and side-effect classification remain descriptive metadata
used by the M11 execution pipeline."))

(defmethod initialize-instance :after ((definition <tool-definition>) &key)
  (flet ((invalid (reason)
           (error 'invalid-tool-definition :reason reason)))
    (let ((id (tool-definition-id definition))
          (description (tool-definition-description definition))
          (parameters (tool-definition-parameters definition))
          (output-type (tool-definition-output-type definition))
          (timeout (tool-definition-timeout definition))
          (host-mode (tool-definition-host-mode definition))
          (concurrency (tool-definition-concurrency-safety definition))
          (side-effect-p (tool-definition-side-effect-p definition)))
      (unless (and id (symbolp id))
        (invalid (format nil "Tool id must be a non-nil symbol, got ~S." id)))
      (unless (stringp description)
        (invalid (format nil "Tool description must be a string, got ~S." description)))
      (unless (and (listp parameters)
                   (every (lambda (parameter) (typep parameter '<tool-parameter>))
                          parameters))
        (invalid "Tool parameters must be a list of <TOOL-PARAMETER> instances."))
      (let ((seen '()))
        (dolist (parameter parameters)
          (let ((name (tool-parameter-name parameter)))
            (when (member name seen :test #'eq)
              (invalid (format nil "Duplicate parameter name ~S." name)))
            (push name seen))))
      (unless (or (symbolp output-type) (consp output-type))
        (invalid (format nil "Tool output type must be a type specifier, got ~S."
                         output-type)))
      (unless (or (null timeout) (and (realp timeout) (plusp timeout)))
        (invalid (format nil "Tool timeout must be NIL or a positive real, got ~S."
                         timeout)))
      (unless (member host-mode '(:in-process :process :remote) :test #'eq)
        (invalid (format nil "Tool host mode must be :IN-PROCESS, :PROCESS, or :REMOTE, got ~S."
                         host-mode)))
      (unless (member concurrency '(:exclusive :parallel-safe) :test #'eq)
        (invalid (format nil "Tool concurrency safety must be :EXCLUSIVE or :PARALLEL-SAFE, got ~S."
                         concurrency)))
      (unless (member side-effect-p '(t nil))
        (invalid (format nil "Tool side-effect flag must be T or NIL, got ~S."
                         side-effect-p))))
    (setf (slot-value definition 'parameters)
          (copy-list (tool-definition-parameters definition))
          (slot-value definition 'output-validator)
          (%normalize-definition-callback
           (tool-definition-output-validator definition) "Output validator")
          (slot-value definition 'content-projector)
          (%normalize-definition-callback
           (tool-definition-content-projector definition) "Content projector"))))

(defun make-tool-definition (&key id (description "") (parameters nil)
                                  (output-type t) output-validator
                                  content-projector timeout
                                  (host-mode :in-process)
                                  (concurrency-safety :exclusive)
                                  (side-effect-p nil))
  "Create and validate a <TOOL-DEFINITION>."
  (make-instance '<tool-definition>
                 :id id
                 :description description
                 :parameters parameters
                 :output-type output-type
                 :output-validator output-validator
                 :content-projector content-projector
                 :timeout timeout
                 :host-mode host-mode
                 :concurrency-safety concurrency-safety
                 :side-effect-p side-effect-p))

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
