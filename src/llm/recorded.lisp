(in-package #:lisp-harness.llm)

(defun %recorded-invalid (reason)
  (error 'invalid-recorded-fixture :reason reason))

(defun %recorded-plist-has-key-p (plist key)
  (loop for (candidate nil) on plist by #'cddr
        thereis (eq candidate key)))

(defun %recorded-data-equal-p (left right)
  (cond
    ((and (stringp left) (stringp right)) (string= left right))
    ((and (numberp left) (numberp right)) (= left right))
    ((and (consp left) (consp right))
     (and (%recorded-data-equal-p (car left) (car right))
          (%recorded-data-equal-p (cdr left) (cdr right))))
    (t (equal left right))))

;;; Canonical serializable data conversion

(defun %recorded-tool-call->datum (call)
  (list :id (tool-call-id call)
        :name (tool-call-name call)
        :arguments (copy-list (tool-call-arguments call))))

(defun %recorded-message->datum (message)
  (list :role (message-role message)
        :content (message-content message)
        :tool-calls (mapcar #'%recorded-tool-call->datum
                            (message-tool-calls message))
        :tool-call-id (message-tool-call-id message)
        :tool-name (message-tool-name message)))

(defun %recorded-tool-parameter->datum (parameter)
  (list :name (tool-parameter-name parameter)
        :type (tool-parameter-type parameter)
        :description (tool-parameter-description parameter)
        :required-p (tool-parameter-required-p parameter)
        :default (tool-parameter-default parameter)
        :default-supplied-p (tool-parameter-default-supplied-p parameter)))

(defun %recorded-tool-definition->datum (definition)
  (list :id (tool-definition-id definition)
        :description (tool-definition-description definition)
        :parameters (mapcar #'%recorded-tool-parameter->datum
                            (tool-definition-parameters definition))))

(defun %recorded-request->datum (request)
  (list :model (completion-request-model request)
        :messages (mapcar #'%recorded-message->datum
                          (completion-request-messages request))
        :temperature (completion-request-temperature request)
        :max-tokens (completion-request-max-tokens request)
        :tools (mapcar #'%recorded-tool-definition->datum
                       (completion-request-tools request))))

(defun %recorded-token-usage->datum (usage)
  (when usage
    (list :prompt-tokens (token-usage-prompt-tokens usage)
          :completion-tokens (token-usage-completion-tokens usage)
          :total-tokens (token-usage-total-tokens usage))))

(defun %recorded-response->datum (response)
  (list :message (%recorded-message->datum (completion-response-message response))
        :finish-reason (completion-response-finish-reason response)
        :model (completion-response-model response)
        :usage (%recorded-token-usage->datum (completion-response-usage response))))

(defun %recorded-stream-event->datum (event)
  (cond
    ((typep event '<text-delta>)
     (list :text-delta :text (text-delta-text event)))
    ((typep event '<stream-finish>)
     (list :stream-finish
           :finish-reason (stream-finish-finish-reason event)
           :usage (%recorded-token-usage->datum (stream-finish-usage event))))
    (t
     (%recorded-invalid (format nil "Unsupported stream event ~S." event)))))

(defun %recorded-error-kind (condition)
  (cond
    ((typep condition 'provider-timeout-error) :timeout)
    ((typep condition 'provider-rate-limit-error) :rate-limit)
    ((typep condition 'provider-transient-error) :transient)
    ((typep condition 'provider-authentication-error) :authentication)
    ((typep condition 'provider-invalid-request-error) :invalid-request)
    ((typep condition 'provider-response-error) :response)
    ((typep condition 'provider-unexpected-error) :unexpected)
    (t :generic)))

(defun %recorded-error->datum (condition)
  (list :kind (%recorded-error-kind condition)
        :message (provider-error-message condition)
        :status-code (provider-error-status-code condition)
        :retry-after (and (typep condition 'provider-rate-limit-error)
                          (provider-rate-limit-error-retry-after condition))))

(defun %recorded-tool-call-from-datum (datum)
  (make-tool-call :id (getf datum :id)
                  :name (getf datum :name)
                  :arguments (getf datum :arguments nil)))

(defun %recorded-message-from-datum (datum)
  (make-message (getf datum :role)
                (getf datum :content)
                :tool-calls (mapcar #'%recorded-tool-call-from-datum
                                    (getf datum :tool-calls nil))
                :tool-call-id (getf datum :tool-call-id)
                :tool-name (getf datum :tool-name)))

(defun %recorded-tool-parameter-from-datum (datum)
  (let* ((supplied (getf datum :default-supplied-p nil))
         (arguments
           (append
            (list :name (getf datum :name)
                  :type (getf datum :type)
                  :description (getf datum :description "")
                  :required-p (getf datum :required-p nil))
            (when supplied
              (list :default (getf datum :default))))))
    (apply #'make-tool-parameter arguments)))

(defun %recorded-tool-definition-from-datum (datum)
  (make-tool-definition
   :id (getf datum :id)
   :description (getf datum :description "")
   :parameters (mapcar #'%recorded-tool-parameter-from-datum
                       (getf datum :parameters nil))))

(defun %recorded-token-usage-from-datum (datum)
  (when datum
    (apply #'make-token-usage
           (append (list :prompt-tokens (getf datum :prompt-tokens)
                         :completion-tokens (getf datum :completion-tokens))
                   (when (getf datum :total-tokens)
                     (list :total-tokens (getf datum :total-tokens)))))))

(defun %recorded-response-from-datum (datum)
  (make-completion-response
   :message (%recorded-message-from-datum (getf datum :message))
   :finish-reason (getf datum :finish-reason :stop)
   :model (getf datum :model)
   :usage (%recorded-token-usage-from-datum (getf datum :usage))))

(defun %recorded-stream-event-from-datum (datum)
  (case (first datum)
    (:text-delta
     (make-text-delta (getf (rest datum) :text)))
    (:stream-finish
     (let ((plist (rest datum)))
       (make-stream-finish
        :finish-reason (getf plist :finish-reason :stop)
        :usage (%recorded-token-usage-from-datum (getf plist :usage)))))
    (otherwise
     (%recorded-invalid (format nil "Unknown recorded stream event ~S." datum)))))

(defun %recorded-error-from-datum (datum provider-id)
  (make-provider-error
   (or (getf datum :kind) :generic)
   provider-id
   :message (or (getf datum :message) "Recorded provider error.")
   :status-code (getf datum :status-code)
   :retry-after (getf datum :retry-after)))

;;; Recording provider

(defclass <recording-call> ()
  ((operation :initarg :operation
              :reader recording-call-operation)
   (request-datum :initarg :request-datum
                  :reader recording-call-request-datum)
   (status :initarg :status
           :initform :ok
           :accessor %recording-call-status)
   (response-datum :initarg :response-datum
                   :initform nil
                   :accessor %recording-call-response-datum)
   (error-datum :initarg :error-datum
                :initform nil
                :accessor %recording-call-error-datum)
   (stream-events :initform '()
                  :accessor %recording-call-stream-events))
  (:documentation "Mutable recorded interaction used while capturing provider calls."))

(defun %recording-call->plist (call)
  (let ((plist (list :operation (recording-call-operation call)
                     :request (recording-call-request-datum call)
                     :status (%recording-call-status call))))
    (if (eq (%recording-call-status call) :ok)
        (cond
          ((eq (recording-call-operation call) :stream)
           (append plist
                   (list :events (mapcar #'copy-list
                                         (reverse (%recording-call-stream-events call))))))
          (t
           (append plist
                   (list :response (%recording-call-response-datum call)))))
        (append plist (list :error (%recording-call-error-datum call))))))

(defclass <recording-provider> (<llm-provider>)
  ((inner :initarg :inner
          :reader recording-provider-inner)
   (calls :initform (make-array 0 :adjustable t :fill-pointer 0)
          :reader %recording-provider-calls))
  (:documentation "Provider wrapper that records deterministic serializable interactions."))

(defun make-recording-provider (&key inner (id nil id-supplied-p))
  "Wrap INNER provider and record complete/stream calls as serializable data."
  (check-type inner <llm-provider>)
  (make-instance '<recording-provider>
                 :inner inner
                 :id (if id-supplied-p id (provider-id inner))))

(defun recording-provider-calls (provider)
  "Return recorded interactions in chronological order as fresh plists."
  (check-type provider <recording-provider>)
  (mapcar #'%recording-call->plist
          (coerce (%recording-provider-calls provider) 'list)))

(defun recording-provider-reset (provider)
  "Clear recorded interactions and return PROVIDER."
  (check-type provider <recording-provider>)
  (setf (fill-pointer (%recording-provider-calls provider)) 0)
  provider)

(defun recording-provider-fixture (provider)
  "Return a serializable recorded-provider fixture plist."
  (check-type provider <recording-provider>)
  (list :recorded-provider
        :version 1
        :calls (recording-provider-calls provider)))

(defun %record-recording-call (provider call)
  (vector-push-extend call (%recording-provider-calls provider))
  call)

(defmethod provider-complete ((provider <recording-provider>) request)
  (check-type request <completion-request>)
  (let ((call (make-instance '<recording-call>
                             :operation :complete
                             :request-datum (%recorded-request->datum request))))
    (%record-recording-call provider call)
    (handler-case
        (let ((response (provider-complete (recording-provider-inner provider) request)))
          (setf (%recording-call-status call) :ok
                (%recording-call-response-datum call)
                (%recorded-response->datum response))
          response)
      (provider-error (condition)
        (setf (%recording-call-status call) :error
              (%recording-call-error-datum call)
              (%recorded-error->datum condition))
        (error condition)))))

(defclass <recording-stream> (<llm-stream>)
  ((inner :initarg :inner
          :reader recording-stream-inner)
   (call :initarg :call
         :reader recording-stream-call)
   (closed-p :initform nil
             :accessor %recording-stream-closed-p)))

(defmethod llm-stream-next ((stream <recording-stream>))
  (when (%recording-stream-closed-p stream)
    (return-from llm-stream-next nil))
  (handler-case
      (let ((event (llm-stream-next (recording-stream-inner stream))))
        (when event
          (push (%recorded-stream-event->datum event)
                (%recording-call-stream-events (recording-stream-call stream))))
        event)
    (provider-error (condition)
      (setf (%recording-call-status (recording-stream-call stream)) :error
            (%recording-call-error-datum (recording-stream-call stream))
            (%recorded-error->datum condition))
      (error condition))))

(defmethod llm-stream-close ((stream <recording-stream>))
  (unless (%recording-stream-closed-p stream)
    (setf (%recording-stream-closed-p stream) t)
    (llm-stream-close (recording-stream-inner stream)))
  nil)

(defmethod provider-stream ((provider <recording-provider>) request)
  (check-type request <completion-request>)
  (let ((call (make-instance '<recording-call>
                             :operation :stream
                             :request-datum (%recorded-request->datum request))))
    (%record-recording-call provider call)
    (handler-case
        (let ((stream (provider-stream (recording-provider-inner provider) request)))
          (make-instance '<recording-stream> :inner stream :call call))
      (provider-error (condition)
        (setf (%recording-call-status call) :error
              (%recording-call-error-datum call)
              (%recorded-error->datum condition))
        (error condition)))))

;;; Replay provider

(defun %recorded-validate-fixture (fixture)
  (unless (and (listp fixture)
               (eq :recorded-provider (first fixture)))
    (%recorded-invalid "Fixture must start with :RECORDED-PROVIDER."))
  (let ((plist (rest fixture)))
    (unless (loop for (key nil) on plist by #'cddr never (null key))
      (%recorded-invalid "Recorded provider fixture must be a property list."))
    (unless (eql (getf plist :version) 1)
      (%recorded-invalid (format nil "Unsupported recorded provider fixture version ~S."
                                 (getf plist :version))))
    (let ((calls (getf plist :calls)))
      (unless (listp calls)
        (%recorded-invalid "Recorded provider :CALLS must be a list."))
      (dolist (call calls)
        (unless (and (listp call)
                     (member (getf call :operation) '(:complete :stream) :test #'eq)
                     (%recorded-plist-has-key-p call :request)
                     (member (getf call :status) '(:ok :error) :test #'eq))
          (%recorded-invalid (format nil "Invalid recorded call ~S." call))))
      (copy-list calls))))

(defun %recorded-calls-from-fixture (fixture)
  (when (null fixture)
    (return-from %recorded-calls-from-fixture '()))
  (let ((plist (rest fixture)))
    (%recorded-validate-fixture fixture)
    (getf plist :calls)))

(defclass <replay-stream> (<llm-stream>)
  ((events :initarg :events
           :reader replay-stream-events)
   (position :initform 0
             :accessor %replay-stream-position)
   (closed-p :initform nil
             :accessor %replay-stream-closed-p)))

(defmethod llm-stream-next ((stream <replay-stream>))
  (when (%replay-stream-closed-p stream)
    (return-from llm-stream-next nil))
  (let ((position (%replay-stream-position stream))
        (events (replay-stream-events stream)))
    (if (< position (length events))
        (prog1 (nth position events)
          (setf (%replay-stream-position stream) (1+ position)))
        nil)))

(defmethod llm-stream-close ((stream <replay-stream>))
  (setf (%replay-stream-closed-p stream) t)
  nil)

(defclass <replay-provider> (<llm-provider>)
  ((fixture :initarg :fixture
            :initform nil
            :reader replay-provider-fixture)
   (calls :initarg :calls
          :reader %replay-provider-calls)
   (position :initform 0
             :accessor %replay-provider-position))
  (:documentation "Deterministic provider that replays recorded fixture calls without credentials."))

(defun make-replay-provider (&key (id :replay) fixture calls)
  "Create a <REPLAY-PROVIDER> from a recorded-provider FIXTURE or CALLS plist list."
  (when (and fixture calls)
    (%recorded-invalid "Specify either :FIXTURE or :CALLS, not both."))
  (let ((effective-fixture
          (or fixture
              (list :recorded-provider :version 1 :calls (copy-list calls)))))
    (make-instance '<replay-provider>
                   :id id
                   :fixture effective-fixture
                   :calls (%recorded-calls-from-fixture effective-fixture))))

(defun replay-provider-remaining (provider)
  "Return the number of recorded calls not yet replayed by PROVIDER."
  (check-type provider <replay-provider>)
  (- (length (%replay-provider-calls provider))
     (%replay-provider-position provider)))

(defun replay-provider-rewind (provider)
  "Reset PROVIDER to the first recorded call and return PROVIDER."
  (check-type provider <replay-provider>)
  (setf (%replay-provider-position provider) 0)
  provider)

(defun %replay-provider-next (provider operation request)
  (let* ((calls (%replay-provider-calls provider))
         (position (%replay-provider-position provider)))
    (when (>= position (length calls))
      (error 'recorded-replay-exhausted
             :reason (format nil "No recorded call remains for operation ~S." operation)))
    (let* ((call (nth position calls))
           (recorded-operation (getf call :operation))
           (recorded-request (getf call :request))
           (actual-request (%recorded-request->datum request)))
      (unless (eq operation recorded-operation)
        (error 'recorded-replay-mismatch
               :reason (format nil "Call ~D expected operation ~S, got ~S."
                               position recorded-operation operation)))
      (unless (%recorded-data-equal-p recorded-request actual-request)
        (error 'recorded-replay-mismatch
               :reason (format nil "Call ~D request does not match the recorded request."
                               position)))
      (setf (%replay-provider-position provider) (1+ position))
      call)))

(defmethod provider-complete ((provider <replay-provider>) request)
  (check-type request <completion-request>)
  (let ((call (%replay-provider-next provider :complete request)))
    (ecase (getf call :status)
      (:error (error (%recorded-error-from-datum (getf call :error)
                                                 (provider-id provider))))
      (:ok (%recorded-response-from-datum (getf call :response))))))

(defmethod provider-stream ((provider <replay-provider>) request)
  (check-type request <completion-request>)
  (let ((call (%replay-provider-next provider :stream request)))
    (ecase (getf call :status)
      (:error (error (%recorded-error-from-datum (getf call :error)
                                                 (provider-id provider))))
      (:ok
       (make-instance '<replay-stream>
                      :events (mapcar #'%recorded-stream-event-from-datum
                                      (getf call :events nil)))))))
