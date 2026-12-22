(in-package #:ailh.execution.core)

;;; Remote worker protocol and execution backend boundary

(defparameter +remote-execution-protocol-version+ "1.0"
  "Protocol version carried by every remote execution message.")

(defparameter +remote-enforced-resources+
  '(:cpu-time :wall-clock-time :memory-bytes :disk-bytes :output-bytes
    :network-bytes :process-count)
  "Resource metrics a remote worker backend is expected to enforce natively.")

(defparameter +remote-message-types+
  '(:execution-submit :execution-accepted :execution-started :execution-output
    :execution-heartbeat :execution-completed :execution-failed
    :execution-cancel :execution-cancelled :execution-status
    :artifact-upload :artifact-download)
  "Remote execution protocol message types (RFC-0006 section 16.5).")

(defparameter +remote-health-statuses+
  '(:healthy :degraded :unhealthy :offline))

(defun %remote-invalid-worker (reason)
  (error 'invalid-remote-worker :reason reason))

(defun %remote-protocol-error (reason &key worker-id execution-id)
  (error 'remote-protocol-error
         :worker-id worker-id
         :execution-id execution-id
         :reason reason))

;;; Worker identity and registry

(defclass <remote-worker> ()
  ((id :initarg :id
       :reader remote-worker-id)
   (certificate-fingerprint :initarg :certificate-fingerprint
                            :initform nil
                            :reader remote-worker-certificate-fingerprint)
   (runtime-id :initarg :runtime-id
               :reader remote-worker-runtime-id)
   (operations :initarg :operations
               :initform :all
               :reader remote-worker-operations)
   (supported-profiles :initarg :supported-profiles
                       :initform :all
                       :reader remote-worker-supported-profiles)
   (resource-capacity :initarg :resource-capacity
                      :initform nil
                      :reader remote-worker-resource-capacity)
   (software-version :initarg :software-version
                     :initform +ailisp-harness-version+
                     :reader remote-worker-software-version)
   (health-status :initarg :health-status
                  :initform :healthy
                  :accessor remote-worker-health-status)
   (authenticated-p :initarg :authenticated-p
                    :initform nil
                    :reader remote-worker-authenticated-p)
   (endpoint :initarg :endpoint
             :initform nil
             :reader remote-worker-endpoint)
   (metadata :initarg :metadata
             :initform nil
             :reader remote-worker-metadata))
  (:documentation "Registered remote worker identity, capabilities, and capacity."))

(defun make-remote-worker (&key id certificate-fingerprint runtime-id
                                (operations :all)
                                (supported-profiles :all)
                                resource-capacity
                                (software-version +ailisp-harness-version+)
                                (health-status :healthy)
                                authenticated-p endpoint metadata)
  "Create a validated <REMOTE-WORKER>.

Registration requires AUTHENTICATED-P true and a non-empty certificate
fingerprint; missing/string-only claims are not trusted."
  (unless (%valid-id-p id)
    (%remote-invalid-worker "Remote worker id must be a valid identifier."))
  (unless (or (null certificate-fingerprint)
              (and (stringp certificate-fingerprint)
                   (plusp (length certificate-fingerprint))))
    (%remote-invalid-worker "Remote worker certificate fingerprint must be NIL or a non-empty string."))
  (unless (%valid-id-p runtime-id)
    (%remote-invalid-worker "Remote worker runtime-id must be a valid identifier."))
  (unless (or (eq operations :all)
              (and (listp operations)
                   (every (lambda (operation)
                            (and (symbolp operation) operation))
                          operations)))
    (%remote-invalid-worker "Remote worker operations must be :ALL or a list of non-nil symbols."))
  (unless (or (eq supported-profiles :all)
              (and (listp supported-profiles)
                   (every #'%valid-id-p supported-profiles)))
    (%remote-invalid-worker "Remote worker supported-profiles must be :ALL or a list of identifiers."))
  (unless (and (listp resource-capacity)
               (%proper-plist-p resource-capacity))
    (%remote-invalid-worker "Remote worker resource-capacity must be a non-empty property list."))
  (loop for (key value) on resource-capacity by #'cddr
        do (unless (keywordp key)
             (%remote-invalid-worker "Remote worker capacity keys must be keywords."))
           (unless (and (realp value) (not (minusp value)))
             (%remote-invalid-worker
              (format nil "Remote worker capacity ~S must be a non-negative real." key))))
  (unless (and (stringp software-version) (plusp (length software-version)))
    (%remote-invalid-worker "Remote worker software-version must be a non-empty string."))
  (unless (member health-status +remote-health-statuses+ :test #'eq)
    (%remote-invalid-worker
     (format nil "Remote worker health-status must be one of ~S." +remote-health-statuses+)))
  (unless (member authenticated-p '(t nil) :test #'eq)
    (%remote-invalid-worker "Remote worker authenticated-p must be T or NIL."))
  (unless (or (null endpoint) (stringp endpoint))
    (%remote-invalid-worker "Remote worker endpoint must be NIL or a string."))
  (unless (or (null metadata) (%proper-plist-p metadata))
    (%remote-invalid-worker "Remote worker metadata must be NIL or a property list."))
  (make-instance '<remote-worker>
                 :id id
                 :certificate-fingerprint certificate-fingerprint
                 :runtime-id runtime-id
                 :operations (if (listp operations) (copy-list operations) operations)
                 :supported-profiles (if (listp supported-profiles)
                                         (copy-list supported-profiles)
                                         supported-profiles)
                 :resource-capacity (copy-tree resource-capacity)
                 :software-version software-version
                 :health-status health-status
                 :authenticated-p authenticated-p
                 :endpoint endpoint
                 :metadata (copy-tree metadata)))

(defgeneric worker-health (worker)
  (:documentation "Return a health plist for a remote WORKER."))

(defmethod worker-health ((worker <remote-worker>))
  (list :worker-id (remote-worker-id worker)
        :status (remote-worker-health-status worker)
        :healthy-p (eq (remote-worker-health-status worker) :healthy)
        :authenticated-p (and (remote-worker-authenticated-p worker) t)
        :software-version (remote-worker-software-version worker)))

(defgeneric worker-capabilities (worker)
  (:documentation "Return a capability/identity plist for a remote WORKER."))

(defmethod worker-capabilities ((worker <remote-worker>))
  (list :worker-id (remote-worker-id worker)
        :runtime-id (remote-worker-runtime-id worker)
        :operations (if (listp (remote-worker-operations worker))
                        (copy-list (remote-worker-operations worker))
                        (remote-worker-operations worker))
        :supported-profiles
        (if (listp (remote-worker-supported-profiles worker))
            (copy-list (remote-worker-supported-profiles worker))
            (remote-worker-supported-profiles worker))
        :resource-capacity (copy-tree (remote-worker-resource-capacity worker))
        :software-version (remote-worker-software-version worker)
        :health-status (remote-worker-health-status worker)))

(defun worker-supports-operation-p (worker operation)
  "Return true when WORKER supports OPERATION."
  (check-type worker <remote-worker>)
  (let ((operations (remote-worker-operations worker)))
    (or (eq operations :all)
        (member operation operations :test #'eq))))

(defun worker-supports-profile-p (worker profile-id)
  "Return true when WORKER supports PROFILE-ID (NIL means no restriction)."
  (check-type worker <remote-worker>)
  (let ((profiles (remote-worker-supported-profiles worker)))
    (or (null profile-id)
        (eq profiles :all)
        (member profile-id profiles :test #'equal))))

(defun worker-has-capacity-p (worker limits)
  "Return true when WORKER's resource capacity covers normalized LIMITS."
  (check-type worker <remote-worker>)
  (let ((capacity (remote-worker-resource-capacity worker)))
    (loop for (resource limit) on limits by #'cddr
          always (let ((available (getf capacity resource :missing)))
                   (and (realp available) (<= limit available))))))

(defclass <worker-registry> ()
  ((workers :initform (make-hash-table :test #'equal)
            :reader %worker-registry-workers)
   (order :initform nil
          :accessor %worker-registry-order)
   (lock :initform (make-lock :name "remote-worker-registry")
         :reader %worker-registry-lock))
  (:documentation "Registry of authenticated remote workers."))

(defun make-worker-registry ()
  "Create an empty <WORKER-REGISTRY>."
  (make-instance '<worker-registry>))

(defgeneric register-worker (registry worker)
  (:documentation "Register an authenticated WORKER in REGISTRY."))

(defmethod register-worker ((registry <worker-registry>) worker)
  (check-type worker <remote-worker>)
  (unless (remote-worker-authenticated-p worker)
    (error 'remote-worker-untrusted
           :worker-id (remote-worker-id worker)
           :reason "Worker authentication is required before registration."))
  (unless (and (stringp (remote-worker-certificate-fingerprint worker))
               (plusp (length (remote-worker-certificate-fingerprint worker))))
    (error 'remote-worker-untrusted
           :worker-id (remote-worker-id worker)
           :reason "Worker certificate fingerprint is required before registration."))
  (with-lock ((%worker-registry-lock registry))
    (let ((id (remote-worker-id worker)))
      (setf (gethash id (%worker-registry-workers registry)) worker)
      (unless (member id (%worker-registry-order registry) :test #'equal)
        (setf (%worker-registry-order registry)
              (append (%worker-registry-order registry) (list id)))))
    worker))

(defgeneric unregister-worker (registry worker-id)
  (:documentation "Remove WORKER-ID from REGISTRY and return true when removed."))

(defmethod unregister-worker ((registry <worker-registry>) worker-id)
  (with-lock ((%worker-registry-lock registry))
    (let ((existing (gethash worker-id (%worker-registry-workers registry))))
      (when existing
        (remhash worker-id (%worker-registry-workers registry))
        (setf (%worker-registry-order registry)
              (remove worker-id (%worker-registry-order registry) :test #'equal))
        t))))

(defun find-remote-worker (registry worker-id)
  "Return WORKER-ID's worker in REGISTRY, or NIL."
  (check-type registry <worker-registry>)
  (with-lock ((%worker-registry-lock registry))
    (gethash worker-id (%worker-registry-workers registry))))

(defun list-remote-workers (registry)
  "Return all registered workers in registration order."
  (check-type registry <worker-registry>)
  (with-lock ((%worker-registry-lock registry))
    (loop for id in (%worker-registry-order registry)
          for worker = (gethash id (%worker-registry-workers registry))
          when worker collect worker)))

(defgeneric discover-workers (registry &key capabilities profile healthy-only)
  (:documentation "Return workers matching required CAPABILITIES, PROFILE, and health."))

(defmethod discover-workers ((registry <worker-registry>) &key capabilities profile
                                                              (healthy-only t))
  (let ((required (if (listp capabilities) capabilities (and capabilities (list capabilities)))))
    (loop for worker in (list-remote-workers registry)
          when (and (or (not healthy-only)
                        (eq (remote-worker-health-status worker) :healthy))
                    (every (lambda (capability)
                             (worker-supports-operation-p worker capability))
                           required)
                    (worker-supports-profile-p worker profile))
            collect worker)))

;;; Remote execution protocol messages

(defclass <remote-execution-message> ()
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
  "Create a validated <REMOTE-EXECUTION-MESSAGE>."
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
  (make-instance '<remote-execution-message>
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
  (check-type message <remote-execution-message>)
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
  (check-type worker <remote-worker>)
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
  (check-type message <remote-execution-message>)
  (let ((worker-id (remote-message-worker-id message))
        (execution-id (remote-message-execution-id message)))
    (unless (string= (remote-message-protocol-version message)
                     +remote-execution-protocol-version+)
      (%remote-protocol-error
       (format nil "Unsupported remote protocol version ~S."
               (remote-message-protocol-version message))
       :worker-id worker-id :execution-id execution-id))
    (when worker
      (check-type worker <remote-worker>)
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

;;; Remote execution channel

(defclass <remote-execution-channel> ()
  ((id :initarg :id
       :initform :remote-channel
       :reader remote-channel-id))
  (:documentation "Abstract authenticated transport channel to remote workers."))

(defgeneric remote-channel-available-p (channel worker)
  (:documentation "Return true when CHANNEL can reach WORKER."))

(defmethod remote-channel-available-p ((channel <remote-execution-channel>) worker)
  (declare (ignore channel worker))
  t)

(defgeneric remote-channel-submit (channel message)
  (:documentation "Submit MESSAGE and return the worker response message or plist."))

(defmethod remote-channel-submit ((channel <remote-execution-channel>) message)
  (declare (ignore message))
  (%remote-protocol-error
   (format nil "Remote channel ~S does not implement submit." (remote-channel-id channel))))

(defgeneric remote-channel-status (channel message)
  (:documentation "Request execution status using MESSAGE."))

(defmethod remote-channel-status ((channel <remote-execution-channel>) message)
  (declare (ignore channel message))
  nil)

(defgeneric remote-channel-cancel (channel message)
  (:documentation "Request cancellation using MESSAGE."))

(defmethod remote-channel-cancel ((channel <remote-execution-channel>) message)
  (declare (ignore channel message))
  nil)

(defgeneric remote-channel-terminate (channel message)
  (:documentation "Request termination using MESSAGE."))

(defmethod remote-channel-terminate ((channel <remote-execution-channel>) message)
  (declare (ignore channel message))
  nil)

(defclass <function-remote-channel> (<remote-execution-channel>)
  ((availability-function :initarg :availability-function
                          :initform nil
                          :reader %function-remote-channel-availability)
   (submit-function :initarg :submit-function
                    :reader %function-remote-channel-submit)
   (status-function :initarg :status-function
                    :initform nil
                    :reader %function-remote-channel-status)
   (cancel-function :initarg :cancel-function
                    :initform nil
                    :reader %function-remote-channel-cancel)
   (terminate-function :initarg :terminate-function
                       :initform nil
                       :reader %function-remote-channel-terminate))
  (:documentation "Function-injected remote execution channel adapter for tests."))

(defun make-function-remote-channel (&key (id :function-remote-channel)
                                         availability-function submit-function
                                         status-function cancel-function
                                         terminate-function)
  "Create a function-backed remote channel.

Hooks: SUBMIT-FUNCTION `(lambda (channel message))`, STATUS/CANCEL/TERMINATE
`(lambda (channel message))`, AVAILABILITY-FUNCTION `(lambda (channel worker))`."
  (unless (functionp submit-function)
    (%remote-protocol-error "Remote channel submit-function is required."))
  (dolist (pair (list (cons "availability" availability-function)
                      (cons "status" status-function)
                      (cons "cancel" cancel-function)
                      (cons "terminate" terminate-function)))
    (let ((value (cdr pair)))
      (unless (or (null value) (functionp value))
        (%remote-protocol-error
         (format nil "Remote channel ~A hook must be NIL or a function." (car pair))))))
  (make-instance '<function-remote-channel>
                 :id id
                 :availability-function availability-function
                 :submit-function submit-function
                 :status-function status-function
                 :cancel-function cancel-function
                 :terminate-function terminate-function))

(defmethod remote-channel-available-p ((channel <function-remote-channel>) worker)
  (let ((hook (%function-remote-channel-availability channel)))
    (if hook (and (funcall hook channel worker) t) t)))

(defmethod remote-channel-submit ((channel <function-remote-channel>) message)
  (funcall (%function-remote-channel-submit channel) channel message))

(defmethod remote-channel-status ((channel <function-remote-channel>) message)
  (let ((hook (%function-remote-channel-status channel)))
    (and hook (funcall hook channel message))))

(defmethod remote-channel-cancel ((channel <function-remote-channel>) message)
  (let ((hook (%function-remote-channel-cancel channel)))
    (and hook (funcall hook channel message))))

(defmethod remote-channel-terminate ((channel <function-remote-channel>) message)
  (let ((hook (%function-remote-channel-terminate channel)))
    (and hook (funcall hook channel message))))

;;; Remote worker execution backend

(defclass <remote-worker-execution-backend> (<execution-backend>)
  ((registry :initarg :registry
             :reader remote-execution-backend-registry)
   (channel :initarg :channel
            :reader remote-execution-backend-channel)
   (max-timestamp-skew :initarg :max-timestamp-skew
                       :initform nil
                       :reader remote-execution-backend-max-timestamp-skew)
   (active-executions :initform (make-hash-table :test #'equal)
                      :accessor %remote-backend-active-executions)
   (active-order :initform nil
                 :accessor %remote-backend-active-order)
   (seen-executions :initform (make-hash-table :test #'equal)
                    :reader %remote-backend-seen-executions)
   (seen-order :initform nil
               :accessor %remote-backend-seen-order)
   (lock :initform (make-lock :name "remote-worker-execution-backend")
         :reader %remote-backend-lock))
  (:documentation "Execution backend that dispatches requests to authenticated remote workers."))

(defun make-remote-worker-execution-backend (&key (id :remote-worker)
                                                   (name "Remote worker execution backend")
                                                   (operations :all)
                                                   registry channel
                                                   (max-timestamp-skew nil)
                                                   capabilities configuration)
  "Create a <REMOTE-WORKER-EXECUTION-BACKEND>.

The backend declares L5 remote isolation and native resource quota enforcement."
  (unless (typep registry '<worker-registry>)
    (%execution-invalid-backend "Remote execution backend requires a <worker-registry>."))
  (unless (typep channel '<remote-execution-channel>)
    (%execution-invalid-backend "Remote execution backend requires a <remote-execution-channel>."))
  (when (and max-timestamp-skew
             (not (and (realp max-timestamp-skew) (plusp max-timestamp-skew))))
    (%execution-invalid-backend "Remote backend max-timestamp-skew must be NIL or a positive real."))
  (let ((declared-capabilities
          (append (list :operations operations
                        :isolation-level :l5
                        :remote-execution t
                        :cancellation t
                        :artifact-transfer t
                        :enforced-resources (copy-list +remote-enforced-resources+))
                  (copy-tree capabilities))))
    (make-instance '<remote-worker-execution-backend>
                   :id id
                   :name name
                   :registry registry
                   :channel channel
                   :max-timestamp-skew max-timestamp-skew
                   :capabilities declared-capabilities
                   :configuration configuration)))

(defmethod backend-isolation-descriptor ((backend <remote-worker-execution-backend>))
  (append (call-next-method)
          (list :remote-protocol-version +remote-execution-protocol-version+
                :remote-worker-registry-p t)))

(defun remote-backend-active-executions (backend)
  "Return active remote execution summaries for BACKEND."
  (check-type backend <remote-worker-execution-backend>)
  (let (result)
    (with-lock ((%remote-backend-lock backend))
      (dolist (execution-id (%remote-backend-active-order backend))
        (let ((entry (gethash execution-id (%remote-backend-active-executions backend))))
          (when entry
            (setf result
                  (append result
                          (list (list :execution-id execution-id
                                      :worker-id (remote-worker-id (getf entry :worker))
                                      :last-sequence (getf entry :last-sequence)
                                      :cancel-requested-p
                                      (and (getf entry :cancel-requested-p) t)))))))))
    result))

(defun %remote-backend-select-worker (backend request plan)
  (let* ((operation (execution-request-operation request))
         (profile (execution-request-profile request))
         (profile-id (and profile (execution-profile-id profile)))
         (metadata (execution-request-metadata request))
         (requested-worker-id (getf metadata :remote-worker-id))
         (limits (execution-isolation-plan-limits plan))
         (registry (remote-execution-backend-registry backend))
         (channel (remote-execution-backend-channel backend)))
    (if requested-worker-id
        (let ((worker (find-remote-worker registry requested-worker-id)))
          (unless worker
            (error 'remote-worker-unavailable
                   :worker-id requested-worker-id
                   :reason "Requested remote worker is not registered."))
          (unless (and (remote-worker-authenticated-p worker)
                       (eq (remote-worker-health-status worker) :healthy)
                       (worker-supports-operation-p worker operation)
                       (worker-supports-profile-p worker profile-id)
                       (worker-has-capacity-p worker limits)
                       (remote-channel-available-p channel worker))
            (error 'remote-worker-unavailable
                   :worker-id requested-worker-id
                   :reason "Requested remote worker is unhealthy, incapable, or lacks capacity."))
          worker)
        (let* ((discovered (discover-workers
                            registry
                            :capabilities (list operation)
                            :profile profile-id
                            :healthy-only t))
               (candidates (remove-if-not
                            (lambda (worker)
                              (and (remote-worker-authenticated-p worker)
                                   (worker-has-capacity-p worker limits)
                                   (remote-channel-available-p channel worker)))
                            discovered)))
          (or (first candidates)
              (error 'remote-worker-unavailable
                     :reason (if discovered
                                 "No healthy remote worker has sufficient resource capacity."
                                 "No authenticated healthy remote worker supports the request.")))))))

(defun %coerce-remote-message (value)
  (if (typep value '<remote-execution-message>)
      value
      (if (%proper-plist-p value)
          (make-remote-execution-message
           :type (getf value :type)
           :protocol-version (or (getf value :protocol-version)
                                 +remote-execution-protocol-version+)
           :worker-id (getf value :worker-id)
           :execution-id (getf value :execution-id)
           :request-id (getf value :request-id)
           :correlation-id (getf value :correlation-id)
           :sequence (or (getf value :sequence) 1)
           :timestamp (or (getf value :timestamp) (platform-universal-time))
           :auth-context (getf value :auth-context)
           :payload (getf value :payload))
          (%remote-protocol-error "Remote channel must return a message or message plist."))))

(defun %remote-backend-register-seen (backend execution-id state &optional response)
  (with-lock ((%remote-backend-lock backend))
    (let ((id (list :execution-id execution-id)))
      (setf (gethash id (%remote-backend-seen-executions backend))
            (list :state state :response response)))
    (unless (member execution-id (%remote-backend-seen-order backend) :test #'equal)
      (setf (%remote-backend-seen-order backend)
            (append (%remote-backend-seen-order backend) (list execution-id))))
    (when (> (length (%remote-backend-seen-order backend)) 1024)
      (let ((oldest (first (%remote-backend-seen-order backend))))
        (remhash (list :execution-id oldest) (%remote-backend-seen-executions backend))
        (setf (%remote-backend-seen-order backend)
              (rest (%remote-backend-seen-order backend)))))))

(defun %remote-backend-seen-execution (backend execution-id)
  (with-lock ((%remote-backend-lock backend))
    (gethash (list :execution-id execution-id)
             (%remote-backend-seen-executions backend))))

(defun %remote-backend-register-active (backend execution-id worker submit-message)
  (with-lock ((%remote-backend-lock backend))
    (setf (gethash execution-id (%remote-backend-active-executions backend))
          (list :worker worker
                :submit-message submit-message
                :last-sequence (remote-message-sequence submit-message)
                :started-at (platform-monotonic-seconds)
                :cancel-requested-p nil))
    (unless (member execution-id (%remote-backend-active-order backend) :test #'equal)
      (setf (%remote-backend-active-order backend)
            (append (%remote-backend-active-order backend) (list execution-id)))))
  submit-message)

(defun %remote-backend-unregister-active (backend execution-id)
  (with-lock ((%remote-backend-lock backend))
    (remhash execution-id (%remote-backend-active-executions backend))
    (setf (%remote-backend-active-order backend)
          (remove execution-id (%remote-backend-active-order backend)
                  :test #'equal))))

(defun %remote-backend-active-entry (backend execution-id)
  (with-lock ((%remote-backend-lock backend))
    (gethash execution-id (%remote-backend-active-executions backend))))

(defun %remote-backend-next-message (backend execution-id type &key payload)
  (let ((entry (%remote-backend-active-entry backend execution-id)))
    (unless entry
      (return-from %remote-backend-next-message nil))
    (let* ((submit (getf entry :submit-message))
           (worker (getf entry :worker))
           (sequence (1+ (getf entry :last-sequence)))
           (message
             (make-remote-execution-message
              :type type
              :protocol-version +remote-execution-protocol-version+
              :worker-id (remote-worker-id worker)
              :execution-id execution-id
              :request-id (remote-message-request-id submit)
              :correlation-id (remote-message-correlation-id submit)
              :sequence sequence
              :timestamp (platform-universal-time)
              :auth-context (remote-auth-context worker)
              :payload payload)))
      (with-lock ((%remote-backend-lock backend))
        (let ((table (%remote-backend-active-executions backend))
              (current (gethash execution-id
                                (%remote-backend-active-executions backend))))
          (when current
            (setf (getf current :last-sequence) sequence)
            (when (eq type :execution-cancel)
              (setf (getf current :cancel-requested-p) t))
            (setf (gethash execution-id table) current))))
      message)))

(defun %remote-submit-payload (backend request plan execution-id)
  (declare (ignore backend))
  (let* ((profile (execution-request-profile request))
         (token (execution-request-capability-token request))
         (capability (cond ((typep token '<capability>) (capability-data token))
                           (token token)
                           (t nil)))
         (limits (execution-isolation-plan-limits plan)))
    (list :operation (execution-request-operation request)
          :parameters (copy-tree (execution-request-parameters request))
          :profile (and profile (execution-profile-data profile))
          :resource-limits (copy-tree limits)
          :isolation-plan (execution-isolation-plan-data plan)
          :capability capability
          :timeout (execution-request-timeout request)
          :idempotency-key (or (getf (execution-request-metadata request)
                                     :idempotency-key)
                               execution-id)
          :artifacts (copy-tree (getf (execution-request-metadata request)
                                      :artifacts)))))

(defun %remote-result-from-message (backend request response worker submit)
  (let* ((execution-id (execution-request-id request))
         (worker-id (remote-worker-id worker))
         (payload (remote-message-payload response)))
    (validate-remote-execution-message
     response
     :worker worker
     :expected-execution-id execution-id
     :expected-request-id (remote-message-request-id submit)
     :expected-correlation-id (remote-message-correlation-id submit)
     :min-sequence (remote-message-sequence submit)
     :now (platform-universal-time)
     :max-age (remote-execution-backend-max-timestamp-skew backend))
    (unless (member (remote-message-type response)
                    '(:execution-completed :execution-failed) :test #'eq)
      (%remote-protocol-error
       (format nil "Unexpected remote response type ~S." (remote-message-type response))
       :worker-id worker-id :execution-id execution-id))
    (%validate-remote-result-payload payload request execution-id worker-id)
    (let* ((payload-status (getf payload :status))
           (status (cond (payload-status payload-status)
                         ((eq (remote-message-type response) :execution-failed) :failed)
                         (t :completed)))
           (usage (copy-tree (getf payload :resource-usage)))
           (stdout (or (getf payload :stdout) ""))
           (stderr (or (getf payload :stderr) "")))
      (unless (member status '(:completed :failed :cancelled :timed-out :rejected
                               :indeterminate :running) :test #'eq)
        (%remote-protocol-error
         (format nil "Invalid remote result status ~S." status)
         :worker-id worker-id :execution-id execution-id))
      (when (and usage (not (%proper-plist-p usage)))
        (%remote-protocol-error "Remote result resource-usage must be a property list."
                                :worker-id worker-id :execution-id execution-id))
      (let ((usage (copy-list usage)))
        (unless (loop for (key nil) on usage by #'cddr thereis (eq key :wall-clock-time))
          (setf (getf usage :wall-clock-time) (or (getf payload :duration) 0)))
        (unless (loop for (key nil) on usage by #'cddr thereis (eq key :output-bytes))
          (setf (getf usage :output-bytes) (+ (length stdout) (length stderr))))
        (make-execution-result
         :execution-id execution-id
         :backend-id (execution-backend-id backend)
         :status status
         :exit-code (getf payload :exit-code)
         :stdout stdout
         :stderr stderr
         :value (getf payload :value)
         :started-at (getf payload :started-at)
         :completed-at (getf payload :completed-at)
         :duration (getf payload :duration)
         :resource-usage usage
         :metadata (append (list :remote-worker-id worker-id
                                 :remote-runtime-id (remote-worker-runtime-id worker)
                                 :remote-protocol-version
                                 (remote-message-protocol-version response)
                                 :remote-message-sequence
                                 (remote-message-sequence response)
                                 :remote-integrity (getf payload :integrity)
                                 :remote-idempotency-key (getf payload :idempotency-key))
                           (getf payload :metadata)))))))

(defmethod execute ((backend <remote-worker-execution-backend>) request)
  (let* ((execution-id (execution-request-id request))
         (profile (execution-request-profile request))
         (plan (or (execution-request-isolation-plan request)
                   (prepare-execution-isolation
                    backend request
                    (execution-effective-resource-limits profile request)))))
    (when (%remote-backend-seen-execution backend execution-id)
      (%remote-protocol-error "Duplicate remote execution id."
                              :execution-id execution-id))
    (let* ((worker (%remote-backend-select-worker backend request plan))
           (metadata (execution-request-metadata request))
           (request-id (or (getf metadata :request-id) execution-id))
           (correlation-id (or (getf metadata :correlation-id) execution-id))
           (submit (make-remote-execution-message
                    :type :execution-submit
                    :protocol-version +remote-execution-protocol-version+
                    :worker-id (remote-worker-id worker)
                    :execution-id execution-id
                    :request-id request-id
                    :correlation-id correlation-id
                    :sequence 1
                    :timestamp (platform-universal-time)
                    :auth-context (remote-auth-context worker)
                    :payload (%remote-submit-payload backend request plan execution-id)))
           (channel (remote-execution-backend-channel backend)))
      (%remote-backend-register-active backend execution-id worker submit)
      (unwind-protect
           (handler-case
               (let* ((raw-response (remote-channel-submit channel submit))
                      (response (%coerce-remote-message raw-response))
                      (result (%remote-result-from-message
                               backend request response worker submit)))
                 (execution-enforce-resource-limits
                  (execution-result-resource-usage result)
                  (execution-isolation-plan-limits plan)
                  (execution-backend-id backend))
                 (%remote-backend-register-seen backend execution-id
                                               (execution-result-status result)
                                               result)
                 result)
             (error (condition)
               (%remote-backend-register-seen backend execution-id :failed nil)
               (error condition)))
        (%remote-backend-unregister-active backend execution-id)))))

(defmethod cancel-execution ((backend <remote-worker-execution-backend>) execution-id
                             &key reason)
  (let ((entry (%remote-backend-active-entry backend execution-id)))
    (when entry
      (let ((message (%remote-backend-next-message
                      backend execution-id :execution-cancel
                      :payload (list :reason (or reason "cancelled")))))
        (when message
          (remote-channel-cancel (remote-execution-backend-channel backend) message)
          t)))))

(defmethod terminate-execution ((backend <remote-worker-execution-backend>) execution-id
                                &key reason)
  (let ((entry (%remote-backend-active-entry backend execution-id)))
    (when entry
      (let ((message (%remote-backend-next-message
                      backend execution-id :execution-cancel
                      :payload (list :reason (or reason "terminated")
                                     :terminate t))))
        (when message
          (remote-channel-terminate (remote-execution-backend-channel backend) message)
          t)))))

(defmethod execution-status ((backend <remote-worker-execution-backend>) execution-id)
  (let ((entry (%remote-backend-active-entry backend execution-id)))
    (if entry
        (let ((message (%remote-backend-next-message
                        backend execution-id :execution-status :payload nil)))
          (if message
              (remote-channel-status (remote-execution-backend-channel backend) message)
              :running))
        (let ((seen (%remote-backend-seen-execution backend execution-id)))
          (if seen (getf seen :state) :not-found)))))

(defmethod cleanup-execution ((backend <remote-worker-execution-backend>) execution-id)
  (let ((entry (%remote-backend-active-entry backend execution-id)))
    (when entry
      (%remote-backend-unregister-active backend execution-id)
      t)))

(defmethod stop-backend ((backend <remote-worker-execution-backend>))
  (with-lock ((%remote-backend-lock backend))
    (setf (%remote-backend-active-executions backend)
          (make-hash-table :test #'equal)
          (%remote-backend-active-order backend) nil))
  (call-next-method))

(defmethod dispose-backend ((backend <remote-worker-execution-backend>))
  (stop-backend backend)
  (call-next-method))
