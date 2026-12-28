(in-package #:ailh-llm)

;;; Model pricing and token/cost accounting

(defun %non-negative-real (value description)
  (unless (and (realp value) (>= value 0))
    (error 'model-gateway-error
           :reason (format nil "~A must be a non-negative real, got ~S."
                           description value)
           :code :invalid-pricing))
  value)

(defun %pricing-currency (currency)
  (unless (and (stringp currency) (plusp (length currency))
               (not (position #\Newline currency))
               (not (position #\Return currency)))
    (error 'model-gateway-error
           :reason "Model pricing currency must be a non-empty single-line string."
           :code :invalid-pricing))
  currency)

(defclass model-pricing ()
  ((input-per-million :initarg :input-per-million
                      :reader model-pricing-input-per-million)
   (output-per-million :initarg :output-per-million
                       :reader model-pricing-output-per-million)
   (currency :initarg :currency
             :initform "USD"
             :reader model-pricing-currency)
   (effective-date :initarg :effective-date
                   :initform nil
                   :reader model-pricing-effective-date)
   (metadata :initarg :metadata
             :initform nil
             :reader model-pricing-metadata))
  (:documentation "User-configured token pricing (rate per million tokens) used for cost estimates."))

(defun make-model-pricing (&key input-per-million output-per-million
                                (currency "USD") effective-date metadata)
  "Create validated pricing metadata. Rates are per one million tokens."
  (%non-negative-real input-per-million "Input price per million tokens")
  (%non-negative-real output-per-million "Output price per million tokens")
  (%pricing-currency currency)
  (when (and effective-date (not (stringp effective-date)))
    (error 'model-gateway-error
           :reason "Model pricing effective date must be NIL or a string."
           :code :invalid-pricing))
  (unless (or (null metadata)
              (and (listp metadata) (evenp (length metadata))))
    (error 'model-gateway-error
           :reason "Model pricing metadata must be NIL or a property list."
           :code :invalid-pricing))
  (make-instance 'model-pricing
                 :input-per-million input-per-million
                 :output-per-million output-per-million
                 :currency currency
                 :effective-date effective-date
                 :metadata (copy-tree metadata)))

(defun token-usage-data (usage)
  "Return a safe plist for TOKEN-USAGE USAGE, or NIL."
  (when usage
    (list :prompt-tokens (token-usage-prompt-tokens usage)
          :completion-tokens (token-usage-completion-tokens usage)
          :total-tokens (token-usage-total-tokens usage))))

(defun model-pricing-data (pricing)
  "Return a safe plist for PRICING."
  (check-type pricing model-pricing)
  (list :input-per-million (model-pricing-input-per-million pricing)
        :output-per-million (model-pricing-output-per-million pricing)
        :currency (model-pricing-currency pricing)
        :effective-date (model-pricing-effective-date pricing)
        :metadata (copy-tree (model-pricing-metadata pricing))))

(defun %message-text-characters (message)
  (labels ((block-chars (block)
             (cond
               ((typep block 'text-block) (length (text-block-text block)))
               ((typep block 'reasoning-block) (length (reasoning-block-text block)))
               ((typep block 'audio-block)
                 (length (or (audio-block-transcript block) "")))
               ((typep block 'document-block)
                 (length (or (document-block-text-extraction block) "")))
               ((typep block 'refusal-block)
                 (length (refusal-block-text block)))
               ((typep block 'untrusted-text-block)
                 (length (untrusted-text-block-text block)))
               ((typep block 'json-block)
                 (length (prin1-to-string (json-block-value block))))
               ((typep block 'tool-result-block)
                 (length (or (content-block-text block) "")))
               ((typep block 'tool-call-block)
                 (length (prin1-to-string
                          (tool-call-arguments
                           (tool-call-block-tool-call block)))))
               (t 0))))
    (if (message-content-blocks message)
        (reduce #'+ (message-content-blocks message) :key #'block-chars :initial-value 0)
        (length (or (message-content message) "")))))

(defun %request-character-count (request)
  (let ((chars 0))
    (dolist (message (completion-request-messages request))
      (incf chars (%message-text-characters message)))
    ;; Tool definitions add schema tokens; include a bounded approximation.
    (dolist (tool (completion-request-tools request))
      (incf chars (length (prin1-to-string (tool-definition-parameters tool)))))
    chars))

(defun estimate-request-input-tokens (request)
  "Return a deterministic heuristic prompt-token estimate for REQUEST."
  (max 0 (ceiling (%request-character-count request) 4)))

(defun estimate-response-output-tokens (response)
  "Return a deterministic heuristic completion-token estimate for RESPONSE."
  (let ((message (completion-response-message response)))
    (max 0 (ceiling (%message-text-characters message) 4))))

(defun %safe-message-estimate (request)
  (handler-case (estimate-request-input-tokens request)
    (error () 0)))

(defun %safe-response-estimate (response)
  (handler-case (estimate-response-output-tokens response)
    (error () 0)))

(defun model-usage-accounting (request &key usage response estimated-completion-tokens)
  "Return (values token-usage usage-source) for REQUEST and provider usage/response.

Usage values reported by the provider are preferred and marked :PROVIDER.
Missing values fall back to deterministic character-based estimates and are
marked :ESTIMATED so callers can distinguish them from provider metering."
  (let* ((prompt (and usage (token-usage-prompt-tokens usage)))
         (completion (and usage (token-usage-completion-tokens usage)))
         (total (and usage (token-usage-total-tokens usage)))
         (source (if (and prompt completion)
                     :provider
                     :estimated))
         (effective-prompt (or prompt (%safe-message-estimate request)))
         (effective-completion
           (or completion
               (cond
                 (response (%safe-response-estimate response))
                 (estimated-completion-tokens (max 0 estimated-completion-tokens))
                 (t 0))))
         (effective-total (or total
                              (+ effective-prompt effective-completion))))
    (values (make-token-usage
             :prompt-tokens effective-prompt
             :completion-tokens effective-completion
             :total-tokens effective-total
             :cached-input-tokens (and usage
                                       (token-usage-cached-input-tokens usage))
             :reasoning-tokens (and usage (token-usage-reasoning-tokens usage))
             :audio-input-tokens (and usage
                                      (token-usage-audio-input-tokens usage))
             :audio-output-tokens (and usage
                                       (token-usage-audio-output-tokens usage))
             :image-input-tokens (and usage
                                      (token-usage-image-input-tokens usage))
             :estimated-p (or (and usage (token-usage-estimated-p usage))
                              (eq source :estimated)))
            source)))

(defun compute-model-cost (pricing usage &key usage-source)
  "Return a cost plist for PRICING and USAGE. Never reports estimated values as invoices."
  (let* ((tokens (typecase usage
                   (token-usage usage)
                   (list (apply #'make-token-usage usage))
                   (t nil))))
    (when (null tokens)
      (return-from compute-model-cost
        (list :available-p nil :source :unavailable :total-cost nil
              :usage-source usage-source :prompt-tokens nil
              :completion-tokens nil :cached-input-tokens nil
              :estimated-p nil)))
    (let ((prompt (or (token-usage-prompt-tokens tokens) 0))
          (completion (or (token-usage-completion-tokens tokens) 0))
          (cached (or (token-usage-cached-input-tokens tokens) 0))
          (usage-estimated-p (token-usage-estimated-p tokens)))
      (if (null pricing)
          (list :available-p nil
                :source :unavailable
                :total-cost nil
                :currency nil
                :usage-source usage-source
                :prompt-tokens prompt
                :completion-tokens completion
                :cached-input-tokens cached
                :estimated-p (or (not (eq usage-source :provider))
                                 usage-estimated-p))
          (let* ((price (if (typep pricing 'model-pricing)
                            pricing
                            (apply #'make-model-pricing pricing)))
                 (input-cost (* (/ prompt 1000000.0)
                                (model-pricing-input-per-million price)))
                 (output-cost (* (/ completion 1000000.0)
                                 (model-pricing-output-per-million price))))
            (list :available-p t
                  :source :estimated
                  :currency (model-pricing-currency price)
                  :input-cost input-cost
                  :output-cost output-cost
                  :total-cost (+ input-cost output-cost)
                  :prompt-tokens prompt
                  :completion-tokens completion
                  :cached-input-tokens cached
                  :usage-source usage-source
                  :estimated-p (or (not (eq usage-source :provider))
                                   usage-estimated-p
                                   (plusp cached))
                  :pricing (model-pricing-data price)))))))
