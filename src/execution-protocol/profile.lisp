(in-package #:lisp-harness.execution-protocol)

(defun %execution-invalid-profile (reason)
  (error 'invalid-execution-profile :reason reason))

(defun %proper-plist-p (value)
  (and (listp value)
       (handler-case (progn (length value) t)
         (type-error () nil))
       (evenp (length value))
       (loop for (key nil) on value by #'cddr
             always (keywordp key))))

(defun %valid-identifier-p (value)
  (or (keywordp value)
      (and (symbolp value) value)
      (and (stringp value) (plusp (length value)))))

(defclass <execution-profile> ()
  ((id :initarg :id
       :reader execution-profile-id)
   (name :initarg :name
         :initform nil
         :reader execution-profile-name)
   (version :initarg :version
            :initform "1.0"
            :reader execution-profile-version)
   (isolation-level :initarg :isolation-level
                    :initform :l1
                    :reader execution-profile-isolation-level)
   (allowed-operations :initarg :allowed-operations
                       :initform :all
                       :reader execution-profile-allowed-operations)
   (filesystem-policy :initarg :filesystem-policy
                      :initform nil
                      :reader execution-profile-filesystem-policy)
   (network-policy :initarg :network-policy
                   :initform nil
                   :reader execution-profile-network-policy)
   (process-policy :initarg :process-policy
                   :initform nil
                   :reader execution-profile-process-policy)
   (resource-limits :initarg :resource-limits
                    :initform nil
                    :reader execution-profile-resource-limits)
   (secret-policy :initarg :secret-policy
                  :initform nil
                  :reader execution-profile-secret-policy)
   (audit-policy :initarg :audit-policy
                 :initform nil
                 :reader execution-profile-audit-policy))
  (:documentation "Declarative execution profile (isolation level and operation constraints).

Profiles constrain operations; they never grant security authorization or expand
the capabilities of a backend."))

(defmethod initialize-instance :after ((profile <execution-profile>) &key)
  (unless (%valid-identifier-p (execution-profile-id profile))
    (%execution-invalid-profile "Execution profile id must be a keyword, symbol, or non-empty string."))
  (let ((name (execution-profile-name profile))
        (version (execution-profile-version profile)))
    (unless (or (null name) (stringp name))
      (%execution-invalid-profile "Execution profile name must be NIL or a string."))
    (unless (and (stringp version) (plusp (length version)))
      (%execution-invalid-profile "Execution profile version must be a non-empty string.")))
  (unless (member (execution-profile-isolation-level profile)
                  '(:l0 :l1 :l2 :l3 :l4 :l5)
                  :test #'eq)
    (%execution-invalid-profile
     (format nil "Isolation level must be one of :L0 through :L5, got ~S."
             (execution-profile-isolation-level profile))))
  (let ((operations (execution-profile-allowed-operations profile)))
    (unless (or (eq operations :all)
                (and (listp operations)
                     (handler-case (progn (length operations) t)
                       (type-error () nil))
                     (every (lambda (operation)
                              (and (symbolp operation) operation))
                            operations)))
      (%execution-invalid-profile
       "Allowed operations must be :ALL or a proper list of non-nil symbols.")))
  (dolist (slot-accessor (list #'execution-profile-filesystem-policy
                               #'execution-profile-network-policy
                               #'execution-profile-process-policy
                               #'execution-profile-resource-limits
                               #'execution-profile-secret-policy
                               #'execution-profile-audit-policy))
    (let ((value (funcall slot-accessor profile)))
      (unless (or (null value) (%proper-plist-p value))
        (%execution-invalid-profile
         "Execution profile policy/limit fields must be NIL or property lists.")))))

(defun make-execution-profile (&key id name (version "1.0") (isolation-level :l1)
                                    (allowed-operations :all)
                                    filesystem-policy network-policy process-policy
                                    resource-limits secret-policy audit-policy)
  "Create a validated <EXECUTION-PROFILE>."
  (make-instance '<execution-profile>
                 :id id
                 :name name
                 :version version
                 :isolation-level isolation-level
                 :allowed-operations (if (listp allowed-operations)
                                         (copy-list allowed-operations)
                                         allowed-operations)
                 :filesystem-policy filesystem-policy
                 :network-policy network-policy
                 :process-policy process-policy
                 :resource-limits resource-limits
                 :secret-policy secret-policy
                 :audit-policy audit-policy))

(defun execution-profile-allows-operation-p (profile operation)
  "Return true when PROFILE permits OPERATION.

NIL PROFILE means no profile-level restriction."
  (unless (or (null profile) (typep profile '<execution-profile>))
    (%execution-invalid-profile "Profile must be NIL or an <EXECUTION-PROFILE>."))
  (unless (and operation (symbolp operation))
    (%execution-invalid-profile "Operation must be a non-nil symbol."))
  (or (null profile)
      (let ((allowed (execution-profile-allowed-operations profile)))
        (or (eq allowed :all)
            (member operation allowed :test #'eq)))))

(defun execution-profile-data (profile)
  "Return a safe plist representation of PROFILE."
  (when profile
    (check-type profile <execution-profile>)
    (list :id (execution-profile-id profile)
          :name (execution-profile-name profile)
          :version (execution-profile-version profile)
          :isolation-level (execution-profile-isolation-level profile)
          :allowed-operations (if (listp (execution-profile-allowed-operations profile))
                                  (copy-list (execution-profile-allowed-operations profile))
                                  (execution-profile-allowed-operations profile))
          :filesystem-policy (copy-tree (execution-profile-filesystem-policy profile))
          :network-policy (copy-tree (execution-profile-network-policy profile))
          :process-policy (copy-tree (execution-profile-process-policy profile))
          :resource-limits (copy-tree (execution-profile-resource-limits profile))
          :secret-policy (copy-tree (execution-profile-secret-policy profile))
          :audit-policy (copy-tree (execution-profile-audit-policy profile)))))

(defun make-default-execution-profile ()
  "Return the baseline execution profile used when no profile is specified."
  (make-execution-profile
   :id :default
   :name "Default execution profile"
   :isolation-level :l1
   :allowed-operations :all
   :filesystem-policy '(:mode :workspace)
   :network-policy '(:mode :restricted)
   :process-policy '(:mode :restricted)
   :resource-limits '(:max-output-bytes 1048576)
   :secret-policy '(:mode :redact)
   :audit-policy '(:level :standard)))

(defun make-trusted-internal-execution-profile ()
  "Return the trusted internal profile for first-party kernel operations."
  (make-execution-profile
   :id :trusted-internal
   :name "Trusted internal execution profile"
   :isolation-level :l0
   :allowed-operations :all
   :filesystem-policy '(:mode :host)
   :network-policy '(:mode :allowed)
   :process-policy '(:mode :allowed)
   :resource-limits '(:max-output-bytes 4194304)
   :secret-policy '(:mode :inherit)
   :audit-policy '(:level :standard)))

(defun make-restricted-shell-execution-profile ()
  "Return a restricted profile for shell/terminal/process execution."
  (make-execution-profile
   :id :restricted-shell
   :name "Restricted shell execution profile"
   :isolation-level :l3
   :allowed-operations '(:process :terminal :filesystem-read :filesystem-write)
   :filesystem-policy '(:mode :workspace)
   :network-policy '(:mode :denied)
   :process-policy '(:mode :restricted)
   :resource-limits '(:max-output-bytes 1048576)
   :secret-policy '(:mode :deny)
   :audit-policy '(:level :elevated)))

(defun make-browser-sandbox-execution-profile ()
  "Return a restricted profile for browser automation."
  (make-execution-profile
   :id :browser-sandbox
   :name "Browser sandbox execution profile"
   :isolation-level :l3
   :allowed-operations '(:browser :network)
   :filesystem-policy '(:mode :isolated)
   :network-policy '(:mode :restricted)
   :process-policy '(:mode :denied)
   :resource-limits '(:max-output-bytes 1048576)
   :secret-policy '(:mode :deny)
   :audit-policy '(:level :elevated)))

(defun make-container-sandbox-execution-profile ()
  "Return a container-sandbox execution profile (RFC-0006 L3)."
  (make-execution-profile
   :id :container-sandbox
   :name "Container sandbox execution profile"
   :isolation-level :l3
   :allowed-operations '(:process :container :command :filesystem-read :filesystem-write)
   :filesystem-policy '(:mode :isolated)
   :network-policy '(:mode :denied)
   :process-policy '(:mode :container)
   :resource-limits '(:max-output-bytes 1048576
                      :max-wall-clock-time 30
                      :max-cpu-time 30
                      :max-memory-bytes 268435456
                      :max-process-count 64)
   :secret-policy '(:mode :deny)
   :audit-policy '(:level :elevated)))

(defun make-remote-worker-execution-profile ()
  "Return a remote-worker execution profile (RFC-0006 L5)."
  (make-execution-profile
   :id :remote-worker
   :name "Remote worker execution profile"
   :isolation-level :l5
   :allowed-operations :all
   :filesystem-policy '(:mode :isolated)
   :network-policy '(:mode :restricted)
   :process-policy '(:mode :remote)
   :resource-limits '(:max-output-bytes 1048576
                      :max-wall-clock-time 30
                      :max-cpu-time 30
                      :max-memory-bytes 268435456
                      :max-process-count 64)
   :secret-policy '(:mode :deny)
   :audit-policy '(:level :elevated)))
