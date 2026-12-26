(in-package #:ailh-persistence)

;;; Domain-owned codec and snapshot registration

(defclass persistence-codec ()
  ((kind :initarg :kind
         :reader persistence-codec-kind)
   (key :initarg :key
        :reader persistence-codec-key)
   (version :initarg :version
            :initform 1
            :reader persistence-codec-version)
   (encoder :initarg :encoder
            :reader persistence-codec-encoder)
   (decoder :initarg :decoder
            :reader persistence-codec-decoder)
   (owner :initarg :owner
          :initform nil
          :reader persistence-codec-owner)
   (metadata :initarg :metadata
             :initform nil
             :reader persistence-codec-metadata))
  (:documentation "Versioned persistence codec registered by an owning domain."))

(defclass persistence-codec-registry ()
  ((codecs :initform (make-hash-table :test #'equal)
           :reader %persistence-codec-table)
   (lock :initform (%thread-lock "persistence-codec-registry")
         :reader %persistence-codec-lock))
  (:documentation "Thread-safe registry of event payload and definition snapshot codecs."))

(defun make-persistence-codec-registry ()
  "Create an empty PERSISTENCE-CODEC-REGISTRY."
  (make-instance 'persistence-codec-registry))

(defvar *persistence-codec-registry* (make-persistence-codec-registry)
  "Default persistence codec registry populated by owning domain registrations.")

(defun current-persistence-codec-registry ()
  "Return the current persistence codec registry."
  *persistence-codec-registry*)

(defmacro with-persistence-codec-registry ((registry) &body body)
  "Evaluate BODY with REGISTRY bound as the current persistence codec registry."
  `(let ((*persistence-codec-registry* ,registry))
     ,@body))

(defun %persistence-codec-registry (registry)
  (check-type registry persistence-codec-registry)
  registry)

(defun %persistence-codec-metadata-valid-p (metadata)
  (or (null metadata) (%proper-plist-p metadata)))

(defun %validate-persistence-codec (kind key version encoder decoder owner metadata)
  (unless (and kind (keywordp kind))
    (error 'invalid-persistence-codec
           :reason (format nil "Codec kind must be a non-nil keyword, got ~S." kind)))
  (cond
    ((eq kind :event)
     (unless (and key (symbolp key))
       (error 'invalid-persistence-codec
              :reason (format nil "Event codec key must be a non-nil symbol, got ~S." key))))
    ((eq kind :snapshot)
     (unless (%non-empty-string-p key)
       (error 'invalid-persistence-codec
              :reason (format nil "Snapshot codec key must be a non-empty string, got ~S." key))))
    (t
     (unless (or (and key (symbolp key)) (%non-empty-string-p key))
       (error 'invalid-persistence-codec
              :reason (format nil "Codec key must be a non-nil symbol or non-empty string, got ~S."
                              key)))))
  (unless (and (integerp version) (plusp version))
    (error 'invalid-persistence-codec
           :reason (format nil "Codec version must be a positive integer, got ~S." version)))
  (unless (and (functionp encoder) (functionp decoder))
    (error 'invalid-persistence-codec
           :reason "Codec encoder and decoder must both be functions."))
  (unless (or (null owner) (symbolp owner))
    (error 'invalid-persistence-codec
           :reason (format nil "Codec owner must be NIL or a symbol, got ~S." owner)))
  (unless (%persistence-codec-metadata-valid-p metadata)
    (error 'invalid-persistence-codec
           :reason (format nil "Codec metadata must be NIL or a property list, got ~S." metadata))))

(defun %codec-entry-key (kind key version)
  (list kind key version))

(defun register-persistence-codec (registry kind key &key (version 1) encoder decoder
                                                        owner metadata (replace nil))
  "Register a persistence codec for KIND/KEY/VERSION in REGISTRY and return it.

KIND is a keyword such as :EVENT or :SNAPSHOT. KEY is the event type for
:EVENT codecs or the snapshot source reference string for :SNAPSHOT codecs.
Registration without REPLACE fails with DUPLICATE-PERSISTENCE-CODEC when the
same kind, key, and version already exists."
  (%persistence-codec-registry registry)
  (%validate-persistence-codec kind key version encoder decoder owner metadata)
  (let ((entry-key (%codec-entry-key kind key version)))
    (with-lock ((%persistence-codec-lock registry))
      (let ((existing (gethash entry-key (%persistence-codec-table registry))))
        (when (and existing (not replace))
          (error 'duplicate-persistence-codec
                 :kind kind
                 :key key
                 :version version
                 :reason (format nil "Codec ~S/~S version ~D is already registered."
                                 kind key version)))
        (let ((codec (make-instance 'persistence-codec
                                    :kind kind
                                    :key key
                                    :version version
                                    :encoder encoder
                                    :decoder decoder
                                    :owner owner
                                    :metadata metadata)))
          (setf (gethash entry-key (%persistence-codec-table registry)) codec)
          codec)))))

(defun register-persistence-event-codec (registry &key type (version 1) encoder decoder
                                                     owner metadata (replace nil))
  "Register an event payload codec for event TYPE in REGISTRY."
  (register-persistence-codec registry :event type
                              :version version
                              :encoder encoder
                              :decoder decoder
                              :owner owner
                              :metadata metadata
                              :replace replace))

(defun register-persistence-snapshot-codec (registry &key source-reference (version 1)
                                                        encoder decoder owner metadata
                                                        (replace nil))
  "Register a definition snapshot content codec for SOURCE-REFERENCE in REGISTRY."
  (register-persistence-codec registry :snapshot source-reference
                              :version version
                              :encoder encoder
                              :decoder decoder
                              :owner owner
                              :metadata metadata
                              :replace replace))

(defun find-persistence-codec (registry kind key &key version)
  "Return the newest codec for KIND/KEY in REGISTRY, or the exact VERSION."
  (%persistence-codec-registry registry)
  (with-lock ((%persistence-codec-lock registry))
    (if version
        (gethash (%codec-entry-key kind key version)
                 (%persistence-codec-table registry))
        (let ((best nil))
          (maphash (lambda (entry-key codec)
                     (when (and (eq (first entry-key) kind)
                                (equal (second entry-key) key)
                                (or (null best)
                                    (> (persistence-codec-version codec)
                                       (persistence-codec-version best))))
                       (setf best codec)))
                   (%persistence-codec-table registry))
          best))))

(defun find-persistence-event-codec (registry type &key version)
  "Return the event payload codec registered for TYPE in REGISTRY, or NIL."
  (find-persistence-codec registry :event type :version version))

(defun find-persistence-snapshot-codec (registry source-reference)
  "Return the definition snapshot codec registered for SOURCE-REFERENCE, or NIL."
  (find-persistence-codec registry :snapshot source-reference))

(defun list-persistence-codecs (registry &key kind key)
  "Return registered codecs in deterministic order, optionally filtered by KIND/KEY."
  (%persistence-codec-registry registry)
  (let ((codecs '()))
    (with-lock ((%persistence-codec-lock registry))
      (maphash (lambda (entry-key codec)
                 (when (and (or (null kind) (eq kind (first entry-key)))
                            (or (null key) (equal key (second entry-key))))
                   (push codec codecs)))
               (%persistence-codec-table registry)))
    (sort codecs #'string<
          :key (lambda (codec)
                 (format nil "~S/~S/~D"
                         (persistence-codec-kind codec)
                         (persistence-codec-key codec)
                         (persistence-codec-version codec))))))

(defun persistence-codec-count (registry &key kind key)
  "Return the number of registered codecs in REGISTRY."
  (length (list-persistence-codecs registry :kind kind :key key)))

(defun encode-registered-persistence-value (registry kind key value &key version)
  "Encode VALUE with the registered codec, signaling when no codec is present."
  (let ((codec (find-persistence-codec registry kind key :version version)))
    (unless codec
      (error 'invalid-persistence-codec
             :reason (format nil "No persistence codec registered for ~S/~S version ~S."
                             kind key (or version :latest))))
    (handler-case
        (funcall (persistence-codec-encoder codec) value)
      (persistence-codec-error (condition) (error condition))
      (error (condition)
        (error 'invalid-persistence-codec
               :reason (format nil "Codec ~S/~S failed to encode value: ~A"
                               kind key condition))))))

(defun decode-registered-persistence-value (registry kind key data &key version)
  "Decode DATA with the registered codec, signaling when no codec is present."
  (let ((codec (find-persistence-codec registry kind key :version version)))
    (unless codec
      (error 'invalid-persistence-codec
             :reason (format nil "No persistence codec registered for ~S/~S version ~S."
                             kind key (or version :latest))))
    (handler-case
        (funcall (persistence-codec-decoder codec) data)
      (persistence-codec-error (condition) (error condition))
      (error (condition)
        (error 'invalid-persistence-codec
               :reason (format nil "Codec ~S/~S failed to decode data: ~A"
                               kind key condition))))))

;;; Persistence-owned recovery event codec

(defun %persistence-recovery-event-payload (payload)
  (unless (or (null payload) (%proper-plist-p payload))
    (error 'invalid-persistence-codec
           :reason (format nil "Recovery event payload must be a property list, got ~S."
                           payload)))
  (copy-tree payload))

(register-persistence-event-codec
 (current-persistence-codec-registry)
 :type :recovery.action
 :version 1
 :encoder #'%persistence-recovery-event-payload
 :decoder #'%persistence-recovery-event-payload
 :owner :persistence
 :metadata (list :category :recovery-event)
 :replace t)
