(in-package #:ailh-execution-core)

;;; Remote worker identity, registry, and protocol constants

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

(defclass remote-worker ()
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
  "Create a validated REMOTE-WORKER.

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
  (make-instance 'remote-worker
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

(defmethod worker-health ((worker remote-worker))
  (list :worker-id (remote-worker-id worker)
        :status (remote-worker-health-status worker)
        :healthy-p (eq (remote-worker-health-status worker) :healthy)
        :authenticated-p (and (remote-worker-authenticated-p worker) t)
        :software-version (remote-worker-software-version worker)))

(defgeneric worker-capabilities (worker)
  (:documentation "Return a capability/identity plist for a remote WORKER."))

(defmethod worker-capabilities ((worker remote-worker))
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
  (check-type worker remote-worker)
  (let ((operations (remote-worker-operations worker)))
    (or (eq operations :all)
        (member operation operations :test #'eq))))

(defun worker-supports-profile-p (worker profile-id)
  "Return true when WORKER supports PROFILE-ID (NIL means no restriction)."
  (check-type worker remote-worker)
  (let ((profiles (remote-worker-supported-profiles worker)))
    (or (null profile-id)
        (eq profiles :all)
        (member profile-id profiles :test #'equal))))

(defun worker-has-capacity-p (worker limits)
  "Return true when WORKER's resource capacity covers normalized LIMITS."
  (check-type worker remote-worker)
  (let ((capacity (remote-worker-resource-capacity worker)))
    (loop for (resource limit) on limits by #'cddr
          always (let ((available (getf capacity resource :missing)))
                   (and (realp available) (<= limit available))))))

(defclass worker-registry ()
  ((workers :initform (make-hash-table :test #'equal)
            :reader %worker-registry-workers)
   (order :initform nil
          :accessor %worker-registry-order)
   (lock :initform (make-lock :name "remote-worker-registry")
         :reader %worker-registry-lock))
  (:documentation "Registry of authenticated remote workers."))

(defun make-worker-registry ()
  "Create an empty WORKER-REGISTRY."
  (make-instance 'worker-registry))

(defgeneric register-worker (registry worker)
  (:documentation "Register an authenticated WORKER in REGISTRY."))

(defmethod register-worker ((registry worker-registry) worker)
  (check-type worker remote-worker)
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

(defmethod unregister-worker ((registry worker-registry) worker-id)
  (with-lock ((%worker-registry-lock registry))
    (let ((existing (gethash worker-id (%worker-registry-workers registry))))
      (when existing
        (remhash worker-id (%worker-registry-workers registry))
        (setf (%worker-registry-order registry)
              (remove worker-id (%worker-registry-order registry) :test #'equal))
        t))))

(defun find-remote-worker (registry worker-id)
  "Return WORKER-ID's worker in REGISTRY, or NIL."
  (check-type registry worker-registry)
  (with-lock ((%worker-registry-lock registry))
    (gethash worker-id (%worker-registry-workers registry))))

(defun list-remote-workers (registry)
  "Return all registered workers in registration order."
  (check-type registry worker-registry)
  (with-lock ((%worker-registry-lock registry))
    (loop for id in (%worker-registry-order registry)
          for worker = (gethash id (%worker-registry-workers registry))
          when worker collect worker)))

(defgeneric discover-workers (registry &key capabilities profile healthy-only)
  (:documentation "Return workers matching required CAPABILITIES, PROFILE, and health."))

(defmethod discover-workers ((registry worker-registry) &key capabilities profile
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
