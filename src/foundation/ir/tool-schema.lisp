(in-package #:ailh-ir)

(defclass tool-call ()
  ((id :initarg :id
       :reader tool-call-id)
   (name :initarg :name
         :reader tool-call-name)
   (arguments :initarg :arguments
              :initform nil
              :reader tool-call-arguments))
  (:documentation "Model-requested invocation of a tool.

ID is a non-empty string used to correlate the invocation with its observation.
NAME is a non-nil symbol identifying the tool. ARGUMENTS is a property list
mapping non-nil symbol keys to values."))

(defmethod initialize-instance :after ((call tool-call) &key)
  (let ((id (tool-call-id call))
        (name (tool-call-name call))
        (arguments (tool-call-arguments call)))
    (unless (and (stringp id) (plusp (length id)))
      (error 'invalid-tool-call
             :reason (format nil "Tool call id must be a non-empty string, got ~S." id)))
    (unless (and name (symbolp name))
      (error 'invalid-tool-call
             :reason (format nil "Tool call name must be a non-nil symbol, got ~S." name)))
    (unless (and (listp arguments) (evenp (length arguments)))
      (error 'invalid-tool-call
             :reason (format nil "Tool call arguments must be a property list, got ~S."
                             arguments)))
    (loop for (key nil) on arguments by #'cddr
          do (unless (and key (symbolp key))
               (error 'invalid-tool-call
                      :reason (format nil "Tool call argument key ~S must be a non-nil symbol."
                                      key))))
    (setf (slot-value call 'arguments) (copy-list arguments))))

(defun make-tool-call (&key id name (arguments nil))
  "Create and validate a TOOL-CALL."
  (make-instance 'tool-call :id id :name name :arguments arguments))

(defclass tool-parameter ()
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

(defmethod initialize-instance :after ((parameter tool-parameter) &key)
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
  "Create and validate a TOOL-PARAMETER."
  (make-instance 'tool-parameter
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

(defclass tool-definition ()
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
TOOL-EXECUTOR. Optional output schema/projector, timeout, host mode,
concurrency safety, and side-effect classification remain descriptive metadata
used by the execution pipeline."))

(defmethod initialize-instance :after ((definition tool-definition) &key)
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
                   (every (lambda (parameter) (typep parameter 'tool-parameter))
                          parameters))
        (invalid "Tool parameters must be a list of TOOL-PARAMETER instances."))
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
  "Create and validate a TOOL-DEFINITION."
  (make-instance 'tool-definition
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

(defun %tool-definition-content (definition)
  (list :id (tool-definition-id definition)
        :description (tool-definition-description definition)
        :parameters
        (mapcar (lambda (parameter)
                  (let ((entry
                          (list :name (tool-parameter-name parameter)
                                :type (tool-parameter-type parameter)
                                :description (tool-parameter-description parameter)
                                :required-p (tool-parameter-required-p parameter))))
                    (when (tool-parameter-default-supplied-p parameter)
                      (setf entry (append entry
                                          (list :default (tool-parameter-default parameter)))))
                    entry))
                (tool-definition-parameters definition))
        :output-type (tool-definition-output-type definition)
        :output-validator-p (not (null (tool-definition-output-validator definition)))
        :content-projector-p (not (null (tool-definition-content-projector definition)))
        :timeout (tool-definition-timeout definition)
        :host-mode (tool-definition-host-mode definition)
        :concurrency-safety (tool-definition-concurrency-safety definition)
        :side-effect-p (tool-definition-side-effect-p definition)))

(defmethod definition-descriptor-of ((definition tool-definition))
  (make-definition-descriptor
   :id (tool-definition-id definition)
   :kind :tool
   :version +definition-default-version+
   :schema :tool-definition-v1
   :source :builtin
   :owner :tools
   :status :active
   :metadata (list :description (tool-definition-description definition))
   :content (%tool-definition-content definition)))
