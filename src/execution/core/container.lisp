(in-package #:ailh-execution-core)

;;; Container execution backend boundary

(defparameter +container-enforced-resources+
  '(:cpu-time :wall-clock-time :memory-bytes :disk-bytes :output-bytes
    :network-bytes :process-count)
  "Resource metrics a container backend is expected to enforce natively.")

(defparameter +container-safe-capabilities+
  '(:chown :dac-override :fowner :setgid :setuid :net-bind-service)
  "Linux capabilities that may be added only when explicitly requested.")

(defclass container-profile ()
  ((id :initarg :id
       :initform :container-profile
       :reader container-profile-id)
   (image :initarg :image
          :reader container-profile-image)
   (image-digest :initarg :image-digest
                 :initform nil
                 :reader container-profile-image-digest)
   (user :initarg :user
         :initform "65534"
         :reader container-profile-user)
   (read-only-root :initarg :read-only-root
                   :initform t
                   :reader container-profile-read-only-root-p)
   (filesystem-mounts :initarg :filesystem-mounts
                      :initform nil
                      :reader container-profile-filesystem-mounts)
   (network-mode :initarg :network-mode
                 :initform :none
                 :reader container-profile-network-mode)
   (cpu-limit :initarg :cpu-limit
              :initform 1.0
              :reader container-profile-cpu-limit)
   (memory-limit :initarg :memory-limit
                 :initform 268435456
                 :reader container-profile-memory-limit)
   (pid-limit :initarg :pid-limit
              :initform 64
              :reader container-profile-pid-limit)
   (file-descriptor-limit :initarg :file-descriptor-limit
                          :initform 256
                          :reader container-profile-file-descriptor-limit)
   (disk-limit :initarg :disk-limit
               :initform nil
               :reader container-profile-disk-limit)
   (capabilities :initarg :capabilities
                 :initform nil
                 :reader container-profile-capabilities)
   (seccomp-profile :initarg :seccomp-profile
                    :initform "runtime-default"
                    :reader container-profile-seccomp-profile)
   (apparmor-profile :initarg :apparmor-profile
                     :initform nil
                     :reader container-profile-apparmor-profile)
   (environment-policy :initarg :environment-policy
                       :initform '(:mode :deny)
                       :reader container-profile-environment-policy)
   (timeout :initarg :timeout
            :initform 30
            :reader container-profile-timeout)
   (privileged :initarg :privileged
               :initform nil
               :reader container-profile-privileged-p)
   (runtime :initarg :runtime
            :initform :docker
            :reader container-profile-runtime)
   (metadata :initarg :metadata
             :initform nil
             :reader container-profile-metadata))
  (:documentation "Declarative container security profile (RFC-0006 section 15.3)."))

