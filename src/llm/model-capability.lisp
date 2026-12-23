(in-package #:ailh-llm)

(register-default-config-domain :provider
  :description "Concrete provider configuration plist."
  :fields
  (list
        (config-field-spec :kind :enum :choices '(:deepseek :openai-compatible) :normalizer :keyword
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
        (config-field-spec :supports-streaming-v2-p :boolean :allow-nil t)
        (config-field-spec :supports-system-prompt-p :boolean :allow-nil t)
        (config-field-spec :supports-temperature-p :boolean :allow-nil t)
        (config-field-spec :supports-max-tokens-p :boolean :allow-nil t)
        (config-field-spec :supports-tool-choice-p :boolean :allow-nil t)
        (config-field-spec :supports-parallel-tool-calls-p :boolean :allow-nil t)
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
   (supports-streaming-v2-p :initarg :supports-streaming-v2-p
                            :initform t
                            :reader model-capability-supports-streaming-v2-p)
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
   (metadata :initarg :metadata
             :initform nil
             :reader model-capability-metadata))
  (:documentation "Advisory capability metadata for a model id.

Capabilities are descriptive configuration, not protocol guarantees; providers
never send undocumented capability flags on the wire."))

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
    (dolist (flag (list (cons "supports-streaming-p" (model-capability-supports-streaming-p capability))
                        (cons "supports-tools-p" (model-capability-supports-tools-p capability))
                        (cons "supports-reasoning-p" (model-capability-supports-reasoning-p capability))
                        (cons "supports-images-p" (model-capability-supports-images-p capability))
                        (cons "supports-files-p" (model-capability-supports-files-p capability))
                        (cons "supports-audio-p" (model-capability-supports-audio-p capability))
                        (cons "supports-video-p" (model-capability-supports-video-p capability))
                        (cons "supports-documents-p"
                              (model-capability-supports-documents-p capability))
                        (cons "supports-streaming-v2-p" (model-capability-supports-streaming-v2-p capability))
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
                                   (supports-streaming-v2-p t)
                                   (supports-system-prompt-p t)
                                   (supports-temperature-p t)
                                   (supports-max-tokens-p t)
                                   (supports-tool-choice-p nil)
                                   (supports-parallel-tool-calls-p nil)
                                   metadata)
  "Create advisory model capability metadata for MODEL."
  (make-instance 'model-capability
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
                 :supports-streaming-v2-p supports-streaming-v2-p
                 :supports-system-prompt-p supports-system-prompt-p
                 :supports-temperature-p supports-temperature-p
                 :supports-max-tokens-p supports-max-tokens-p
                 :supports-tool-choice-p supports-tool-choice-p
                 :supports-parallel-tool-calls-p supports-parallel-tool-calls-p
                 :metadata metadata))

(defparameter +model-capability-feature-keywords+
  '(:streaming :streaming-v2 :tools :reasoning :images :files
    :audio :video :documents
    :system-prompt :temperature :max-tokens :tool-choice :parallel-tool-calls)
  "Feature keywords recognized by MODEL-CAPABILITY-FEATURE-P and routing rules.")

(defun model-capability-feature-p (capability feature)
  "Return true when CAPABILITY advertises FEATURE."
  (check-type capability model-capability)
  (case feature
    (:streaming (model-capability-supports-streaming-p capability))
    (:streaming-v2 (model-capability-supports-streaming-v2-p capability))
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
        :supports-streaming-v2-p (model-capability-supports-streaming-v2-p capability)
        :supports-system-prompt-p (model-capability-supports-system-prompt-p capability)
        :supports-temperature-p (model-capability-supports-temperature-p capability)
        :supports-max-tokens-p (model-capability-supports-max-tokens-p capability)
        :supports-tool-choice-p (model-capability-supports-tool-choice-p capability)
        :supports-parallel-tool-calls-p
        (model-capability-supports-parallel-tool-calls-p capability)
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
  '(:streaming :streaming-v2))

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
