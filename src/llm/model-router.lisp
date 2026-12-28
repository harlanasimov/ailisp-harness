(in-package #:ailh-llm)

;;; RFC-0006 model router, routing policies, aliases, and routing results

(defparameter +routing-strategies+
  '(:explicit :priority :capability :cost :latency :round-robin)
  "Closed set of RFC-0006 model routing strategies.")

(defparameter +routing-constraint-keys+
  '(:required-features :required-input-modalities :required-output-modalities
    :require-tools-p :require-tool-calling-p :tools
    :require-structured-output-p :structured-output
    :min-context-window :min-output-tokens :min-max-output-tokens
    :max-estimated-cost :max-latency
    :allowed-providers :denied-providers :allowed-models :denied-models
    :data-residency :security-classification :data-classification
    :allowed-classifications :require-available-p :available-p)
  "Supported routing constraint keys.")

(defun %router-plist-or-nil-p (value)
  (or (null value)
      (and (listp value) (evenp (length value)))))

(defun %router-keyword-list (value description)
  (unless (or (null value)
              (and (listp value) (every #'keywordp value)))
    (error 'model-gateway-error
           :reason (format nil "~A must be NIL or a list of keywords, got ~S."
                           description value)
           :code :invalid-routing-policy))
  (copy-list value))

(defun %router-symbol-list (value description)
  (unless (or (null value)
              (and (listp value)
                   (every (lambda (item) (and (symbolp item) item)) value)))
    (error 'model-gateway-error
           :reason (format nil "~A must be NIL or a list of non-nil symbols, got ~S."
                           description value)
           :code :invalid-routing-policy))
  (copy-list value))

(defun %router-model-list (value description)
  (unless (or (null value)
              (and (listp value)
                   (every (lambda (item)
                            (or (and (stringp item) (plusp (length item)))
                                (and (symbolp item) item)))
                          value)))
    (error 'model-gateway-error
           :reason (format nil "~A must be NIL or a list of model ids, got ~S."
                           description value)
           :code :invalid-routing-policy))
  (copy-list value))

(defun %normalize-routing-constraints (constraints)
  (unless (%router-plist-or-nil-p constraints)
    (error 'model-gateway-error
           :reason "Routing policy constraints must be NIL or a property list."
           :code :invalid-routing-policy))
  (loop for (key value) on constraints by #'cddr
        do (unless (member key +routing-constraint-keys+ :test #'eq)
             (error 'model-gateway-error
                    :reason (format nil "Unknown routing constraint ~S." key)
                    :code :invalid-routing-policy))
           (case key
             ((:required-features :tools)
              (unless (or (null value)
                          (and (listp value) (every #'keywordp value)))
                (error 'model-gateway-error
                       :reason "Routing required features must be NIL or a list of keywords."
                       :code :invalid-routing-policy)))
             ((:required-input-modalities :required-output-modalities)
              (unless (or (null value)
                          (and (listp value)
                               (every (lambda (item)
                                        (member item +model-modalities+ :test #'eq))
                                      value)))
                (error 'model-gateway-error
                       :reason "Routing modalities constraints must be modality keywords."
                       :code :invalid-routing-policy)))
             ((:allowed-providers :denied-providers)
              (%router-symbol-list value "Routing provider constraint"))
             ((:allowed-models :denied-models)
              (%router-model-list value "Routing model constraint"))
             ((:allowed-classifications)
              (%router-keyword-list value "Routing classifications constraint"))
             ((:min-context-window :min-output-tokens :min-max-output-tokens)
              (unless (or (null value) (and (integerp value) (plusp value)))
                (error 'model-gateway-error
                       :reason (format nil "Routing constraint ~S must be a positive integer." key)
                       :code :invalid-routing-policy)))
             ((:max-estimated-cost :max-latency)
              (unless (or (null value) (and (realp value) (>= value 0)))
                (error 'model-gateway-error
                       :reason (format nil "Routing constraint ~S must be a non-negative real." key)
                       :code :invalid-routing-policy)))))
  (copy-tree constraints))

(defun make-routing-policy (&key (name :default) (strategy :priority)
                                 constraints preferences fallbacks limits)
  "Create a validated ROUTING-POLICY."
  (unless (member strategy +routing-strategies+ :test #'eq)
    (error 'model-gateway-error
           :reason (format nil "Routing strategy must be one of ~S, got ~S."
                           +routing-strategies+ strategy)
           :code :invalid-routing-policy))
  (unless (or (null name) (symbolp name) (and (stringp name) (plusp (length name))))
    (error 'model-gateway-error
           :reason "Routing policy name must be NIL, a symbol, or a non-empty string."
           :code :invalid-routing-policy))
  (unless (%router-plist-or-nil-p preferences)
    (error 'model-gateway-error
           :reason "Routing policy preferences must be NIL or a property list."
           :code :invalid-routing-policy))
  (unless (or (null fallbacks) (listp fallbacks))
    (error 'model-gateway-error
           :reason "Routing policy fallbacks must be NIL or a list."
           :code :invalid-routing-policy))
  (unless (%router-plist-or-nil-p limits)
    (error 'model-gateway-error
           :reason "Routing policy limits must be NIL or a property list."
           :code :invalid-routing-policy))
  (make-instance 'routing-policy
                 :name name
                 :strategy strategy
                 :constraints (%normalize-routing-constraints constraints)
                 :preferences (copy-tree preferences)
                 :fallbacks (copy-list fallbacks)
                 :limits (copy-tree limits)))

(defclass routing-policy ()
  ((name :initarg :name :initform :default :reader policy-name)
   (strategy :initarg :strategy :initform :priority :reader policy-strategy)
   (constraints :initarg :constraints :initform nil :reader policy-constraints)
   (preferences :initarg :preferences :initform nil :reader policy-preferences)
   (fallbacks :initarg :fallbacks :initform nil :reader policy-fallbacks)
   (limits :initarg :limits :initform nil :reader policy-limits))
  (:documentation "RFC-0006 declarative model routing policy."))

(defun routing-policy-name (policy) (policy-name policy))
(defun routing-policy-strategy (policy) (policy-strategy policy))
(defun routing-policy-constraints (policy) (policy-constraints policy))
(defun routing-policy-preferences (policy) (policy-preferences policy))
(defun routing-policy-fallbacks (policy) (policy-fallbacks policy))
(defun routing-policy-limits (policy) (policy-limits policy))

(defclass routing-result ()
  ((model :initarg :model :reader routing-result-model)
   (provider :initarg :provider
             :initarg :provider-id
             :reader routing-result-provider)
   (policy :initarg :policy :initform nil :reader routing-result-policy)
   (reason :initarg :reason :initform nil :reader routing-result-reason)
   (alternatives :initarg :alternatives :initform nil
                 :reader routing-result-alternatives)
   (metadata :initarg :metadata :initform nil :reader routing-result-metadata))
  (:documentation "RFC-0006 routing decision result including alternatives and reason."))

(defun make-routing-result (&key model provider provider-id policy reason alternatives metadata)
  (make-instance 'routing-result
                 :model model
                 :provider (or provider-id provider)
                 :policy policy
                 :reason reason
                 :alternatives (copy-list alternatives)
                 :metadata (copy-tree metadata)))

(defun routing-result-provider-id (result)
  (routing-result-provider result))

(defclass model-router ()
  ((model-registry :initarg :model-registry
                   :initform nil
                   :reader router-model-registry)
   (policies :initarg :policies
             :initform nil
             :accessor router-policies)
   (health-registry :initarg :health-registry
                    :initform nil
                    :reader router-health-registry)
   (configuration :initarg :configuration
                  :initform nil
                  :reader router-configuration)
   (aliases :initarg :aliases
            :initform nil
            :reader router-aliases)
   (round-robin-counters :initform (make-hash-table :test #'equal)
                         :reader %router-round-robin-counters))
  (:documentation "RFC-0006 provider-independent model router."))

(defun make-model-router (&key model-registry policies health-registry configuration aliases)
  "Create a validated MODEL-ROUTER."
  (when (and health-registry (not (typep health-registry 'provider-health-registry)))
    (error 'model-gateway-error
           :reason "Model router :HEALTH-REGISTRY must be NIL or a PROVIDER-HEALTH-REGISTRY."
           :code :invalid-router))
  (let* ((effective-policies
           (cond
             ((null policies) nil)
             ((listp policies) policies)
             (t (error 'model-gateway-error
                       :reason "Model router policies must be NIL or a list."
                       :code :invalid-router))))
         (effective-aliases
           (or aliases (and (listp configuration) (getf configuration :aliases)))))
    (dolist (policy effective-policies)
      (unless (typep policy 'routing-policy)
        (error 'model-gateway-error
               :reason "Model router policies must be ROUTING-POLICY instances."
               :code :invalid-router)))
    (when (and effective-aliases
               (not (%router-plist-or-nil-p effective-aliases)))
      (error 'model-gateway-error
             :reason "Model router aliases must be NIL or a plist/alist."
             :code :invalid-router))
    (make-instance 'model-router
                   :model-registry model-registry
                   :policies (copy-list effective-policies)
                   :health-registry health-registry
                   :configuration (copy-tree configuration)
                   :aliases (copy-tree effective-aliases))))

(defun resolve-model-alias (aliases reference)
  "Resolve REFERENCE using ALIASES; return a plist (:provider-id ... :model ...) or NIL."
  (when aliases
    (let ((entry nil))
      (cond
        ((and (listp aliases)
              (evenp (length aliases))
              (or (null aliases) (not (consp (first aliases)))))
         (loop for (k v) on aliases by #'cddr
               when (%access-model-equal-p reference k)
                 do (setf entry v)
                    (return)))
        ((listp aliases)
         (loop for candidate in aliases
               when (and (consp candidate)
                         (%access-model-equal-p reference (car candidate)))
                 do (setf entry (cdr candidate))
                    (return))))
      (cond
        ((null entry) nil)
        ((and (listp entry) (keywordp (first entry)))
         (list :provider-id (getf entry :provider-id (getf entry :provider))
               :model (getf entry :model)))
        ((consp entry)
         (list :provider-id (car entry) :model (cdr entry)))
        ((symbolp entry)
         (list :provider-id entry :model nil))
        (t nil)))))

(defun %request-with-model-and-provider (request model provider-id)
  (let ((effective-model (or model (completion-request-model request))))
    (values
     (if (string= effective-model (completion-request-model request))
         request
         (make-model-request
          :request-id (completion-request-id request)
          :model effective-model
          :messages (completion-request-messages request)
          :temperature (completion-request-temperature request)
          :max-tokens (completion-request-max-tokens request)
          :tools (completion-request-tools request)
          :tool-choice (completion-request-tool-choice request)
          :response-format (copy-tree (completion-request-response-format request))
          :sampling (copy-tree (completion-request-sampling request))
          :limits (copy-tree (completion-request-limits request))
          :modalities (copy-list (completion-request-modalities request))
          :metadata (copy-tree (completion-request-metadata request))
          :extensions (copy-tree (completion-request-extensions request))))
     provider-id)))

(defun %candidate-plist-p (candidate)
  (and (listp candidate) (evenp (length candidate)) (keywordp (first candidate))))

(defun %candidate-value (candidate key &optional default)
  (cond
    ((typep candidate 'model-route-target)
     (case key
       (:provider-id (model-route-target-provider-id candidate))
       (:model (model-route-target-model candidate))
       (:priority 100)
       (otherwise default)))
    ((%candidate-plist-p candidate)
     (getf candidate key default))
    (t default)))

(defun %normalize-router-candidate (candidate)
  (cond
    ((typep candidate 'model-route-target)
     (list :provider-id (model-route-target-provider-id candidate)
           :model (model-route-target-model candidate)
           :capability nil
           :features (copy-list (model-route-target-requires candidate))
           :priority 100
           :cost nil
           :latency nil
           :metadata nil))
    ((%candidate-plist-p candidate)
     (let* ((provider (getf candidate :provider))
            (provider-id (or (getf candidate :provider-id)
                             (and (typep provider 'llm-provider) (provider-id provider))
                             (and (symbolp provider) provider)
                             (getf candidate :provider)))
            (model (getf candidate :model))
            (capability (let ((cap (or (getf candidate :capability)
                                       (getf candidate :capabilities))))
                          (cond
                            ((typep cap 'model-capability) cap)
                            (t
                             (and provider
                                  (typep provider 'llm-provider)
                                  (stringp model)
                                  (provider-model-capability provider model))))))
            (features (let ((raw (or (getf candidate :features)
                                     (getf candidate :required-features))))
                        (if (and (listp raw) (every #'keywordp raw))
                            (copy-list raw)
                            nil)))
            (cost (let ((raw (getf candidate :cost)))
                    (cond
                      ((realp raw) raw)
                      ((and (listp raw) (realp (getf raw :estimated-cost)))
                       (getf raw :estimated-cost))
                      ((and (listp raw) (realp (getf raw :cost)))
                       (getf raw :cost))
                      (t nil))))
            (latency (let ((raw (getf candidate :latency)))
                       (cond
                         ((realp raw) raw)
                         ((and (listp raw) (realp (getf raw :average)))
                          (getf raw :average))
                         ((and (listp raw) (realp (getf raw :p95)))
                          (getf raw :p95))
                         (t nil)))))
       (unless (and (symbolp provider-id) provider-id)
         (error 'model-gateway-error
                :reason (format nil "Routing candidate provider id must be a non-nil symbol, got ~S."
                                provider-id)
                :code :invalid-router))
       (list :provider-id provider-id
             :model model
             :provider provider
             :capability capability
             :features features
             :priority (or (getf candidate :priority) 100)
             :cost cost
             :latency latency
             :metadata (copy-tree (getf candidate :metadata)))))
    (t
     (error 'model-gateway-error
            :reason (format nil "Invalid routing candidate ~S." candidate)
            :code :invalid-router))))

(defun %registry-candidates (model-registry)
  (cond
    ((null model-registry) nil)
    ((typep model-registry 'model-router) (router-candidates model-registry))
    ((typep model-registry 'provider-registry)
     (let ((candidates '()))
       (dolist (provider (provider-registry-providers model-registry))
         (unless (typep provider 'routing-provider)
           (let* ((summary (handler-case (provider-config-summary provider) (error () nil)))
                  (capabilities (handler-case (provider-model-capabilities provider)
                                  (error () nil)))
                  (priority (or (getf summary :priority) 100))
                  (metadata (list :provider-summary summary)))
             (if capabilities
                 (dolist (capability capabilities)
                   (push (list :provider-id (provider-id provider)
                               :provider provider
                               :model (model-capability-model capability)
                               :capability capability
                               :priority priority
                               :cost (getf (model-capability-metadata capability) :cost)
                               :latency (getf (model-capability-metadata capability) :latency)
                               :metadata metadata)
                         candidates))
                 (let ((model (getf summary :model)))
                   (when (and (stringp model) (plusp (length model)))
                     (push (list :provider-id (provider-id provider)
                                 :provider provider
                                 :model model
                                 :capability (provider-model-capability provider model)
                                 :priority priority
                                 :metadata metadata)
                           candidates)))))))
       (nreverse candidates)))
    ((listp model-registry)
     (if (and model-registry (not (or (%candidate-plist-p (first model-registry))
                                      (typep (first model-registry) 'model-route-target))))
         (mapcar #'%normalize-router-candidate model-registry)
         (mapcar #'%normalize-router-candidate model-registry)))
    (t
     (error 'model-gateway-error
            :reason "Model registry must be NIL, a list of candidates, or a PROVIDER-REGISTRY."
            :code :invalid-router))))

(defun router-candidates (router)
  "Return normalized candidates from ROUTER's model registry."
  (check-type router model-router)
  (%registry-candidates (router-model-registry router)))

(defun %request-all-features (request)
  (let ((features '()))
    (flet ((need (feature)
             (unless (member feature features :test #'eq)
               (push feature features))))
      (when (completion-request-tools request) (need :tools))
      (when (some (lambda (message)
                    (member (message-role message) '(:system :developer) :test #'eq))
                  (completion-request-messages request))
        (need :system-prompt))
      (when (completion-request-temperature request) (need :temperature))
      (when (completion-request-max-tokens request) (need :max-tokens))
      (when (and (completion-request-tools request)
                 (let ((choice (completion-request-tool-choice request)))
                   (and (not (eq choice :auto)) (not (eq choice :none)))))
        (need :tool-choice))
      (unless (eq (completion-request-response-format request) :text)
        (need :structured-output))
      (dolist (message (completion-request-messages request))
        (dolist (block (message-content-blocks message))
          (cond
            ((typep block 'image-block) (need :images))
            ((typep block 'file-block) (need :files))
            ((typep block 'audio-block) (need :audio))
            ((typep block 'video-block) (need :video))
            ((typep block 'document-block) (need :documents))))))
    (nreverse features)))

(defun %request-input-modalities-for-router (request)
  (let ((modalities '()))
    (dolist (message (completion-request-messages request) (nreverse modalities))
      (dolist (block (message-content-blocks message))
        (let ((modality (cond
                          ((typep block 'image-block) :image)
                          ((typep block 'audio-block) :audio)
                          ((typep block 'video-block) :video)
                          ((or (typep block 'document-block)
                               (typep block 'file-block)) :document)
                          ((typep block 'text-block) :text)
                          ((typep block 'json-block) :structured-json)
                          (t nil))))
          (when (and modality (not (member modality modalities :test #'eq)))
            (push modality modalities)))))))

(defun %candidate-feature-p (candidate feature)
  (let ((capability (getf candidate :capability))
        (features (getf candidate :features)))
    (cond
      ((typep capability 'model-capability)
       (not (null (model-capability-feature-p capability feature))))
      ((member feature features :test #'eq) t)
      (t nil))))

(defun %candidate-capability-value (candidate accessor slot-name)
  (let ((capability (getf candidate :capability)))
    (cond
      ((typep capability 'model-capability)
       (funcall accessor capability))
      (t (getf candidate slot-name)))))

(defun %candidate-modality-supported-p (candidate modality direction)
  (let ((capability (getf candidate :capability)))
    (cond
      ((typep capability 'model-capability)
       (member (model-capability-modality-support capability modality :direction direction)
               '(:native :transformed)
               :test #'eq))
      ((eq modality :text) t)
      (t (let ((metadata (getf candidate :metadata)))
           (or (member modality (getf metadata :modalities) :test #'eq)
               (member modality (getf metadata (if (eq direction :input)
                                                   :input-modalities
                                                   :output-modalities))
                       :test #'eq)
               (member modality (getf candidate :features) :test #'eq)))))))

(defun %candidate-metadata-allows-p (candidate key required)
  (let* ((metadata (getf candidate :metadata))
         (value (or (getf metadata key)
                    (getf metadata (case key
                                     (:security-classification :classification)
                                     (:allowed-classifications :classifications)
                                     (otherwise key))))))
    (cond
      ((null required) t)
      ((null value) nil)
      ((listp value) (or (member required value :test #'equal)
                         (member required value :test #'eq)))
      (t (equal value required)))))

(defun %candidate-healthy-p (router candidate)
  (let ((registry (router-health-registry router)))
    (or (null registry)
        (let* ((provider-id (getf candidate :provider-id))
               (model (getf candidate :model))
               (state (provider-health-registry-state registry provider-id :model model)))
          (not (member state '(:open :disabled) :test #'eq))))))

(defgeneric filter-candidates (router candidates request policy)
  (:documentation "Return eligible candidates for REQUEST under POLICY constraints."))

(defmethod filter-candidates ((router model-router) candidates request
                              (policy routing-policy))
  (let* ((constraints (policy-constraints policy))
         (required-features
           (remove-duplicates
            (append (%request-all-features request)
                    (or (getf constraints :required-features)
                        (getf constraints :tools)))
            :test #'eq))
         (required-input
           (append (%request-input-modalities-for-router request)
                   (getf constraints :required-input-modalities)))
         (required-output
           (or (getf constraints :required-output-modalities)
               (completion-request-modalities request)
               (list :text)))
         (min-context (or (getf constraints :min-context-window)
                          (getf constraints :context-window)))
         (min-output (or (getf constraints :min-output-tokens)
                         (getf constraints :min-max-output-tokens)))
         (max-cost (getf constraints :max-estimated-cost))
         (max-latency (getf constraints :max-latency))
         (allowed-providers (getf constraints :allowed-providers))
         (denied-providers (getf constraints :denied-providers))
         (allowed-models (getf constraints :allowed-models))
         (denied-models (getf constraints :denied-models))
         (data-residency (getf constraints :data-residency))
         (classification (or (getf constraints :security-classification)
                             (getf constraints :data-classification)
                             (getf (completion-request-metadata request)
                                   :data-classification)))
         (eligible '()))
    (dolist (raw candidates (nreverse eligible))
      (let* ((candidate (%normalize-router-candidate raw))
             (provider-id (getf candidate :provider-id))
             (model (getf candidate :model))
             (capability (getf candidate :capability))
             (valid t))
        (unless (%candidate-healthy-p router candidate)
          (setf valid nil))
        (when (and valid allowed-providers
                   (not (member provider-id allowed-providers :test #'eq)))
          (setf valid nil))
        (when (and valid (member provider-id denied-providers :test #'eq))
          (setf valid nil))
        (when (and valid allowed-models
                   (not (%access-model-member-p model allowed-models)))
          (setf valid nil))
        (when (and valid (%access-model-member-p model denied-models))
          (setf valid nil))
        (dolist (feature required-features)
          (when (and valid (not (%candidate-feature-p candidate feature)))
            (setf valid nil)))
        (when (and valid (getf constraints :require-tools-p)
                   (not (%candidate-feature-p candidate :tools)))
          (setf valid nil))
        (when (and valid (getf constraints :require-tool-calling-p)
                   (not (%candidate-feature-p candidate :tools)))
          (setf valid nil))
        (when (and valid (or (getf constraints :require-structured-output-p)
                             (getf constraints :structured-output))
                   (not (%candidate-feature-p candidate :structured-output)))
          (setf valid nil))
        (dolist (modality (remove-duplicates required-input :test #'eq))
          (when (and valid (not (%candidate-modality-supported-p candidate modality :input)))
            (setf valid nil)))
        (dolist (modality (remove-duplicates required-output :test #'eq))
          (when (and valid (not (%candidate-modality-supported-p candidate modality :output)))
            (setf valid nil)))
        (when (and valid min-context)
          (let ((window (and (typep capability 'model-capability)
                             (model-capability-context-window capability))))
            (unless (and window (>= window min-context))
              (setf valid nil))))
        (when (and valid min-output)
          (let ((max-out (and (typep capability 'model-capability)
                              (model-capability-max-output-tokens capability))))
            (unless (and max-out (>= max-out min-output))
              (setf valid nil))))
        (when (and valid max-cost)
          (let ((cost (getf candidate :cost)))
            (unless (and (realp cost) (<= cost max-cost))
              (setf valid nil))))
        (when (and valid max-latency)
          (let ((latency (getf candidate :latency)))
            (unless (and (realp latency) (<= latency max-latency))
              (setf valid nil))))
        (when (and valid data-residency
                   (not (%candidate-metadata-allows-p candidate :data-residency data-residency)))
          (setf valid nil))
        (when (and valid classification
                   (not (%candidate-metadata-allows-p candidate :security-classification classification)))
          (setf valid nil))
        (when valid
          (push candidate eligible))))))

(defun %candidate-explicit-p (candidate request policy)
  (let ((preferences (policy-preferences policy)))
    (flet ((matches (provider-id model)
             (and (or (null provider-id)
                      (eq provider-id (getf candidate :provider-id)))
                  (or (null model)
                      (%access-model-equal-p model (getf candidate :model))))))
      (or (matches (getf preferences :provider-id) (getf preferences :model))
          (matches (getf (completion-request-metadata request) :provider-id)
                   (getf (completion-request-metadata request) :model))
          (matches nil (completion-request-model request))))))

(defun %destructively-string< (left right)
  (let ((l (princ-to-string left))
        (r (princ-to-string right)))
    (not (not (string< l r)))))

(defgeneric rank-candidates (router candidates request policy)
  (:documentation "Rank eligible CANDIDATES for REQUEST under POLICY."))

(defmethod rank-candidates ((router model-router) candidates request
                            (policy routing-policy))
  (let* ((strategy (policy-strategy policy))
         (preferences (policy-preferences policy))
         (preferred-features (or (getf preferences :preferred-features) '()))
         (preferred-providers (or (getf preferences :preferred-providers) '()))
         (preferred-models (or (getf preferences :preferred-models) '()))
         (normalized (mapcar #'%normalize-router-candidate candidates)))
    (labels ((priority-key (candidate)
               (or (getf candidate :priority) 100))
             (tie-key (candidate)
               (list (or (getf candidate :provider-id) "")
                     (or (getf candidate :model) "")))
             (cost-key (candidate)
               (let ((cost (getf candidate :cost)))
                 (if (realp cost) cost most-positive-fixnum)))
             (latency-key (candidate)
               (let ((latency (getf candidate :latency)))
                 (if (realp latency) latency most-positive-fixnum)))
             (feature-score (candidate)
               (+ (count-if (lambda (feature)
                              (%candidate-feature-p candidate feature))
                            preferred-features)
                  (if (member (getf candidate :provider-id)
                              preferred-providers :test #'eq)
                      10 0)
                  (if (member (getf candidate :model)
                              preferred-models :test #'equal)
                      10 0))))
      (case strategy
        (:explicit
         (let ((matching (remove-if-not
                          (lambda (candidate)
                            (%candidate-explicit-p candidate request policy))
                          normalized)))
           (append matching
                   (remove-if (lambda (candidate)
                                (member candidate matching :test #'eq))
                              normalized))))
        (:priority
         (stable-sort (copy-list normalized)
                      (lambda (left right)
                        (let ((lp (priority-key left))
                              (rp (priority-key right)))
                          (if (= lp rp)
                              (%destructively-string< (tie-key left) (tie-key right))
                              (< lp rp))))))
        (:capability
         (stable-sort (copy-list normalized)
                      (lambda (left right)
                        (let ((ls (feature-score left))
                              (rs (feature-score right)))
                          (if (= ls rs)
                              (let ((lp (priority-key left))
                                    (rp (priority-key right)))
                                (if (= lp rp)
                                    (%destructively-string< (tie-key left) (tie-key right))
                                    (< lp rp)))
                              (> ls rs))))))
        (:cost
         (stable-sort (copy-list normalized)
                      (lambda (left right)
                        (let ((lc (cost-key left))
                              (rc (cost-key right)))
                          (if (= lc rc)
                              (let ((lp (priority-key left))
                                    (rp (priority-key right)))
                                (if (= lp rp)
                                    (%destructively-string< (tie-key left) (tie-key right))
                                    (< lp rp)))
                              (< lc rc))))))
        (:latency
         (stable-sort (copy-list normalized)
                      (lambda (left right)
                        (let ((ll (latency-key left))
                              (rl (latency-key right)))
                          (if (= ll rl)
                              (let ((lp (priority-key left))
                                    (rp (priority-key right)))
                                (if (= lp rp)
                                    (%destructively-string< (tie-key left) (tie-key right))
                                    (< lp rp)))
                              (< ll rl))))))
        (:round-robin
         (stable-sort (copy-list normalized)
                      (lambda (left right)
                        (let ((lp (priority-key left))
                              (rp (priority-key right)))
                          (if (= lp rp)
                              (%destructively-string< (tie-key left) (tie-key right))
                              (< lp rp))))))
        (otherwise normalized)))))

(defun %rotate-candidates (candidates offset)
  (let ((length (length candidates)))
    (when (or (null candidates) (<= length 1))
      (return-from %rotate-candidates (copy-list candidates)))
    (let* ((position (mod offset length))
           (rest (nthcdr position candidates)))
      (append (copy-list rest) (subseq candidates 0 position)))))

(defgeneric select-candidate (router candidates request policy)
  (:documentation "Select the best eligible candidate for REQUEST under POLICY."))

(defmethod select-candidate ((router model-router) candidates request
                             (policy routing-policy))
  (let* ((filtered (filter-candidates router candidates request policy))
         (ranked (rank-candidates router filtered request policy)))
    (if (and (eq (policy-strategy policy) :round-robin)
             (cdr ranked))
        (let* ((counter (%router-round-robin-counters router))
               (key (list (policy-name policy)
                          (completion-request-model request)))
               (offset (gethash key counter 0)))
          (first (%rotate-candidates ranked offset)))
      (first ranked))))

(defun %resolve-policy (router policy)
  (cond
    ((typep policy 'routing-policy) policy)
    ((null policy)
     (or (first (router-policies router))
         (make-routing-policy :name :default :strategy :priority)))
    ((listp policy)
     (apply #'make-routing-policy policy))
    ((or (keywordp policy) (stringp policy) (symbolp policy))
     (or (find-if (lambda (candidate)
                    (%access-model-equal-p (policy-name candidate) policy))
                  (router-policies router))
         (error 'routing-error
                :reason (format nil "Unknown routing policy ~S." policy)
                :code :unknown-policy)))
    (t
     (error 'routing-error
            :reason (format nil "Invalid routing policy ~S." policy)
            :code :invalid-policy))))

(defgeneric route-request (router request &key policy)
  (:documentation "Select a model/provider for REQUEST and return a ROUTING-RESULT."))

(defmethod route-request ((router model-router) request &key policy)
  (check-type request completion-request)
  (let* ((effective-policy (%resolve-policy router policy))
         (aliases (or (router-aliases router)
                      (and (listp (router-configuration router))
                           (getf (router-configuration router) :aliases))))
         (alias-target (resolve-model-alias aliases (completion-request-model request)))
         (effective-request
           (if alias-target
               (multiple-value-bind (updated provider-id)
                   (%request-with-model-and-provider
                    request
                    (or (getf alias-target :model) (completion-request-model request))
                    (getf alias-target :provider-id))
                 (declare (ignore provider-id))
                 updated)
               request))
         (candidates (router-candidates router))
         (filtered (filter-candidates router candidates effective-request effective-policy))
         (ranked (rank-candidates router filtered effective-request effective-policy))
         (ordered (if (and (eq (policy-strategy effective-policy) :round-robin)
                           (cdr ranked))
                      (let* ((counter (%router-round-robin-counters router))
                             (key (list (policy-name effective-policy)
                                        (completion-request-model effective-request)))
                             (offset (gethash key counter 0)))
                        (%rotate-candidates ranked offset))
                      ranked)))
    (when (null ordered)
      (error 'routing-error
             :reason (format nil "No eligible model candidate for ~S under policy ~S."
                             (completion-request-model effective-request)
                             (policy-name effective-policy))
             :code :no-eligible-candidate))
    (when (and (eq (policy-strategy effective-policy) :round-robin)
               (cdr ranked))
      (let ((counter (%router-round-robin-counters router))
            (key (list (policy-name effective-policy)
                       (completion-request-model effective-request))))
        (incf (gethash key counter 0))))
    (let* ((selected (first ordered))
           (alternatives (mapcar (lambda (candidate)
                                   (list :provider-id (getf candidate :provider-id)
                                         :model (getf candidate :model)))
                                 (rest ordered)))
           (provider-id (getf selected :provider-id))
           (model (or (getf selected :model)
                      (completion-request-model effective-request))))
      (make-routing-result
       :model model
       :provider provider-id
       :policy effective-policy
       :reason (policy-strategy effective-policy)
       :alternatives alternatives
       :metadata (list :alias alias-target
                       :candidate selected)))))
