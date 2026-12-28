(in-package #:ailh-llm)

(defclass fake-provider (llm-provider)
  ((responses :initarg :responses
              :initform nil
              :accessor %fake-provider-responses)
   (stream-responses :initarg :stream-responses
                     :initform nil
                     :accessor %fake-provider-stream-responses)
   (last-response :initform nil
                  :accessor %fake-provider-last-response)
   (last-stream-response :initform nil
                         :accessor %fake-provider-last-stream-response)
   (calls :initform (make-array 0 :adjustable t :fill-pointer 0)
          :reader %fake-provider-calls))
  (:documentation "Deterministic scripted provider for tests and local development.

Completion behaviors are consumed from RESPONSES; stream behaviors from
STREAM-RESPONSES. The last behavior repeats after the script is exhausted.

Completion behavior forms:
- a string: successful assistant text response;
- a COMPLETION-RESPONSE: returned as-is;
- an error condition: signaled;
- a plist: :CONTENT, :FINISH-REASON, :USAGE, :MODEL, :DELAY, :TOOL-CALLS
  (list of TOOL-CALL objects or (:ID ... :NAME ... :ARGUMENTS ...) plists),
  and either :ERROR (condition or error spec) or
  :KIND/:STATUS/:MESSAGE/:CAUSE/:RETRY-AFTER.

Stream behavior forms:
- a string: one text delta followed by a :STOP finish;
- an error condition: signaled;
- a plist: :DELAY, :EVENTS or :DELTAS/:FINISH-REASON/:USAGE, :CHUNK-DELAY,
  setup error keys as above, and optional :MID-ERROR (error spec) with
  non-negative :AFTER event count."))

(defun make-fake-provider (&key (id :fake) responses stream-responses)
  "Create a deterministic fake provider with scripted RESPONSES and STREAM-RESPONSES."
  (check-type responses list)
  (check-type stream-responses list)
  (dolist (behavior (append responses stream-responses))
    (when (null behavior)
      (error 'provider-response-error
             :provider-id id
             :message "Fake provider behaviors must not be NIL.")))
  (make-instance 'fake-provider
                 :id id
                 :responses (copy-list responses)
                 :stream-responses (copy-list stream-responses)))

(defun %record-fake-call (provider operation request)
  (vector-push-extend (list :operation operation :request request)
                      (%fake-provider-calls provider))
  request)

(defun fake-provider-calls (provider)
  "Return recorded calls to PROVIDER in chronological order.

Each call is a plist (:OPERATION :COMPLETE-or-:STREAM :REQUEST request)."
  (check-type provider fake-provider)
  (mapcar #'copy-list (coerce (%fake-provider-calls provider) 'list)))

(defun fake-provider-clear-calls (provider)
  "Clear recorded calls on PROVIDER and return PROVIDER."
  (check-type provider fake-provider)
  (setf (fill-pointer (%fake-provider-calls provider)) 0)
  provider)

(defun %pop-fake-behavior (provider description queue-slot last-slot)
  (let ((queue (slot-value provider queue-slot)))
    (cond
      (queue
       (let ((behavior (pop queue)))
         (setf (slot-value provider queue-slot) queue)
         (setf (slot-value provider last-slot) behavior)
         behavior))
      ((slot-value provider last-slot)
       (slot-value provider last-slot))
      (t
       (error 'provider-response-error
              :provider-id (provider-id provider)
              :message (format nil "Fake provider ~S has no scripted ~A behavior."
                               (provider-id provider) description))))))

(defun %plist-has-key-p (plist key)
  (loop for (candidate nil) on plist by #'cddr
        thereis (eq candidate key)))

(defun %fake-delay (provider behavior key)
  (let ((delay (getf behavior key)))
    (cond
      ((null delay) nil)
      ((and (realp delay) (not (minusp delay)))
       (when (plusp delay)
         (platform-sleep delay)))
      (t
       (error 'provider-response-error
              :provider-id (provider-id provider)
              :message (format nil "Invalid ~S delay ~S for fake provider ~S."
                               key delay (provider-id provider)))))))

(defun %fake-error-spec (provider spec)
  (flet ((invalid ()
           (error 'provider-response-error
                  :provider-id (provider-id provider)
                  :message (format nil "Invalid fake error spec ~S." spec))))
    (cond
      ((typep spec 'error) spec)
      ((and (listp spec) spec)
       (let ((condition (and (%plist-has-key-p spec :condition)
                             (getf spec :condition))))
         (cond
           (condition
            (unless (typep condition 'error)
              (invalid))
            condition)
           ((and (%plist-has-key-p spec :status) (getf spec :status))
            (map-provider-status (provider-id provider)
                                 (getf spec :status)
                                 :message (getf spec :message)
                                 :cause (getf spec :cause)
                                 :retry-after (getf spec :retry-after)
                                 :code (getf spec :code)
                                 :request-id (getf spec :request-id)))
           ((and (%plist-has-key-p spec :kind) (getf spec :kind))
            (make-provider-error (getf spec :kind)
                                 (provider-id provider)
                                 :message (getf spec :message)
                                 :cause (getf spec :cause)
                                 :status-code (getf spec :status)
                                 :retry-after (getf spec :retry-after)
                                 :code (getf spec :code)
                                 :request-id (getf spec :request-id)))
           (t (invalid)))))
      (t (invalid)))))

(defun %fake-behavior-error (provider behavior)
  (cond
    ((and (%plist-has-key-p behavior :error) (getf behavior :error))
     (%fake-error-spec provider (getf behavior :error)))
    ((or (and (%plist-has-key-p behavior :status) (getf behavior :status))
         (and (%plist-has-key-p behavior :kind) (getf behavior :kind)))
     (%fake-error-spec provider behavior))
    (t nil)))

(defun %normalize-usage (provider usage)
  (cond
    ((null usage) nil)
    ((typep usage 'token-usage) usage)
    ((listp usage) (apply #'make-token-usage usage))
    (t
     (error 'provider-response-error
            :provider-id (provider-id provider)
            :message (format nil "Invalid usage ~S for fake provider ~S."
                             usage (provider-id provider))))))

(defun %normalize-fake-tool-call (provider spec)
  (cond
    ((typep spec 'tool-call) spec)
    ((and (listp spec) spec)
     (make-tool-call :id (getf spec :id)
                     :name (getf spec :name)
                     :arguments (getf spec :arguments nil)))
    (t
     (error 'provider-response-error
            :provider-id (provider-id provider)
            :message (format nil "Invalid fake tool call ~S." spec)))))

(defun %normalize-fake-content-block (provider spec)
  (cond
    ((typep spec 'content-block) spec)
    ((and (listp spec) spec)
     (let ((tag (first spec))
           (body (rest spec)))
       (unless (and (listp body) (evenp (length body)))
         (error 'provider-response-error
                :provider-id (provider-id provider)
                :message (format nil "Fake content block body must be a property list, got ~S."
                                 spec)))
       (case tag
         (:text-block
          (make-text-block (or (getf body :text)
                               (error 'provider-response-error
                                      :provider-id (provider-id provider)
                                      :message "Fake :TEXT-BLOCK requires :TEXT."))))
         (:reasoning-block
          (make-reasoning-block (or (getf body :text)
                                    (error 'provider-response-error
                                           :provider-id (provider-id provider)
                                           :message "Fake :REASONING-BLOCK requires :TEXT."))))
         (:image-block
          (make-image-block (getf body :uri)
                            :media-type (getf body :media-type)
                            :alt-text (getf body :alt-text)
                            :data (getf body :data)))
         (:file-block
          (make-file-block (getf body :uri)
                           :media-type (getf body :media-type)
                           :name (getf body :name)
                           :size (getf body :size)
                           :digest (getf body :digest)
                           :data (getf body :data)))
         (:audio-block
          (make-audio-block (getf body :uri)
                            :media-type (getf body :media-type)
                            :format (getf body :format)
                            :mode (getf body :mode :input)
                            :transcript (getf body :transcript)
                            :duration (getf body :duration)
                            :speaker-id (getf body :speaker-id)
                            :data (getf body :data)))
         (:video-block
          (make-video-block
           (mapcar (lambda (frame)
                     (if (typep frame 'video-frame)
                         frame
                         (make-video-frame
                          (getf frame :timestamp)
                          (%normalize-fake-content-block provider
                                                         (getf frame :image))
                          :metadata (getf frame :metadata))))
                   (getf body :frames))
           :duration (getf body :duration)
           :uri (getf body :uri)))
         (:document-block
          (make-document-block (getf body :uri)
                               :media-type (getf body :media-type)
                               :filename (getf body :filename)
                               :size (getf body :size)
                               :digest (getf body :digest)
                               :text-extraction (getf body :text-extraction)
                               :data (getf body :data)))
         (:json-block
          (make-json-block (getf body :value)
                           :schema (getf body :schema)))
         (:refusal-block
          (make-refusal-block (getf body :text)))
         (:untrusted-text-block
          (make-untrusted-text-block (getf body :text)
                                     :source (getf body :source)))
         (:tool-result-block
          (make-tool-result-block
           :tool-call-id (getf body :tool-call-id)
           :name (getf body :name)
           :content (let ((content (getf body :content)))
                      (if (stringp content)
                          content
                          (mapcar (lambda (nested)
                                    (%normalize-fake-content-block provider nested))
                                  content)))
           :is-error (getf body :is-error nil)
           :metadata (getf body :metadata)))
         (:tool-call-block
          (make-tool-call-block :tool-call (getf body :tool-call)
                                :id (getf body :id)
                                :name (getf body :name)
                                :arguments (getf body :arguments)))
         (otherwise
          (error 'provider-response-error
                 :provider-id (provider-id provider)
                 :message (format nil "Unknown fake content block spec ~S." spec))))))
    (t
     (error 'provider-response-error
            :provider-id (provider-id provider)
            :message (format nil "Invalid fake content block ~S." spec)))))

(defun %fake-malformed-error (provider behavior description)
  (make-provider-error :response
                       (provider-id provider)
                       :code :malformed-data
                       :request-id (getf behavior :request-id)
                       :message (or (getf behavior :message)
                                    (format nil "Fake provider ~S generated malformed ~A."
                                            (provider-id provider) description))))

(defun %process-fake-complete-behavior (provider request behavior)
  (cond
    ((typep behavior 'error)
     (error behavior))
    ((stringp behavior)
     (make-completion-response
      :message (make-assistant-message behavior)
      :finish-reason :stop
      :model (completion-request-model request)))
    ((typep behavior 'completion-response)
     behavior)
    ((and (listp behavior) behavior)
     (%fake-delay provider behavior :delay)
     (when (getf behavior :malformed-data)
       (error (%fake-malformed-error provider behavior "completion response")))
     (let ((error-condition (%fake-behavior-error provider behavior)))
       (when error-condition
         (error error-condition)))
     (let* ((has-tool-calls (%plist-has-key-p behavior :tool-calls))
            (tool-call-specs (when has-tool-calls (getf behavior :tool-calls)))
            (tool-calls
              (progn
                (when (and has-tool-calls (not (listp tool-call-specs)))
                  (error 'provider-response-error
                         :provider-id (provider-id provider)
                         :message (format nil "Fake completion :TOOL-CALLS must be a list, got ~S."
                                          tool-call-specs)))
                (mapcar (lambda (spec) (%normalize-fake-tool-call provider spec))
                        tool-call-specs)))
            (has-blocks (%plist-has-key-p behavior :content-blocks))
            (block-specs (when has-blocks (getf behavior :content-blocks)))
            (blocks (progn
                      (when (and has-blocks (not (listp block-specs)))
                        (error 'provider-response-error
                               :provider-id (provider-id provider)
                               :message "Fake completion :CONTENT-BLOCKS must be a list."))
                      (mapcar (lambda (spec) (%normalize-fake-content-block provider spec))
                              block-specs)))
            (has-content (%plist-has-key-p behavior :content))
            (content (cond
                       (has-content (getf behavior :content))
                       (has-blocks nil)
                       (t "")))
            (message (make-assistant-message content
                                             :tool-calls tool-calls
                                             :content-blocks blocks))
            (effective-tool-calls (message-tool-calls message))
            (finish-reason (getf behavior :finish-reason
                                 (if effective-tool-calls :tool-calls :stop)))
            (usage (%normalize-usage provider (getf behavior :usage)))
            (model (getf behavior :model (completion-request-model request))))
       (make-completion-response
        :message message
        :finish-reason finish-reason
        :model model
        :usage usage)))
    (t
     (error 'provider-response-error
            :provider-id (provider-id provider)
            :message (format nil "Invalid fake completion behavior ~S." behavior)))))

(defclass fake-stream (llm-stream)
  ((provider-id :initarg :provider-id
                :initform nil
                :reader %fake-stream-provider-id)
   (request :initarg :request
            :initform nil
            :reader %fake-stream-request)
   (stream-start-emitted-p :initform nil
                           :accessor %fake-stream-start-emitted-p)
   (events :initarg :events
           :initform #()
           :reader %fake-stream-events)
   (position :initform 0
             :accessor %fake-stream-position)
   (mid-error :initarg :mid-error
              :initform nil
              :reader %fake-stream-mid-error)
   (after :initarg :after
          :initform nil
          :reader %fake-stream-after)
   (chunk-delay :initarg :chunk-delay
                :initform nil
                :reader %fake-stream-chunk-delay)
   (cancel-after :initarg :cancel-after
                 :initform nil
                 :reader %fake-stream-cancel-after)
   (stall-after :initarg :stall-after
                :initform nil
                :reader %fake-stream-stall-after)
   (stall-delay :initarg :stall-delay
                :initform nil
                :reader %fake-stream-stall-delay)
   (stall-triggered-p :initform nil
                      :accessor %fake-stream-stall-triggered-p)
   (cancelled-p :initform nil
                :accessor %fake-stream-cancelled-p)
   (closed-p :initform nil
             :accessor %fake-stream-closed-p)))

(defun %make-fake-stream (events &key provider-id request mid-error after chunk-delay
                                     cancel-after stall-after stall-delay)
  (make-instance 'fake-stream
                 :provider-id provider-id
                 :request request
                 :request-id (and request (completion-request-id request))
                 :events (coerce events 'vector)
                 :mid-error mid-error
                 :after after
                 :chunk-delay chunk-delay
                 :cancel-after cancel-after
                 :stall-after stall-after
                 :stall-delay stall-delay))

(defun %fake-stream-delay-pump (stream delay)
  (let ((remaining (float delay)))
    (loop while (plusp remaining)
          while (not (or (%fake-stream-closed-p stream)
                         (%fake-stream-cancelled-p stream)))
          do (let ((step (min 0.01 remaining)))
               (platform-sleep step)
               (decf remaining step)))))

(defmethod llm-stream-next ((stream fake-stream))
  (when (or (%fake-stream-closed-p stream)
            (%fake-stream-cancelled-p stream))
    (return-from llm-stream-next nil))
  (unless (%fake-stream-start-emitted-p stream)
    (setf (%fake-stream-start-emitted-p stream) t)
    (let ((request (%fake-stream-request stream)))
      (return-from llm-stream-next
        (make-stream-start
         :provider-id (%fake-stream-provider-id stream)
         :model (and request (completion-request-model request))
         :request-id (and request (completion-request-id request))))))
  (let ((delay (%fake-stream-chunk-delay stream)))
    (when (and delay (plusp delay))
      (%fake-stream-delay-pump stream delay)))
  (when (or (%fake-stream-closed-p stream)
            (%fake-stream-cancelled-p stream))
    (return-from llm-stream-next nil))
  (let ((cancel-after (%fake-stream-cancel-after stream)))
    (when (and cancel-after
               (>= (%fake-stream-position stream) cancel-after))
      (setf (%fake-stream-cancelled-p stream) t
            (%fake-stream-closed-p stream) t)
      (error 'llm-stream-cancelled
             :provider-id (%fake-stream-provider-id stream)
             :reason "Fake stream scenario cancelled cooperatively.")))
  (let ((stall-after (%fake-stream-stall-after stream))
        (stall-delay (%fake-stream-stall-delay stream)))
    (when (and stall-after
               (>= (%fake-stream-position stream) stall-after)
               (not (%fake-stream-stall-triggered-p stream)))
      (setf (%fake-stream-stall-triggered-p stream) t)
      (%fake-stream-delay-pump stream (or stall-delay 0.0))
      (when (or (%fake-stream-closed-p stream)
                (%fake-stream-cancelled-p stream))
        (return-from llm-stream-next nil))))
  (let ((mid-error (%fake-stream-mid-error stream))
        (after (%fake-stream-after stream)))
    (when (and mid-error after
               (>= (%fake-stream-position stream) after))
      (setf (%fake-stream-closed-p stream) t)
      (error mid-error)))
  (let ((position (%fake-stream-position stream))
        (events (%fake-stream-events stream)))
    (if (< position (length events))
        (prog1 (aref events position)
          (setf (%fake-stream-position stream) (1+ position)))
        nil)))

(defmethod llm-stream-close ((stream fake-stream))
  (setf (%fake-stream-closed-p stream) t)
  nil)

(defmethod llm-stream-cancel ((stream fake-stream))
  (setf (%fake-stream-cancelled-p stream) t
        (%fake-stream-closed-p stream) t)
  nil)

(defun %fake-tagged-plist (spec)
  (let ((body (rest spec)))
    (unless (and (listp body) (evenp (length body)))
      (error 'provider-response-error
             :message (format nil "Fake stream event spec must have a property list body, got ~S."
                              spec)))
    body))

(defun %normalize-stream-event (provider event)
  (cond
    ((stringp event) (make-text-delta event))
    ((typep event 'stream-event) event)
    ((and (listp event) event)
     (let ((tag (first event))
           (body (%fake-tagged-plist event)))
       (flet ((invalid (reason)
                (error 'provider-response-error
                       :provider-id (provider-id provider)
                       :message reason)))
         (case tag
           (:block-start
            (make-block-start (or (getf body :block-index)
                                  (invalid "Fake :BLOCK-START requires :BLOCK-INDEX."))
                              (or (getf body :block-type)
                                  (invalid "Fake :BLOCK-START requires :BLOCK-TYPE."))
                              :metadata (getf body :metadata)
                              :index (getf body :index)
                              :elapsed-seconds (getf body :elapsed-seconds)))
           (:block-end
            (make-block-end (or (getf body :block-index)
                                (invalid "Fake :BLOCK-END requires :BLOCK-INDEX."))
                            (or (getf body :block-type)
                                (invalid "Fake :BLOCK-END requires :BLOCK-TYPE."))
                            :content-block
                            (let ((spec (getf body :content-block)))
                              (and spec (%normalize-fake-content-block provider spec)))
                            :index (getf body :index)
                            :elapsed-seconds (getf body :elapsed-seconds)))
           (:text-delta
            (make-text-delta (or (getf body :text)
                                 (invalid "Fake :TEXT-DELTA requires :TEXT."))
                             :block-index (getf body :block-index)
                             :index (getf body :index)
                             :elapsed-seconds (getf body :elapsed-seconds)))
           (:reasoning-delta
            (make-reasoning-delta (or (getf body :text)
                                      (invalid "Fake :REASONING-DELTA requires :TEXT."))
                                  :block-index (getf body :block-index 0)
                                  :index (getf body :index)
                                  :elapsed-seconds (getf body :elapsed-seconds)))
           (:tool-call-delta
            (make-tool-call-delta
             :block-index (getf body :block-index 0)
             :tool-call-id (getf body :tool-call-id)
             :tool-call-name (getf body :tool-call-name)
             :arguments-delta (getf body :arguments-delta)
             :index (getf body :index)
             :elapsed-seconds (getf body :elapsed-seconds)))
           (:usage-event
            (let ((usage (getf body :usage)))
              (make-usage-event (%normalize-usage provider usage)
                                :index (getf body :index)
                                :elapsed-seconds (getf body :elapsed-seconds))))
           (:stream-finish
            (make-stream-finish
             :finish-reason (getf body :finish-reason :stop)
             :usage (%normalize-usage provider (getf body :usage))
             :error (getf body :error)
             :index (getf body :index)
             :elapsed-seconds (getf body :elapsed-seconds)))
           (otherwise
            (invalid (format nil "Unknown fake stream event spec ~S." event)))))))
    (t
     (error 'provider-response-error
            :provider-id (provider-id provider)
            :message (format nil "Invalid fake stream event ~S." event)))))

(defun %apply-fake-timings (provider events timings)
  (unless (listp timings)
    (error 'provider-response-error
           :provider-id (provider-id provider)
           :message "Fake stream :TIMINGS must be a list."))
  (unless (= (length events) (length timings))
    (error 'provider-response-error
           :provider-id (provider-id provider)
           :message (format nil "Fake stream :TIMINGS length ~D does not match event count ~D."
                            (length timings) (length events))))
  (loop for event in events
        for timing in timings
        do (unless (or (null timing)
                       (and (realp timing) (>= timing 0)))
             (error 'provider-response-error
                    :provider-id (provider-id provider)
                    :message (format nil "Invalid fake stream timing ~S." timing)))
           (when timing
             (setf (slot-value event 'elapsed-seconds) timing)))
  events)

(defun %fake-terminal-stream-events (finish-reason usage)
  (append (when usage
            (list (make-usage-event usage)))
          (list (make-stream-finish :finish-reason finish-reason :usage usage))))

(defun %fake-text-block-events (deltas finish-reason usage)
  (append (list (make-block-start 0 :text))
          (mapcar (lambda (text)
                    (make-text-delta text :block-index 0))
                  deltas)
          (list (make-block-end 0 :text))
          (%fake-terminal-stream-events finish-reason usage)))

(defun %fake-tool-call-delta-events (provider specs finish-reason usage)
  (unless (listp specs)
    (error 'provider-response-error
           :provider-id (provider-id provider)
           :message "Fake stream :TOOL-CALL-DELTAS must be a list."))
  (let ((events (list (make-block-start 0 :tool-call))))
    (dolist (spec specs)
      (unless (and (listp spec) (evenp (length spec)))
        (error 'provider-response-error
               :provider-id (provider-id provider)
               :message (format nil "Fake tool-call delta must be a property list, got ~S."
                                spec)))
      (setf events
            (append events
                    (list (make-tool-call-delta
                           :block-index (getf spec :block-index 0)
                           :tool-call-id (or (getf spec :tool-call-id)
                                             (getf spec :id))
                           :tool-call-name (or (getf spec :tool-call-name)
                                               (getf spec :name))
                           :arguments-delta (or (getf spec :arguments-delta)
                                                (getf spec :arguments)))))))
    (append events
            (list (make-block-end 0 :tool-call))
            (%fake-terminal-stream-events finish-reason usage))))

(defun %fake-stream-stall-settings (provider behavior)
  (let ((stall-after (getf behavior :stall-after))
        (stall-delay (getf behavior :stall-delay))
        (stall-spec (when (%plist-has-key-p behavior :stream-stall)
                      (getf behavior :stream-stall))))
    (when stall-spec
      (cond
        ((eq stall-spec t)
         (setf stall-after (or stall-after 0)))
        ((listp stall-spec)
         (setf stall-after (or (getf stall-spec :after) stall-after)
               stall-delay (or (getf stall-spec :delay) stall-delay)))
        (t
         (error 'provider-response-error
                :provider-id (provider-id provider)
                :message "Fake :STREAM-STALL must be T or a (:AFTER N :DELAY seconds) plist."))))
    (when (and stall-after
               (not (and (integerp stall-after) (>= stall-after 0))))
      (error 'provider-response-error
             :provider-id (provider-id provider)
             :message (format nil "Fake stream :STALL-AFTER must be a non-negative integer, got ~S."
                              stall-after)))
    (when (and stall-delay
               (not (and (realp stall-delay) (>= stall-delay 0))))
      (error 'provider-response-error
             :provider-id (provider-id provider)
             :message (format nil "Fake stream :STALL-DELAY must be a non-negative real, got ~S."
                              stall-delay)))
    (when (and stall-after (null stall-delay))
      (error 'provider-response-error
             :provider-id (provider-id provider)
             :message "Fake stream stall requires :STALL-DELAY / {:DELAY seconds}."))
    (values stall-after stall-delay)))

(defun %fake-partial-disconnect-condition (provider behavior after)
  (make-provider-error
   :transient
   (provider-id provider)
   :code :partial-disconnect
   :request-id (getf behavior :request-id)
   :message (or (getf behavior :message)
                (format nil "Fake stream disconnected after ~D events." after))))

(defun %fake-stream-events-from-behavior (provider behavior finish-reason usage)
  (cond
    ((%plist-has-key-p behavior :events)
     (let ((specs (getf behavior :events)))
       (unless (listp specs)
         (error 'provider-response-error
                :provider-id (provider-id provider)
                :message "Fake stream :EVENTS must be a list."))
       (mapcar (lambda (event) (%normalize-stream-event provider event))
               specs)))
    ((and (%plist-has-key-p behavior :empty-response)
          (getf behavior :empty-response))
     (%fake-terminal-stream-events finish-reason usage))
    ((%plist-has-key-p behavior :tool-call-deltas)
     (%fake-tool-call-delta-events provider
                                   (getf behavior :tool-call-deltas)
                                   finish-reason
                                   usage))
    (t
     (let ((deltas (getf behavior :deltas nil)))
       (unless (listp deltas)
         (error 'provider-response-error
                :provider-id (provider-id provider)
                :message (format nil "Fake stream :DELTAS must be a list, got ~S."
                                 deltas)))
       (%fake-text-block-events deltas finish-reason usage)))))

(defun %process-fake-stream-behavior (provider request behavior)
  (cond
    ((typep behavior 'error)
     (error behavior))
    ((stringp behavior)
     (%make-fake-stream (%fake-text-block-events (list behavior) :stop nil)
                        :provider-id (provider-id provider)
                        :request request))
    ((and (listp behavior) behavior)
     (%fake-delay provider behavior :delay)
     (when (getf behavior :malformed-data)
       (error (%fake-malformed-error provider behavior "stream event")))
     (when (and (%plist-has-key-p behavior :empty-response)
                (not (member (getf behavior :empty-response) '(t nil))))
       (error 'provider-response-error
              :provider-id (provider-id provider)
              :message "Fake :EMPTY-RESPONSE must be T or NIL."))
     (let ((setup-error (%fake-behavior-error provider behavior)))
       (when setup-error
         (error setup-error)))
     (let* ((finish-reason (getf behavior :finish-reason :stop))
            (usage (%normalize-usage provider (getf behavior :usage)))
            (events (%fake-stream-events-from-behavior
                     provider behavior finish-reason usage))
            (events (if (%plist-has-key-p behavior :timings)
                        (%apply-fake-timings provider events
                                             (getf behavior :timings))
                        events))
            (mid-spec (getf behavior :mid-error))
            (mid-error (when mid-spec (%fake-error-spec provider mid-spec)))
            (after (getf behavior :after))
            (partial (when (%plist-has-key-p behavior :partial-disconnect)
                       (getf behavior :partial-disconnect)))
            (mid-error
              (if mid-error
                  mid-error
                  (when partial
                    (let ((disconnect-after
                            (cond
                              ((integerp partial) partial)
                              ((eq partial t) after)
                              (t
                               (error 'provider-response-error
                                      :provider-id (provider-id provider)
                                      :message "Fake :PARTIAL-DISCONNECT must be T or a non-negative integer.")))))
                      (setf after disconnect-after)
                      (%fake-partial-disconnect-condition provider behavior
                                                          disconnect-after)))))
            (chunk-delay (getf behavior :chunk-delay))
            (cancel-after (getf behavior :cancel-after)))
       (when (and mid-error (not (and (integerp after) (>= after 0))))
         (error 'provider-response-error
                :provider-id (provider-id provider)
                :message "Fake stream behavior with mid-stream failure requires non-negative integer :AFTER / :PARTIAL-DISCONNECT."))
       (when (and chunk-delay (not (and (realp chunk-delay) (>= chunk-delay 0))))
         (error 'provider-response-error
                :provider-id (provider-id provider)
                :message (format nil "Invalid :CHUNK-DELAY ~S for fake provider ~S."
                                 chunk-delay (provider-id provider))))
       (when (and cancel-after
                  (not (and (integerp cancel-after) (>= cancel-after 0))))
         (error 'provider-response-error
                :provider-id (provider-id provider)
                :message (format nil "Fake stream :CANCEL-AFTER must be a non-negative integer, got ~S."
                                 cancel-after)))
       (multiple-value-bind (stall-after stall-delay)
           (%fake-stream-stall-settings provider behavior)
         (%make-fake-stream events
                            :provider-id (provider-id provider)
                            :request request
                            :mid-error mid-error
                            :after after
                            :chunk-delay chunk-delay
                            :cancel-after cancel-after
                            :stall-after stall-after
                            :stall-delay stall-delay))))
    (t
     (error 'provider-response-error
            :provider-id (provider-id provider)
            :message (format nil "Invalid fake stream behavior ~S." behavior)))))

(defmethod provider-complete ((provider fake-provider) request)
  (check-type request completion-request)
  (%record-fake-call provider :complete request)
  (%process-fake-complete-behavior
   provider
   request
   (%pop-fake-behavior provider "completion" 'responses 'last-response)))

(defmethod provider-stream ((provider fake-provider) request)
  (check-type request completion-request)
  (%record-fake-call provider :stream request)
  (%process-fake-stream-behavior
   provider
   request
   (%pop-fake-behavior provider "stream" 'stream-responses 'last-stream-response)))
