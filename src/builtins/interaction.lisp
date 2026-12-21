(in-package #:lisp-harness.builtins)

(defparameter +builtin-max-artifact-bytes+ 1048576)

(defun %tool-ask-user-question-definition ()
  (make-tool-definition
   :id :ask_user_question
   :description
   "Ask the user a question and wait for their answer through the control host question roundtrip."
   :parameters
   (list (make-tool-parameter :name :prompt :type 'string :required-p t
                              :description "Question text shown to the user.")
         (make-tool-parameter :name :options :type '(or null list)
                              :default nil
                              :description "Optional list of suggested answer strings.")
         (make-tool-parameter :name :context :type '(or null list)
                              :default nil
                              :description "Optional safe context plist/list for the client."))
   :output-type 'string
   :timeout nil
   :host-mode :in-process
   :concurrency-safety :exclusive
   :side-effect-p nil))

(defun %tool-read-artifact-definition ()
  (make-tool-definition
   :id :read_artifact
   :description
   "Retrieve bounded text content from a previously spilled artifact locator (artifact://...)."
   :parameters
   (list (make-tool-parameter :name :locator :type 'string :required-p t
                              :description "Artifact locator or artifact id.")
         (make-tool-parameter :name :offset :type '(integer 0) :default 0
                              :description "Character offset into the artifact content.")
         (make-tool-parameter :name :max-bytes :type '(integer 1) :default 200000
                              :description "Maximum UTF-8 bytes to return (capped at 1048576)."))
   :output-type 'string
   :timeout 15
   :host-mode :in-process
   :concurrency-safety :parallel-safe
   :side-effect-p nil))

(defun builtin-interaction-definitions ()
  (list (%tool-ask-user-question-definition)
        (%tool-read-artifact-definition)))

(defun %make-ask-user-question-handler ()
  (lambda (arguments execution-context)
    (let* ((prompt (getf arguments :prompt))
           (options (getf arguments :options))
           (context (getf arguments :context))
           (hook (tool-execution-context-question-hook execution-context)))
      (unless (and (stringp prompt) (plusp (length prompt)))
        (%builtin-error "Question prompt must be non-empty."))
      (when (and options (not (every #'stringp options)))
        (%builtin-error "Question options must be a list of strings."))
      (unless hook
        (error 'tool-question-error
               :tool-id :ask_user_question
               :reason "No user question hook is configured."))
      (let* ((request
               (make-question-request
                :definition (tool-execution-context-definition execution-context)
                :permission (tool-execution-context-permission execution-context)
                :arguments arguments
                :prompt prompt
                :options options
                :context context
                :execution-context execution-context))
             (answer (request-user-question hook request)))
        (format nil "User answer: ~A"
                (if (stringp answer) answer (format nil "~S" answer)))))))

(defun %make-read-artifact-handler (content-store)
  (lambda (arguments execution-context)
    (declare (ignore execution-context))
    (let* ((locator (getf arguments :locator))
           (offset (max 0 (getf arguments :offset)))
           (max-bytes (min (getf arguments :max-bytes) +builtin-max-artifact-bytes+))
           (content
             (handler-case
                 (content-store-get content-store locator)
               (artifact-not-found (condition)
                 (%builtin-error "Artifact not found: ~A" condition))
               (error (condition)
                 (%builtin-error "Could not read artifact ~A: ~A" locator condition)))))
      (if (>= offset (length content))
          ""
          (let* ((slice (subseq content offset))
                 (text "")
                 (offset-truncated-p nil))
            (multiple-value-setq (text offset-truncated-p)
              (%truncate-utf8 slice max-bytes))
            (if offset-truncated-p
                (format nil "~A~%[artifact truncated at ~D bytes; offset ~D]"
                        text max-bytes offset)
                text))))))

(defun make-interaction-handlers (content-store)
  (list :ask_user_question (%make-ask-user-question-handler)
        :read_artifact (%make-read-artifact-handler content-store)))
