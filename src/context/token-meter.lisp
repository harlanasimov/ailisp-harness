(in-package #:lisp-harness.context)

(defclass <context-budget> ()
  ((name :initarg :name
         :initform nil
         :reader context-budget-name)
   (context-window :initarg :context-window
                   :initform 8192
                   :reader context-budget-context-window)
   (output-reserve :initarg :output-reserve
                   :initform 0
                   :reader context-budget-output-reserve)
   (pressure-threshold :initarg :pressure-threshold
                       :initform 0.75
                       :reader context-budget-pressure-threshold)
   (critical-threshold :initarg :critical-threshold
                       :initform 0.9
                       :reader context-budget-critical-threshold))
  (:documentation "Per-model context window budget, output reserve, and pressure thresholds."))

(defun make-context-budget (&key name (context-window 8192) (output-reserve 0)
                               (pressure-threshold 0.75)
                               (critical-threshold 0.9))
  "Create a validated <CONTEXT-BUDGET>."
  (flet ((invalid (reason)
           (error 'invalid-context-budget :reason reason)))
    (unless (and (integerp context-window) (plusp context-window))
      (invalid (format nil "Context window must be a positive integer, got ~S."
                       context-window)))
    (unless (and (integerp output-reserve) (>= output-reserve 0)
                 (< output-reserve context-window))
      (invalid (format nil "Output reserve must be a non-negative integer smaller than context window, got ~S."
                       output-reserve)))
    (unless (and (realp pressure-threshold) (> pressure-threshold 0)
                 (<= pressure-threshold 1))
      (invalid (format nil "Pressure threshold must be in (0, 1], got ~S."
                       pressure-threshold)))
    (unless (and (realp critical-threshold) (> critical-threshold 0)
                 (<= critical-threshold 1)
                 (>= critical-threshold pressure-threshold))
      (invalid (format nil "Critical threshold must be in [pressure-threshold, 1], got ~S."
                       critical-threshold)))
    (make-instance '<context-budget>
                   :name name
                   :context-window context-window
                   :output-reserve output-reserve
                   :pressure-threshold pressure-threshold
                   :critical-threshold critical-threshold)))

(defclass <context-budget-registry> ()
  ((default-budget :initarg :default-budget
                   :reader context-budget-registry-default)
   (entries :initform '()
            :accessor %context-budget-registry-entries))
  (:documentation "Registry mapping model names to <CONTEXT-BUDGET> values."))

(defun make-context-budget-registry (&key (default-budget (make-context-budget)) budgets)
  "Create a <CONTEXT-BUDGET-REGISTRY>.

BUDGETS is an association list of (MODEL-STRING . <CONTEXT-BUDGET>) entries."
  (check-type default-budget <context-budget>)
  (unless (and (%proper-list-p budgets)
               (every (lambda (entry)
                        (and (consp entry)
                             (stringp (car entry))
                             (plusp (length (car entry)))
                             (typep (cdr entry) '<context-budget>)))
                      budgets))
    (error 'invalid-context-budget
           :reason "Budget entries must be a list of (model-string . <CONTEXT-BUDGET>) pairs."))
  (let ((registry (make-instance '<context-budget-registry>
                                 :default-budget default-budget)))
    (dolist (entry budgets registry)
      (context-budget-register registry (car entry) (cdr entry)))))

(defun context-budget-entries (registry)
  "Return REGISTRY's model budget entries as a fresh association list."
  (check-type registry <context-budget-registry>)
  (mapcar (lambda (entry) (cons (car entry) (cdr entry)))
          (%context-budget-registry-entries registry)))

(defun context-budget-register (registry model budget)
  "Associate MODEL with BUDGET in REGISTRY and return BUDGET."
  (check-type registry <context-budget-registry>)
  (unless (%non-empty-string-p model)
    (error 'invalid-context-budget
           :reason (format nil "Budget model must be a non-empty string, got ~S." model)))
  (check-type budget <context-budget>)
  (let ((entries (%context-budget-registry-entries registry))
        (found nil))
    (setf entries
          (mapcar (lambda (entry)
                    (if (string= (car entry) model)
                        (progn (setf found t)
                               (cons model budget))
                        entry))
                  entries))
    (unless found
      (setf entries (append entries (list (cons model budget)))))
    (setf (%context-budget-registry-entries registry) entries)
    budget))

(defun context-budget-for-model (registry model)
  "Return the exact budget for MODEL or REGISTRY's default budget."
  (check-type registry <context-budget-registry>)
  (unless (%non-empty-string-p model)
    (error 'invalid-context-budget
           :reason (format nil "Model name must be a non-empty string, got ~S." model)))
  (let ((entry (assoc model (%context-budget-registry-entries registry)
                      :test #'string=)))
    (if entry (cdr entry) (context-budget-registry-default registry))))

(defclass <token-meter> ()
  ((model :initarg :model
          :reader token-meter-model)
   (budget :initarg :budget
           :reader token-meter-budget)
   (chars-per-token :initarg :chars-per-token
                    :initform 4
                    :reader token-meter-chars-per-token)
   (message-overhead :initarg :message-overhead
                     :initform 4
                     :reader %token-meter-message-overhead)
   (estimator :initarg :estimator
              :initform nil
              :reader %token-meter-estimator)
   (anchors :initform '()
            :accessor %token-meter-anchors))
  (:documentation "Conservative token estimator calibrated by provider usage anchors."))

(defun make-token-meter (&key model budget (chars-per-token 4)
                              (message-overhead 4) estimator)
  "Create a validated <TOKEN-METER> for MODEL and BUDGET."
  (flet ((invalid (reason)
           (error 'invalid-token-meter :reason reason)))
    (unless (%non-empty-string-p model)
      (invalid (format nil "Token meter model must be a non-empty string, got ~S." model)))
    (unless (typep budget '<context-budget>)
      (invalid (format nil "Token meter budget must be a <CONTEXT-BUDGET>, got ~S." budget)))
    (unless (and (realp chars-per-token) (plusp chars-per-token))
      (invalid (format nil "Chars per token must be a positive real, got ~S."
                       chars-per-token)))
    (unless (and (integerp message-overhead) (>= message-overhead 0))
      (invalid (format nil "Message overhead must be a non-negative integer, got ~S."
                       message-overhead)))
    (unless (or (null estimator)
                (functionp estimator)
                (and (symbolp estimator) (fboundp estimator)))
      (invalid (format nil "Estimator must be NIL, a function, or an fbound symbol, got ~S."
                       estimator)))
    (make-instance '<token-meter>
                   :model model
                   :budget budget
                   :chars-per-token chars-per-token
                   :message-overhead message-overhead
                   :estimator (cond ((null estimator) nil)
                                    ((functionp estimator) estimator)
                                    (t (symbol-function estimator))))))

(defun make-token-meter-for-model (registry model &rest keys)
  "Create a <TOKEN-METER> using the budget resolved for MODEL from REGISTRY."
  (apply #'make-token-meter
         :model model
         :budget (context-budget-for-model registry model)
         keys))

(defun token-meter-anchors (meter)
  "Return a fresh copy of METER's provider usage anchors, newest first."
  (check-type meter <token-meter>)
  (mapcar #'copy-list (%token-meter-anchors meter)))

(defun token-meter-reset-anchors (meter)
  "Clear METER's usage anchors and return METER."
  (check-type meter <token-meter>)
  (setf (%token-meter-anchors meter) '())
  meter)

(defun estimate-text-tokens (meter text &key (minimum 0))
  "Return a conservative token estimate for TEXT using METER."
  (check-type meter <token-meter>)
  (unless (stringp text)
    (error 'invalid-token-meter
           :reason (format nil "Text must be a string, got ~S." text)))
  (unless (and (integerp minimum) (>= minimum 0))
    (error 'invalid-token-meter
           :reason (format nil "Minimum must be a non-negative integer, got ~S." minimum)))
  (let ((estimator (%token-meter-estimator meter)))
    (max minimum
         (if estimator
             (let ((value (funcall estimator meter text)))
               (unless (and (integerp value) (>= value 0))
                 (error 'invalid-token-meter
                        :reason (format nil "Token estimator returned ~S, expected a non-negative integer."
                                        value)))
               value)
             (ceiling (length text) (token-meter-chars-per-token meter))))))

(defun %estimate-tool-call-tokens (meter tool-call)
  (estimate-text-tokens
   meter
   (%canonical-sexp-string
    (list :tool-call
          (tool-call-id tool-call)
          (tool-call-name tool-call)
          (tool-call-arguments tool-call)))
   :minimum 1))

(defun estimate-message-tokens (meter message)
  "Return a conservative token estimate for MESSAGE with METER."
  (check-type meter <token-meter>)
  (check-type message <message>)
  (let ((tokens (%token-meter-message-overhead meter)))
    (incf tokens (estimate-text-tokens meter (message-content message)))
    (when (message-tool-call-id message)
      (incf tokens (estimate-text-tokens meter (message-tool-call-id message))))
    (when (message-tool-name message)
      (incf tokens (estimate-text-tokens meter (symbol-name (message-tool-name message)))))
    (dolist (tool-call (message-tool-calls message))
      (incf tokens (%estimate-tool-call-tokens meter tool-call)))
    tokens))

(defun estimate-tool-definition-tokens (meter definition)
  "Return a conservative token estimate for tool DEFINITION with METER."
  (check-type meter <token-meter>)
  (check-type definition <tool-definition>)
  (let ((form
          (list :tool-definition
                (tool-definition-id definition)
                (tool-definition-description definition)
                (mapcar (lambda (parameter)
                          (list (tool-parameter-name parameter)
                                (tool-parameter-type parameter)
                                (tool-parameter-description parameter)
                                (tool-parameter-required-p parameter)))
                        (tool-definition-parameters definition)))))
    (estimate-text-tokens meter (%canonical-sexp-string form) :minimum 1)))

(defun %estimate-request-heuristic (meter request)
  (check-type meter <token-meter>)
  (check-type request <completion-request>)
  (let ((tokens (%token-meter-message-overhead meter)))
    (dolist (message (completion-request-messages request))
      (incf tokens (estimate-message-tokens meter message)))
    (dolist (tool (completion-request-tools request))
      (incf tokens (estimate-tool-definition-tokens meter tool)))
    tokens))

(defun %token-meter-calibration-factor (meter)
  (let ((anchors (%token-meter-anchors meter)))
    (if anchors
        (max 1.0d0
             (reduce #'max anchors
                     :key (lambda (anchor)
                            (coerce (getf anchor :ratio 1.0d0) 'double-float))))
        1.0d0)))

(defun estimate-request-tokens (meter request)
  "Return a conservative token estimate for REQUEST, calibrated by usage anchors."
  (check-type meter <token-meter>)
  (check-type request <completion-request>)
  (let* ((heuristic (%estimate-request-heuristic meter request))
         (factor (%token-meter-calibration-factor meter)))
    (max 1 (ceiling (* heuristic factor)))))

(defun token-meter-request-estimate (meter request)
  "Alias for ESTIMATE-REQUEST-TOKENS."
  (estimate-request-tokens meter request))

(defun %request-fingerprint (request)
  (%context-digest
   (list :model (completion-request-model request)
         :messages (mapcar (lambda (message)
                             (list (message-role message)
                                   (message-content message)
                                   (mapcar (lambda (call)
                                             (list (tool-call-id call)
                                                   (tool-call-name call)
                                                   (tool-call-arguments call)))
                                           (message-tool-calls message))
                                   (message-tool-call-id message)
                                   (message-tool-name message)))
                           (completion-request-messages request))
         :tools (mapcar #'tool-definition-id (completion-request-tools request)))))

(defun token-meter-record-usage (meter request usage &key (max-anchors 8))
  "Record a provider usage anchor for REQUEST and return the anchor plist.

Only prompt token usage calibrates input estimates. The calibration factor is
clamped to at least 1.0 so provider anchors never make estimates less
conservative than the heuristic baseline."
  (check-type meter <token-meter>)
  (check-type request <completion-request>)
  (unless (typep usage '<token-usage>)
    (error 'invalid-token-meter
           :reason (format nil "Usage must be a <TOKEN-USAGE>, got ~S." usage)))
  (unless (and (integerp max-anchors) (plusp max-anchors))
    (error 'invalid-token-meter
           :reason (format nil "Max anchors must be a positive integer, got ~S."
                           max-anchors)))
  (let ((prompt (token-usage-prompt-tokens usage)))
    (when (and (integerp prompt) (plusp prompt))
      (let* ((estimated (max 1 (%estimate-request-heuristic meter request)))
             (ratio (max 1.0d0 (/ (coerce prompt 'double-float)
                                  (coerce estimated 'double-float))))
             (anchor (list :model (token-meter-model meter)
                           :estimated-tokens estimated
                           :prompt-tokens prompt
                           :ratio ratio
                           :request-digest (%request-fingerprint request))))
        (let ((all (cons anchor (%token-meter-anchors meter))))
          (setf (%token-meter-anchors meter)
                (subseq all 0 (min max-anchors (length all)))))
        anchor))))

(defun context-budget-pressure (budget estimated-tokens &key request-max-tokens)
  "Classify token pressure for ESTIMATED-TOKENS under BUDGET."
  (check-type budget <context-budget>)
  (unless (and (integerp estimated-tokens) (>= estimated-tokens 0))
    (error 'invalid-context-budget
           :reason (format nil "Estimated tokens must be a non-negative integer, got ~S."
                           estimated-tokens)))
  (unless (or (null request-max-tokens)
              (and (integerp request-max-tokens) (plusp request-max-tokens)))
    (error 'invalid-context-budget
           :reason (format nil "Request max tokens must be NIL or a positive integer, got ~S."
                           request-max-tokens)))
  (let* ((reserve (max (context-budget-output-reserve budget)
                       (or request-max-tokens 0)))
         (available (max 1 (- (context-budget-context-window budget) reserve)))
         (ratio (coerce (/ (float estimated-tokens 1.0d0)
                           (float available 1.0d0))
                        'double-float))
         (pressure (context-budget-pressure-threshold budget))
         (critical (context-budget-critical-threshold budget))
         (level (cond ((>= ratio critical) :critical)
                      ((>= ratio pressure) :elevated)
                      (t :normal))))
    (list :level level
          :ratio ratio
          :estimated-tokens estimated-tokens
          :available-tokens available
          :context-window (context-budget-context-window budget)
          :output-reserve (context-budget-output-reserve budget)
          :request-max-tokens request-max-tokens
          :pressure-threshold pressure
          :critical-threshold critical)))

(defun token-meter-pressure (meter request)
  "Return a pressure plist for REQUEST under METER's budget."
  (check-type meter <token-meter>)
  (check-type request <completion-request>)
  (context-budget-pressure
   (token-meter-budget meter)
   (estimate-request-tokens meter request)
   :request-max-tokens (completion-request-max-tokens request)))
