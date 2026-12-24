(in-package #:ailh-tests)

(defclass recording-plugin (plugin)
  ((events :initarg :events
           :initform nil
           :reader recording-plugin-events)
   (fail-on :initarg :fail-on
            :initform nil
            :reader recording-plugin-fail-on)
   (published-key :initarg :published-key
                  :initform nil
                  :reader recording-plugin-published-key)
   (provided-service :initarg :provided-service
                     :initform nil
                     :reader recording-plugin-provided-service)))

(defun make-recording-plugin (id &key depends-on optional-dependencies
                                    version-requirements (version "0.2.0")
                                    required-service-injections
                                    optional-service-injections
                                    events fail-on published-key
                                    provided-service)
  (make-instance 'recording-plugin
                 :id id
                 :version version
                 :depends-on depends-on
                 :optional-dependencies optional-dependencies
                 :version-requirements version-requirements
                 :required-service-injections required-service-injections
                 :optional-service-injections optional-service-injections
                 :events events
                 :fail-on fail-on
                 :published-key published-key
                 :provided-service provided-service))

(defun make-event-log ()
  (make-array 0 :adjustable t :fill-pointer 0))

(defun record-event (plugin event)
  (let ((events (recording-plugin-events plugin)))
    (unless (null events)
      (vector-push-extend (cons (plugin-id plugin) event) events))))

(defmethod plugin-initialize ((plugin recording-plugin) context)
  (declare (ignore context))
  (record-event plugin :initialize)
  (when (eq (recording-plugin-fail-on plugin) :initialize)
    (error "Synthetic initialize failure for ~S." (plugin-id plugin)))
  plugin)

(defmethod plugin-start ((plugin recording-plugin) context)
  (record-event plugin :start)
  (when (eq (recording-plugin-fail-on plugin) :start)
    (error "Synthetic start failure for ~S." (plugin-id plugin)))
  (when (recording-plugin-published-key plugin)
    (context-set context (recording-plugin-published-key plugin) :started))
  (let ((spec (recording-plugin-provided-service plugin)))
    (when spec
      (let ((id (getf spec :id))
            (value (getf spec :value))
            (contract-version (getf spec :contract-version "1.0")))
        (if (getf spec :scope-p)
            (scope-provide-service (current-plugin-scope) id
                                   :value value
                                   :contract-version contract-version)
            (plugin-provide-service id
                                    :value value
                                    :contract-version contract-version)))))
  plugin)

(defmethod plugin-stop ((plugin recording-plugin) context)
  (record-event plugin :stop)
  (when (recording-plugin-published-key plugin)
    (context-remove context (recording-plugin-published-key plugin)))
  (when (eq (recording-plugin-fail-on plugin) :stop)
    (error "Synthetic stop failure for ~S." (plugin-id plugin)))
  plugin)
