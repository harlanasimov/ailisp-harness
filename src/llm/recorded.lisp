(in-package #:ailh-llm)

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

(defun %recorded-tool-call-to-datum (call)
  (list :id (tool-call-id call)
        :name (tool-call-name call)
        :arguments (copy-list (tool-call-arguments call))))

(defun %recorded-content-block-to-datum (block)
  (append
   (list (content-block-kind block))
   (cond
     ((typep block 'text-block)
      (list :text (text-block-text block)))
     ((typep block 'reasoning-block)
      (list :text (reasoning-block-text block)))
     ((typep block 'image-block)
      (append (list :uri (image-block-uri block)
                    :media-type (image-block-media-type block)
                    :alt-text (image-block-alt-text block))
              (when (image-block-data block)
                (list :data (image-block-data block)))))
     ((typep block 'file-block)
      (append (list :uri (file-block-uri block)
                    :media-type (file-block-media-type block)
                    :name (file-block-name block)
                    :size (file-block-size block)
                    :digest (file-block-digest block))
              (when (file-block-data block)
                (list :data (file-block-data block)))))
     ((typep block 'audio-block)
      (append (list :uri (audio-block-uri block)
                    :media-type (audio-block-media-type block)
                    :format (audio-block-format block)
                    :mode (audio-block-mode block)
                    :transcript (audio-block-transcript block)
                    :duration (audio-block-duration block)
                    :speaker-id (audio-block-speaker-id block))
              (when (audio-block-data block)
                (list :data (audio-block-data block)))))
     ((typep block 'video-block)
      (list :uri (video-block-uri block)
            :duration (video-block-duration block)
            :frames (mapcar (lambda (frame)
                              (list :video-frame
                                    :timestamp (video-frame-timestamp frame)
                                    :image (%recorded-content-block-to-datum
                                            (video-frame-image frame))
                                    :metadata (video-frame-metadata frame)))
                            (video-block-frames block))))
     ((typep block 'document-block)
      (append (list :uri (document-block-uri block)
                    :media-type (document-block-media-type block)
                    :filename (document-block-filename block)
                    :size (document-block-size block)
                    :digest (document-block-digest block)
                    :text-extraction (document-block-text-extraction block))
              (when (document-block-data block)
                (list :data (document-block-data block)))))
     ((typep block 'json-block)
      (list :value (json-block-value block)
            :schema (json-block-schema block)))
     ((typep block 'refusal-block)
      (list :text (refusal-block-text block)))
     ((typep block 'untrusted-text-block)
      (list :text (untrusted-text-block-text block)
            :source (untrusted-text-block-source block)))
     ((typep block 'tool-result-block)
      (let ((content (tool-result-block-content block)))
        (list :tool-call-id (tool-result-block-tool-call-id block)
              :name (tool-result-block-name block)
              :content (if (stringp content)
                           content
                           (mapcar #'%recorded-content-block-to-datum content))
              :is-error (tool-result-block-error-p block)
              :metadata (tool-result-block-metadata block))))
     ((typep block 'tool-call-block)
      (list :tool-call (%recorded-tool-call-to-datum
                        (tool-call-block-tool-call block))))
     (t
      (%recorded-invalid (format nil "Unsupported content block ~S." block))))))

(defun %recorded-message-to-datum (message)
  (list :role (message-role message)
        :content (message-content message)
        :content-blocks (mapcar #'%recorded-content-block-to-datum
                                (message-content-blocks message))
        :tool-calls (mapcar #'%recorded-tool-call-to-datum
                            (message-tool-calls message))
        :tool-call-id (message-tool-call-id message)
        :tool-name (message-tool-name message)))

(defun %recorded-tool-parameter-to-datum (parameter)
  (list :name (tool-parameter-name parameter)
        :type (tool-parameter-type parameter)
        :description (tool-parameter-description parameter)
        :required-p (tool-parameter-required-p parameter)
        :default (tool-parameter-default parameter)
        :default-supplied-p (tool-parameter-default-supplied-p parameter)))

(defun %recorded-tool-definition-to-datum (definition)
  (list :id (tool-definition-id definition)
        :description (tool-definition-description definition)
        :parameters (mapcar #'%recorded-tool-parameter-to-datum
                            (tool-definition-parameters definition))))

(defun %recorded-request-to-datum (request)
  (list :model (completion-request-model request)
        :messages (mapcar #'%recorded-message-to-datum
                          (completion-request-messages request))
        :temperature (completion-request-temperature request)
        :max-tokens (completion-request-max-tokens request)
        :tools (mapcar #'%recorded-tool-definition-to-datum
                       (completion-request-tools request))))

(defun %recorded-token-usage-to-datum (usage)
  (when usage
    (list :prompt-tokens (token-usage-prompt-tokens usage)
          :completion-tokens (token-usage-completion-tokens usage)
          :total-tokens (token-usage-total-tokens usage))))

(defun %recorded-response-to-datum (response)
  (list :message (%recorded-message-to-datum (completion-response-message response))
        :finish-reason (completion-response-finish-reason response)
        :model (completion-response-model response)
        :usage (%recorded-token-usage-to-datum (completion-response-usage response))))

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

(defun %recorded-error-to-datum (condition)
  (if (typep condition 'provider-error)
      (list :kind (or (ailh-kernel:with-best-effort-value (nil)
       (provider-error-kind condition))
                      (%recorded-error-kind condition))
            :code (ailh-kernel:with-best-effort-value (nil)
       (provider-error-code condition))
            :request-id (ailh-kernel:with-best-effort-value (nil)
       (provider-error-request-id condition))
            :message (provider-error-message condition)
            :status-code (provider-error-status-code condition)
            :retry-after (and (typep condition 'provider-rate-limit-error)
                              (provider-rate-limit-error-retry-after condition)))
      (list :kind :unexpected
            :message (princ-to-string condition))))

(defun %recorded-error-from-datum (datum provider-id)
  (make-provider-error
   (or (getf datum :kind) :generic)
   (or provider-id :recorded)
   :message (or (getf datum :message) "Recorded provider error.")
   :status-code (getf datum :status-code)
   :retry-after (getf datum :retry-after)
   :code (getf datum :code)
   :request-id (getf datum :request-id)))

(defun %recorded-stream-event-timing (event)
  (append
   (when (stream-event-index event)
     (list :index (stream-event-index event)))
   (when (stream-event-elapsed-seconds event)
     (list :elapsed-seconds (stream-event-elapsed-seconds event)))))

(defun %recorded-stream-event-to-datum (event)
  (append
   (cond
     ((typep event 'stream-start)
      (list :stream-start
            :provider-id (stream-start-provider-id event)
            :model (stream-start-model event)))
     ((typep event 'block-start)
      (list :block-start
            :block-index (block-start-block-index event)
            :block-type (block-start-block-type event)
            :metadata (block-start-metadata event)))
     ((typep event 'block-end)
      (list :block-end
            :block-index (block-end-block-index event)
            :block-type (block-end-block-type event)
            :content-block (let ((block (block-end-content-block event)))
                             (and block
                                  (%recorded-content-block-to-datum block)))))
     ((typep event 'text-delta)
      (append (list :text-delta :text (text-delta-text event))
              (when (text-delta-block-index event)
                (list :block-index (text-delta-block-index event)))))
     ((typep event 'reasoning-delta)
      (list :reasoning-delta
            :text (reasoning-delta-text event)
            :block-index (reasoning-delta-block-index event)))
     ((typep event 'tool-call-delta)
      (list :tool-call-delta
            :block-index (tool-call-delta-block-index event)
            :tool-call-id (tool-call-delta-tool-call-id event)
            :tool-call-name (tool-call-delta-tool-call-name event)
            :arguments-delta (copy-list
                              (tool-call-delta-arguments-delta event))))
     ((typep event 'usage-event)
      (list :usage-event
            :usage (%recorded-token-usage-to-datum (usage-event-usage event))))
     ((typep event 'stream-finish)
      (append
       (list :stream-finish
             :finish-reason (stream-finish-finish-reason event)
             :usage (%recorded-token-usage-to-datum (stream-finish-usage event)))
       (when (stream-finish-error event)
         (list :error (%recorded-error-to-datum (stream-finish-error event))))))
     (t
      (%recorded-invalid (format nil "Unsupported stream event ~S." event))))
   (%recorded-stream-event-timing event)))

(defun %recorded-tool-call-from-datum (datum)
  (make-tool-call :id (getf datum :id)
                  :name (getf datum :name)
                  :arguments (getf datum :arguments nil)))

(defun %recorded-content-block-from-datum (datum)
  (unless (and (listp datum) datum)
    (%recorded-invalid (format nil "Recorded content block must be a non-empty list, got ~S."
                               datum)))
  (let ((tag (first datum))
        (plist (rest datum)))
    (unless (and (listp plist) (evenp (length plist)))
      (%recorded-invalid (format nil "Recorded content block body must be a plist, got ~S."
                                 datum)))
    (case tag
      (:text (make-text-block (getf plist :text)))
      (:reasoning (make-reasoning-block (getf plist :text)))
      (:image (make-image-block (getf plist :uri)
                                :media-type (getf plist :media-type)
                                :alt-text (getf plist :alt-text)
                                :data (getf plist :data)))
      (:file (make-file-block (getf plist :uri)
                              :media-type (getf plist :media-type)
                              :name (getf plist :name)
                              :size (getf plist :size)
                              :digest (getf plist :digest)
                              :data (getf plist :data)))
      (:audio (make-audio-block (getf plist :uri)
                                :media-type (getf plist :media-type)
                                :format (getf plist :format)
                                :mode (getf plist :mode :input)
                                :transcript (getf plist :transcript)
                                :duration (getf plist :duration)
                                :speaker-id (getf plist :speaker-id)
                                :data (getf plist :data)))
      (:video
       (make-video-block
        (mapcar (lambda (frame-datum)
                  (unless (and (listp frame-datum)
                               (eq (first frame-datum) :video-frame)
                               (listp (rest frame-datum))
                               (evenp (length (rest frame-datum))))
                    (%recorded-invalid
                     (format nil "Malformed recorded video frame ~S." frame-datum)))
                  (let ((frame-plist (rest frame-datum)))
                    (make-video-frame
                     (getf frame-plist :timestamp)
                     (%recorded-content-block-from-datum
                      (getf frame-plist :image))
                     :metadata (getf frame-plist :metadata))))
                (getf plist :frames))
        :duration (getf plist :duration)
        :uri (getf plist :uri)))
      (:document (make-document-block (getf plist :uri)
                                     :media-type (getf plist :media-type)
                                     :filename (getf plist :filename)
                                     :size (getf plist :size)
                                     :digest (getf plist :digest)
                                     :text-extraction (getf plist :text-extraction)
                                     :data (getf plist :data)))
      (:json (make-json-block (getf plist :value)
                              :schema (getf plist :schema)))
      (:refusal (make-refusal-block (getf plist :text)))
      (:untrusted-text (make-untrusted-text-block (getf plist :text)
                                                  :source (getf plist :source)))
      (:tool-result
       (let ((content (getf plist :content)))
         (make-tool-result-block
          :tool-call-id (getf plist :tool-call-id)
          :name (getf plist :name)
          :content (if (stringp content)
                       content
                       (mapcar #'%recorded-content-block-from-datum content))
          :is-error (getf plist :is-error nil)
          :metadata (getf plist :metadata))))
      (:tool-call
       (make-tool-call-block
        :tool-call (%recorded-tool-call-from-datum (getf plist :tool-call))))
      (otherwise
       (%recorded-invalid (format nil "Unknown recorded content block ~S." datum))))))

(defun %recorded-message-from-datum (datum)
  (make-message (getf datum :role)
                (getf datum :content)
                :content-blocks (mapcar #'%recorded-content-block-from-datum
                                        (getf datum :content-blocks nil))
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
  (unless (and (listp datum) datum)
    (%recorded-invalid (format nil "Recorded stream event must be a non-empty list, got ~S."
                               datum)))
  (let* ((tag (first datum))
         (plist (rest datum))
         (timing (list :index (getf plist :index)
                       :elapsed-seconds (getf plist :elapsed-seconds))))
    (unless (and (listp plist) (evenp (length plist)))
      (%recorded-invalid (format nil "Recorded stream event body must be a plist, got ~S."
                                 datum)))
    (case tag
      (:stream-start
       (apply #'make-stream-start
              (append (list :provider-id (getf plist :provider-id)
                            :model (getf plist :model))
                      timing)))
      ((:content-start :block-start)
       (apply #'make-block-start
              (getf plist :block-index)
              (getf plist :block-type)
              (append (list :metadata (getf plist :metadata)) timing)))
      ((:content-end :block-end)
       (apply #'make-block-end
              (getf plist :block-index)
              (getf plist :block-type)
              (append
               (list :content-block
                     (let ((block (getf plist :content-block)))
                       (and block (%recorded-content-block-from-datum block))))
               timing)))
      (:text-delta
       (apply #'make-text-delta
              (getf plist :text)
              (append (when (getf plist :block-index)
                        (list :block-index (getf plist :block-index)))
                      timing)))
      (:reasoning-delta
       (apply #'make-reasoning-delta
              (getf plist :text)
              (append (list :block-index (getf plist :block-index 0)) timing)))
      (:tool-call-delta
       (apply #'make-tool-call-delta
              (append
               (list :block-index (getf plist :block-index 0)
                     :tool-call-id (getf plist :tool-call-id)
                     :tool-call-name (getf plist :tool-call-name)
                     :arguments-delta (getf plist :arguments-delta))
               timing)))
      (:usage-event
       (apply #'make-usage-event
              (%recorded-token-usage-from-datum (getf plist :usage))
              timing))
      (:stream-finish
       (apply #'make-stream-finish
              (append
               (list :finish-reason (getf plist :finish-reason :stop)
                     :usage (%recorded-token-usage-from-datum (getf plist :usage))
                     :error (let ((error-datum (getf plist :error)))
                              (and error-datum
                                   (%recorded-error-from-datum
                                    error-datum nil))))
               timing)))
      (otherwise
       (%recorded-invalid (format nil "Unknown recorded stream event ~S." datum))))))

;;; Recording provider

(defclass recording-call ()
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
   (error-phase :initarg :error-phase
                :initform nil
                :accessor %recording-call-error-phase)
   (stream-events :initform '()
                  :accessor %recording-call-stream-events))
  (:documentation "Mutable recorded interaction used while capturing provider calls."))

(defun %recording-call-to-plist (call)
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
        (let ((error-plist (list :error (%recording-call-error-datum call))))
          (if (and (eq (recording-call-operation call) :stream)
                   (eq (%recording-call-error-phase call) :stream))
              (append plist
                      (list :events (mapcar #'copy-list
                                            (reverse (%recording-call-stream-events call))))
                      (list :error-phase :stream)
                      error-plist)
              (append plist error-plist))))))

(defclass recording-provider (llm-provider)
  ((inner :initarg :inner
          :reader recording-provider-inner)
   (calls :initform (make-array 0 :adjustable t :fill-pointer 0)
          :reader %recording-provider-calls))
  (:documentation "Provider wrapper that records deterministic serializable interactions."))

(defun make-recording-provider (&key inner (id nil id-supplied-p))
  "Wrap INNER provider and record complete/stream calls as serializable data."
  (check-type inner llm-provider)
  (make-instance 'recording-provider
                 :inner inner
                 :id (if id-supplied-p id (provider-id inner))))

(defun recording-provider-calls (provider)
  "Return recorded interactions in chronological order as fresh plists."
  (check-type provider recording-provider)
  (mapcar #'%recording-call-to-plist
          (coerce (%recording-provider-calls provider) 'list)))

(defun recording-provider-reset (provider)
  "Clear recorded interactions and return PROVIDER."
  (check-type provider recording-provider)
  (setf (fill-pointer (%recording-provider-calls provider)) 0)
  provider)

(defun recording-provider-fixture (provider)
  "Return a serializable recorded-provider fixture plist."
  (check-type provider recording-provider)
  (list :recorded-provider
        :version 1
        :calls (recording-provider-calls provider)))

(defun %record-recording-call (provider call)
  (vector-push-extend call (%recording-provider-calls provider))
  call)

(defmethod provider-complete ((provider recording-provider) request)
  (check-type request completion-request)
  (let ((call (make-instance 'recording-call
                             :operation :complete
                             :request-datum (%recorded-request-to-datum request))))
    (%record-recording-call provider call)
    (handler-case
        (let ((response (provider-complete (recording-provider-inner provider) request)))
          (setf (%recording-call-status call) :ok
                (%recording-call-response-datum call)
                (%recorded-response-to-datum response))
          response)
      (provider-error (condition)
        (setf (%recording-call-status call) :error
              (%recording-call-error-datum call)
              (%recorded-error-to-datum condition))
        (error condition)))))

(defclass recording-stream (llm-stream)
  ((inner :initarg :inner
          :reader recording-stream-inner)
   (call :initarg :call
         :reader recording-stream-call)
   (closed-p :initform nil
             :accessor %recording-stream-closed-p)))

(defmethod llm-stream-next ((stream recording-stream))
  (when (%recording-stream-closed-p stream)
    (return-from llm-stream-next nil))
  (handler-case
      (let ((event (llm-stream-next (recording-stream-inner stream))))
        (when event
          (push (%recorded-stream-event-to-datum event)
                (%recording-call-stream-events (recording-stream-call stream))))
        event)
    (provider-error (condition)
      (setf (%recording-call-status (recording-stream-call stream)) :error
            (%recording-call-error-phase (recording-stream-call stream)) :stream
            (%recording-call-error-datum (recording-stream-call stream))
            (%recorded-error-to-datum condition))
      (error condition))))

(defmethod llm-stream-close ((stream recording-stream))
  (unless (%recording-stream-closed-p stream)
    (setf (%recording-stream-closed-p stream) t)
    (llm-stream-close (recording-stream-inner stream)))
  nil)

(defmethod provider-stream ((provider recording-provider) request)
  (check-type request completion-request)
  (let ((call (make-instance 'recording-call
                             :operation :stream
                             :request-datum (%recorded-request-to-datum request))))
    (%record-recording-call provider call)
    (handler-case
        (let ((stream (provider-stream (recording-provider-inner provider) request)))
          (make-instance 'recording-stream :inner stream :call call))
      (provider-error (condition)
        (setf (%recording-call-status call) :error
              (%recording-call-error-phase call) :setup
              (%recording-call-error-datum call)
              (%recorded-error-to-datum condition))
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

(defclass replay-stream (llm-stream)
  ((events :initarg :events
           :reader replay-stream-events)
   (position :initform 0
             :accessor %replay-stream-position)
   (mid-error :initarg :mid-error
              :initform nil
              :accessor %replay-stream-mid-error)
   (closed-p :initform nil
             :accessor %replay-stream-closed-p)))

(defmethod llm-stream-next ((stream replay-stream))
  (when (%replay-stream-closed-p stream)
    (return-from llm-stream-next nil))
  (let ((position (%replay-stream-position stream))
        (events (replay-stream-events stream)))
    (if (< position (length events))
        (prog1 (nth position events)
          (setf (%replay-stream-position stream) (1+ position)))
        (let ((mid-error (%replay-stream-mid-error stream)))
          (when mid-error
            (setf (%replay-stream-mid-error stream) nil
                  (%replay-stream-position stream) (1+ position))
            (error mid-error))
          nil))))

(defmethod llm-stream-close ((stream replay-stream))
  (setf (%replay-stream-closed-p stream) t)
  nil)

(defclass replay-provider (llm-provider)
  ((fixture :initarg :fixture
            :initform nil
            :reader replay-provider-fixture)
   (calls :initarg :calls
          :reader %replay-provider-calls)
   (position :initform 0
             :accessor %replay-provider-position))
  (:documentation "Deterministic provider that replays recorded fixture calls without credentials."))

(defun make-replay-provider (&key (id :replay) fixture calls)
  "Create a REPLAY-PROVIDER from a recorded-provider FIXTURE or CALLS plist list."
  (when (and fixture calls)
    (%recorded-invalid "Specify either :FIXTURE or :CALLS, not both."))
  (let ((effective-fixture
          (or fixture
              (list :recorded-provider :version 1 :calls (copy-list calls)))))
    (make-instance 'replay-provider
                   :id id
                   :fixture effective-fixture
                   :calls (%recorded-calls-from-fixture effective-fixture))))

(defun replay-provider-remaining (provider)
  "Return the number of recorded calls not yet replayed by PROVIDER."
  (check-type provider replay-provider)
  (- (length (%replay-provider-calls provider))
     (%replay-provider-position provider)))

(defun replay-provider-rewind (provider)
  "Reset PROVIDER to the first recorded call and return PROVIDER."
  (check-type provider replay-provider)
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
           (actual-request (%recorded-request-to-datum request)))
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

(defmethod provider-complete ((provider replay-provider) request)
  (check-type request completion-request)
  (let ((call (%replay-provider-next provider :complete request)))
    (ecase (getf call :status)
      (:error (error (%recorded-error-from-datum (getf call :error)
                                                 (provider-id provider))))
      (:ok (%recorded-response-from-datum (getf call :response))))))

(defmethod provider-stream ((provider replay-provider) request)
  (check-type request completion-request)
  (let ((call (%replay-provider-next provider :stream request)))
    (ecase (getf call :status)
      (:error
       (let ((condition (%recorded-error-from-datum (getf call :error)
                                                    (provider-id provider))))
         (if (eq (getf call :error-phase) :stream)
             (make-instance 'replay-stream
                            :events (mapcar #'%recorded-stream-event-from-datum
                                            (getf call :events nil))
                            :mid-error condition)
             (error condition))))
      (:ok
       (make-instance 'replay-stream
                      :events (mapcar #'%recorded-stream-event-from-datum
                                      (getf call :events nil)))))))
