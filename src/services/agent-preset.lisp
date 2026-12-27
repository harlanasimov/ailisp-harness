(in-package #:ailh-services)

;;; Per-agent scope presets and overrides

(defclass agent-preset ()
  ((id :initarg :id :initform nil :reader agent-preset-id)
   (system-prompt :initarg :system-prompt :initform nil
                  :reader agent-preset-system-prompt)
   (provider-id :initarg :provider-id :initform nil
                :reader agent-preset-provider-id)
   (model :initarg :model :initform nil :reader agent-preset-model)
   (max-turns :initarg :max-turns :initform nil :reader agent-preset-max-turns)
   (temperature :initarg :temperature :initform nil
                :reader agent-preset-temperature)
   (max-tokens :initarg :max-tokens :initform nil
               :reader agent-preset-max-tokens)
   (streaming-p :initarg :streaming-p :initform nil
                :reader %agent-preset-streaming-p-slot)
   (tool-definitions :initarg :tool-definitions :initform nil
                     :reader %agent-preset-tool-definitions-slot)
   (prompt-sections :initarg :prompt-sections :initform nil
                    :reader %agent-preset-prompt-sections-slot)
   (skills :initarg :skills :initform nil
           :reader %agent-preset-skills-slot)
   (providers :initarg :providers :initform nil
              :reader %agent-preset-providers-slot)
   (metadata :initarg :metadata :initform nil
             :reader %agent-preset-metadata-slot)
   (supplied-keys :initarg :supplied-keys :initform nil
                  :reader %agent-preset-supplied-keys))
  (:documentation "Per-agent preset controlling scoped registries and model defaults.

A preset contributes tool, prompt, skill, and provider entries into an agent's
child scope (overriding parent contributions with the same id), and supplies
default system-prompt/model settings. Explicit RUNTIME-CREATE-AGENT arguments
take precedence over preset fields; :PRESET-OVERRIDES layer over both the
runtime default preset and the per-agent preset."))

(defun %invalid-agent-preset (reason)
  (error 'invalid-runtime-config :reason reason))

(defun %validate-preset-id (value label)
  (unless (or (null value)
              (and (stringp value) (plusp (length value)))
              (and (symbolp value) (not (null value))))
    (%invalid-agent-preset
     (format nil "Agent preset ~A must be NIL, a non-empty string, or a symbol, got ~S."
             label value)))
  value)

(defun %validate-id-list (items key-function label)
  (let ((seen '()))
    (dolist (item items)
      (let ((id (funcall key-function item)))
        (when (member id seen :test #'equal)
          (%invalid-agent-preset
           (format nil "Agent preset ~A contains duplicate id ~S." label id)))
        (push id seen))))
  items)

(defun make-agent-preset (&key
                            (id nil id-supplied-p)
                            (system-prompt nil system-prompt-supplied-p)
                            (provider-id nil provider-id-supplied-p)
                            (model nil model-supplied-p)
                            (max-turns nil max-turns-supplied-p)
                            (temperature nil temperature-supplied-p)
                            (max-tokens nil max-tokens-supplied-p)
                            (streaming-p nil streaming-p-supplied-p)
                            (tool-definitions nil tool-definitions-supplied-p)
                            (prompt-sections nil prompt-sections-supplied-p)
                            (skills nil skills-supplied-p)
                            (providers nil providers-supplied-p)
                            (metadata nil metadata-supplied-p))
  "Create a validated AGENT-PRESET for per-agent scope and config overrides."
  (%validate-preset-id id "id")
  (unless (or (null system-prompt) (stringp system-prompt))
    (%invalid-agent-preset
     (format nil "Agent preset system prompt must be NIL or a string, got ~S."
             system-prompt)))
  (unless (or (null provider-id) (and (symbolp provider-id) (not (null provider-id))))
    (%invalid-agent-preset
     (format nil "Agent preset provider id must be NIL or a non-nil symbol, got ~S."
             provider-id)))
  (unless (or (null model) (and (stringp model) (plusp (length model))))
    (%invalid-agent-preset
     (format nil "Agent preset model must be NIL or a non-empty string, got ~S."
             model)))
  (unless (or (null max-turns) (and (integerp max-turns) (plusp max-turns)))
    (%invalid-agent-preset
     (format nil "Agent preset max-turns must be NIL or a positive integer, got ~S."
             max-turns)))
  (unless (or (null temperature)
              (and (realp temperature) (>= temperature 0)))
    (%invalid-agent-preset
     (format nil "Agent preset temperature must be NIL or a non-negative real, got ~S."
             temperature)))
  (unless (or (null max-tokens)
              (and (integerp max-tokens) (plusp max-tokens)))
    (%invalid-agent-preset
     (format nil "Agent preset max-tokens must be NIL or a positive integer, got ~S."
             max-tokens)))
  (unless (member streaming-p '(t nil))
    (%invalid-agent-preset
     (format nil "Agent preset streaming flag must be T or NIL, got ~S."
             streaming-p)))
  (unless (or (null metadata) (config-proper-plist-p metadata))
    (%invalid-agent-preset
     (format nil "Agent preset metadata must be NIL or a property list, got ~S."
             metadata)))
  (dolist (definition tool-definitions)
    (unless (typep definition 'tool-definition)
      (%invalid-agent-preset
       (format nil "Agent preset tool definition must be a TOOL-DEFINITION, got ~S."
               definition))))
  (dolist (section prompt-sections)
    (unless (typep section 'prompt-section)
      (%invalid-agent-preset
       (format nil "Agent preset prompt section must be a PROMPT-SECTION, got ~S."
               section))))
  (dolist (skill skills)
    (unless (typep skill 'skill)
      (%invalid-agent-preset
       (format nil "Agent preset skill must be a SKILL, got ~S." skill))))
  (dolist (provider providers)
    (unless (typep provider 'llm-provider)
      (%invalid-agent-preset
       (format nil "Agent preset provider must be an LLM-PROVIDER, got ~S."
               provider))))
  (%validate-id-list tool-definitions #'tool-definition-id "tool definitions")
  (%validate-id-list prompt-sections #'prompt-section-name "prompt sections")
  (%validate-id-list skills #'skill-id "skills")
  (%validate-id-list providers #'provider-id "providers")
  (let ((supplied-keys '()))
    (when id-supplied-p (push :id supplied-keys))
    (when system-prompt-supplied-p (push :system-prompt supplied-keys))
    (when provider-id-supplied-p (push :provider-id supplied-keys))
    (when model-supplied-p (push :model supplied-keys))
    (when max-turns-supplied-p (push :max-turns supplied-keys))
    (when temperature-supplied-p (push :temperature supplied-keys))
    (when max-tokens-supplied-p (push :max-tokens supplied-keys))
    (when streaming-p-supplied-p (push :streaming-p supplied-keys))
    (when tool-definitions-supplied-p (push :tool-definitions supplied-keys))
    (when prompt-sections-supplied-p (push :prompt-sections supplied-keys))
    (when skills-supplied-p (push :skills supplied-keys))
    (when providers-supplied-p (push :providers supplied-keys))
    (when metadata-supplied-p (push :metadata supplied-keys))
    (make-instance 'agent-preset
                   :id id
                   :system-prompt system-prompt
                   :provider-id provider-id
                   :model model
                   :max-turns max-turns
                   :temperature temperature
                   :max-tokens max-tokens
                   :streaming-p streaming-p
                   :tool-definitions (copy-list tool-definitions)
                   :prompt-sections (copy-list prompt-sections)
                   :skills (copy-list skills)
                   :providers (copy-list providers)
                   :metadata (copy-tree metadata)
                   :supplied-keys supplied-keys)))

(defun agent-preset-tool-definitions (preset)
  "Return PRESET's tool definition contributions in order."
  (check-type preset agent-preset)
  (copy-list (%agent-preset-tool-definitions-slot preset)))

(defun agent-preset-prompt-sections (preset)
  "Return PRESET's prompt section contributions in order."
  (check-type preset agent-preset)
  (copy-list (%agent-preset-prompt-sections-slot preset)))

(defun agent-preset-skills (preset)
  "Return PRESET's skill contributions in order."
  (check-type preset agent-preset)
  (copy-list (%agent-preset-skills-slot preset)))

(defun agent-preset-providers (preset)
  "Return PRESET's provider contributions in order."
  (check-type preset agent-preset)
  (copy-list (%agent-preset-providers-slot preset)))

(defun agent-preset-streaming-p (preset)
  "Return PRESET's streaming override, or NIL when unset."
  (check-type preset agent-preset)
  (%agent-preset-streaming-p-slot preset))

(defun agent-preset-metadata (preset)
  "Return a copy of PRESET's metadata plist."
  (check-type preset agent-preset)
  (copy-tree (%agent-preset-metadata-slot preset)))

(defun agent-preset-data (preset)
  "Return a portable plist representation of PRESET."
  (check-type preset agent-preset)
  (list :id (agent-preset-id preset)
        :system-prompt (agent-preset-system-prompt preset)
        :provider-id (agent-preset-provider-id preset)
        :model (agent-preset-model preset)
        :max-turns (agent-preset-max-turns preset)
        :temperature (agent-preset-temperature preset)
        :max-tokens (agent-preset-max-tokens preset)
        :streaming-p (agent-preset-streaming-p preset)
        :tool-definitions (agent-preset-tool-definitions preset)
        :prompt-sections (agent-preset-prompt-sections preset)
        :skills (agent-preset-skills preset)
        :providers (agent-preset-providers preset)
        :metadata (agent-preset-metadata preset)))

(defun agent-preset-from-data (data)
  "Build an AGENT-PRESET from property list DATA."
  (unless (config-proper-plist-p data)
    (%invalid-agent-preset
     (format nil "Agent preset data must be a property list, got ~S." data)))
  (apply #'make-agent-preset
         (loop for key in '(:id :system-prompt :provider-id :model :max-turns
                            :temperature :max-tokens :streaming-p
                            :tool-definitions :prompt-sections :skills
                            :providers :metadata)
               when (member key data :test #'eq)
                 append (list key (getf data key)))))

(defun %coerce-agent-preset (value)
  (cond
    ((null value) nil)
    ((typep value 'agent-preset) value)
    ((listp value) (agent-preset-from-data value))
    (t
     (%invalid-agent-preset
      (format nil "Agent preset must be NIL, an AGENT-PRESET, or a property list, got ~S."
              value)))))

(defun %agent-preset-field-value (override key base-value)
  (if (member key (%agent-preset-supplied-keys override) :test #'eq)
      (ecase key
        (:id (agent-preset-id override))
        (:system-prompt (agent-preset-system-prompt override))
        (:provider-id (agent-preset-provider-id override))
        (:model (agent-preset-model override))
        (:max-turns (agent-preset-max-turns override))
        (:temperature (agent-preset-temperature override))
        (:max-tokens (agent-preset-max-tokens override))
        (:streaming-p (agent-preset-streaming-p override))
        (:tool-definitions (agent-preset-tool-definitions override))
        (:prompt-sections (agent-preset-prompt-sections override))
        (:skills (agent-preset-skills override))
        (:providers (agent-preset-providers override))
        (:metadata (agent-preset-metadata override)))
      base-value))

(defun %merge-agent-presets (base override)
  (cond
    ((null base) override)
    ((null override) base)
    (t
     (let ()
       (apply #'make-agent-preset
              (append
               (list :id (%agent-preset-field-value override :id
                                                    (agent-preset-id base))
                     :system-prompt
                     (%agent-preset-field-value override :system-prompt
                                                (agent-preset-system-prompt base))
                     :provider-id
                     (%agent-preset-field-value override :provider-id
                                                (agent-preset-provider-id base))
                     :model
                     (%agent-preset-field-value override :model
                                                (agent-preset-model base))
                     :max-turns
                     (%agent-preset-field-value override :max-turns
                                                (agent-preset-max-turns base))
                     :temperature
                     (%agent-preset-field-value override :temperature
                                                (agent-preset-temperature base))
                     :max-tokens
                     (%agent-preset-field-value override :max-tokens
                                                (agent-preset-max-tokens base))
                     :tool-definitions
                     (%agent-preset-field-value override :tool-definitions
                                                (agent-preset-tool-definitions base))
                     :prompt-sections
                     (%agent-preset-field-value override :prompt-sections
                                                (agent-preset-prompt-sections base))
                     :skills
                     (%agent-preset-field-value override :skills
                                                (agent-preset-skills base))
                     :providers
                     (%agent-preset-field-value override :providers
                                                (agent-preset-providers base))
                     :metadata
                     (%agent-preset-field-value override :metadata
                                                (agent-preset-metadata base))
                     :streaming-p
                     (%agent-preset-field-value override :streaming-p
                                                (agent-preset-streaming-p base)))))))))
