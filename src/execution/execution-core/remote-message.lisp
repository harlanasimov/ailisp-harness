(in-package #:ailh-execution-core)

;;; Remote execution protocol messages and result integrity

(defclass remote-execution-message ()
  ((type :initarg :type
         :reader remote-message-type)
   (protocol-version :initarg :protocol-version
                     :initform +remote-execution-protocol-version+
                     :reader remote-message-protocol-version)
   (worker-id :initarg :worker-id
              :reader remote-message-worker-id)
   (execution-id :initarg :execution-id
                 :reader remote-message-execution-id)
   (request-id :initarg :request-id
               :initform nil
               :reader remote-message-request-id)
   (correlation-id :initarg :correlation-id
                   :initform nil
                   :reader remote-message-correlation-id)
   (sequence :initarg :sequence
             :initform 1
             :reader remote-message-sequence)
   (timestamp :initarg :timestamp
              :initform nil
              :reader remote-message-timestamp)
   (auth-context :initarg :auth-context
                 :initform nil
                 :reader remote-message-auth-context)
   (payload :initarg :payload
            :initform nil
            :reader remote-message-payload))
  (:documentation "Protocol message exchanged with a remote execution worker."))

(defun make-remote-execution-message (&key type
                                          (protocol-version +remote-execution-protocol-version+)
                                          worker-id execution-id request-id correlation-id
                                          (sequence 1)
                                          (timestamp (platform-universal-time))
                                          auth-context payload)
  "Create a validated REMOTE-EXECUTION-MESSAGE."
  (unless (member type +remote-message-types+ :test #'eq)
    (%remote-protocol-error (format nil "Unknown remote message type ~S." type)
                            :worker-id worker-id :execution-id execution-id))
  (unless (and (stringp protocol-version) (plusp (length protocol-version)))
    (%remote-protocol-error "Remote message protocol-version must be a non-empty string."
                            :worker-id worker-id :execution-id execution-id))
  (unless (%valid-id-p worker-id)
    (%remote-protocol-error "Remote message worker-id must be a valid identifier."
                            :worker-id worker-id :execution-id execution-id))
  (unless (%valid-id-p execution-id)
    (%remote-protocol-error "Remote message execution-id must be a valid identifier."
                            :worker-id worker-id :execution-id execution-id))
  (unless (and (integerp sequence) (plusp sequence))
    (%remote-protocol-error "Remote message sequence must be a positive integer."
                            :worker-id worker-id :execution-id execution-id))
  (unless (realp timestamp)
    (%remote-protocol-error "Remote message timestamp must be a real number."
                            :worker-id worker-id :execution-id execution-id))
  (dolist (pair (list (cons "request-id" request-id)
                      (cons "correlation-id" correlation-id)))
    (when (cdr pair)
      (unless (%valid-id-p (cdr pair))
        (%remote-protocol-error
         (format nil "Remote message ~A must be NIL or a valid identifier." (car pair))
         :worker-id worker-id :execution-id execution-id))))
  (unless (or (null auth-context) (%proper-plist-p auth-context))
    (%remote-protocol-error "Remote message auth-context must be NIL or a property list."
                            :worker-id worker-id :execution-id execution-id))
  (unless (or (null payload) (%proper-plist-p payload))
    (%remote-protocol-error "Remote message payload must be NIL or a property list."
                            :worker-id worker-id :execution-id execution-id))
  (make-instance 'remote-execution-message
                 :type type
                 :protocol-version protocol-version
                 :worker-id worker-id
                 :execution-id execution-id
                 :request-id request-id
                 :correlation-id correlation-id
                 :sequence sequence
                 :timestamp timestamp
                 :auth-context (copy-tree auth-context)
                 :payload (copy-tree payload)))

(defun remote-message-data (message)
  "Return a safe plist representation of MESSAGE."
  (check-type message remote-execution-message)
  (list :type (remote-message-type message)
        :protocol-version (remote-message-protocol-version message)
        :worker-id (remote-message-worker-id message)
        :execution-id (remote-message-execution-id message)
        :request-id (remote-message-request-id message)
        :correlation-id (remote-message-correlation-id message)
        :sequence (remote-message-sequence message)
        :timestamp (remote-message-timestamp message)
        :auth-context (copy-tree (remote-message-auth-context message))
        :payload (copy-tree (remote-message-payload message))))

(defun remote-auth-context (worker)
  "Return the authentication context payload for authenticated WORKER."
  (check-type worker remote-worker)
  (list :certificate-fingerprint (remote-worker-certificate-fingerprint worker)
        :authenticated-p (and (remote-worker-authenticated-p worker) t)
        :runtime-id (remote-worker-runtime-id worker)
        :protocol-version +remote-execution-protocol-version+))

(defun validate-remote-execution-message (message
                                          &key worker expected-execution-id
                                            expected-request-id expected-correlation-id
                                            (min-sequence 0) now max-age)
  "Validate MESSAGE identity, protocol, auth context, and replay sequence.

Signals REMOTE-PROTOCOL-ERROR on protocol version, worker/auth mismatch,
identity mismatch, stale/duplicate sequence, or expired timestamp."
  (check-type message remote-execution-message)
  (let ((worker-id (remote-message-worker-id message))
        (execution-id (remote-message-execution-id message)))
    (unless (string= (remote-message-protocol-version message)
                     +remote-execution-protocol-version+)
      (%remote-protocol-error
       (format nil "Unsupported remote protocol version ~S."
               (remote-message-protocol-version message))
       :worker-id worker-id :execution-id execution-id))
    (when worker
      (check-type worker remote-worker)
      (unless (equal (remote-worker-id worker) worker-id)
        (%remote-protocol-error
         (format nil "Message worker-id ~S does not match worker ~S."
                 worker-id (remote-worker-id worker))
         :worker-id worker-id :execution-id execution-id))
      (let ((auth (remote-message-auth-context message)))
        (unless (and (getf auth :authenticated-p)
                     (equal (getf auth :certificate-fingerprint)
                            (remote-worker-certificate-fingerprint worker)))
          (%remote-protocol-error
           "Message authentication context does not match the worker identity."
           :worker-id worker-id :execution-id execution-id)))
      (let ((fingerprint (getf (remote-message-auth-context message)
                               :certificate-fingerprint)))
        (unless (and (stringp fingerprint) (plusp (length fingerprint)))
          (%remote-protocol-error
           "Message auth-context requires a certificate fingerprint."
           :worker-id worker-id :execution-id execution-id))))
    (when (and expected-execution-id
               (not (equal expected-execution-id execution-id)))
      (%remote-protocol-error
       (format nil "Message execution-id ~S does not match expected ~S."
               execution-id expected-execution-id)
       :worker-id worker-id :execution-id execution-id))
    (when (and expected-request-id
               (not (equal expected-request-id (remote-message-request-id message))))
      (%remote-protocol-error
       "Message request-id does not match the submitted request."
       :worker-id worker-id :execution-id execution-id))
    (when (and expected-correlation-id
               (not (equal expected-correlation-id
                           (remote-message-correlation-id message))))
      (%remote-protocol-error
       "Message correlation-id does not match the submitted request."
       :worker-id worker-id :execution-id execution-id))
    (when (<= (remote-message-sequence message) min-sequence)
      (%remote-protocol-error
       (format nil "Remote message sequence ~D is not greater than ~D (replay)."
               (remote-message-sequence message) min-sequence)
       :worker-id worker-id :execution-id execution-id))
    (when (and now max-age
               (> (abs (- now (remote-message-timestamp message))) max-age))
      (%remote-protocol-error
       "Remote message timestamp is outside the allowed clock skew."
       :worker-id worker-id :execution-id execution-id)))
  message)

;;; Result integrity and remote payload validation

(defun %fnv1a-64 (string)
  (let ((hash #xCBF29CE484222325)
        (prime #x100000001B3)
        (mask #xFFFFFFFFFFFFFFFF))
    (loop for character across string
          do (setf hash (logand (* (logxor hash (char-code character)) prime)
                                mask)))
    hash))

(defun %canonical-payload-value (value)
  (cond
    ((and (listp value) (%proper-plist-p value))
     (let ((keys (sort (loop for (key nil) on value by #'cddr collect key)
                       (lambda (left right)
                         (string< (string-upcase (symbol-name left))
                                  (string-upcase (symbol-name right)))))))
       (loop for key in keys
             append (list key (%canonical-payload-value (getf value key))))))
    ((and (listp value)
          (handler-case (progn (length value) t) (type-error () nil)))
     (mapcar #'%canonical-payload-value value))
    (t value)))

(defun %payload-without-integrity (payload)
  (let (result)
    (loop for (key value) on payload by #'cddr
          unless (eq key :integrity)
            do (setf (getf result key) value))
    result))

(defun remote-execution-payload-digest (payload)
  "Return a deterministic integrity digest for remote execution PAYLOAD.

The digest is computed over the canonicalized payload excluding :INTEGRITY."
  (unless (or (null payload) (%proper-plist-p payload))
    (%remote-protocol-error "Remote execution payload must be NIL or a property list."))
  (let ((canonical (%canonical-payload-value
                    (%payload-without-integrity (copy-tree payload)))))
    (with-standard-io-syntax
      (format nil "fnv1a64:~16,'0X"
              (%fnv1a-64 (prin1-to-string canonical))))))

(defun %validate-remote-result-payload (payload request execution-id worker-id)
  (unless (%proper-plist-p payload)
    (%remote-protocol-error "Remote execution result payload must be a property list."
                            :worker-id worker-id :execution-id execution-id))
  (let ((integrity (getf payload :integrity)))
    (unless (and (stringp integrity) (plusp (length integrity)))
      (%remote-protocol-error "Remote result payload is missing integrity digest."
                              :worker-id worker-id :execution-id execution-id))
    (unless (string= integrity (remote-execution-payload-digest payload))
      (%remote-protocol-error "Remote result payload integrity verification failed."
                              :worker-id worker-id :execution-id execution-id)))
  (let ((expected-key (or (getf (execution-request-metadata request) :idempotency-key)
                          (execution-request-id request))))
    (unless (equal expected-key (getf payload :idempotency-key))
      (%remote-protocol-error "Remote result idempotency key does not match the request."
                              :worker-id worker-id :execution-id execution-id)))
  (let ((timeout (execution-request-timeout request))
        (duration (getf payload :duration)))
    (when (and timeout (realp duration) (> duration timeout))
      (%remote-protocol-error "Remote execution exceeded the request deadline."
                              :worker-id worker-id :execution-id execution-id)))
  (dolist (artifact (getf payload :artifacts))
    (unless (and (%proper-plist-p artifact)
                 (stringp (getf artifact :name))
                 (plusp (length (getf artifact :name)))
                 (stringp (getf artifact :hash))
                 (or (%string-prefix-p "sha256:" (getf artifact :hash))
                     (%string-prefix-p "sha512:" (getf artifact :hash))))
      (%remote-protocol-error "Remote artifact reference requires name and sha256/sha512 hash."
                              :worker-id worker-id :execution-id execution-id)))
  payload)
