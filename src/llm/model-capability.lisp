(in-package #:ailh-llm)

(register-default-config-domain :provider
  :description "Concrete provider configuration plist."
  :fields
  (list
        (config-field-spec :kind :enum :choices '(:deepseek :openai-compatible :anthropic :gemini) :normalizer :keyword
           :required-p t)
        (config-field-spec :id :symbol :allow-nil t)
        (config-field-spec :base-url :string :allow-nil t)
        (config-field-spec :endpoint :string :allow-nil t)
        (config-field-spec :model :string :allow-nil t)
        (config-field-spec :credential-reference :any :allow-nil t :secret-reference-p t)
        (config-field-spec :credential-env :string :allow-nil t :secret-reference-p t)
        (config-field-spec :credential-name :any :allow-nil t :secret-reference-p t)
        (config-field-spec :credential-provider :any :allow-nil t)
        (config-field-spec :transport :any :allow-nil t)
        (config-field-spec :timeout :real :minimum 0 :minimum-exclusive-p t :allow-nil t)
        (config-field-spec :idle-timeout :real :minimum 0 :minimum-exclusive-p t :allow-nil t)
        (config-field-spec :headers :list :allow-nil t)
        (config-field-spec :attribution-headers :list :allow-nil t)
        (config-field-spec :app-name :string :allow-nil t)
        (config-field-spec :app-url :string :allow-nil t)
        (config-field-spec :model-capabilities :list :allow-nil t)
        (config-field-spec :diagnostics :any :allow-nil t)
        (config-field-spec :auth-header-name :string :allow-nil t)
        (config-field-spec :auth-prefix :string :allow-nil t)
        (config-field-spec :default-max-tokens :positive-integer :allow-nil t)
        (config-field-spec :api-version :string :allow-nil t)
        (config-field-spec :include-stream-usage :boolean :allow-nil t)
        (config-field-spec :reasoning-effort :any :allow-nil t)))

(register-default-config-domain :model-capability
  :description "Advisory model capability configuration."
  :fields
  (list
        (config-field-spec :model :string :required-p t)
        (config-field-spec :context-window :positive-integer :allow-nil t)
        (config-field-spec :max-output-tokens :positive-integer :allow-nil t)
        (config-field-spec :supports-streaming-p :boolean :allow-nil t)
        (config-field-spec :supports-tools-p :boolean :allow-nil t)
        (config-field-spec :supports-reasoning-p :boolean :allow-nil t)
        (config-field-spec :supports-images-p :boolean :allow-nil t)
        (config-field-spec :supports-files-p :boolean :allow-nil t)
        (config-field-spec :supports-audio-p :boolean :allow-nil t)
        (config-field-spec :supports-video-p :boolean :allow-nil t)
        (config-field-spec :supports-documents-p :boolean :allow-nil t)
        (config-field-spec :supports-system-prompt-p :boolean :allow-nil t)
        (config-field-spec :supports-temperature-p :boolean :allow-nil t)
        (config-field-spec :supports-max-tokens-p :boolean :allow-nil t)
        (config-field-spec :supports-tool-choice-p :boolean :allow-nil t)
        (config-field-spec :supports-parallel-tool-calls-p :boolean :allow-nil t)
        (config-field-spec :supports-structured-output-p :boolean :allow-nil t)
        (config-field-spec :input-modalities :keyword-list :allow-nil t)
        (config-field-spec :output-modalities :keyword-list :allow-nil t)
        (config-field-spec :input-modality-support :plist :allow-nil t)
        (config-field-spec :output-modality-support :plist :allow-nil t)
        (config-field-spec :sampling-parameters :keyword-list :allow-nil t)
        (config-field-spec :metadata :plist :allow-nil t)))

(register-default-config-domain :model-route-target
  :description "One ordered model route fallback target."
  :fields
  (list
        (config-field-spec :provider-id :symbol :required-p t)
        (config-field-spec :model :string :allow-nil t)
        (config-field-spec :requires :keyword-list :allow-nil t)))

(register-default-config-domain :model-route
  :description "Ordered provider/model fallback route configuration."
  :fields
  (list
        (config-field-spec :id :symbol :required-p t)
        (config-field-spec :targets :list :required-p t)
        (config-field-spec :fallback-on :keyword-list :allow-nil t)))

;;; Advisory model capability metadata

(defclass model-capability ()
  ((model :initarg :model
          :reader model-capability-model)
   (context-window :initarg :context-window
                   :initform nil
                   :reader model-capability-context-window)
   (max-output-tokens :initarg :max-output-tokens
                      :initform nil
                      :reader model-capability-max-output-tokens)
   (supports-streaming-p :initarg :supports-streaming-p
                         :initform t
                         :reader model-capability-supports-streaming-p)
   (supports-tools-p :initarg :supports-tools-p
                     :initform nil
                     :reader model-capability-supports-tools-p)
   (supports-reasoning-p :initarg :supports-reasoning-p
                         :initform nil
                         :reader model-capability-supports-reasoning-p)
   (supports-images-p :initarg :supports-images-p
                      :initform nil
                      :reader model-capability-supports-images-p)
   (supports-files-p :initarg :supports-files-p
                     :initform nil
                     :reader model-capability-supports-files-p)
   (supports-audio-p :initarg :supports-audio-p
                     :initform nil
                     :reader model-capability-supports-audio-p)
   (supports-video-p :initarg :supports-video-p
                     :initform nil
                     :reader model-capability-supports-video-p)
   (supports-documents-p :initarg :supports-documents-p
                         :initform nil
                         :reader model-capability-supports-documents-p)
   (supports-system-prompt-p :initarg :supports-system-prompt-p
                             :initform t
                             :reader model-capability-supports-system-prompt-p)
   (supports-temperature-p :initarg :supports-temperature-p
                           :initform t
                           :reader model-capability-supports-temperature-p)
   (supports-max-tokens-p :initarg :supports-max-tokens-p
                          :initform t
                          :reader model-capability-supports-max-tokens-p)
   (supports-tool-choice-p :initarg :supports-tool-choice-p
                           :initform nil
                           :reader model-capability-supports-tool-choice-p)
   (supports-parallel-tool-calls-p :initarg :supports-parallel-tool-calls-p
                                   :initform nil
                                   :reader model-capability-supports-parallel-tool-calls-p)
   (supports-structured-output-p :initarg :supports-structured-output-p
                                 :initform nil
                                 :reader model-capability-supports-structured-output-p)
   (input-modalities :initarg :input-modalities
                     :initform nil
                     :reader model-capability-input-modalities)
   (output-modalities :initarg :output-modalities
                      :initform nil
                      :reader model-capability-output-modalities)
   (input-modality-support :initarg :input-modality-support
                           :initform nil
                           :reader model-capability-input-modality-support)
   (output-modality-support :initarg :output-modality-support
                            :initform nil
                            :reader model-capability-output-modality-support)
   (sampling-parameters :initarg :sampling-parameters
                        :initform nil
                        :reader model-capability-sampling-parameters)
   (metadata :initarg :metadata
             :initform nil
             :reader model-capability-metadata))
  (:documentation "Advisory capability metadata for a model id.

Capabilities are descriptive configuration, not protocol guarantees; providers
never send undocumented capability flags on the wire."))

(defclass model-capabilities (model-capability)
  ()
  (:documentation "RFC-0006 canonical MODEL-CAPABILITIES class (subclass of MODEL-CAPABILITY)."))

(defparameter +model-modality-support-values+
  '(:native :transformed :unsupported :unknown)
  "RFC-0006 modality support values.")

(defun %capability-validate-modality-list (modalities description)
  (unless (or (null modalities)
              (and (listp modalities)
                   (every (lambda (modality)
                            (member modality +model-modalities+ :test #'eq))
                          modalities)))
    (error 'invalid-provider-config
           :reason (format nil "~A must be NIL or a list of ~S values, got ~S."
                           description +model-modalities+ modalities)))
  modalities)

(defun %capability-validate-modality-support (support description)
  (unless (or (null support)
              (and (listp support)
                   (evenp (length support))
                   (loop for (key value) on support by #'cddr
                         always (and (member key +model-modalities+ :test #'eq)
                                     (member value +model-modality-support-values+ :test #'eq)))))
    (error 'invalid-provider-config
           :reason (format nil "~A must be NIL or a plist mapping modality keywords to ~S, got ~S."
                           description +model-modality-support-values+ support)))
  support)

(defun %capability-derived-input-modalities (capability)
  (remove-duplicates
   (append (list :text)
           (when (model-capability-supports-images-p capability) (list :image))
           (when (model-capability-supports-audio-p capability) (list :audio))
           (when (model-capability-supports-video-p capability) (list :video))
           (when (or (model-capability-supports-documents-p capability)
                     (model-capability-supports-files-p capability))
             (list :document)))
   :test #'eq))

(defun %capability-support-plist (modalities)
  (loop for modality in +model-modalities+
        collect modality
        collect (if (member modality modalities :test #'eq) :native :unsupported)))

(defmethod initialize-instance :after ((capability model-capability) &key)
  (let ((model (model-capability-model capability))
        (context-window (model-capability-context-window capability))
        (max-output (model-capability-max-output-tokens capability))
        (metadata (model-capability-metadata capability)))
    (unless (and (stringp model) (plusp (length model))
                 (not (position #\Newline model))
                 (not (position #\Return model)))
      (error 'invalid-provider-config
             :reason "Model capability requires a non-empty model id string."))
    (dolist (entry (list (cons "Context window" context-window)
                         (cons "Max output tokens" max-output)))
      (unless (or (null (cdr entry))
                  (and (integerp (cdr entry)) (plusp (cdr entry))))
        (error 'invalid-provider-config
               :reason (format nil "~A must be NIL or a positive integer." (car entry)))))
    (unless (or (null metadata) (and (listp metadata) (evenp (length metadata))))
      (error 'invalid-provider-config
             :reason "Model capability metadata must be NIL or a property list."))
    (unless (member (model-capability-supports-structured-output-p capability) '(t nil))
      (error 'invalid-provider-config
             :reason "Model capability supports-structured-output-p must be T or NIL."))
    (let ((input (model-capability-input-modalities capability))
          (output (model-capability-output-modalities capability))
          (input-support (model-capability-input-modality-support capability))
          (output-support (model-capability-output-modality-support capability))
          (sampling (model-capability-sampling-parameters capability)))
      (%capability-validate-modality-list input "Model input-modalities")
      (%capability-validate-modality-list output "Model output-modalities")
      (%capability-validate-modality-support input-support "Model input-modality-support")
      (%capability-validate-modality-support output-support "Model output-modality-support")
      (unless (or (null sampling)
                  (and (listp sampling)
                       (every (lambda (parameter)
                                (member parameter +sampling-parameter-keys+ :test #'eq))
                              sampling)))
        (error 'invalid-provider-config
               :reason (format nil "Model sampling-parameters must be NIL or a list of ~S keywords, got ~S."
                               +sampling-parameter-keys+ sampling)))
      (flet ((merge-support (explicit effective)
               (loop for modality in +model-modalities+
                     collect modality
                     collect (let ((value (getf explicit modality :sentinel)))
                               (if (eq value :sentinel)
                                   (if (member modality effective :test #'eq)
                                       :native
                                       :unsupported)
                                   value)))))
        (let* ((derived-input (%capability-derived-input-modalities capability))
               (derived-output (list :text))
               (input-modalities (remove-duplicates
                                  (append (or input derived-input)
                                          (loop for (key value) on input-support by #'cddr
                                                when (member value '(:native :transformed) :test #'eq)
                                                  collect key))
                                  :test #'eq))
               (output-modalities (remove-duplicates
                                   (append (or output derived-output)
                                           (loop for (key value) on output-support by #'cddr
                                                 when (member value '(:native :transformed) :test #'eq)
                                                   collect key))
                                   :test #'eq)))
          (setf (slot-value capability 'input-modalities) (copy-list input-modalities)
                (slot-value capability 'output-modalities) (copy-list output-modalities)
                (slot-value capability 'input-modality-support)
                (merge-support input-support input-modalities)
                (slot-value capability 'output-modality-support)
                (merge-support output-support output-modalities)
                (slot-value capability 'sampling-parameters)
                (copy-list sampling)))))
    (dolist (flag (list (cons "supports-streaming-p" (model-capability-supports-streaming-p capability))
                        (cons "supports-tools-p" (model-capability-supports-tools-p capability))
                        (cons "supports-reasoning-p" (model-capability-supports-reasoning-p capability))
                        (cons "supports-images-p" (model-capability-supports-images-p capability))
                        (cons "supports-files-p" (model-capability-supports-files-p capability))
                        (cons "supports-audio-p" (model-capability-supports-audio-p capability))
                        (cons "supports-video-p" (model-capability-supports-video-p capability))
                        (cons "supports-documents-p"
                              (model-capability-supports-documents-p capability))
                        (cons "supports-system-prompt-p" (model-capability-supports-system-prompt-p capability))
                        (cons "supports-temperature-p" (model-capability-supports-temperature-p capability))
                        (cons "supports-max-tokens-p" (model-capability-supports-max-tokens-p capability))
                        (cons "supports-tool-choice-p" (model-capability-supports-tool-choice-p capability))
                        (cons "supports-parallel-tool-calls-p"
                              (model-capability-supports-parallel-tool-calls-p capability))))
      (unless (member (cdr flag) '(t nil))
        (error 'invalid-provider-config
               :reason (format nil "Model capability ~A must be T or NIL." (car flag)))))))

(defun make-model-capability (&key model context-window max-output-tokens
                                   (supports-streaming-p t)
                                   (supports-tools-p nil)
                                   (supports-reasoning-p nil)
                                   (supports-images-p nil)
                                   (supports-files-p nil)
                                   (supports-audio-p nil)
                                   (supports-video-p nil)
                                   (supports-documents-p nil)
                                   (supports-system-prompt-p t)
                                   (supports-temperature-p t)
                                   (supports-max-tokens-p t)
                                   (supports-tool-choice-p nil)
                                   (supports-parallel-tool-calls-p nil)
                                   (supports-structured-output-p nil)
                                   input-modalities output-modalities
                                   input-modality-support output-modality-support
                                   sampling-parameters
                                   metadata)
  "Create advisory RFC-0006 model capability metadata for MODEL."
  (make-instance 'model-capabilities
                 :model model
                 :context-window context-window
                 :max-output-tokens max-output-tokens
                 :supports-streaming-p supports-streaming-p
                 :supports-tools-p supports-tools-p
                 :supports-reasoning-p supports-reasoning-p
                 :supports-images-p supports-images-p
                 :supports-files-p supports-files-p
                 :supports-audio-p supports-audio-p
                 :supports-video-p supports-video-p
                 :supports-documents-p supports-documents-p
                 :supports-system-prompt-p supports-system-prompt-p
                 :supports-temperature-p supports-temperature-p
                 :supports-max-tokens-p supports-max-tokens-p
                 :supports-tool-choice-p supports-tool-choice-p
                 :supports-parallel-tool-calls-p supports-parallel-tool-calls-p
                 :supports-structured-output-p supports-structured-output-p
                 :input-modalities input-modalities
                 :output-modalities output-modalities
                 :input-modality-support input-modality-support
                 :output-modality-support output-modality-support
                 :sampling-parameters sampling-parameters
                 :metadata metadata))

;;; Canonical RFC-0006 MODEL-CAPABILITIES accessors

(defun capabilities-input-modalities (capability)
  (model-capability-input-modalities capability))

(defun capabilities-output-modalities (capability)
  (model-capability-output-modalities capability))

(defun capabilities-tool-calling (capability)
  (model-capability-supports-tools-p capability))

(defun capabilities-structured-output (capability)
  (model-capability-supports-structured-output-p capability))

(defun capabilities-streaming (capability)
  (model-capability-supports-streaming-p capability))

(defun capabilities-reasoning-output (capability)
  (model-capability-supports-reasoning-p capability))

(defun capabilities-context-window (capability)
  (model-capability-context-window capability))

(defun capabilities-max-output-tokens (capability)
  (model-capability-max-output-tokens capability))

(defun model-capability-modality-support (capability modality &key (direction :input))
  "Return CAPABILITY's RFC-0006 support value for MODALITY in DIRECTION."
  (check-type capability model-capability)
  (unless (member modality +model-modalities+ :test #'eq)
    (error 'invalid-provider-config
           :reason (format nil "Unknown modality ~S." modality)))
  (let* ((support (ecase direction
                    (:input (model-capability-input-modality-support capability))
                    (:output (model-capability-output-modality-support capability))))
         (value (getf support modality :unsupported)))
    value))

(defparameter +model-capability-feature-keywords+
  '(:streaming :tools :reasoning :images :files
    :audio :video :documents
    :system-prompt :temperature :max-tokens :tool-choice :parallel-tool-calls
    :structured-output)
  "Feature keywords recognized by MODEL-CAPABILITY-FEATURE-P and routing rules.")

(defun model-capability-feature-p (capability feature)
  "Return true when CAPABILITY advertises FEATURE."
  (check-type capability model-capability)
  (case feature
    (:streaming (model-capability-supports-streaming-p capability))
    (:tools (model-capability-supports-tools-p capability))
    (:reasoning (model-capability-supports-reasoning-p capability))
    (:images (model-capability-supports-images-p capability))
    (:files (model-capability-supports-files-p capability))
    (:audio (model-capability-supports-audio-p capability))
    (:video (model-capability-supports-video-p capability))
    (:documents (model-capability-supports-documents-p capability))
    (:system-prompt (model-capability-supports-system-prompt-p capability))
    (:temperature (model-capability-supports-temperature-p capability))
    (:max-tokens (model-capability-supports-max-tokens-p capability))
    (:tool-choice (model-capability-supports-tool-choice-p capability))
    (:parallel-tool-calls (model-capability-supports-parallel-tool-calls-p capability))
    (:structured-output (model-capability-supports-structured-output-p capability))
    (otherwise
     (error 'invalid-provider-config
            :reason (format nil "Unknown model capability feature ~S." feature)))))

(defun model-capability-features (capability)
  "Return the feature keywords advertised by CAPABILITY."
  (check-type capability model-capability)
  (remove-if-not (lambda (feature)
                   (model-capability-feature-p capability feature))
                 +model-capability-feature-keywords+))

(defun model-capability-plist (capability)
  "Return a safe descriptor plist for CAPABILITY."
  (check-type capability model-capability)
  (list :model (model-capability-model capability)
        :context-window (model-capability-context-window capability)
        :max-output-tokens (model-capability-max-output-tokens capability)
        :supports-streaming-p (model-capability-supports-streaming-p capability)
        :supports-tools-p (model-capability-supports-tools-p capability)
        :supports-reasoning-p (model-capability-supports-reasoning-p capability)
        :supports-images-p (model-capability-supports-images-p capability)
        :supports-files-p (model-capability-supports-files-p capability)
        :supports-audio-p (model-capability-supports-audio-p capability)
        :supports-video-p (model-capability-supports-video-p capability)
        :supports-documents-p (model-capability-supports-documents-p capability)
        :supports-system-prompt-p (model-capability-supports-system-prompt-p capability)
        :supports-temperature-p (model-capability-supports-temperature-p capability)
        :supports-max-tokens-p (model-capability-supports-max-tokens-p capability)
        :supports-tool-choice-p (model-capability-supports-tool-choice-p capability)
        :supports-parallel-tool-calls-p
        (model-capability-supports-parallel-tool-calls-p capability)
        :supports-structured-output-p
        (model-capability-supports-structured-output-p capability)
        :input-modalities (copy-list (model-capability-input-modalities capability))
        :output-modalities (copy-list (model-capability-output-modalities capability))
        :input-modality-support (copy-tree (model-capability-input-modality-support capability))
        :output-modality-support (copy-tree (model-capability-output-modality-support capability))
        :sampling-parameters (copy-list (model-capability-sampling-parameters capability))
        :features (model-capability-features capability)
        :metadata (copy-list (model-capability-metadata capability))))


;;; Provider introspection protocol (implementations live in adapters)

(defgeneric provider-model-capabilities (provider)
  (:documentation "Return the advisory model capability catalog for PROVIDER."))

(defgeneric provider-model-capability (provider model)
  (:documentation "Return advisory capability metadata for MODEL under PROVIDER, or NIL."))

(defmethod provider-model-capabilities ((provider llm-provider))
  (declare (ignore provider))
  nil)

(defgeneric provider-capabilities (provider)
  (:documentation "Return the provider-neutral capability catalog for PROVIDER."))

(defmethod provider-capabilities ((provider llm-provider))
  (provider-model-capabilities provider))

(defgeneric provider-health (provider)
  (:documentation "Return PROVIDER's current RFC-0006 health state keyword or plist."))

(defmethod provider-health ((provider llm-provider))
  (declare (ignore provider))
  :healthy)

(defgeneric provider-supports-idempotency-p (provider)
  (:documentation "Return true when PROVIDER supports caller-supplied idempotency keys."))

(defmethod provider-supports-idempotency-p ((provider llm-provider))
  (declare (ignore provider))
  nil)

(defmethod provider-model-capability ((provider llm-provider) model)
  (check-type model string)
  (find model (provider-model-capabilities provider)
        :key #'model-capability-model
        :test #'string=))

(defgeneric provider-config-summary (provider)
  (:documentation "Return a safe configuration plist for PROVIDER that contains no secret values."))

(defmethod provider-config-summary ((provider llm-provider))
  (list :kind :llm :provider-id (provider-id provider)))

(defgeneric provider-credential-available-p (provider)
  (:documentation "Return true when PROVIDER's credential reference resolves to a non-empty secret.

Never returns or exposes the secret and never signals resolution errors."))

(defmethod provider-credential-available-p ((provider llm-provider))
  (declare (ignore provider))
  nil)

(defgeneric provider-adapter-features (provider)
  (:documentation "Return adapter-level feature keywords supported by PROVIDER."))

(defmethod provider-adapter-features ((provider llm-provider))
  (declare (ignore provider))
  '(:streaming))

(defgeneric provider-capability-catalog (provider)
  (:documentation "Return a safe provider-level capability catalog plist for PROVIDER."))

(defun %provider-catalog-models (provider)
  (mapcar #'model-capability-plist (provider-model-capabilities provider)))

(defun %merge-features (&rest feature-lists)
  (let ((result '()))
    (dolist (features feature-lists)
      (dolist (feature features)
        (unless (member feature result :test #'eq)
          (setf result (append result (list feature))))))
    result))

(defmethod provider-capability-catalog ((provider llm-provider))
  (let* ((summary (provider-config-summary provider))
         (models (%provider-catalog-models provider))
         (adapter-features (provider-adapter-features provider)))
    (list :provider-id (provider-id provider)
          :kind (getf summary :kind)
          :default-model (getf summary :model)
          :summary summary
          :credential-available-p (provider-credential-available-p provider)
          :adapter-features (copy-list adapter-features)
          :models models
          :model-count (length models)
          :features (%merge-features
                     adapter-features
                     (mapcan #'model-capability-features
                             (provider-model-capabilities provider))))))

(defgeneric provider-list-models (provider &key refresh)
  (:documentation "Return supported model metadata for PROVIDER.

The base method returns the configured advisory capability catalog. Providers
may override it to query a remote models endpoint when REFRESH is true."))

(defmethod provider-list-models ((provider llm-provider) &key refresh)
  (declare (ignore refresh))
  (let* ((models (%provider-catalog-models provider))
         (summary (provider-config-summary provider))
         (default-model (getf summary :model)))
    (list :provider-id (provider-id provider)
          :source :catalog
          :remote-p nil
          :default-model default-model
          :models models
          :model-count (length models)
          :available-models (mapcar (lambda (entry) (getf entry :model)) models))))
