(in-package #:ailh-event-registry)

(defun %invalid-entry (type control &rest arguments)
  (error 'invalid-event-registry-entry
         :type type
         :reason (apply #'format nil control arguments)))

(defun %invalid-envelope (type control &rest arguments)
  (error 'invalid-event-envelope
         :type type
         :reason (apply #'format nil control arguments)))

(defun %proper-plist-p (value)
  (and (listp value)
       (handler-case (progn (length value) (evenp (length value)))
         (type-error () nil))))

(defun %validate-metadata (metadata type)
  (unless (or (null metadata) (%proper-plist-p metadata))
    (%invalid-entry type "Event metadata must be a property list, got ~S." metadata))
  metadata)

(defun %valid-envelope-reference-p (value)
  (or (null value)
      (and (symbolp value) value)
      (and (stringp value) (plusp (length value)))))

(defclass event-envelope ()
  ((id :initarg :id
       :initform nil
       :reader event-envelope-id)
   (type :initarg :type
         :reader event-envelope-type)
   (version :initarg :version
            :initform 1
            :reader event-envelope-version)
   (payload :initarg :payload
            :initform nil
            :reader event-envelope-payload)
   (metadata :initarg :metadata
             :initform nil
             :reader event-envelope-metadata)
   (correlation-id :initarg :correlation-id
                   :initform nil
                   :reader event-envelope-correlation-id)
   (causation-id :initarg :causation-id
                 :initform nil
                 :reader event-envelope-causation-id)
   (occurred-at :initarg :occurred-at
                :initform nil
                :reader event-envelope-occurred-at))
  (:documentation "Domain-neutral event envelope carried by event stores and codecs.

TYPE and VERSION identify the registered descriptor; PAYLOAD is the
versioned payload datum; METADATA carries optional safe context. Domain
packages supply codecs through the registry and never need to put domain
classes in the foundation layer."))

(defmethod initialize-instance :after ((envelope event-envelope) &key)
  (let ((type (event-envelope-type envelope))
        (version (event-envelope-version envelope))
        (metadata (event-envelope-metadata envelope))
        (id (event-envelope-id envelope))
        (correlation-id (event-envelope-correlation-id envelope))
        (causation-id (event-envelope-causation-id envelope))
        (occurred-at (event-envelope-occurred-at envelope)))
    (unless (and type (keywordp type))
      (%invalid-envelope type "Event envelope type must be a keyword, got ~S." type))
    (unless (and (integerp version) (plusp version))
      (%invalid-envelope type "Event envelope version must be a positive integer, got ~S."
                         version))
    (unless (or (null metadata) (%proper-plist-p metadata))
      (%invalid-envelope type "Event envelope metadata must be a property list, got ~S."
                         metadata))
    (unless (%valid-envelope-reference-p id)
      (%invalid-envelope type "Event envelope id must be NIL, a symbol, or a non-empty string, got ~S."
                         id))
    (unless (%valid-envelope-reference-p correlation-id)
      (%invalid-envelope type
                         "Event envelope correlation id must be NIL, a symbol, or a non-empty string, got ~S."
                         correlation-id))
    (unless (%valid-envelope-reference-p causation-id)
      (%invalid-envelope type
                         "Event envelope causation id must be NIL, a symbol, or a non-empty string, got ~S."
                         causation-id))
    (unless (or (null occurred-at) (realp occurred-at))
      (%invalid-envelope type "Event envelope occurred-at must be NIL or a real, got ~S."
                         occurred-at)))
  (when (event-envelope-metadata envelope)
    (setf (slot-value envelope 'metadata)
          (copy-tree (event-envelope-metadata envelope)))))

(defun make-event-envelope (&key id type (version 1) payload metadata
                               correlation-id causation-id occurred-at)
  "Create a validated, domain-neutral EVENT-ENVELOPE."
  (make-instance 'event-envelope
                 :id id
                 :type type
                 :version version
                 :payload payload
                 :metadata metadata
                 :correlation-id correlation-id
                 :causation-id causation-id
                 :occurred-at occurred-at))
