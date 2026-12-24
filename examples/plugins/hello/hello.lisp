(in-package #:ailh-plugin-hello)

(defconstant +greeting-service-key+ :ailh-plugin-hello/greeting
  "Context key under which the HELLO plugin publishes its greeting service.")

(defconstant +greeting-service-id+ :hello/greeting
  "Kernel service id under which the HELLO plugin registers its greeting service.")

(defparameter +greeting-service-contract-version+ "1.0"
  "Contract version for the HELLO greeting service.")

(defconstant +greet-event-type+ :hello/greet
  "Typed event accepted by the HELLO plugin listener.

Event data may contain :RECIPIENT; the handler returns the greeting string.")

(defparameter +hello-plugin-version+ "1.0.0")
(defparameter +hello-plugin-min-runtime-version+ "0.3.1")

(defun format-greeting (greeting recipient &key (punctuation "!"))
  "Return a deterministic greeting for GREETING, RECIPIENT, and PUNCTUATION."
  (check-type greeting string)
  (check-type recipient string)
  (check-type punctuation string)
  (if (zerop (length recipient))
      (format nil "~A~A" greeting punctuation)
      (format nil "~A, ~A~A" greeting recipient punctuation)))

(defclass greeting-service ()
  ((greeting :initarg :greeting
             :reader greeting-service-greeting)
   (recipient :initarg :recipient
              :reader greeting-service-recipient)
   (punctuation :initarg :punctuation
                :initform "!"
                :reader greeting-service-punctuation))
  (:documentation "Greeting service published by the HELLO plugin.

It is a plain CLOS value shared through the kernel service registry, the
plugin context, and the plugin scope contribution namespace."))

(defun greeting-message (service &optional recipient)
  "Return SERVICE's greeting, optionally addressed to RECIPIENT.

When RECIPIENT is omitted, the configured default recipient is used."
  (check-type service greeting-service)
  (check-type recipient (or null string))
  (format-greeting (greeting-service-greeting service)
                   (or recipient (greeting-service-recipient service))
                   :punctuation (greeting-service-punctuation service)))

(defclass hello-plugin (plugin)
  ((service :initarg :service
            :initform nil
            :accessor hello-plugin-service))
  (:documentation "Reference plugin that provides a configurable greeting service.

While started it publishes a greeting service in the kernel context and service
registry, exposes a scoped contribution, and answers :HELLO/GREET typed events.
All contributions are attached to the plugin scope and disposed on stop."))

(defmethod plugin-config-spec ((plugin hello-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :greeting
                          :type 'string
                          :default "Hello")
        (make-config-spec :recipient
                          :type 'string
                          :default "AILisp Harness")
        (make-config-spec :punctuation
                          :type 'string
                          :default "!")))

(defun make-hello-plugin (&key (id :hello) (version +hello-plugin-version+)
                               greeting recipient punctuation)
  "Create a HELLO plugin with the given plugin ID, version, and greeting config."
  (make-instance 'hello-plugin
                 :id id
                 :name "Hello Plugin"
                 :version version
                 :runtime-min-version +hello-plugin-min-runtime-version+
                 :manifest-version 1
                 :service-contracts
                 (list (list :id +greeting-service-id+
                             :version +greeting-service-contract-version+))
                 :config (append (when greeting (list :greeting greeting))
                                 (when recipient (list :recipient recipient))
                                 (when punctuation (list :punctuation punctuation)))))

(defun hello-plugin-greeting (plugin)
  "Return the greeting message configured for PLUGIN.

The configured service is used when initialized; otherwise a preview is
formatted directly from the validated configuration."
  (check-type plugin hello-plugin)
  (let ((service (hello-plugin-service plugin)))
    (if service
        (greeting-message service)
        (format-greeting (plugin-config-value plugin :greeting)
                         (plugin-config-value plugin :recipient)
                         :punctuation (plugin-config-value plugin :punctuation)))))

(defmethod plugin-initialize ((plugin hello-plugin) context)
  (declare (ignore context))
  (setf (hello-plugin-service plugin)
        (make-instance 'greeting-service
                       :greeting (plugin-config-value plugin :greeting)
                       :recipient (plugin-config-value plugin :recipient)
                       :punctuation (plugin-config-value plugin :punctuation)))
  plugin)

(defmethod plugin-start ((plugin hello-plugin) context)
  (let ((service (or (hello-plugin-service plugin)
                     (progn
                       (plugin-initialize plugin context)
                       (hello-plugin-service plugin)))))
    (plugin-register-effect
     (lambda () (context-remove context +greeting-service-key+))
     :description "remove HELLO greeting service from kernel context")
    (context-set context +greeting-service-key+ service)
    (plugin-provide-service +greeting-service-id+
                            :value service
                            :scope :singleton
                            :contract-version +greeting-service-contract-version+)
    (plugin-contribute :hello :greeting service)
    (plugin-listen-event +greet-event-type+
                         (lambda (event-context)
                           (let* ((event (event-context-event event-context))
                                  (data (runtime-event-data event)))
                             (greeting-message service (getf data :recipient)))))
    plugin))

(defmethod plugin-stop ((plugin hello-plugin) context)
  (context-remove context +greeting-service-key+)
  (setf (hello-plugin-service plugin) nil)
  plugin)

(defmethod plugin-dispose ((plugin hello-plugin) context)
  (declare (ignore context))
  (setf (hello-plugin-service plugin) nil)
  plugin)

(defmethod plugin-health ((plugin hello-plugin) context)
  (if (and (hello-plugin-service plugin)
           (context-has-p context +greeting-service-key+))
      :healthy
      :degraded))
