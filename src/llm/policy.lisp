(in-package #:ailh-llm)

;;; Provider access policy, sensitive-data redaction, health states, and circuit breaker

(defparameter +provider-data-classifications+
  '(:public :internal :confidential :restricted)
  "Suggested RFC-0006 data classification keywords.")

(defparameter +provider-access-policy-keys+
  '(:allowed-providers :denied-providers :allowed-models :denied-models
    :allowed-modalities :allowed-classifications :allowed-data-classifications
    :max-request-cost :max-token-budget :allow-network-p
    :allow-external-network-p)
  "Supported provider access policy configuration keys.")

(defclass provider-access-policy ()
  ((allowed-providers :initarg :allowed-providers
                      :initform nil
                      :reader provider-access-policy-allowed-providers)
   (denied-providers :initarg :denied-providers
                     :initform nil
                     :reader provider-access-policy-denied-providers)
   (allowed-models :initarg :allowed-models
                   :initform nil
                   :reader provider-access-policy-allowed-models)
   (denied-models :initarg :denied-models
                  :initform nil
                  :reader provider-access-policy-denied-models)
   (allowed-modalities :initarg :allowed-modalities
                       :initform nil
                       :reader provider-access-policy-allowed-modalities)
   (allowed-classifications :initarg :allowed-classifications
                            :initarg :allowed-data-classifications
                            :initform nil
                            :reader provider-access-policy-allowed-classifications)
   (max-request-cost :initarg :max-request-cost
                     :initform nil
                     :reader provider-access-policy-max-request-cost)
   (max-token-budget :initarg :max-token-budget
                     :initform nil
                     :reader provider-access-policy-max-token-budget)
   (allow-network-p :initarg :allow-network-p
                    :initarg :allow-external-network-p
                    :initform t
                    :reader provider-access-policy-allow-network-p))
  (:documentation "Provider-neutral runtime access policy for model gateway requests."))

(defun %access-symbol-list (value description)
  (unless (or (null value)
              (and (listp value)
                   (every (lambda (item) (and (symbolp item) item)) value)))
    (error 'model-gateway-error
           :reason (format nil "~A must be NIL or a list of non-nil symbols, got ~S."
                           description value)
           :code :invalid-access-policy))
  (copy-list value))

(defun %access-model-list (value description)
  (unless (or (null value)
              (and (listp value)
                   (every (lambda (item)
                            (or (and (stringp item) (plusp (length item)))
                                (and (symbolp item) item)))
                          value)))
    (error 'model-gateway-error
           :reason (format nil "~A must be NIL or a list of model ids (strings or symbols), got ~S."
                           description value)
           :code :invalid-access-policy))
  (copy-list value))

