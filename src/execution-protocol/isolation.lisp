(in-package #:lisp-harness.execution-protocol)

;;; Backend isolation and resource quota plan boundary

(defparameter +execution-isolation-levels+
  '(:l0 :l1 :l2 :l3 :l4 :l5)
  "Ordered RFC-0006 isolation levels from in-process to remote isolated worker.")

(defun execution-isolation-level-rank (level)
  "Return the numeric rank of isolation LEVEL (:L0 through :L5)."
  (let ((position (position level +execution-isolation-levels+ :test #'eq)))
    (unless position
      (%execution-invalid-profile
       (format nil "Unknown execution isolation level ~S." level)))
    position))

(defun execution-isolation-level-at-least-p (actual required)
  "Return true when isolation level ACTUAL is at least as strong as REQUIRED."
  (>= (execution-isolation-level-rank actual)
      (execution-isolation-level-rank required)))

(defun execution-resource-limit-key (key)
  "Map a request/profile resource limit key to a ledger usage resource key."
  (case key
    (:max-output-bytes :output-bytes)
    (:max-wall-clock-time :wall-clock-time)
    (:max-cpu-time :cpu-time)
    (:max-memory-bytes :memory-bytes)
    (:max-disk-bytes :disk-bytes)
    (:max-network-bytes :network-bytes)
    (:max-process-count :process-count)
    (:max-file-descriptors :file-descriptor-count)
    (:max-open-files :open-files)
    (:max-artifacts :artifacts)
    (:max-turns :turns)
    (:max-tool-calls :tool-calls)
    (:max-tokens :tokens)
    (:max-executions :executions)
    (otherwise key)))

(defun execution-effective-resource-limits (profile request)
  "Return normalized effective resource limits for PROFILE merged with REQUEST limits."
  (let ((result '()))
    (loop for (key value) on (and profile (execution-profile-resource-limits profile))
          by #'cddr
          do (setf (getf result (execution-resource-limit-key key)) value))
    (loop for (key value) on (execution-request-resource-limits request)
          by #'cddr
          do (setf (getf result (execution-resource-limit-key key)) value))
    result))

(defun execution-enforce-resource-limits (usage limits backend-id)
  "Signal RESOURCE-LIMIT-EXCEEDED when USAGE exceeds LIMITS for BACKEND-ID."
  (loop for (resource limit) on limits by #'cddr
        for used = (getf usage resource :missing)
        when (and (realp used) (> used limit))
          do (error 'resource-limit-exceeded
                    :backend-id backend-id
                    :resource resource
                    :limit limit
                    :used used
                    :reason (format nil "Execution resource ~S exceeded limit ~A."
                                    resource limit))))

(defclass <execution-isolation-plan> ()
  ((backend-id :initarg :backend-id
               :reader execution-isolation-plan-backend-id)
   (profile-id :initarg :profile-id
               :initform nil
               :reader execution-isolation-plan-profile-id)
   (required-isolation-level :initarg :required-isolation-level
                             :initform nil
                             :reader execution-isolation-plan-required-isolation-level)
   (isolation-level :initarg :isolation-level
                    :initform :l0
                    :reader execution-isolation-plan-isolation-level)
   (limits :initarg :limits
           :initform nil
           :reader execution-isolation-plan-limits)
   (backend-enforced-limits :initarg :backend-enforced-limits
                            :initform nil
                            :reader execution-isolation-plan-backend-enforced-limits)
   (service-enforced-limits :initarg :service-enforced-limits
                            :initform nil
                            :reader execution-isolation-plan-service-enforced-limits)
   (enforced-resources :initarg :enforced-resources
                       :initform nil
                       :reader execution-isolation-plan-enforced-resources)
   (isolation :initarg :isolation
              :initform nil
              :reader execution-isolation-plan-isolation))
  (:documentation "Plan describing which resource limits are enforced by the backend and which remain service-side fallbacks."))

(defun make-execution-isolation-plan (&key backend-id profile-id
                                           required-isolation-level
                                           (isolation-level :l0) limits
                                           backend-enforced-limits
                                           service-enforced-limits
                                           enforced-resources isolation)
  "Create a validated <EXECUTION-ISOLATION-PLAN>."
  (unless (%valid-id-p backend-id)
    (%execution-invalid-backend "Isolation plan backend-id must be a valid identifier."))
  (when required-isolation-level
    (execution-isolation-level-rank required-isolation-level))
  (execution-isolation-level-rank isolation-level)
  (dolist (limits (list limits backend-enforced-limits service-enforced-limits))
    (unless (or (null limits) (%proper-plist-p limits))
      (%execution-invalid-backend "Isolation plan limits must be NIL or property lists.")))
  (make-instance '<execution-isolation-plan>
                 :backend-id backend-id
                 :profile-id profile-id
                 :required-isolation-level required-isolation-level
                 :isolation-level isolation-level
                 :limits (copy-tree limits)
                 :backend-enforced-limits (copy-tree backend-enforced-limits)
                 :service-enforced-limits (copy-tree service-enforced-limits)
                 :enforced-resources (copy-list enforced-resources)
                 :isolation (copy-tree isolation)))

(defun execution-isolation-plan-data (plan)
  "Return a safe plist representation of PLAN."
  (check-type plan <execution-isolation-plan>)
  (list :backend-id (execution-isolation-plan-backend-id plan)
        :profile-id (execution-isolation-plan-profile-id plan)
        :required-isolation-level
        (execution-isolation-plan-required-isolation-level plan)
        :isolation-level (execution-isolation-plan-isolation-level plan)
        :limits (copy-tree (execution-isolation-plan-limits plan))
        :backend-enforced-limits
        (copy-tree (execution-isolation-plan-backend-enforced-limits plan))
        :service-enforced-limits
        (copy-tree (execution-isolation-plan-service-enforced-limits plan))
        :enforced-resources
        (copy-list (execution-isolation-plan-enforced-resources plan))
        :isolation (copy-tree (execution-isolation-plan-isolation plan))))

(defun %backend-capability-value (backend key &optional default)
  (let ((capabilities (execution-backend-capabilities backend)))
    (if (and capabilities
             (listp capabilities)
             (keywordp (first capabilities)))
        (getf capabilities key default)
        default)))

(defgeneric backend-declared-isolation-level (backend)
  (:documentation "Return the RFC-0006 isolation level BACKEND declares (default :L0)."))

(defmethod backend-declared-isolation-level ((backend <execution-backend>))
  (let* ((capability-value (%backend-capability-value backend :isolation-level))
         (configuration (execution-backend-configuration backend))
         (configured-value (and configuration (getf configuration :isolation-level)))
         (level (or capability-value configured-value :l0)))
    (execution-isolation-level-rank level)
    level))

(defgeneric backend-declared-resource-enforcement (backend)
  (:documentation "Return resource keys BACKEND enforces natively, or :ALL."))

(defmethod backend-declared-resource-enforcement ((backend <execution-backend>))
  (let ((value (or (%backend-capability-value backend :enforced-resources)
                   (%backend-capability-value backend :resource-enforcement))))
    (cond
      ((or (null value) (eq value :none)) nil)
      ((eq value :all) :all)
      ((and (listp value) (every #'keywordp value))
       (copy-list value))
      (t
       (%execution-invalid-backend
        "Backend enforced-resources capability must be :ALL, :NONE, or a list of keyword resources.")))))

(defgeneric backend-enforces-resource-p (backend resource)
  (:documentation "Return true when BACKEND can enforce RESOURCE natively."))

(defmethod backend-enforces-resource-p ((backend <execution-backend>) resource)
  (let ((declared (backend-declared-resource-enforcement backend)))
    (or (eq declared :all)
        (and (listp declared) (member resource declared :test #'eq)))))

(defgeneric backend-isolation-descriptor (backend)
  (:documentation "Return a standardized isolation/quota descriptor plist for BACKEND."))

(defmethod backend-isolation-descriptor ((backend <execution-backend>))
  (let ((enforced (backend-declared-resource-enforcement backend)))
    (list :isolation-level (backend-declared-isolation-level backend)
          :enforced-resources (if (eq enforced :all) :all (copy-list enforced))
          :resource-enforcement-p (not (null enforced))
          :container-isolation-p (and (%backend-capability-value backend :container-isolation) t)
          :remote-execution-p (and (%backend-capability-value backend :remote-execution) t)
          :cancellation-p (and (%backend-capability-value backend :cancellation) t)
          :artifact-transfer-p (and (%backend-capability-value backend :artifact-transfer) t))))

(defgeneric backend-supports-isolation-level-p (backend level)
  (:documentation "Return true when BACKEND declares isolation at least as strong as LEVEL."))

(defmethod backend-supports-isolation-level-p ((backend <execution-backend>) level)
  (execution-isolation-level-at-least-p
   (backend-declared-isolation-level backend) level))

(defmethod backend-capability-descriptor :around ((backend <execution-backend>))
  (let ((base (call-next-method))
        (isolation (backend-isolation-descriptor backend)))
    (append base
            (list :isolation-level (getf isolation :isolation-level)
                  :enforced-resources (copy-tree (getf isolation :enforced-resources))
                  :resource-enforcement
                  (not (null (getf isolation :resource-enforcement-p)))
                  :container-isolation
                  (not (null (getf isolation :container-isolation-p)))
                  :remote-execution
                  (not (null (getf isolation :remote-execution-p)))
                  :cancellation
                  (not (null (getf isolation :cancellation-p)))
                  :artifact-transfer
                  (not (null (getf isolation :artifact-transfer-p)))))))

(defun execution-required-isolation-level (profile request)
  "Return the isolation level required by PROFILE or REQUEST metadata, or NIL."
  (let* ((metadata (execution-request-metadata request))
         (explicit (getf metadata :require-isolation-level))
         (require-p (getf metadata :require-backend-isolation-p)))
    (cond
      (explicit explicit)
      (require-p (or (and profile (execution-profile-isolation-level profile)) :l1))
      ((and profile
            (execution-isolation-level-at-least-p
             (execution-profile-isolation-level profile) :l2))
       (execution-profile-isolation-level profile))
      (t nil))))

(defgeneric prepare-execution-isolation (backend request limits)
  (:documentation "Build an <EXECUTION-ISOLATION-PLAN> for REQUEST on BACKEND.

Backends with native isolation/quota support may specialize this method to add
backend-specific configuration while preserving the split between backend and
service-enforced limits."))

(defmethod prepare-execution-isolation ((backend <execution-backend>) request limits)
  (let ((normalized (copy-tree limits))
        (backend-enforced '())
        (service-enforced '())
        (enforced-resources '()))
    (loop for (resource value) on normalized by #'cddr
          do (if (backend-enforces-resource-p backend resource)
                 (progn
                   (setf (getf backend-enforced resource) value)
                   (setf enforced-resources (append enforced-resources (list resource))))
                 (setf (getf service-enforced resource) value)))
    (let ((profile (execution-request-profile request)))
      (make-execution-isolation-plan
       :backend-id (execution-backend-id backend)
       :profile-id (and profile (execution-profile-id profile))
       :required-isolation-level (execution-required-isolation-level profile request)
       :isolation-level (backend-declared-isolation-level backend)
       :limits normalized
       :backend-enforced-limits backend-enforced
       :service-enforced-limits service-enforced
       :enforced-resources enforced-resources
       :isolation (backend-isolation-descriptor backend)))))

(defun validate-execution-isolation (backend request plan)
  "Validate PLAN isolation and quota requirements against BACKEND and REQUEST.

Signals EXECUTION-ISOLATION-UNSUPPORTED when the backend cannot meet the
required isolation level, and EXECUTION-QUOTA-UNSUPPORTED when
`:REQUIRE-BACKEND-QUOTA-ENFORCEMENT` is set and a requested limit is not
natively enforced by the backend."
  (check-type backend <execution-backend>)
  (check-type request <execution-request>)
  (check-type plan <execution-isolation-plan>)
  (let* ((required (or (execution-isolation-plan-required-isolation-level plan)
                       (execution-required-isolation-level
                        (execution-request-profile request) request)))
         (backend-level (execution-isolation-plan-isolation-level plan)))
    (when required
      (unless (backend-supports-isolation-level-p backend required)
        (error 'execution-isolation-unsupported
               :backend-id (execution-backend-id backend)
               :required-level required
               :backend-level backend-level
               :reason (format nil "Backend ~S cannot satisfy required isolation level ~S."
                               (execution-backend-id backend) required))))
    (when (getf (execution-request-metadata request)
                :require-backend-quota-enforcement)
      (let ((unsupported
              (loop for (resource nil) on (execution-isolation-plan-limits plan)
                    by #'cddr
                    unless (backend-enforces-resource-p backend resource)
                      collect resource)))
        (when unsupported
          (error 'execution-quota-unsupported
                 :backend-id (execution-backend-id backend)
                 :resources unsupported
                 :reason (format nil "Backend ~S does not natively enforce resource limits ~S."
                                 (execution-backend-id backend) unsupported)))))
    plan))

(defun execution-request-isolation-plan (request)
  "Return the <EXECUTION-ISOLATION-PLAN> attached to REQUEST metadata, if any."
  (getf (execution-request-metadata request) :execution-isolation-plan))

(defun execution-request-with-isolation-plan (request plan &key profile security-decision)
  "Return a copy of REQUEST carrying PLAN in metadata for backend enforcement."
  (check-type request <execution-request>)
  (check-type plan <execution-isolation-plan>)
  (copy-execution-request
   request
   :profile profile
   :security-decision security-decision
   :metadata (append (list :execution-isolation-plan plan)
                     (copy-tree (execution-request-metadata request)))))