(defun %container-invalid (reason)
  (error 'invalid-container-profile :reason reason))

(defun %container-violation (profile-id reason)
  (error 'container-security-violation :profile-id profile-id :reason reason))

(defun make-container-profile (&key (id :container-profile) image image-digest
                                    (user "65534") (read-only-root t)
                                    filesystem-mounts (network-mode :none)
                                    (cpu-limit 1.0) (memory-limit 268435456)
                                    (pid-limit 64) (file-descriptor-limit 256)
                                    disk-limit capabilities
                                    (seccomp-profile "runtime-default")
                                    apparmor-profile
                                    (environment-policy '(:mode :deny))
                                    (timeout 30) privileged (runtime :docker)
                                    metadata)
  "Create a validated CONTAINER-PROFILE without applying runtime policy checks."
  (unless (%valid-id-p id)
    (%container-invalid "Container profile id must be a valid identifier."))
  (unless (%non-empty-string-p image)
    (%container-invalid "Container profile image must be a non-empty string."))
  (unless (or (null image-digest) (stringp image-digest))
    (%container-invalid "Container image digest must be NIL or a string."))
  (unless (or (stringp user) (integerp user))
    (%container-invalid "Container user must be a string or integer."))
  (unless (member read-only-root '(t nil) :test #'eq)
    (%container-invalid "Container read-only-root must be T or NIL."))
  (unless (or (null filesystem-mounts) (listp filesystem-mounts))
    (%container-invalid "Container filesystem-mounts must be NIL or a list."))
  (unless (and (realp cpu-limit) (plusp cpu-limit))
    (%container-invalid "Container cpu-limit must be a positive real."))
  (unless (and (realp memory-limit) (plusp memory-limit))
    (%container-invalid "Container memory-limit must be a positive real."))
  (unless (and (integerp pid-limit) (plusp pid-limit))
    (%container-invalid "Container pid-limit must be a positive integer."))
  (unless (and (integerp file-descriptor-limit) (plusp file-descriptor-limit))
    (%container-invalid "Container file-descriptor-limit must be a positive integer."))
  (unless (or (null disk-limit) (and (realp disk-limit) (plusp disk-limit)))
    (%container-invalid "Container disk-limit must be NIL or a positive real."))
  (unless (or (null capabilities) (listp capabilities))
    (%container-invalid "Container capabilities must be NIL or a list."))
  (unless (or (null seccomp-profile) (stringp seccomp-profile))
    (%container-invalid "Container seccomp-profile must be NIL or a string."))
  (unless (or (null apparmor-profile) (stringp apparmor-profile))
    (%container-invalid "Container apparmor-profile must be NIL or a string."))
  (unless (%proper-plist-p environment-policy)
    (%container-invalid "Container environment-policy must be a property list."))
  (unless (and (realp timeout) (plusp timeout))
    (%container-invalid "Container timeout must be a positive real."))
  (unless (member privileged '(t nil) :test #'eq)
    (%container-invalid "Container privileged flag must be T or NIL."))
  (unless (%valid-id-p runtime)
    (%container-invalid "Container runtime must be a valid identifier."))
  (unless (or (null metadata) (%proper-plist-p metadata))
    (%container-invalid "Container profile metadata must be NIL or a property list."))
  (make-instance 'container-profile
                 :id id
                 :image image
                 :image-digest image-digest
                 :user user
                 :read-only-root read-only-root
                 :filesystem-mounts (copy-tree filesystem-mounts)
                 :network-mode network-mode
                 :cpu-limit cpu-limit
                 :memory-limit memory-limit
                 :pid-limit pid-limit
                 :file-descriptor-limit file-descriptor-limit
                 :disk-limit disk-limit
                 :capabilities (copy-list capabilities)
                 :seccomp-profile seccomp-profile
                 :apparmor-profile apparmor-profile
                 :environment-policy (copy-tree environment-policy)
                 :timeout timeout
                 :privileged privileged
                 :runtime runtime
                 :metadata (copy-tree metadata)))

(defun copy-container-profile (profile &key (cpu-limit :unchanged)
                                          (memory-limit :unchanged)
                                          (pid-limit :unchanged)
                                          (file-descriptor-limit :unchanged)
                                          (disk-limit :unchanged)
                                          (timeout :unchanged))
  "Return a copy of PROFILE with optional limit overrides."
  (check-type profile container-profile)
  (make-container-profile
   :id (container-profile-id profile)
   :image (container-profile-image profile)
   :image-digest (container-profile-image-digest profile)
   :user (container-profile-user profile)
   :read-only-root (container-profile-read-only-root-p profile)
   :filesystem-mounts (container-profile-filesystem-mounts profile)
   :network-mode (container-profile-network-mode profile)
   :cpu-limit (if (eq cpu-limit :unchanged)
                  (container-profile-cpu-limit profile)
                  cpu-limit)
   :memory-limit (if (eq memory-limit :unchanged)
                     (container-profile-memory-limit profile)
                     memory-limit)
   :pid-limit (if (eq pid-limit :unchanged)
                  (container-profile-pid-limit profile)
                  pid-limit)
   :file-descriptor-limit
   (if (eq file-descriptor-limit :unchanged)
       (container-profile-file-descriptor-limit profile)
       file-descriptor-limit)
   :disk-limit (if (eq disk-limit :unchanged)
                   (container-profile-disk-limit profile)
                   disk-limit)
   :capabilities (container-profile-capabilities profile)
   :seccomp-profile (container-profile-seccomp-profile profile)
   :apparmor-profile (container-profile-apparmor-profile profile)
   :environment-policy (container-profile-environment-policy profile)
   :timeout (if (eq timeout :unchanged)
                (container-profile-timeout profile)
                timeout)
   :privileged (container-profile-privileged-p profile)
   :runtime (container-profile-runtime profile)
   :metadata (container-profile-metadata profile)))

(defun container-profile-data (profile)
  "Return a safe plist representation of PROFILE."
  (check-type profile container-profile)
  (list :id (container-profile-id profile)
        :image (container-profile-image profile)
        :image-digest (container-profile-image-digest profile)
        :user (container-profile-user profile)
        :read-only-root (container-profile-read-only-root-p profile)
        :filesystem-mounts (copy-tree (container-profile-filesystem-mounts profile))
        :network-mode (container-profile-network-mode profile)
        :cpu-limit (container-profile-cpu-limit profile)
        :memory-limit (container-profile-memory-limit profile)
        :pid-limit (container-profile-pid-limit profile)
        :file-descriptor-limit (container-profile-file-descriptor-limit profile)
        :disk-limit (container-profile-disk-limit profile)
        :capabilities (copy-list (container-profile-capabilities profile))
        :seccomp-profile (container-profile-seccomp-profile profile)
        :apparmor-profile (container-profile-apparmor-profile profile)
        :environment-policy (copy-tree (container-profile-environment-policy profile))
        :timeout (container-profile-timeout profile)
        :privileged (container-profile-privileged-p profile)
        :runtime (container-profile-runtime profile)
        :metadata (copy-tree (container-profile-metadata profile))))

(defun %string-prefix-p (prefix string)
  (and (stringp prefix) (stringp string)
       (<= (length prefix) (length string))
       (string= prefix string :end2 (length prefix))))

(defun %container-user-root-p (user)
  (or (null user)
      (eql user 0)
      (and (stringp user)
           (member (string-downcase user) '("root" "0" "0:0" "root:root")
                   :test #'string=))))

(defun %container-image-registry (image)
  (let ((slash (position #\/ image)))
    (if (null slash)
        "docker.io"
        (let ((first (subseq image 0 slash)))
          (if (or (find #\. first) (find #\: first)
                  (string-equal first "localhost"))
              first
              "docker.io")))))

(defun %container-forbidden-mount-source-p (source)
  (or (string= source "/")
      (some (lambda (prefix) (%string-prefix-p prefix source))
            '("/etc/" "/proc/" "/sys/" "/dev/" "/var/run/" "/run/"))
      (search "docker.sock" source :test #'char-equal)))

(defun validate-container-profile (profile
                                  &key registry-allowlist runtime-allowlist
                                    (require-digest-p t) (require-seccomp-p t))
  "Validate PROFILE against RFC-0006 container security rules.

Signals CONTAINER-SECURITY-VIOLATION when privileged mode, root user,
writable root filesystem, host/socket mounts, host networking, unsafe
capabilities, missing seccomp, or mutable image references are used. Returns
PROFILE on success."
  (check-type profile container-profile)
  (let ((id (container-profile-id profile))
        (image (container-profile-image profile))
        (digest (container-profile-image-digest profile)))
    (when (container-profile-privileged-p profile)
      (%container-violation id "Privileged mode is forbidden for containers."))
    (when (%container-user-root-p (container-profile-user profile))
      (%container-violation id "Container must run as a non-root user."))
    (unless (container-profile-read-only-root-p profile)
      (%container-violation id "Container root filesystem must be read-only."))
    (when require-digest-p
      (unless (and (%non-empty-string-p digest)
                   (>= (length digest) 8)
                   (or (%string-prefix-p "sha256:" digest)
                       (%string-prefix-p "sha512:" digest)))
        (%container-violation id "Container image must use an explicit digest (sha256:/sha512:).")))
    (when (and registry-allowlist
               (not (member (%container-image-registry image)
                            registry-allowlist :test #'string=)))
      (%container-violation
       id (format nil "Container image registry ~A is not in the allowlist."
                  (%container-image-registry image))))
    (when (and runtime-allowlist
               (not (member (container-profile-runtime profile)
                            runtime-allowlist :test #'equal)))
      (%container-violation
       id (format nil "Container runtime ~S is not allowed."
                  (container-profile-runtime profile))))
    (dolist (mount (container-profile-filesystem-mounts profile))
      (unless (%proper-plist-p mount)
        (%container-invalid "Each container mount must be a property list."))
      (when (getf mount :host-p)
        (%container-violation id "Host filesystem mounts are forbidden."))
      (let ((source (getf mount :source))
            (target (getf mount :target)))
        (unless (and (stringp source) (%non-empty-string-p source))
          (%container-invalid "Container mount source must be a non-empty string."))
        (unless (and (stringp target) (%non-empty-string-p target)
                     (char= (char target 0) #\/))
          (%container-invalid "Container mount target must be an absolute path."))
        (when (%container-forbidden-mount-source-p source)
          (%container-violation
           id (format nil "Host/sensitive mount source ~S is forbidden." source)))
        (unless (getf mount :read-only)
          (%container-violation id "Container filesystem mounts must be read-only."))))
    (let ((network (container-profile-network-mode profile)))
      (unless (member network '(:none :restricted :bridge :isolated) :test #'eq)
        (%container-violation
         id (format nil "Container network mode ~S is forbidden or unsupported." network))))
    (dolist (capability (container-profile-capabilities profile))
      (unless (and (keywordp capability)
                   (member capability +container-safe-capabilities+ :test #'eq))
        (%container-violation
         id (format nil "Container capability ~S is not allowed." capability))))
    (when require-seccomp-p
      (unless (and (stringp (container-profile-seccomp-profile profile))
                   (plusp (length (container-profile-seccomp-profile profile))))
        (%container-violation id "Container seccomp profile is required.")))
    profile))

;;; Container driver protocol

(defclass container-driver ()
  ((id :initarg :id
       :initform :container-driver
       :reader container-driver-id)
   (runtime :initarg :runtime
            :initform :docker
            :reader container-driver-runtime))
  (:documentation "Abstract container runtime driver boundary (Docker/Podman/OCI/etc.)."))

(defun %container-driver-error (driver reason)
  (error 'container-runtime-error
         :runtime (container-driver-runtime driver)
         :reason reason))

(defun %container-runtime-error (&key runtime reason)
  (error 'container-runtime-error :runtime runtime :reason reason))

(defgeneric container-driver-available-p (driver)
  (:documentation "Return true when DRIVER can create and run containers."))

(defmethod container-driver-available-p ((driver container-driver))
  (declare (ignore driver))
  nil)

(defgeneric container-driver-create (driver profile request)
  (:documentation "Create a container handle for PROFILE and REQUEST."))

(defmethod container-driver-create ((driver container-driver) profile request)
  (declare (ignore profile request))
  (%container-driver-error driver "Container driver does not implement create."))

(defgeneric container-driver-start (driver handle)
  (:documentation "Start a created container HANDLE."))

(defmethod container-driver-start ((driver container-driver) handle)
  (declare (ignore handle))
  (%container-driver-error driver "Container driver does not implement start."))

(defgeneric container-driver-wait (driver handle &key timeout)
  (:documentation "Wait for HANDLE to finish and return a result plist."))

(defmethod container-driver-wait ((driver container-driver) handle &key timeout)
  (declare (ignore handle timeout))
  (%container-driver-error driver "Container driver does not implement wait."))

(defgeneric container-driver-status (driver handle)
  (:documentation "Return the current container state for HANDLE."))

(defmethod container-driver-status ((driver container-driver) handle)
  (declare (ignore handle))
  (%container-driver-error driver "Container driver does not implement status."))

(defgeneric container-driver-stop (driver handle &key reason)
  (:documentation "Stop a running container HANDLE."))

(defmethod container-driver-stop ((driver container-driver) handle &key reason)
  (declare (ignore handle reason))
  (%container-driver-error driver "Container driver does not implement stop."))

(defgeneric container-driver-remove (driver handle)
  (:documentation "Remove a stopped container HANDLE and release its resources."))

(defmethod container-driver-remove ((driver container-driver) handle)
  (declare (ignore handle))
  (%container-driver-error driver "Container driver does not implement remove."))

(defclass function-container-driver (container-driver)
  ((availability-function :initarg :availability-function
                          :initform nil
                          :reader %function-container-driver-availability)
   (create-function :initarg :create-function
                    :reader %function-container-driver-create)
   (start-function :initarg :start-function
                   :reader %function-container-driver-start)
   (wait-function :initarg :wait-function
                  :reader %function-container-driver-wait)
   (status-function :initarg :status-function
                    :initform nil
                    :reader %function-container-driver-status)
   (stop-function :initarg :stop-function
                  :initform nil
                  :reader %function-container-driver-stop)
   (remove-function :initarg :remove-function
                    :initform nil
                    :reader %function-container-driver-remove))
  (:documentation "Function-injected container driver adapter for tests and external runtimes."))

(defun make-function-container-driver (&key (id :function-container-driver)
                                           (runtime :docker)
                                           availability-function
                                           create-function
                                           start-function
                                           wait-function
                                           status-function
                                           stop-function
                                           remove-function)
  "Create a function-backed container driver.

Hooks: AVAILABILITY-FUNCTION `(lambda (driver))`, CREATE-FUNCTION
`(lambda (driver profile request))`, START-FUNCTION `(lambda (driver handle))`,
WAIT-FUNCTION `(lambda (driver handle &key timeout))`, STATUS-FUNCTION
`(lambda (driver handle))`, STOP-FUNCTION `(lambda (driver handle &key reason))`,
REMOVE-FUNCTION `(lambda (driver handle))`."
  (dolist (pair (list (cons "create" create-function)
                      (cons "start" start-function)
                      (cons "wait" wait-function)))
    (unless (functionp (cdr pair))
      (%container-invalid (format nil "Container driver ~A function is required." (car pair)))))
  (dolist (pair (list (cons "availability" availability-function)
                      (cons "status" status-function)
                      (cons "stop" stop-function)
                      (cons "remove" remove-function)))
    (let ((value (cdr pair)))
      (unless (or (null value) (functionp value))
        (%container-invalid
         (format nil "Container driver ~A hook must be NIL or a function." (car pair))))))
  (make-instance 'function-container-driver
                 :id id
                 :runtime runtime
                 :availability-function availability-function
                 :create-function create-function
                 :start-function start-function
                 :wait-function wait-function
                 :status-function status-function
                 :stop-function stop-function
                 :remove-function remove-function))

(defmethod container-driver-available-p ((driver function-container-driver))
  (let ((hook (%function-container-driver-availability driver)))
    (if hook (and (funcall hook driver) t) t)))

(defmethod container-driver-create ((driver function-container-driver) profile request)
  (funcall (%function-container-driver-create driver) driver profile request))

(defmethod container-driver-start ((driver function-container-driver) handle)
  (funcall (%function-container-driver-start driver) driver handle))

(defmethod container-driver-wait ((driver function-container-driver) handle &key timeout)
  (funcall (%function-container-driver-wait driver) driver handle :timeout timeout))

(defmethod container-driver-status ((driver function-container-driver) handle)
  (let ((hook (%function-container-driver-status driver)))
    (if hook
        (funcall hook driver handle)
        (%container-driver-error driver "Container driver does not implement status."))))

(defmethod container-driver-stop ((driver function-container-driver) handle &key reason)
  (let ((hook (%function-container-driver-stop driver)))
    (if hook
        (funcall hook driver handle :reason reason)
        t)))

(defmethod container-driver-remove ((driver function-container-driver) handle)
  (let ((hook (%function-container-driver-remove driver)))
    (if hook
        (funcall hook driver handle)
        t)))

(defun make-unavailable-container-driver (&key (id :unavailable-container-driver)
                                               (runtime :docker))
  "Create a container driver that fails closed because no runtime is configured."
  (make-function-container-driver
   :id id
   :runtime runtime
   :availability-function (lambda (driver) (declare (ignore driver)) nil)
   :create-function (lambda (driver profile request)
                      (declare (ignore profile request))
                      (%container-driver-error driver "No container runtime is configured."))
   :start-function (lambda (driver handle)
                     (declare (ignore handle))
                     (%container-driver-error driver "No container runtime is configured."))
   :wait-function (lambda (driver handle &key timeout)
                    (declare (ignore handle timeout))
                    (%container-driver-error driver "No container runtime is configured."))))

;;; Container execution backend

(defclass container-execution-backend (execution-backend)
  ((driver :initarg :driver
           :reader container-execution-backend-driver)
   (profile :initarg :container-profile
            :reader container-execution-backend-profile)
   (registry-allowlist :initarg :registry-allowlist
                       :initform nil
                       :reader container-execution-backend-registry-allowlist)
   (runtime-allowlist :initarg :runtime-allowlist
                      :initform nil
                      :reader container-execution-backend-runtime-allowlist)
   (require-digest-p :initarg :require-digest-p
                     :initform t
                     :reader container-execution-backend-require-digest-p)
   (require-seccomp-p :initarg :require-seccomp-p
                      :initform t
                      :reader container-execution-backend-require-seccomp-p)
   (active-containers :initform (make-hash-table :test #'equal)
                      :reader %container-backend-active-containers)
   (active-order :initform nil
                 :accessor %container-backend-active-order)
   (lock :initform (make-lock :name "container-execution-backend")
         :reader %container-backend-lock))
  (:documentation "Execution backend that runs requests in isolated containers through a driver."))

(defun make-container-execution-backend (&key (id :container)
                                              (name "Container execution backend")
                                              (operations '(:process :container :command))
                                              driver container-profile
                                              registry-allowlist
                                              runtime-allowlist
                                              (require-digest-p t)
                                              (require-seccomp-p t)
                                              capabilities configuration)
  "Create a CONTAINER-EXECUTION-BACKEND.

DRIVER must be a CONTAINER-DRIVER and CONTAINER-PROFILE a
CONTAINER-PROFILE. The backend declares L3 container isolation and native
resource quota enforcement."
  (unless (typep driver 'container-driver)
    (%execution-invalid-backend "Container execution backend requires a container-driver."))
  (unless (typep container-profile 'container-profile)
    (%execution-invalid-backend "Container execution backend requires a container-profile."))
  (let ((declared-capabilities
          (append (list :operations operations
                        :isolation-level :l3
                        :container-isolation t
                        :cancellation t
                        :artifact-transfer t
                        :enforced-resources (copy-list +container-enforced-resources+))
                  (copy-tree capabilities))))
    (make-instance 'container-execution-backend
                   :id id
                   :name name
                   :driver driver
                   :container-profile container-profile
                   :registry-allowlist (copy-list registry-allowlist)
                   :runtime-allowlist (copy-list runtime-allowlist)
                   :require-digest-p require-digest-p
                   :require-seccomp-p require-seccomp-p
                   :capabilities declared-capabilities
                   :configuration configuration)))

(defmethod backend-isolation-descriptor ((backend container-execution-backend))
  (append (call-next-method)
          (list :container-runtime (container-driver-runtime
                                    (container-execution-backend-driver backend))
                :container-profile-id (container-profile-id
                                       (container-execution-backend-profile backend)))))

(defun %container-handle-id (handle)
  (if (and (listp handle) (%proper-plist-p handle))
      (or (getf handle :container-id) (getf handle :id))
      handle))

(defun container-execution-backend-active-containers (backend)
  "Return a snapshot list of active container summaries for BACKEND."
  (check-type backend container-execution-backend)
  (let (result)
    (with-lock ((%container-backend-lock backend))
      (dolist (execution-id (%container-backend-active-order backend))
        (let ((entry (gethash execution-id (%container-backend-active-containers backend))))
          (when entry
            (setf result
                  (append result
                          (list (list :execution-id execution-id
                                      :handle (getf entry :handle)
                                      :container-id
                                      (%container-handle-id (getf entry :handle))
                                      :profile-id (getf entry :profile-id)
                                      :started-at (getf entry :started-at)
                                      :cancel-requested-p
                                      (and (getf entry :cancel-requested-p) t)))))))))
    result))

(defun %container-backend-register-active (backend execution-id handle profile)
  (with-lock ((%container-backend-lock backend))
    (setf (gethash execution-id (%container-backend-active-containers backend))
          (list :handle handle
                :profile-id (container-profile-id profile)
                :started-at (platform-monotonic-seconds)
                :cancel-requested-p nil))
    (unless (member execution-id (%container-backend-active-order backend) :test #'equal)
      (setf (%container-backend-active-order backend)
            (append (%container-backend-active-order backend) (list execution-id))))
    handle))

(defun %container-backend-unregister-active (backend execution-id)
  (with-lock ((%container-backend-lock backend))
    (let ((entry (gethash execution-id (%container-backend-active-containers backend))))
      (remhash execution-id (%container-backend-active-containers backend))
      (setf (%container-backend-active-order backend)
            (remove execution-id (%container-backend-active-order backend)
                    :test #'equal))
      (and entry (getf entry :handle)))))

(defun %container-backend-active-handle (backend execution-id)
  (with-lock ((%container-backend-lock backend))
    (let ((entry (gethash execution-id (%container-backend-active-containers backend))))
      (and entry (getf entry :handle)))))

(defun %container-request-override-p (request key)
  (loop for (parameter nil) on (execution-request-parameters request) by #'cddr
        thereis (eq parameter key)))

(defun %container-effective-profile (backend profile request limits)
  "Merge normalized LIMITS into PROFILE and validate the resulting security policy."
  (let ((effective
          (copy-container-profile
           profile
           :cpu-limit (or (getf limits :cpu-time)
                          (container-profile-cpu-limit profile))
           :memory-limit (or (getf limits :memory-bytes)
                             (container-profile-memory-limit profile))
           :pid-limit (or (getf limits :process-count)
                          (container-profile-pid-limit profile))
           :disk-limit (or (getf limits :disk-bytes)
                           (container-profile-disk-limit profile))
           :timeout (or (getf limits :wall-clock-time)
                        (container-profile-timeout profile)))))
    (dolist (key '(:image :image-digest :user :privileged :read-only-root
                   :filesystem-mounts :network-mode :capabilities))
      (when (%container-request-override-p request key)
        (%container-violation
         (container-profile-id profile)
         (format nil "Execution request cannot override container security field ~S." key))))
    (validate-container-profile
     effective
     :registry-allowlist (container-execution-backend-registry-allowlist backend)
     :runtime-allowlist (container-execution-backend-runtime-allowlist backend)
     :require-digest-p (container-execution-backend-require-digest-p backend)
     :require-seccomp-p (container-execution-backend-require-seccomp-p backend))))

(defun %container-request-command (request)
  (let* ((parameters (execution-request-parameters request))
         (command (getf parameters :command))
         (arguments (getf parameters :arguments)))
    (cond
      ((null command) "true")
      ((stringp command) (cons command (mapcar #'princ-to-string arguments)))
      ((listp command)
       (append command (mapcar #'princ-to-string arguments)))
      (t (%container-invalid "Container request :command must be a string or list.")))))

(defun %container-result-from-info (backend request profile info started handle)
  (unless (%proper-plist-p info)
    (%container-runtime-error
     :runtime (container-driver-runtime (container-execution-backend-driver backend))
     :reason "Container driver returned a non-plist result."))
  (let* ((completed (platform-monotonic-seconds))
         (duration (max 0 (- completed started)))
         (exit-code (getf info :exit-code))
         (status (or (getf info :status)
                     (if (and (integerp exit-code) (not (zerop exit-code)))
                         :failed
                         :completed)))
         (stdout (or (getf info :stdout) ""))
         (stderr (or (getf info :stderr) ""))
         (usage (copy-tree (getf info :resource-usage)))
         (container-id (or (getf info :container-id)
                           (%container-handle-id handle))))
    (when (and usage (not (%proper-plist-p usage)))
      (%container-runtime-error
       :runtime (container-driver-runtime (container-execution-backend-driver backend))
       :reason "Container driver resource-usage must be a property list."))
    (let ((usage (copy-list usage)))
      (unless (loop for (key nil) on usage by #'cddr thereis (eq key :wall-clock-time))
        (setf (getf usage :wall-clock-time)
              (or (getf info :duration) duration)))
      (unless (loop for (key nil) on usage by #'cddr thereis (eq key :output-bytes))
        (setf (getf usage :output-bytes)
              (+ (length stdout) (length stderr))))
      (unless (loop for (key nil) on usage by #'cddr thereis (eq key :process-count))
        (setf (getf usage :process-count) 1))
      (make-execution-result
       :execution-id (execution-request-id request)
       :backend-id (execution-backend-id backend)
       :status status
       :exit-code exit-code
       :stdout stdout
       :stderr stderr
       :value (getf info :value)
       :started-at (or (getf info :started-at) started)
       :completed-at (or (getf info :completed-at) completed)
       :duration (or (getf info :duration) duration)
       :resource-usage usage
       :metadata (append (list :container-id container-id
                               :container-runtime
                               (container-driver-runtime
                                (container-execution-backend-driver backend))
                               :container-profile-id (container-profile-id profile))
                         (copy-tree (getf info :metadata)))))))

(defmethod execute ((backend container-execution-backend) request)
  (let* ((driver (container-execution-backend-driver backend))
         (plan (execution-request-isolation-plan request))
         (limits (if plan
                     (execution-isolation-plan-limits plan)
                     (execution-effective-resource-limits
                      (execution-request-profile request) request)))
         (profile (%container-effective-profile
                   backend
                   (container-execution-backend-profile backend)
                   request limits))
         (execution-id (execution-request-id request))
         (started (platform-monotonic-seconds))
         (handle nil))
    (unless (container-driver-available-p driver)
      (%container-driver-error driver "Container runtime is unavailable."))
    (unwind-protect
         (progn
           (setf handle (container-driver-create driver profile request))
           (unless handle
             (%container-driver-error driver "Container driver returned no handle."))
           (%container-backend-register-active backend execution-id handle profile)
           (container-driver-start driver handle)
           (let* ((info (container-driver-wait
                         driver handle :timeout (container-profile-timeout profile)))
                  (result (%container-result-from-info
                           backend request profile info started handle)))
             (execution-enforce-resource-limits
              (execution-result-resource-usage result) limits (execution-backend-id backend))
             result))
      (when handle
        (ailh-kernel:with-cleanup-errors-ignored
       (container-driver-stop driver handle :reason "execution cleanup"))
        (ailh-kernel:with-cleanup-errors-ignored
       (container-driver-remove driver handle)))
      (%container-backend-unregister-active backend execution-id))))

(defmethod cancel-execution ((backend container-execution-backend) execution-id &key reason)
  (let* ((driver (container-execution-backend-driver backend))
         (handle (%container-backend-active-handle backend execution-id)))
    (when handle
      (with-lock ((%container-backend-lock backend))
        (let ((table (%container-backend-active-containers backend))
              (entry (gethash execution-id
                              (%container-backend-active-containers backend))))
          (when entry
            (setf (getf entry :cancel-requested-p) t)
            (setf (gethash execution-id table) entry))))
      (container-driver-stop driver handle :reason (or reason "cancelled"))
      t)))

(defmethod terminate-execution ((backend container-execution-backend) execution-id &key reason)
  (cancel-execution backend execution-id :reason (or reason "terminated")))

(defmethod execution-status ((backend container-execution-backend) execution-id)
  (let* ((driver (container-execution-backend-driver backend))
         (handle (%container-backend-active-handle backend execution-id)))
    (if handle
        (container-driver-status driver handle)
        :not-found)))

(defmethod cleanup-execution ((backend container-execution-backend) execution-id)
  (let* ((driver (container-execution-backend-driver backend))
         (handle (%container-backend-unregister-active backend execution-id)))
    (when handle
      (ailh-kernel:with-cleanup-errors-ignored
       (container-driver-stop driver handle :reason "cleanup"))
      (ailh-kernel:with-cleanup-errors-ignored
       (container-driver-remove driver handle))
      t)))

(defun %container-backend-cleanup-all (backend)
  (let ((ids (with-lock ((%container-backend-lock backend))
               (copy-list (%container-backend-active-order backend)))))
    (dolist (id ids)
      (cleanup-execution backend id))))

(defmethod stop-backend ((backend container-execution-backend))
  (%container-backend-cleanup-all backend)
  (call-next-method))

(defmethod dispose-backend ((backend container-execution-backend))
  (%container-backend-cleanup-all backend)
  (call-next-method))
