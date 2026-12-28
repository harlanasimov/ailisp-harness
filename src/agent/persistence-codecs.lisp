(in-package #:ailh-agent-runtime)

;;; Agent definition and RFC-0007 Run persistence codec registrations

(defun %agent-runtime-event-payload (payload)
  (unless (or (null payload)
              (and (listp payload)
                   (handler-case (progn (length payload) t)
                     (type-error () nil))
                   (evenp (length payload))
                   (loop for (key nil) on payload by #'cddr
                         always (keywordp key))))
    (error 'agent-definition-invalid
           :reason (format nil "Agent runtime event payload must be a property list, got ~S."
                           payload)))
  (copy-tree payload))

(defparameter +model-event-persistent-types+
  '(:model/request-started
    :model/request-completed
    :model/request-failed
    :model/stream-started
    :model/stream-completed
    :model/stream-cancelled)
  "Model lifecycle event types persisted as model-request aggregate events.")

(defparameter +model-event-aggregate-type+ :model-request
  "Persistence aggregate type for model lifecycle events.")

(defparameter +model-event-outbox-destination+ :model-events
  "Default transactional outbox destination for model lifecycle events.")

(defun %model-event-validate-payload (payload)
  (unless (and (listp payload)
               (handler-case (progn (length payload) t)
                 (type-error () nil))
               (evenp (length payload))
               (or (null payload) (keywordp (first payload))))
    (error 'invalid-persistence-codec
           :reason (format nil "Model event payload must be a property list, got ~S."
                           payload)))
  (copy-tree payload))

(defun %model-event-payload-safe (payload)
  (let* ((checked (%model-event-validate-payload payload))
         (safe (if (getf checked :redaction-applied-p)
                   checked
                   (redact-sensitive-data checked))))
    (unless (and (listp safe) (evenp (length safe)))
      (error 'invalid-persistence-codec
             :reason "Redacted model event payload is not a property list."))
    safe))

(defun %model-event-payload-decode (payload)
  (%model-event-validate-payload payload))

(defun model-event-persistent-event (event-type payload
                                     &key event-id metadata idempotency-key)
  "Create a validated PERSISTENT-EVENT for a model lifecycle event.

EVENT-TYPE must be a model lifecycle event type. PAYLOAD is validated and
redacted before persistence; the aggregate id is the payload :REQUEST-ID."
  (unless (member event-type +model-event-persistent-types+ :test #'eq)
    (error 'invalid-persistence-codec
           :reason (format nil "~S is not a model lifecycle event type." event-type)))
  (let* ((safe-payload (%model-event-payload-safe payload))
         (request-id (getf safe-payload :request-id)))
    (unless (and (stringp request-id) (plusp (length request-id)))
      (error 'invalid-persistence-codec
             :reason "Model event payload requires a non-empty string :REQUEST-ID."))
    (make-persistent-event
     :event-id event-id
     :aggregate-type +model-event-aggregate-type+
     :aggregate-id request-id
     :event-type event-type
     :schema-version 1
     :payload safe-payload
     :idempotency-key
     (or idempotency-key
         (format nil "~A:~A" request-id (symbol-name event-type)))
     :metadata metadata
     :correlation-id (or (getf safe-payload :correlation-id)
                         (getf safe-payload :run-id)
                         request-id)
     :causation-id (getf safe-payload :run-id))))

(defun record-model-event (event-store event-type payload
                           &key outbox
                             (outbox-destination +model-event-outbox-destination+)
                             metadata idempotency-key)
  "Append a model event to EVENT-STORE and optionally enqueue it on OUTBOX.

Returns (VALUES PERSISTENT-EVENT OUTBOX-RECORD). Persistence is idempotent per
request/event type through the event-store idempotency index."
  (let* ((event (model-event-persistent-event
                 event-type payload
                 :metadata metadata
                 :idempotency-key idempotency-key))
         (stored (append-event event-store event))
         (record (when outbox
                   (enqueue-outbox outbox stored outbox-destination))))
    (values stored record)))

(defun replay-model-events (event-store request-id &key from-sequence)
  "Replay persisted model events for REQUEST-ID in sequence order."
  (replay-events event-store request-id
                 :aggregate-type +model-event-aggregate-type+
                 :from-sequence from-sequence))

(defun install-model-event-persistence (kernel event-store
                                        &key outbox
                                          (outbox-destination
                                           +model-event-outbox-destination+)
                                          (owner :agent-runtime))
  "Install global model-event listeners that persist events into EVENT-STORE.

When OUTBOX is supplied each stored event is also enqueued for delivery.
Returns the list of listener EFFECTs; listeners are owned by OWNER when
registered inside a plugin lifecycle."
  (loop for event-type in (model-lifecycle-event-types)
        collect
        (let ((type event-type))
          (let ((effect
                  (kernel-listen-event
                   kernel type
                   (lambda (event-context)
                     (record-model-event
                      event-store type
                      (runtime-event-data (event-context-event event-context))
                      :outbox outbox
                      :outbox-destination outbox-destination))
                   :owner owner)))
            (when (and (null (current-resource-owner))
                       (current-plugin-scope))
              (scope-add-resource (current-plugin-scope) effect))
            effect))))

(defun register-agent-runtime-persistence-codecs
    (&optional (registry (current-persistence-codec-registry)))
  "Register agent definition snapshot and runtime event codecs in REGISTRY."
  (register-persistence-snapshot-codec
   registry
   :source-reference "agent-definition"
   :version 1
   :encoder #'agent-definition-data
   :decoder #'agent-definition-from-data
   :owner :agent-runtime
   :metadata (list :category :definition-snapshot
                   :definition-kind :agent
                   :description "Agent definition normalized data")
   :replace t)
  (dolist (event-type '(:agent/definition-registered
                        :agent/definition-version-registered
                        :run/created
                        :run/queued
                        :run/started
                        :run/step-started
                        :run/step-completed
                        :run/waiting
                        :run/resumed
                        :run/finalizing
                        :run/cancelled
                        :run/completed
                        :run/failed
                        :run/timed-out))
    (register-persistence-event-codec
     registry
     :type event-type
     :version 1
     :encoder #'%agent-runtime-event-payload
     :decoder #'%agent-runtime-event-payload
     :owner :agent-runtime
     :metadata (list :category :agent-runtime-event)
     :replace t))
  (dolist (event-type +model-event-persistent-types+)
    (register-persistence-event-codec
     registry
     :type event-type
     :version 1
     :encoder #'%model-event-payload-safe
     :decoder #'%model-event-payload-decode
     :owner :agent-runtime
     :metadata (list :category :model-event
                     :redaction-policy :sensitive-data-redacted
                     :accounting-p t)
     :replace t))
  registry)

(register-agent-runtime-persistence-codecs (current-persistence-codec-registry))
