(in-package #:lisp-harness.control)

;;; UI-neutral, plugin-extensible human command registry

(defclass <human-command> ()
  ((name :initarg :name :reader human-command-name)
   (description :initarg :description :reader human-command-description)
   (usage :initarg :usage :initform nil :reader human-command-usage)
   (handler :initarg :handler :reader human-command-handler)
   (source :initarg :source :initform nil :reader human-command-source))
  (:documentation "A slash/human command that is dispatched outside the model conversation."))

(defclass <human-command-registry> ()
  ((commands :initform (make-hash-table :test #'equal) :reader %human-command-table)
   (order :initform '() :accessor %human-command-order))
  (:documentation "Ordered registry of human commands keyed by normalized command name."))

(defun %normalize-human-command-name (name)
  (let ((text (cond
                ((stringp name) name)
                ((symbolp name) (symbol-name name))
                (t (princ-to-string name)))))
    (string-downcase (string-left-trim "/" (string-trim '(#\Space #\Tab #\Return) text)))))

(defun make-human-command (&key name description usage handler source)
  "Create a validated <HUMAN-COMMAND>."
  (unless (and (stringp name) (plusp (length name)))
    (error 'invalid-control-request
           :reason (format nil "Human command name must be a non-empty string, got ~S." name)))
  (unless (and (stringp description) (plusp (length description)))
    (error 'invalid-control-request
           :reason "Human command description must be a non-empty string."))
  (unless (and handler (or (functionp handler)
                           (and (symbolp handler) (fboundp handler))))
    (error 'invalid-control-request
           :reason "Human command handler must be a function or fbound symbol."))
  (when (and usage (not (stringp usage)))
    (error 'invalid-control-request
           :reason "Human command usage must be NIL or a string."))
  (make-instance '<human-command>
                 :name (%normalize-human-command-name name)
                 :description description
                 :usage usage
                 :handler (if (symbolp handler) (symbol-function handler) handler)
                 :source source))

(defun make-human-command-registry ()
  "Create an empty <HUMAN-COMMAND-REGISTRY>."
  (make-instance '<human-command-registry>))

(defun register-human-command (registry name &key description usage handler source)
  "Register a human command in REGISTRY, replacing an existing command with the same name."
  (check-type registry <human-command-registry>)
  (let ((command (if (typep name '<human-command>)
                     name
                     (make-human-command
                      :name name
                      :description (or description (format nil "Command ~A." name))
                      :usage usage
                      :handler handler
                      :source source))))
    (let ((normalized (human-command-name command)))
      (unless (nth-value 1 (gethash normalized (%human-command-table registry)))
        (setf (%human-command-order registry)
              (append (%human-command-order registry) (list normalized))))
      (setf (gethash normalized (%human-command-table registry)) command))
    command))

(defun find-human-command (registry name)
  "Return the <HUMAN-COMMAND> named NAME in REGISTRY, or NIL."
  (check-type registry <human-command-registry>)
  (when (and name (or (stringp name) (symbolp name)))
    (gethash (%normalize-human-command-name name) (%human-command-table registry))))

(defun human-command-names (registry)
  "Return registered command names in deterministic registration order."
  (check-type registry <human-command-registry>)
  (copy-list (%human-command-order registry)))

(defun human-command-descriptions (registry)
  "Return a list of command summary plists for help rendering."
  (check-type registry <human-command-registry>)
  (loop for name in (%human-command-order registry)
        for command = (gethash name (%human-command-table registry))
        collect (list :name name
                      :description (human-command-description command)
                      :usage (human-command-usage command))))

(defun parse-human-command (line)
  "Parse LINE as a slash command and return a plist, or NIL when not a command.

The result is (:NAME \"help\" :ARGUMENTS \"session list\" :RAW \"/help session list\")."
  (when (stringp line)
    (let ((trimmed (string-trim '(#\Space #\Tab #\Return) line)))
      (when (and (plusp (length trimmed)) (char= (char trimmed 0) #\/))
        (let* ((space (position-if (lambda (character)
                                     (member character '(#\Space #\Tab)))
                                   trimmed :start 1))
               (name (if space
                         (subseq trimmed 1 space)
                         (subseq trimmed 1)))
               (arguments (if space
                              (string-trim '(#\Space #\Tab) (subseq trimmed space))
                              "")))
          (when (plusp (length name))
            (list :name (%normalize-human-command-name name)
                  :arguments arguments
                  :raw trimmed)))))))

(defun dispatch-human-command (registry name arguments handler-context)
  "Invoke command NAME with ARGUMENTS and HANDLER-CONTEXT plist.

Returns the handler's result plist. Signals INVALID-CONTROL-REQUEST for an
unknown command or malformed handler result."
  (check-type registry <human-command-registry>)
  (let ((command (find-human-command registry name)))
    (unless command
      (error 'invalid-control-request
             :reason (format nil "Unknown human command ~A." name)))
    (let ((result (funcall (human-command-handler command)
                           (or arguments "")
                           (append (list :command (human-command-name command)
                                         :arguments (or arguments ""))
                                   handler-context))))
      (unless (and (listp result) (evenp (length result)))
        (error 'invalid-control-request
               :reason (format nil "Human command ~A returned malformed result ~S."
                               (human-command-name command) result)))
      result)))