(defun %access-modality-list (value description)
  (unless (or (null value)
              (and (listp value)
                   (every (lambda (item)
                            (member item +model-modalities+ :test #'eq))
                          value)))
    (error 'model-gateway-error
           :reason (format nil "~A must be NIL or a list of ~S values, got ~S."
                           description +model-modalities+ value)
           :code :invalid-access-policy))
  (copy-list value))

(defun %access-classification-list (value description)
  (unless (or (null value)
              (and (listp value) (every #'keywordp value)))
    (error 'model-gateway-error
           :reason (format nil "~A must be NIL or a list of classification keywords, got ~S."
                           description value)
           :code :invalid-access-policy))
  (copy-list value))

(defun make-provider-access-policy (&key allowed-providers denied-providers
                                         allowed-models denied-models
                                         allowed-modalities
                                         allowed-classifications
                                         allowed-data-classifications
                                         max-request-cost max-token-budget
                                         (allow-network-p t))
  "Create a validated PROVIDER-ACCESS-POLICY.

Allowed lists containing NIL permit all values unless denied. Lists are copied
and immutable from the policy caller's perspective."
  (when (and allowed-classifications allowed-data-classifications
             (not (equal allowed-classifications allowed-data-classifications)))
    (error 'model-gateway-error
           :reason "Specify either :ALLOWED-CLASSIFICATIONS or :ALLOWED-DATA-CLASSIFICATIONS, not conflicting values."
           :code :invalid-access-policy))
  (when (and max-request-cost
             (not (and (realp max-request-cost) (>= max-request-cost 0))))
    (error 'model-gateway-error
           :reason "Provider access policy max-request-cost must be NIL or a non-negative real."
           :code :invalid-access-policy))
  (when (and max-token-budget
             (not (and (integerp max-token-budget) (plusp max-token-budget))))
    (error 'model-gateway-error
           :reason "Provider access policy max-token-budget must be NIL or a positive integer."
           :code :invalid-access-policy))
  (unless (member allow-network-p '(t nil))
    (error 'model-gateway-error
           :reason "Provider access policy allow-network-p must be T or NIL."
           :code :invalid-access-policy))
  (make-instance 'provider-access-policy
                 :allowed-providers (%access-symbol-list allowed-providers "Allowed providers")
                 :denied-providers (%access-symbol-list denied-providers "Denied providers")
                 :allowed-models (%access-model-list allowed-models "Allowed models")
                 :denied-models (%access-model-list denied-models "Denied models")
                 :allowed-modalities (%access-modality-list allowed-modalities "Allowed modalities")
                 :allowed-classifications
                 (%access-classification-list
                  (or allowed-classifications allowed-data-classifications)
                  "Allowed classifications")
                 :max-request-cost max-request-cost
                 :max-token-budget max-token-budget
                 :allow-network-p allow-network-p))

(defun provider-access-policy-allowed-data-classifications (policy)
  "Alias for PROVIDER-ACCESS-POLICY-ALLOWED-CLASSIFICATIONS."
  (provider-access-policy-allowed-classifications policy))

(defun provider-access-policy-external-network-allowed-p (policy)
  "Alias for PROVIDER-ACCESS-POLICY-ALLOW-NETWORK-P."
  (provider-access-policy-allow-network-p policy))

(defun provider-access-policy-data (policy)
  "Return a safe plist description of POLICY."
  (check-type policy provider-access-policy)
  (list :allowed-providers (copy-list (provider-access-policy-allowed-providers policy))
        :denied-providers (copy-list (provider-access-policy-denied-providers policy))
        :allowed-models (copy-list (provider-access-policy-allowed-models policy))
        :denied-models (copy-list (provider-access-policy-denied-models policy))
        :allowed-modalities (copy-list (provider-access-policy-allowed-modalities policy))
        :allowed-classifications (copy-list (provider-access-policy-allowed-classifications policy))
        :max-request-cost (provider-access-policy-max-request-cost policy)
        :max-token-budget (provider-access-policy-max-token-budget policy)
        :allow-network-p (provider-access-policy-allow-network-p policy)))

(defun %access-denied (provider-id rule message)
  (error 'provider-access-denied
         :provider-id provider-id
         :kind :authorization
         :code :access-denied
         :rule rule
         :message message))

(defun %access-model-equal-p (first second)
  (cond
    ((and (stringp first) (stringp second)) (string= first second))
    ((and (symbolp first) (symbolp second)) (eq first second))
    ((and (stringp first) (symbolp second)) (string= first (symbol-name second)))
    ((and (symbolp first) (stringp second)) (string= (symbol-name first) second))
    (t (equal first second))))

(defun %access-model-member-p (model candidates)
  (some (lambda (candidate) (%access-model-equal-p model candidate)) candidates))

(defun %request-classification (request)
  (let ((metadata (completion-request-metadata request)))
    (or (getf metadata :data-classification)
        (getf metadata :classification)
        :public)))

(defun %request-input-modalities (request)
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
          (when (and modality (not (member modality modalities :test #'eq))
                     (not (member modality modalities :test #'eq)))
            (push modality modalities)))))))

(defun %request-access-modalities (request)
  (remove-duplicates
   (append (or (completion-request-modalities request) (list :text))
           (%request-input-modalities request))
   :test #'eq))

(defun %external-network-url-p (url)
  (and (stringp url)
       (plusp (length url))
       (let ((lower (string-downcase url)))
         (and (or (search "http://" lower) (search "https://" lower))
              (not (or (search "http://localhost" lower)
                       (search "https://localhost" lower)
                       (search "http://127.0.0.1" lower)
                       (search "https://127.0.0.1" lower)
                       (search "http://[::1]" lower)
                       (search "https://[::1]" lower)))))))

(defun %provider-summary-external-network-p (provider)
  (when provider
    (handler-case
        (let ((summary (provider-config-summary provider)))
          (some (lambda (key)
                  (%external-network-url-p (getf summary key)))
                '(:base-url :url-base :endpoint :url :host)))
      (error () nil))))

(defun enforce-provider-access-policy (policy request &key provider provider-id model)
  "Validate REQUEST against POLICY; return true or signal PROVIDER-ACCESS-DENIED.

MODEL-REQUEST-BUDGET-ERROR is signaled when the policy token budget is exceeded."
  (check-type policy provider-access-policy)
  (check-type request completion-request)
  (let ((effective-provider-id (or provider-id (and provider (provider-id provider))))
        (effective-model (or model (completion-request-model request))))
    (when (and (provider-access-policy-allowed-providers policy)
               (not (member effective-provider-id
                            (provider-access-policy-allowed-providers policy)
                            :test #'eq)))
      (%access-denied effective-provider-id :allowed-providers
                      (format nil "Provider ~S is not allowed by access policy."
                              effective-provider-id)))
    (when (member effective-provider-id
                  (provider-access-policy-denied-providers policy)
                  :test #'eq)
      (%access-denied effective-provider-id :denied-providers
                      (format nil "Provider ~S is denied by access policy."
                              effective-provider-id)))
    (when (and (provider-access-policy-allowed-models policy)
               (not (%access-model-member-p
                     effective-model
                     (provider-access-policy-allowed-models policy))))
      (%access-denied effective-provider-id :allowed-models
                      (format nil "Model ~S is not allowed by access policy."
                              effective-model)))
    (when (%access-model-member-p effective-model
                                 (provider-access-policy-denied-models policy))
      (%access-denied effective-provider-id :denied-models
                      (format nil "Model ~S is denied by access policy."
                              effective-model)))
    (let ((allowed-modalities (provider-access-policy-allowed-modalities policy)))
      (when allowed-modalities
        (dolist (modality (%request-access-modalities request))
          (unless (member modality allowed-modalities :test #'eq)
            (%access-denied effective-provider-id :allowed-modalities
                            (format nil "Modality ~S is not allowed by access policy."
                                    modality))))))
    (let ((classification (%request-classification request))
          (allowed (provider-access-policy-allowed-classifications policy)))
      (when (and allowed (not (member classification allowed :test #'eq)))
        (%access-denied effective-provider-id :allowed-classifications
                        (format nil "Data classification ~S is not allowed by access policy."
                                classification))))
    (let ((request-cost (getf (completion-request-limits request) :max-cost))
          (max-cost (provider-access-policy-max-request-cost policy)))
      (when (and max-cost request-cost (> request-cost max-cost))
        (%access-denied effective-provider-id :max-request-cost
                        (format nil "Requested max cost ~A exceeds access policy limit ~A."
                                request-cost max-cost))))
    (let ((max-budget (provider-access-policy-max-token-budget policy)))
      (when max-budget
        (let* ((estimated-input (estimate-request-input-tokens request))
               (requested-output (or (completion-request-max-tokens request)
                                     (getf (completion-request-limits request)
                                           :max-output-tokens)
                                     0))
               (observed (+ estimated-input requested-output)))
          (when (> observed max-budget)
            (error 'model-request-budget-error
                   :provider-id effective-provider-id
                   :kind :invalid-request
                   :code :budget-exceeded
                   :budget-kind :access-policy-tokens
                   :limit max-budget
                   :observed observed
                   :message (format nil "Request token budget ~D exceeds access policy limit ~D."
                                    observed max-budget))))))
    (when (and (not (provider-access-policy-allow-network-p policy))
               (%provider-summary-external-network-p provider))
      (%access-denied effective-provider-id :external-network
                      (format nil "Provider ~S requires external network access denied by policy."
                              effective-provider-id)))
    t))

;;; Sensitive-data redaction

(defparameter +sensitive-data-keys+
  '(:api-key :api_key :x-api-key :authorization :proxy-authorization
    :password :passwd :secret :client-secret :access-token :refresh-token
    :token :credential :credentials :private-key :idempotency-key)
  "Metadata keys whose values are masked when emitting safe diagnostic data.")

(defparameter +sensitive-text-prefixes+
  '("sk-" "Bearer " "Basic ")
  "Well-known credential prefixes redacted by REDACT-SENSITIVE-TEXT.")

(defparameter +sensitive-assignment-prefixes+
  '("api_key=" "api-key=" "apikey=" "authorization=" "password="
    "secret=" "token=" "access_token=" "access-token=" "client_secret=")
  "Assignment prefixes redacted by REDACT-SENSITIVE-TEXT.")

(defun %sensitive-delimiter-p (char)
  (member char '(#\Space #\Tab #\Newline #\Return #\" #\' #\, #\; #\) #\] #\} #\&)
          :test #'char=))

(defun %redact-prefixed-secret (text prefix)
  (let ((cursor 0)
        (prefix-length (length prefix)))
    (with-output-to-string (output)
      (loop
        (let ((position (search prefix text :start2 cursor :test #'char-equal)))
          (if (null position)
              (progn (write-string (subseq text cursor) output)
                     (return output))
              (let* ((token-start (+ position prefix-length))
                     (token-end token-start))
                (loop while (and (< token-end (length text))
                                 (not (%sensitive-delimiter-p (char text token-end))))
                      do (incf token-end))
                (write-string (subseq text cursor token-start) output)
                (if (> token-end token-start)
                    (progn
                      (write-string "[REDACTED]" output)
                      (setf cursor token-end))
                    (setf cursor token-start)))))))))

(defun redact-sensitive-text (text &optional secrets)
  "Return TEXT with explicit SECRETS and common credential patterns redacted."
  (when (null text)
    (return-from redact-sensitive-text ""))
  (let* ((effective (if (and text (not (stringp text)))
                        (princ-to-string text)
                        text))
         (secret-list (cond
                        ((null secrets) nil)
                        ((stringp secrets) (list secrets))
                        ((listp secrets) secrets)
                        (t nil)))
         (result effective))
    (dolist (secret (sort (remove-if-not #'stringp secret-list)
                          #'> :key #'length))
      (when (plusp (length secret))
        (let ((position (search secret result)))
          (loop while position
                do (setf result
                         (concatenate 'string
                                      (subseq result 0 position)
                                      "[REDACTED]"
                                      (subseq result (+ position (length secret))))
                         position (search secret result :start2 (+ position 10)))))))
    (dolist (prefix +sensitive-assignment-prefixes+)
      (setf result (%redact-prefixed-secret result prefix)))
    (dolist (prefix +sensitive-text-prefixes+)
      (setf result (%redact-prefixed-secret result prefix)))
    result))

(defun %sensitive-key-p (key)
  (or (member key +sensitive-data-keys+ :test #'eq)
      (and (stringp key)
           (member (string-upcase key)
                   (mapcar #'string-upcase
                           '("api-key" "api_key" "authorization" "password"
                             "secret" "token" "credential" "idempotency-key"))
                   :test #'string=))))

(defun redact-sensitive-data (value &optional secrets)
  "Return a safe copy of VALUE with sensitive fields and strings redacted."
  (cond
    ((stringp value) (redact-sensitive-text value secrets))
    ((null value) nil)
    ((consp value)
     (if (and (evenp (length value))
              (keywordp (first value)))
         (loop for (key val) on value by #'cddr
               append (list key
                            (if (%sensitive-key-p key)
                                "[REDACTED]"
                                (redact-sensitive-data val secrets))))
         (mapcar (lambda (item) (redact-sensitive-data item secrets)) value)))
    (t value)))

;;; Provider health states and circuit breaker

(defclass provider-health-entry ()
  ((state :initform :healthy :accessor %health-entry-state)
   (failure-count :initform 0 :accessor %health-entry-failure-count)
   (success-count :initform 0 :accessor %health-entry-success-count)
   (window-start :initform nil :accessor %health-entry-window-start)
   (opened-until :initform nil :accessor %health-entry-opened-until)
   (half-open-probes :initform 0 :accessor %health-entry-half-open-probes)
   (last-failure-at :initform nil :accessor %health-entry-last-failure-at)
   (last-success-at :initform nil :accessor %health-entry-last-success-at)))

(defparameter +default-circuit-failure-categories+
  '(:provider-timeout :provider-unavailable :server-error :transport
    :rate-limit :quota-exceeded :parse-error :internal))

(defclass provider-health-registry ()
  ((entries :initform (make-hash-table :test #'equal)
            :reader %provider-health-registry-entries)
   (lock :initform (make-lock :name "provider-health-registry")
         :reader %provider-health-registry-lock)
   (failure-threshold :initarg :failure-threshold :initform 3
                      :reader provider-health-registry-failure-threshold)
   (observation-window :initarg :observation-window :initform 60.0
                       :reader provider-health-registry-observation-window)
   (open-duration :initarg :open-duration :initform 30.0
                  :reader provider-health-registry-open-duration)
   (half-open-probe-count :initarg :half-open-probe-count :initform 1
                          :reader provider-health-registry-half-open-probe-count)
   (recovery-threshold :initarg :recovery-threshold :initform 1
                       :reader provider-health-registry-recovery-threshold)
   (failure-categories :initarg :failure-categories
                       :initform +default-circuit-failure-categories+
                       :reader provider-health-registry-failure-categories)
   (now-function :initarg :now-function :initform #'platform-now
                 :reader %provider-health-registry-now-function))
  (:documentation "Thread-safe provider health/circuit-breaker state registry."))

(defclass circuit-breaker (provider-health-registry)
  ()
  (:documentation "Provider health registry configured as an RFC-0006 circuit breaker."))

(defun make-provider-health-registry (&key (failure-threshold 3)
                                           (observation-window 60.0)
                                           (open-duration 30.0)
                                           (half-open-probe-count 1)
                                           (half-open-probes nil half-open-probes-supplied-p)
                                           (recovery-threshold 1)
                                           (failure-categories +default-circuit-failure-categories+)
                                           (now-function #'platform-now)
                                           (class 'provider-health-registry))
  "Create a validated provider health registry/circuit breaker configuration."
  (unless (and (integerp failure-threshold) (plusp failure-threshold))
    (error 'model-gateway-error
           :reason "Circuit breaker failure-threshold must be a positive integer."
           :code :invalid-circuit-breaker))
  (unless (and (realp observation-window) (plusp observation-window))
    (error 'model-gateway-error
           :reason "Circuit breaker observation-window must be a positive real."
           :code :invalid-circuit-breaker))
  (unless (and (realp open-duration) (plusp open-duration))
    (error 'model-gateway-error
           :reason "Circuit breaker open-duration must be a positive real."
           :code :invalid-circuit-breaker))
  (let ((probe-count (if half-open-probes-supplied-p
                         half-open-probes
                         half-open-probe-count)))
    (unless (and (integerp probe-count) (plusp probe-count))
      (error 'model-gateway-error
             :reason "Circuit breaker half-open-probe-count must be a positive integer."
             :code :invalid-circuit-breaker))
    (unless (and (integerp recovery-threshold) (plusp recovery-threshold))
      (error 'model-gateway-error
             :reason "Circuit breaker recovery-threshold must be a positive integer."
             :code :invalid-circuit-breaker))
    (unless (and (listp failure-categories) (every #'keywordp failure-categories))
      (error 'model-gateway-error
             :reason "Circuit breaker failure-categories must be a list of keywords."
             :code :invalid-circuit-breaker))
    (unless (or (functionp now-function) (and now-function (symbolp now-function)))
      (error 'model-gateway-error
             :reason "Circuit breaker now-function must be a function designator."
             :code :invalid-circuit-breaker))
    (make-instance class
                   :failure-threshold failure-threshold
                   :observation-window observation-window
                   :open-duration open-duration
                   :half-open-probe-count probe-count
                   :recovery-threshold recovery-threshold
                   :failure-categories (copy-list failure-categories)
                   :now-function now-function)))

(defun make-circuit-breaker (&rest arguments)
  "Create a CIRCUIT-BREAKER sharing PROVIDER-HEALTH-REGISTRY semantics."
  (apply #'make-provider-health-registry :class 'circuit-breaker arguments))

(defun %health-now (registry)
  (funcall (%provider-health-registry-now-function registry)))

(defun %health-entry (registry provider-id model)
  (let* ((key (list provider-id model))
         (entries (%provider-health-registry-entries registry)))
    (or (gethash key entries)
        (setf (gethash key entries) (make-instance 'provider-health-entry)))))

(defun %health-refresh-entry (registry entry now)
  (let ((state (%health-entry-state entry))
        (window (provider-health-registry-observation-window registry)))
    (cond
      ((and (eq state :open)
            (%health-entry-opened-until entry)
            (>= now (%health-entry-opened-until entry)))
       (setf (%health-entry-state entry) :half-open
             (%health-entry-success-count entry) 0
             (%health-entry-half-open-probes entry) 0))
      ((and (not (member state '(:open :half-open :disabled) :test #'eq))
            (%health-entry-window-start entry)
            (>= (- now (%health-entry-window-start entry)) window))
       (setf (%health-entry-failure-count entry) 0
             (%health-entry-window-start entry) nil
             (%health-entry-state entry) :healthy)))
    (%health-entry-state entry)))

(defun provider-health-registry-state (registry provider-id &key model)
  "Return the current health STATE keyword for PROVIDER-ID/MODEL."
  (check-type registry provider-health-registry)
  (with-lock ((%provider-health-registry-lock registry))
    (%health-refresh-entry registry
                           (%health-entry registry provider-id model)
                           (%health-now registry))))

(defun provider-health-registry-available-p (registry provider-id &key model)
  "Return true when PROVIDER-ID/MODEL may accept a request under REGISTRY."
  (let ((state (provider-health-registry-state registry provider-id :model model)))
    (not (member state '(:open :disabled) :test #'eq))))

(defun provider-health-registry-allow-request-p (registry provider-id &key model)
  "Return true and reserve a half-open probe when allowed; NIL when blocked."
  (check-type registry provider-health-registry)
  (with-lock ((%provider-health-registry-lock registry))
    (let* ((entry (%health-entry registry provider-id model))
           (state (%health-refresh-entry registry entry (%health-now registry))))
      (cond
        ((member state '(:open :disabled) :test #'eq) nil)
        ((eq state :half-open)
         (< (%health-entry-half-open-probes entry)
            (provider-health-registry-half-open-probe-count registry)))
        (t t)))))

(defun provider-health-registry-begin-probe (registry provider-id &key model)
  "Count a half-open probe for PROVIDER-ID/MODEL when the state is :HALF-OPEN."
  (check-type registry provider-health-registry)
  (with-lock ((%provider-health-registry-lock registry))
    (let ((entry (%health-entry registry provider-id model)))
      (when (eq (%health-refresh-entry registry entry (%health-now registry)) :half-open)
        (incf (%health-entry-half-open-probes entry))))))

(defun provider-health-registry-record-success (registry provider-id &key model)
  "Record a successful request for PROVIDER-ID/MODEL and return the new state."
  (check-type registry provider-health-registry)
  (with-lock ((%provider-health-registry-lock registry))
    (let* ((now (%health-now registry))
           (entry (%health-entry registry provider-id model))
           (state (%health-refresh-entry registry entry now)))
      (setf (%health-entry-last-success-at entry) now)
      (cond
        ((eq state :disabled) :disabled)
        ((eq state :half-open)
         (incf (%health-entry-success-count entry))
         (if (>= (%health-entry-success-count entry)
                 (provider-health-registry-recovery-threshold registry))
             (progn
               (setf (%health-entry-state entry) :healthy
                     (%health-entry-failure-count entry) 0
                     (%health-entry-success-count entry) 0
                     (%health-entry-half-open-probes entry) 0
                     (%health-entry-opened-until entry) nil
                     (%health-entry-window-start entry) nil)
               :healthy)
             :half-open))
        (t
         (setf (%health-entry-state entry) :healthy
               (%health-entry-failure-count entry) 0
               (%health-entry-success-count entry) 0
               (%health-entry-half-open-probes entry) 0
               (%health-entry-opened-until entry) nil
               (%health-entry-window-start entry) nil)
         :healthy)))))

(defun %health-category (category condition)
  (cond
    (condition (model-error-category condition))
    ((keywordp category) category)
    (t :internal)))

(defun provider-health-registry-record-failure (registry provider-id &key model
                                                                     category condition)
  "Record a failed request for PROVIDER-ID/MODEL and return the new state."
  (check-type registry provider-health-registry)
  (with-lock ((%provider-health-registry-lock registry))
    (let* ((now (%health-now registry))
           (entry (%health-entry registry provider-id model))
           (state (%health-refresh-entry registry entry now))
           (effective-category (%health-category category condition))
           (counted (or (null (provider-health-registry-failure-categories registry))
                        (member effective-category
                                (provider-health-registry-failure-categories registry)
                                :test #'eq))))
      (setf (%health-entry-last-failure-at entry) now)
      (cond
        ((eq state :disabled) :disabled)
        ((not counted) state)
        ((eq state :half-open)
         (setf (%health-entry-state entry) :open
               (%health-entry-opened-until entry)
               (+ now (provider-health-registry-open-duration registry))
               (%health-entry-failure-count entry)
               (max (provider-health-registry-failure-threshold registry)
                    (1+ (%health-entry-failure-count entry)))
               (%health-entry-success-count entry) 0
               (%health-entry-half-open-probes entry) 0)
         :open)
        (t
         (unless (%health-entry-window-start entry)
           (setf (%health-entry-window-start entry) now))
         (incf (%health-entry-failure-count entry))
         (if (>= (%health-entry-failure-count entry)
                 (provider-health-registry-failure-threshold registry))
             (progn
               (setf (%health-entry-state entry) :open
                     (%health-entry-opened-until entry)
                     (+ now (provider-health-registry-open-duration registry))
                     (%health-entry-half-open-probes entry) 0
                     (%health-entry-success-count entry) 0)
               :open)
             (progn
               (setf (%health-entry-state entry) :degraded)
               :degraded)))))))

(defun provider-health-registry-disable (registry provider-id &key model)
  (check-type registry provider-health-registry)
  (with-lock ((%provider-health-registry-lock registry))
    (setf (%health-entry-state (%health-entry registry provider-id model)) :disabled)
    :disabled))

(defun provider-health-registry-enable (registry provider-id &key model)
  (check-type registry provider-health-registry)
  (with-lock ((%provider-health-registry-lock registry))
    (let ((entry (%health-entry registry provider-id model)))
      (setf (%health-entry-state entry) :healthy
            (%health-entry-failure-count entry) 0
            (%health-entry-success-count entry) 0
            (%health-entry-half-open-probes entry) 0
            (%health-entry-opened-until entry) nil
            (%health-entry-window-start entry) nil))
    :healthy))

(defun provider-health-registry-reset (registry &optional provider-id model)
  "Reset all entries, or only PROVIDER-ID/MODEL when PROVIDER-ID is non-NIL."
  (check-type registry provider-health-registry)
  (with-lock ((%provider-health-registry-lock registry))
    (if provider-id
        (remhash (list provider-id model)
                 (%provider-health-registry-entries registry))
        (clrhash (%provider-health-registry-entries registry))))
  registry)

(defun provider-health-registry-snapshot (registry)
  "Return a safe snapshot plist of all health entries."
  (check-type registry provider-health-registry)
  (with-lock ((%provider-health-registry-lock registry))
    (let ((entries '()))
      (maphash (lambda (key entry)
                 (push (list :provider-id (first key)
                             :model (second key)
                             :state (%health-entry-state entry)
                             :failure-count (%health-entry-failure-count entry)
                             :success-count (%health-entry-success-count entry)
                             :half-open-probes (%health-entry-half-open-probes entry)
                             :opened-until (%health-entry-opened-until entry)
                             :last-failure-at (%health-entry-last-failure-at entry)
                             :last-success-at (%health-entry-last-success-at entry))
                       entries))
               (%provider-health-registry-entries registry))
      (list :configuration
            (list :failure-threshold (provider-health-registry-failure-threshold registry)
                  :observation-window (provider-health-registry-observation-window registry)
                  :open-duration (provider-health-registry-open-duration registry)
                  :half-open-probe-count
                  (provider-health-registry-half-open-probe-count registry)
                  :recovery-threshold
                  (provider-health-registry-recovery-threshold registry)
                  :failure-categories
                  (copy-list (provider-health-registry-failure-categories registry)))
            :entries (nreverse entries)))))

;;; Friendly aliases

(defun provider-health-state (registry provider-id &key model)
  (provider-health-registry-state registry provider-id :model model))

(defun provider-health-record-success (registry provider-id &key model)
  (provider-health-registry-record-success registry provider-id :model model))

(defun provider-health-record-failure (registry provider-id &key model category condition)
  (provider-health-registry-record-failure registry provider-id
                                           :model model
                                           :category category
                                           :condition condition))

(defun provider-health-snapshot (registry)
  (provider-health-registry-snapshot registry))
