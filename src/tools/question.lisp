(in-package #:lisp-harness.tools)

(defclass <question-request> ()
  ((tool-call :initarg :tool-call
              :initform nil
              :reader question-request-tool-call)
   (definition :initarg :definition
               :initform nil
               :reader question-request-definition)
   (permission :initarg :permission
               :initform nil
               :reader question-request-permission)
   (arguments :initarg :arguments
              :initform nil
              :reader question-request-arguments)
   (prompt :initarg :prompt
           :reader question-request-prompt)
   (options :initarg :options
            :initform nil
            :reader question-request-options)
   (context :initarg :context
            :initform nil
            :reader question-request-context)
   (execution-context :initarg :execution-context
                      :initform nil
                      :reader question-request-execution-context))
  (:documentation "Context passed to a question hook when a tool asks the user for input."))

(defun make-question-request (&key tool-call definition permission arguments
                                   prompt options context execution-context)
  "Create and validate a <QUESTION-REQUEST>."
  (check-type tool-call (or null <tool-call>))
  (check-type definition (or null <tool-definition>))
  (check-type permission (or null <tool-permission>))
  (check-type arguments list)
  (unless (and (stringp prompt) (plusp (length prompt)))
    (error 'invalid-tool-pipeline
           :reason "Question prompt must be a non-empty string."))
  (when (and options (not (listp options)))
    (error 'invalid-tool-pipeline
           :reason "Question options must be NIL or a list."))
  (make-instance '<question-request>
                 :tool-call tool-call
                 :definition definition
                 :permission permission
                 :arguments (copy-tree arguments)
                 :prompt prompt
                 :options (copy-list options)
                 :context (copy-tree context)
                 :execution-context execution-context))

(defclass <question-hook> ()
  ()
  (:documentation "Base class for hooks that obtain user answers for tool questions."))

(defclass <function-question-hook> (<question-hook>)
  ((function :initarg :function
             :reader function-question-hook-function))
  (:documentation "Question hook delegating to a function of one <QUESTION-REQUEST>."))

(defgeneric request-user-question (hook request)
  (:documentation "Ask the user a question described by REQUEST and return the answer.

Implementations block until answered or fail with TOOL-QUESTION-ERROR."))

(defun make-function-question-hook (function)
  "Wrap FUNCTION as a <QUESTION-HOOK>."
  (let ((handler (cond
                   ((functionp function) function)
                   ((and (symbolp function) (fboundp function))
                    (symbol-function function))
                   (t
                    (error 'invalid-tool-question-hook
                           :reason
                           (format nil "Question hook must be a function or fbound symbol, got ~S."
                                   function))))))
    (make-instance '<function-question-hook> :function handler)))

(defmethod request-user-question ((hook <function-question-hook>) request)
  (funcall (function-question-hook-function hook) request))

(defun %normalize-question-hook (hook)
  (cond
    ((null hook) nil)
    ((typep hook '<question-hook>) hook)
    (t (make-function-question-hook hook))))
