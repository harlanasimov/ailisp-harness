(in-package #:lisp-harness.llm)

(defclass <fake-provider> (<llm-provider>)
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
- a <COMPLETION-RESPONSE>: returned as-is;
- an error condition: signaled;
- a plist: :CONTENT, :FINISH-REASON, :USAGE, :MODEL, :DELAY, :TOOL-CALLS
  (list of <TOOL-CALL> objects or (:ID ... :NAME ... :ARGUMENTS ...) plists),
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
  (make-instance '<fake-provider>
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
  (check-type provider <fake-provider>)
  (mapcar #'copy-list (coerce (%fake-provider-calls provider) 'list)))

(defun fake-provider-clear-calls (provider)
  "Clear recorded calls on PROVIDER and return PROVIDER."
  (check-type provider <fake-provider>)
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
         (sleep delay)))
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
                                 :retry-after (getf spec :retry-after)))
           ((and (%plist-has-key-p spec :kind) (getf spec :kind))
            (make-provider-error (getf spec :kind)
                                 (provider-id provider)
                                 :message (getf spec :message)
                                 :cause (getf spec :cause)
                                 :status-code (getf spec :status)
                                 :retry-after (getf spec :retry-after)))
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
    ((typep usage '<token-usage>) usage)
    ((listp usage) (apply #'make-token-usage usage))
    (t
     (error 'provider-response-error
            :provider-id (provider-id provider)
            :message (format nil "Invalid usage ~S for fake provider ~S."
                             usage (provider-id provider))))))

(defun %normalize-fake-tool-call (provider spec)
  (cond
    ((typep spec '<tool-call>) spec)
    ((and (listp spec) spec)
     (make-tool-call :id (getf spec :id)
                     :name (getf spec :name)
                     :arguments (getf spec :arguments nil)))
    (t
     (error 'provider-response-error
            :provider-id (provider-id provider)
            :message (format nil "Invalid fake tool call ~S." spec)))))

(defun %process-fake-complete-behavior (provider request behavior)
  (cond
    ((typep behavior 'error)
     (error behavior))
    ((stringp behavior)
     (make-completion-response
      :message (make-assistant-message behavior)
      :finish-reason :stop
      :model (completion-request-model request)))
    ((typep behavior '<completion-response>)
     behavior)
    ((and (listp behavior) behavior)
     (%fake-delay provider behavior :delay)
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
            (content (getf behavior :content ""))
            (finish-reason (getf behavior :finish-reason
                                 (if tool-calls :tool-calls :stop)))
            (usage (%normalize-usage provider (getf behavior :usage)))
            (model (getf behavior :model (completion-request-model request))))
       (unless (stringp content)
         (error 'provider-response-error
                :provider-id (provider-id provider)
                :message (format nil "Fake completion :CONTENT must be a string, got ~S."
                                 content)))
       (make-completion-response
        :message (make-assistant-message content :tool-calls tool-calls)
        :finish-reason finish-reason
        :model model
        :usage usage)))
    (t
     (error 'provider-response-error
            :provider-id (provider-id provider)
            :message (format nil "Invalid fake completion behavior ~S." behavior)))))

(defclass <fake-stream> (<llm-stream>)
  ((events :initarg :events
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
   (closed-p :initform nil
             :accessor %fake-stream-closed-p)))

(defun %make-fake-stream (events &key mid-error after chunk-delay)
  (make-instance '<fake-stream>
                 :events (coerce events 'vector)
                 :mid-error mid-error
                 :after after
                 :chunk-delay chunk-delay))

(defmethod llm-stream-next ((stream <fake-stream>))
  (when (%fake-stream-closed-p stream)
    (return-from llm-stream-next nil))
  (let ((delay (%fake-stream-chunk-delay stream)))
    (when (and delay (plusp delay))
      (sleep delay)))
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

(defmethod llm-stream-close ((stream <fake-stream>))
  (setf (%fake-stream-closed-p stream) t)
  nil)

(defun %normalize-stream-event (provider event)
  (cond
    ((stringp event) (make-text-delta event))
    ((typep event '<stream-event>) event)
    (t
     (error 'provider-response-error
            :provider-id (provider-id provider)
            :message (format nil "Invalid fake stream event ~S." event)))))

(defun %process-fake-stream-behavior (provider request behavior)
  (declare (ignore request))
  (cond
    ((typep behavior 'error)
     (error behavior))
    ((stringp behavior)
     (%make-fake-stream (list (make-text-delta behavior)
                              (make-stream-finish))))
    ((and (listp behavior) behavior)
     (%fake-delay provider behavior :delay)
     (let ((setup-error (%fake-behavior-error provider behavior)))
       (when setup-error
         (error setup-error)))
     (let* ((events
              (if (%plist-has-key-p behavior :events)
                  (mapcar (lambda (event) (%normalize-stream-event provider event))
                          (getf behavior :events))
                  (let ((deltas (getf behavior :deltas nil))
                        (finish-reason (getf behavior :finish-reason :stop))
                        (usage (%normalize-usage provider (getf behavior :usage))))
                    (unless (listp deltas)
                      (error 'provider-response-error
                             :provider-id (provider-id provider)
                             :message (format nil "Fake stream :DELTAS must be a list, got ~S."
                                              deltas)))
                    (append (mapcar #'make-text-delta deltas)
                            (list (make-stream-finish :finish-reason finish-reason
                                                      :usage usage))))))
            (mid-spec (getf behavior :mid-error))
            (mid-error (when mid-spec (%fake-error-spec provider mid-spec)))
            (after (getf behavior :after))
            (chunk-delay (getf behavior :chunk-delay)))
       (when (and mid-error (not (and (integerp after) (>= after 0))))
         (error 'provider-response-error
                :provider-id (provider-id provider)
                :message "Fake stream behavior with :MID-ERROR requires non-negative integer :AFTER."))
       (when (and chunk-delay (not (and (realp chunk-delay) (>= chunk-delay 0))))
         (error 'provider-response-error
                :provider-id (provider-id provider)
                :message (format nil "Invalid :CHUNK-DELAY ~S for fake provider ~S."
                                 chunk-delay (provider-id provider))))
       (%make-fake-stream events
                          :mid-error mid-error
                          :after after
                          :chunk-delay chunk-delay)))
    (t
     (error 'provider-response-error
            :provider-id (provider-id provider)
            :message (format nil "Invalid fake stream behavior ~S." behavior)))))

(defmethod provider-complete ((provider <fake-provider>) request)
  (check-type request <completion-request>)
  (%record-fake-call provider :complete request)
  (%process-fake-complete-behavior
   provider
   request
   (%pop-fake-behavior provider "completion" 'responses 'last-response)))

(defmethod provider-stream ((provider <fake-provider>) request)
  (check-type request <completion-request>)
  (%record-fake-call provider :stream request)
  (%process-fake-stream-behavior
   provider
   request
   (%pop-fake-behavior provider "stream" 'stream-responses 'last-stream-response)))
