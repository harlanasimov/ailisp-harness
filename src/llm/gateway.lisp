(in-package #:lisp-harness.llm)

;;; Model gateway: middleware-driven request lifecycle, routing/fallback, capability
;;; validation, retries, token/cost accounting, and telemetry instrumentation.

(defun %gateway-invalid (reason &optional (code :invalid-gateway-config))
  (error 'model-gateway-error :reason reason :code code))

(defun %gateway-check-open (gateway)
  (check-type gateway <model-gateway>)
  (when (eq (gateway-state gateway) :closed)
    (%gateway-invalid "Model gateway is closed." :closed)))

(defun %gateway-effective-registry (gateway)
  (or (model-gateway-provider-registry gateway)
      (let ((context (model-gateway-context gateway)))
        (if context
            (context-provider-registry context)
            (error 'provider-registry-missing)))))

(defun %gateway-top-provider (gateway provider-id)
  (unless (and (symbolp provider-id) provider-id)
    (%gateway-invalid (format nil "Provider id must be a non-nil symbol, got ~S."
                              provider-id)
                      :invalid-request))
  (let ((registry (%gateway-effective-registry gateway)))
    (or (provider-registry-find registry provider-id)
        (error 'unknown-provider :provider-id provider-id))))

(defun %gateway-collector (gateway)
  (or (model-gateway-telemetry-collector gateway)
      (current-telemetry-collector)))

(defun %gateway-octet-pairs (pairs)
  (loop for (key value) on pairs by #'cddr
        when (not (null value))
          append (list key value)))

(defun %gateway-record-metric (gateway name kind value attributes)
  (let ((collector (%gateway-collector gateway)))
    (when collector
      (telemetry-collector-record-metric
       collector
       (make-telemetry-metric :context (current-telemetry-context)
                              :name name
                              :kind kind
                              :value value
                              :attributes (copy-tree attributes))))))

(defun %gateway-bump-stats (gateway &key (requests 0) (attempts 0) (retries 0)
                                      (fallbacks 0) (prompt-tokens 0)
                                      (completion-tokens 0) (total-tokens 0)
                                      cost)
  (with-lock ((%gateway-stats-lock gateway))
    (let* ((stats (%gateway-stats gateway))
           (cost-totals (copy-tree (getf stats :cost-totals)))
           (effective-cost (and cost (getf cost :available-p) cost)))
      (when effective-cost
        (let* ((currency (or (getf cost :currency) "USD"))
               (entry (assoc currency cost-totals :test #'equal))
               (new-total (+ (or (cdr entry) 0) (getf cost :total-cost 0))))
          (if entry
              (setf (cdr entry) new-total)
              (setf cost-totals (append cost-totals (list (cons currency new-total)))))))
      (setf (%gateway-stats gateway)
            (list :requests (+ (getf stats :requests) requests)
                  :attempts (+ (getf stats :attempts) attempts)
                  :retries (+ (getf stats :retries) retries)
                  :fallbacks (+ (getf stats :fallbacks) fallbacks)
                  :prompt-tokens (+ (getf stats :prompt-tokens) prompt-tokens)
                  :completion-tokens (+ (getf stats :completion-tokens)
                                        completion-tokens)
                  :total-tokens (+ (getf stats :total-tokens) total-tokens)
                  :cost-totals cost-totals)))))

(defun %pricing-value (value provider-id model)
  (cond
    ((null value) nil)
    ((typep value '<model-pricing>) value)
    ((and (listp value) (keywordp (first value))
          (not (null (getf value :input-per-million))))
     (apply #'make-model-pricing value))
    (t
     (%gateway-invalid
      (format nil "Invalid pricing entry for ~S/~S: ~S." provider-id model value)
      :invalid-pricing))))

(defun %gateway-resolve-pricing (gateway provider-id model)
  (let ((pricing (model-gateway-pricing gateway)))
    (cond
      ((null pricing) nil)
      ((typep pricing '<model-pricing>) pricing)
      ((functionp pricing)
       (%pricing-value (funcall pricing provider-id model) provider-id model))
      ((listp pricing)
       (if (and (keywordp (first pricing))
                (not (null (getf pricing :input-per-million))))
           (%pricing-value pricing provider-id model)
           (loop for entry in pricing
                 when (consp entry)
                   do (let ((key (car entry))
                            (value (cdr entry)))
                        (when (or (equal key (cons provider-id model))
                                  (eq key provider-id)
                                  (equal key model)
                                  (eq key :default))
                          (return (%pricing-value value provider-id model)))))))
      (t nil))))

(defun %gateway-request-attributes (gateway context status
                                    &key response usage usage-source cost
                                         finish-reason stream-metrics operation)
  (declare (ignore gateway))
  (%gateway-octet-pairs
   (list :lisp_harness.component "model-gateway"
         :model.request.id (request-context-id context)
         :model.provider (or (request-context-selected-provider context)
                             (request-context-provider-id context))
         :model.name (or (request-context-selected-model context)
                         (and response (completion-response-model response)))
         :model.operation operation
         :model.status status
         :model.finish-reason (or finish-reason
                                  (and response
                                       (completion-response-finish-reason response)))
         :model.prompt-tokens (and usage (token-usage-prompt-tokens usage))
         :model.completion-tokens (and usage (token-usage-completion-tokens usage))
         :model.total-tokens (and usage (token-usage-total-tokens usage))
         :model.usage-source usage-source
         :model.cost.source (and cost (getf cost :source))
         :model.cost.total (and cost (getf cost :total-cost))
         :model.cost.currency (and cost (getf cost :currency))
         :model.attempts (length (request-context-attempts context))
         :model.retries (request-context-retry-count context)
         :model.fallbacks (request-context-fallback-count context)
         :model.stream-p (request-context-stream-p context)
         :model.stream.time-to-first-token
         (and stream-metrics (getf stream-metrics :time-to-first-token))
         :model.stream.chunk-count
         (and stream-metrics (getf stream-metrics :chunk-count))
         :model.stream.duration
         (and stream-metrics (getf stream-metrics :duration-seconds))
         :model.stream.interruption-reason
         (and stream-metrics (getf stream-metrics :interruption-reason))
         :trace.id (request-context-trace-id context)
         :trace.span.id (request-context-span-id context)
         :trace.parent_span.id (request-context-parent-span-id context)
         :correlation.id (request-context-correlation-id context)
         :session.id (request-context-session-id context)
         :agent.id (request-context-agent-id context)
         :run.id (request-context-run-id context)
         :task.id (request-context-task-id context))))

(defun %gateway-start-request-span (gateway context name operation)
  (let* ((base (or (request-context-telemetry-context context)
                   (current-telemetry-context)
                   (make-telemetry-context :request-id (request-context-id context))))
         (span-id (make-span-id
                   (list :model-request (request-context-id context)
                         (request-context-trace-id context)
                         name operation (platform-now))))
         (child (telemetry-context-child
                 base
                 :span-id span-id
                 :request-id (request-context-id context)
                 :metadata (list :gateway.span name)))
         (span (make-telemetry-span
                :context child
                :name name
                :kind :model
                :attributes (%gateway-request-attributes
                             gateway context :running
                             :operation operation)
                :started-at (request-context-started-at context)
                :start-universal-time
                (request-context-started-universal-time context))))
    (%request-context-set-telemetry context child)
    span))

(defun %gateway-finish-request-span (gateway context span status
                                     &key response usage usage-source cost
                                          finish-reason stream-metrics operation)
  (setf (telemetry-span-attributes span)
        (%gateway-request-attributes gateway context status
                                      :response response
                                      :usage usage
                                      :usage-source usage-source
                                      :cost cost
                                      :finish-reason finish-reason
                                      :stream-metrics stream-metrics
                                      :operation operation))
  (finish-telemetry-span span :status status)
  (when (telemetry-span-context span)
    (let ((*telemetry-context* (telemetry-span-context span)))
      (record-telemetry-span span (%gateway-collector gateway)))))

(defun %gateway-record-attempt (gateway context attempt)
  (%request-context-add-attempt context attempt)
  (%gateway-bump-stats gateway :attempts 1)
  (%gateway-record-metric gateway "model.attempts" :counter 1
                          (%gateway-octet-pairs
                           (list :provider-id (getf attempt :provider-id)
                                 :model (getf attempt :model)
                                 :operation (getf attempt :operation)
                                 :status (getf attempt :status)
                                 :reason (getf attempt :reason))))
  attempt)

(defun %request-capability-requirements (request operation)
  (let ((features '()))
    (flet ((need (feature)
             (unless (member feature features :test #'eq)
               (push feature features))))
      (case operation
        (:stream (need :streaming))
        (:stream-v2 (need :streaming-v2)))
      (when (completion-request-tools request)
        (need :tools))
      (when (some (lambda (message)
                    (member (message-role message) '(:system :developer) :test #'eq))
                  (completion-request-messages request))
        (need :system-prompt))
      (when (completion-request-temperature request)
        (need :temperature))
      (when (completion-request-max-tokens request)
        (need :max-tokens))
      (dolist (message (completion-request-messages request))
        (dolist (block (message-content-blocks message))
          (cond
            ((typep block '<image-block>) (need :images))
            ((typep block '<file-block>) (need :files))
            ((typep block '<audio-block>) (need :audio))
            ((typep block '<video-block>) (need :video))
            ((typep block '<document-block>) (need :documents))))))
    (nreverse features)))

(defun %request-feature-p (request operation feature)
  (member feature (%request-capability-requirements request operation) :test #'eq))

(defun %validate-request-capability (provider provider-id model request operation)
  (let ((capability (handler-case (provider-model-capability provider model)
                      (error () nil))))
    (when capability
      (dolist (feature (%request-capability-requirements request operation))
        (unless (model-capability-feature-p capability feature)
          (error 'model-capability-error
                 :provider-id provider-id
                 :kind :invalid-request
                 :code :unsupported-capability
                 :message (format nil "Model ~S (provider ~S) does not support feature ~S."
                                  model provider-id feature)
                 :feature feature
                 :model model)))
      (let ((window (model-capability-context-window capability))
            (max-output (model-capability-max-output-tokens capability))
            (estimated (estimate-request-input-tokens request))
            (requested-max (completion-request-max-tokens request)))
        (when (and window (> estimated window))
          (error 'model-capability-error
                 :provider-id provider-id
                 :kind :invalid-request
                 :code :context-window-exceeded
                 :message (format nil "Estimated prompt tokens ~D exceed model context window ~D."
                                  estimated window)
                 :feature :context-window
                 :model model))
        (when (and max-output requested-max (> requested-max max-output))
          (error 'model-capability-error
                 :provider-id provider-id
                 :kind :invalid-request
                 :code :max-output-tokens-exceeded
                 :message (format nil "Requested max tokens ~D exceed model max output ~D."
                                  requested-max max-output)
                 :feature :max-output-tokens
                 :model model))))
  capability))

(defun %gateway-validate-response (provider-id operation result)
  (ecase operation
    (:complete
     (unless (typep result '<completion-response>)
       (error 'provider-response-error
              :provider-id provider-id
              :message (format nil "Provider ~S returned ~S, which is not a <COMPLETION-RESPONSE>."
                               provider-id result))))
    ((:stream :stream-v2)
     (unless (typep result '<llm-stream>)
       (error 'provider-response-error
              :provider-id provider-id
              :code (if (eq operation :stream-v2) :invalid-stream :response)
              :message (format nil "Provider ~S returned ~S, which is not an <LLM-STREAM>."
                               provider-id result)))))
  result)

(defun %gateway-invoke-provider-once (gateway provider provider-id request
                                      operation timeout cancellation-token context)
  (let* ((parent (request-context-telemetry-context context))
         (attributes (%gateway-octet-pairs
                      (list :provider-id provider-id
                            :model (completion-request-model request)
                            :operation operation
                            :request-id (request-context-id context)
                            :trace.id (request-context-trace-id context)
                            :correlation.id (request-context-correlation-id context)))))
    (call-with-telemetry-span
     (format nil "model.attempt.~A" (string-downcase (symbol-name operation)))
     :model
     (lambda ()
       (%call-provider-operation-once
        provider-id
        (lambda ()
          (let ((result
                  (ecase operation
                    (:complete (provider-complete provider request))
                    (:stream (provider-stream provider request))
                    (:stream-v2 (provider-stream-v2 provider request)))))
            (%gateway-validate-response provider-id operation result)
            (if (member operation '(:stream :stream-v2) :test #'eq)
                (%wrap-stream-guards result timeout provider-id cancellation-token)
                result)))
        timeout))
     :attributes attributes
     :context parent
     :collector (%gateway-collector gateway))))

(defun %gateway-invoke-direct-provider (gateway provider request context
                                       operation timeout cancellation-token)
  (let* ((provider-id (provider-id provider))
         (attempt-index (1+ (length (request-context-attempts context))))
         (model (completion-request-model request)))
    (handler-case
        (progn
          (%validate-request-capability provider provider-id model request operation)
          (let ((result (%gateway-invoke-provider-once
                         gateway provider provider-id request operation
                         timeout cancellation-token context)))
            (setf (request-context-selected-provider context) provider-id
                  (request-context-selected-model context)
                  (or (and (typep result '<completion-response>)
                           (completion-response-model result))
                      model))
            (%gateway-record-attempt
             gateway context
             (list :attempt-index attempt-index
                   :provider-id provider-id
                   :model model
                   :operation operation
                   :status :ok
                   :reason :ok))
            result))
      (provider-error (condition)
        (%gateway-record-attempt
         gateway context
         (append (list :attempt-index attempt-index
                       :provider-id provider-id
                       :model model
                       :operation operation
                       :status (if (typep condition 'model-capability-error)
                                   :ineligible :error)
                       :reason (provider-error-kind condition)
                       :condition-type (prin1-to-string (type-of condition))
                       :code (provider-error-code condition))))
        (error condition))
      (unknown-provider (condition)
        (%gateway-record-attempt
         gateway context
         (list :attempt-index attempt-index
               :provider-id provider-id
               :model model
               :operation operation
               :status :error
               :reason :unknown-provider
               :condition-type (prin1-to-string (type-of condition))))
        (error condition)))))

(defun %gateway-invoke-route (gateway route request context operation
                              timeout cancellation-token)
  (let ((targets (routing-provider-targets route))
        (resolved '())
        (attempt-number 0)
        (last-error nil)
        (saw-ineligible nil))
    (labels ((store-attempts ()
               (setf (%routing-provider-last-attempts route)
                     (nreverse (copy-list resolved))))
             (record (record)
               (push record resolved)
               (store-attempts)
               (%gateway-record-attempt
                gateway context
                (append (copy-list record)
                        (list :operation operation
                              :attempt-index (getf record :target-index)))))
             (fallback (condition from-target to-target index &key reason)
               (incf (request-context-fallback-count context))
               (%gateway-bump-stats gateway :fallbacks 1)
               (%gateway-record-metric
                gateway "model.fallbacks" :counter 1
                (%gateway-octet-pairs
                 (list :route-id (provider-id route)
                       :from-provider-id (model-route-target-provider-id from-target)
                       :to-provider-id (model-route-target-provider-id to-target)
                       :reason (or reason (%routing-condition-kind condition)))))
               (%routing-notify-fallback route condition from-target to-target
                                         index :reason reason)))
      (dolist (target targets)
        (incf attempt-number)
        (let* ((target-pid (model-route-target-provider-id target))
               (target-model (model-route-target-model target))
               (next-target (nth attempt-number targets)))
          (handler-case
              (multiple-value-bind (target-request target-provider effective-model ineligible)
                  (%routing-target-request route target request)
                (unless target-provider
                  (error 'unknown-provider :provider-id target-pid))
                (if ineligible
                    (progn
                      (setf saw-ineligible t)
                      (record (%routing-attempt-record
                               attempt-number target target-pid
                               effective-model :ineligible
                               :reason ineligible))
                      (when next-target
                        (fallback
                         (make-provider-error
                          :invalid-request (provider-id route)
                          :code :ineligible
                          :message (format nil "Route target ~S is ineligible for this request."
                                           target-pid))
                         target next-target attempt-number
                         :reason :ineligible)))
                    (handler-case
                        (progn
                          (%validate-request-capability
                           target-provider target-pid effective-model
                           target-request operation)
                          (let ((result (%gateway-invoke-provider-once
                                         gateway target-provider target-pid
                                         target-request operation timeout
                                         cancellation-token context)))
                            (setf (request-context-selected-provider context) target-pid
                                  (request-context-selected-model context) effective-model)
                            (record (%routing-attempt-record
                                     attempt-number target target-pid
                                     effective-model :ok :reason :ok))
                            (return-from %gateway-invoke-route result)))
                      (model-capability-error (condition)
                        (setf saw-ineligible t last-error condition)
                        (record (%routing-attempt-record
                                 attempt-number target target-pid
                                 effective-model :ineligible
                                 :reason (list :missing-feature
                                               (model-capability-error-feature condition))
                                 :condition condition))
                        (if next-target
                            (fallback condition target next-target attempt-number
                                      :reason :ineligible)
                            (return-from %gateway-invoke-route
                              (error condition)))))))
            (provider-error (condition)
              (setf last-error condition)
              (record (%routing-attempt-record
                       attempt-number target target-pid target-model :error
                       :reason (%routing-condition-kind condition)
                       :condition condition))
              (if (and next-target
                       (member (%routing-condition-kind condition)
                               (routing-provider-fallback-on route)))
                  (fallback condition target next-target attempt-number)
                  (error condition)))
            (unknown-provider (condition)
              (setf last-error condition)
              (record (%routing-attempt-record
                       attempt-number target target-pid target-model :error
                       :reason :unknown-provider
                       :condition condition))
              (if (and next-target
                       (member :unknown-provider
                               (routing-provider-fallback-on route)))
                  (fallback condition target next-target attempt-number)
                  (error condition)))
            (error (condition)
              (when (typep condition 'invalid-model-route)
                (error condition))
              (let ((wrapped (make-provider-error
                              :unexpected (or target-pid (provider-id route))
                              :code :unexpected
                              :message (format nil "Unexpected model route target error: ~A"
                                               condition)
                              :cause condition)))
                (setf last-error wrapped)
                (record (%routing-attempt-record
                         attempt-number target target-pid target-model :error
                         :reason :unexpected
                         :condition wrapped))
                (if (and next-target
                         (member :unexpected (routing-provider-fallback-on route)))
                    (fallback wrapped target next-target attempt-number)
                    (error wrapped)))))))
      (store-attempts)
      (cond
        (last-error (error last-error))
        (saw-ineligible
         (error 'provider-invalid-request-error
                :provider-id (provider-id route)
                :code :no-eligible-target
                :message (format nil "No model route target for ~S satisfies the request requirements."
                                 (provider-id route))))
        (t
         (error 'provider-invalid-request-error
                :provider-id (provider-id route)
                :code :no-eligible-target
                :message (format nil "No model route target is available for ~S ~A."
                                 (provider-id route) operation)))))))

(defun %gateway-operation-name (operation)
  (ecase operation
    (:complete "complete")
    (:stream "stream")
    (:stream-v2 "stream-v2")))

(defun %gateway-invoke-selected (gateway provider request context operation
                                 timeout cancellation-token)
  (if (typep provider '<routing-provider>)
      (%gateway-invoke-route gateway provider request context operation
                             timeout cancellation-token)
      (%gateway-invoke-direct-provider gateway provider request context
                                       operation timeout cancellation-token)))

(defun %gateway-invoke-with-retry (gateway provider request context operation
                                   retry-policy timeout cancellation-token
                                   sleep-function)
  (let ((operation-name (%gateway-operation-name operation))
        (sleep-fn (or sleep-function #'platform-sleep)))
    (flet ((invoke ()
             (%gateway-invoke-selected gateway provider request context operation
                                       timeout cancellation-token)))
      (if retry-policy
          (let* ((diagnostics-context (model-gateway-context gateway))
                 (diagnostics-callback
                   (and diagnostics-context
                        (%retry-diagnostics-callback
                         diagnostics-context (provider-id provider) operation-name))))
            (call-with-retry
             (provider-id provider)
             #'invoke
             :policy retry-policy
             :sleep-function sleep-fn
             :on-retry
             (lambda (condition attempt delay)
               (incf (request-context-retry-count context))
               (%gateway-bump-stats gateway :retries 1)
               (%gateway-record-metric
                gateway "model.retries" :counter 1
                (%gateway-octet-pairs
                 (list :provider-id (provider-id provider)
                       :operation operation
                       :attempt attempt
                       :reason (%routing-condition-kind condition))))
               (when diagnostics-callback
                 (funcall diagnostics-callback condition attempt delay)))))
          (invoke)))))

(defun %gateway-run-middleware (gateway request context terminal)
  (labels ((run-next (remaining current-request)
             (if (null remaining)
                 (let ((*telemetry-context*
                         (request-context-telemetry-context context)))
                   (funcall terminal current-request))
                 (let ((*telemetry-context*
                         (request-context-telemetry-context context)))
                   (process-model-request
                    (first remaining) gateway current-request context
                    (lambda (next-request)
                      (run-next (rest remaining) next-request)))))))
    (run-next (model-gateway-middleware gateway) request)))

(defun %gateway-account-complete (gateway context request response)
  (multiple-value-bind (usage usage-source)
      (model-usage-accounting request
                              :usage (completion-response-usage response)
                              :response response)
    (let* ((provider-id (or (request-context-selected-provider context)
                            (request-context-provider-id context)))
           (model (or (request-context-selected-model context)
                      (completion-response-model response)))
           (pricing (%gateway-resolve-pricing gateway provider-id model))
           (cost (compute-model-cost pricing usage :usage-source usage-source)))
      (setf (request-context-usage context) usage
            (request-context-usage-source context) usage-source
            (request-context-cost context) cost
            (request-context-finish-reason context)
            (completion-response-finish-reason response)
            (request-context-duration-seconds context)
            (max 0 (- (platform-now) (request-context-started-at context)))
            (request-context-ended-p context) t)
      (%gateway-bump-stats
       gateway
       :requests 1
       :prompt-tokens (or (token-usage-prompt-tokens usage) 0)
       :completion-tokens (or (token-usage-completion-tokens usage) 0)
       :total-tokens (or (token-usage-total-tokens usage) 0)
       :cost cost)
      (%gateway-record-metric
       gateway "model.requests" :counter 1
       (%gateway-octet-pairs
        (list :provider-id provider-id
              :model model
              :status :ok
              :usage-source usage-source)))
      (%gateway-record-metric
       gateway "model.tokens.prompt" :counter
       (or (token-usage-prompt-tokens usage) 0)
       (%gateway-octet-pairs (list :provider-id provider-id :model model)))
      (%gateway-record-metric
       gateway "model.tokens.completion" :counter
       (or (token-usage-completion-tokens usage) 0)
       (%gateway-octet-pairs (list :provider-id provider-id :model model)))
      (%gateway-record-metric
       gateway "model.tokens.total" :counter
       (or (token-usage-total-tokens usage) 0)
       (%gateway-octet-pairs (list :provider-id provider-id :model model)))
      (when (and cost (getf cost :available-p))
        (%gateway-record-metric
         gateway "model.cost.estimated" :gauge (getf cost :total-cost)
         (%gateway-octet-pairs
          (list :provider-id provider-id
                :model model
                :currency (getf cost :currency)
                :usage-source usage-source))))
      (%gateway-record-metric
       gateway "model.duration.seconds" :gauge
       (request-context-duration-seconds context)
       (%gateway-octet-pairs
        (list :provider-id provider-id :model model :status :ok)))
      (values usage usage-source cost))))

(defun %gateway-record-failure (gateway context condition &key operation)
  (setf (request-context-error context)
        (prin1-to-string (type-of condition))
        (request-context-duration-seconds context)
        (max 0 (- (platform-now) (request-context-started-at context)))
        (request-context-ended-p context) t)
  (%gateway-bump-stats gateway :requests 1)
  (%gateway-record-metric
   gateway "model.requests" :counter 1
   (%gateway-octet-pairs
    (list :provider-id (or (request-context-selected-provider context)
                           (request-context-provider-id context))
          :model (request-context-selected-model context)
          :operation operation
          :status :error
          :reason (and (typep condition 'provider-error)
                       (provider-error-kind condition)))))
  (%gateway-record-metric
   gateway "model.duration.seconds" :gauge
   (request-context-duration-seconds context)
   (%gateway-octet-pairs
    (list :provider-id (or (request-context-selected-provider context)
                           (request-context-provider-id context))
          :model (request-context-selected-model context)
          :operation operation
          :status :error))))

(defun %gateway-prepare-context (gateway provider provider-id request request-context
                                 cancellation-token deadline stream-p policy)
  (declare (ignore gateway))
  (let ((context (or request-context
                     (make-model-request-context
                      :provider-id provider-id
                      :selected-provider (provider-id provider)
                      :selected-model (completion-request-model request)
                      :cancellation-token cancellation-token
                      :deadline deadline
                      :stream-p stream-p
                      :metadata (when policy (list :policy policy))))))
    (when request-context
      (setf (request-context-provider-id context) provider-id
            (request-context-selected-provider context) (provider-id provider)
            (request-context-selected-model context)
            (or (request-context-selected-model context)
                (completion-request-model request)))
      (when cancellation-token
        (setf (request-context-cancellation-token context) cancellation-token)))
    (setf (slot-value context 'stream-p) stream-p)
    (when (and policy (not (getf (request-context-metadata context) :policy)))
      (setf (request-context-metadata context)
            (append (list :policy policy) (request-context-metadata context))))
    context))

;;; Gateway stream wrapper

(defclass <gateway-llm-stream> (<llm-stream>)
  ((inner :initarg :inner :reader gateway-llm-stream-inner)
   (gateway :initarg :gateway :reader gateway-llm-stream-gateway)
   (context :initarg :context :reader gateway-llm-stream-context-slot)
   (span :initarg :span :reader gateway-llm-stream-span)
   (request :initarg :request :reader gateway-llm-stream-request)
   (operation :initarg :operation :reader gateway-llm-stream-operation)
   (chunk-count :initform 0 :accessor %gateway-stream-chunk-count)
   (first-event-at :initform nil :accessor %gateway-stream-first-event-at)
   (text-characters :initform 0 :accessor %gateway-stream-text-characters)
   (usage :initform nil :accessor %gateway-stream-usage)
   (finish-reason :initform nil :accessor %gateway-stream-finish-reason)
   (finish-error :initform nil :accessor %gateway-stream-finish-error)
   (finished-p :initform nil :accessor %gateway-stream-finished-p)
   (closed-p :initform nil :accessor %gateway-stream-closed-p))
  (:documentation "Instrumented LLM stream wrapper owned by a model gateway request."))

(defun gateway-stream-request-context (stream)
  "Return the <MODEL-REQUEST-CONTEXT> associated with gateway STREAM, or NIL."
  (and (typep stream '<gateway-llm-stream>)
       (gateway-llm-stream-context-slot stream)))

(defun %gateway-stream-metrics (stream)
  (let* ((context (gateway-llm-stream-context-slot stream))
         (started (request-context-started-at context))
         (first-at (%gateway-stream-first-event-at stream)))
    (list :time-to-first-token (and first-at (max 0 (- first-at started)))
          :chunk-count (%gateway-stream-chunk-count stream)
          :duration-seconds (max 0 (- (platform-now) started))
          :interruption-reason
          (and (%gateway-stream-finish-error stream)
               (prin1-to-string (type-of (%gateway-stream-finish-error stream)))))))

(defun %gateway-finish-stream (stream &key status error)
  (unless (%gateway-stream-finished-p stream)
    (setf (%gateway-stream-finished-p stream) t)
    (let* ((gateway (gateway-llm-stream-gateway stream))
           (context (gateway-llm-stream-context-slot stream))
           (request (gateway-llm-stream-request stream))
           (span (gateway-llm-stream-span stream))
           (operation (gateway-llm-stream-operation stream))
           (usage (%gateway-stream-usage stream))
           (metrics (%gateway-stream-metrics stream))
           (effective-status (or status
                                 (if (%gateway-stream-finish-error stream) :error :ok))))
      (multiple-value-bind (accounted usage-source)
          (model-usage-accounting request
                                  :usage usage
                                  :estimated-completion-tokens
                                  (ceiling (%gateway-stream-text-characters stream) 4))
        (let* ((provider-id (or (request-context-selected-provider context)
                                (request-context-provider-id context)))
               (model (or (request-context-selected-model context)
                          (completion-request-model request)))
               (pricing (%gateway-resolve-pricing gateway provider-id model))
               (cost (compute-model-cost pricing accounted :usage-source usage-source)))
          (setf (request-context-usage context) accounted
                (request-context-usage-source context) usage-source
                (request-context-cost context) cost
                (request-context-finish-reason context)
                (or (%gateway-stream-finish-reason stream)
                    (and error :stream-error))
                (request-context-stream-metrics context) metrics
                (request-context-duration-seconds context)
                (getf metrics :duration-seconds)
                (request-context-error context)
                (or error
                    (and (%gateway-stream-finish-error stream)
                         (prin1-to-string
                          (type-of (%gateway-stream-finish-error stream)))))
                (request-context-ended-p context) t)
          (%gateway-finish-request-span gateway context span effective-status
                                        :usage accounted
                                        :usage-source usage-source
                                        :cost cost
                                        :finish-reason (request-context-finish-reason context)
                                        :stream-metrics metrics
                                        :operation operation)
          (%gateway-bump-stats
           gateway
           :requests 1
           :prompt-tokens (or (token-usage-prompt-tokens accounted) 0)
           :completion-tokens (or (token-usage-completion-tokens accounted) 0)
           :total-tokens (or (token-usage-total-tokens accounted) 0)
           :cost cost)
          (%gateway-record-metric
           gateway "model.requests" :counter 1
           (%gateway-octet-pairs
            (list :provider-id provider-id
                  :model model
                  :operation operation
                  :status effective-status
                  :usage-source usage-source)))
          (%gateway-record-metric
           gateway "model.tokens.prompt" :counter
           (or (token-usage-prompt-tokens accounted) 0)
           (%gateway-octet-pairs (list :provider-id provider-id :model model)))
          (%gateway-record-metric
           gateway "model.tokens.completion" :counter
           (or (token-usage-completion-tokens accounted) 0)
           (%gateway-octet-pairs (list :provider-id provider-id :model model)))
          (%gateway-record-metric
           gateway "model.tokens.total" :counter
           (or (token-usage-total-tokens accounted) 0)
           (%gateway-octet-pairs (list :provider-id provider-id :model model)))
          (when (and cost (getf cost :available-p))
            (%gateway-record-metric
             gateway "model.cost.estimated" :gauge (getf cost :total-cost)
             (%gateway-octet-pairs
              (list :provider-id provider-id
                    :model model
                    :currency (getf cost :currency)
                    :usage-source usage-source))))
          (%gateway-record-metric
           gateway "model.stream.time_to_first_token" :gauge
           (or (getf metrics :time-to-first-token) -1)
           (%gateway-octet-pairs (list :provider-id provider-id :model model)))
          (%gateway-record-metric
           gateway "model.stream.chunks" :counter
           (getf metrics :chunk-count)
           (%gateway-octet-pairs (list :provider-id provider-id :model model)))
          (%gateway-record-metric
           gateway "model.duration.seconds" :gauge
           (getf metrics :duration-seconds)
           (%gateway-octet-pairs
            (list :provider-id provider-id :model model :status effective-status))))))))

(defun %gateway-stream-observe-event (stream event)
  (when event
    (incf (%gateway-stream-chunk-count stream))
    (when (null (%gateway-stream-first-event-at stream))
      (setf (%gateway-stream-first-event-at stream) (platform-now)))
    (typecase event
      (<text-delta>
       (incf (%gateway-stream-text-characters stream)
             (length (or (text-delta-text event) ""))))
      (<reasoning-delta>
       (incf (%gateway-stream-text-characters stream)
             (length (or (reasoning-delta-text event) ""))))
      (<usage-event>
       (setf (%gateway-stream-usage stream) (usage-event-usage event)))
      (<stream-finish>
       (when (stream-finish-usage event)
         (setf (%gateway-stream-usage stream) (stream-finish-usage event)))
       (setf (%gateway-stream-finish-reason stream)
             (stream-finish-finish-reason event)
             (%gateway-stream-finish-error stream)
             (stream-finish-error event))
       (%gateway-finish-stream stream
                               :status (if (stream-finish-error event)
                                           :error :ok)
                               :error (stream-finish-error event)))))
  event)

(defmethod llm-stream-next ((stream <gateway-llm-stream>))
  (when (%gateway-stream-closed-p stream)
    (return-from llm-stream-next nil))
  (let ((*telemetry-context* (request-context-telemetry-context
                              (gateway-llm-stream-context-slot stream))))
    (handler-case
        (%gateway-stream-observe-event
         stream (llm-stream-next (gateway-llm-stream-inner stream)))
      (error (condition)
        (%gateway-finish-stream stream
                                :status (if (typep condition 'llm-stream-cancelled)
                                            :cancelled :error)
                                :error condition)
        (error condition)))))

(defmethod llm-stream-close ((stream <gateway-llm-stream>))
  (unless (%gateway-stream-closed-p stream)
    (setf (%gateway-stream-closed-p stream) t)
    (ignore-errors (llm-stream-close (gateway-llm-stream-inner stream)))
    (unless (%gateway-stream-finished-p stream)
      (%gateway-finish-stream stream :status :ok)))
  nil)

(defmethod llm-stream-cancel ((stream <gateway-llm-stream>))
  (setf (%gateway-stream-closed-p stream) t)
  (ignore-errors (llm-stream-cancel (gateway-llm-stream-inner stream)))
  (unless (%gateway-stream-finished-p stream)
    (%gateway-finish-stream stream :status :cancelled
                            :error (make-condition 'llm-stream-cancelled
                                                   :provider-id
                                                   (request-context-selected-provider
                                                    (gateway-llm-stream-context-slot stream))
                                                   :reason "Stream was cancelled.")))
  nil)

(defun %make-gateway-llm-stream (gateway request context inner span operation)
  (make-instance '<gateway-llm-stream>
                 :inner inner
                 :gateway gateway
                 :context context
                 :span span
                 :request request
                 :operation operation))

;;; Public gateway API

(defun gateway-complete (gateway request &key provider-id
                                             (retry-policy nil retry-policy-supplied-p)
                                             (timeout nil timeout-supplied-p)
                                             cancellation-token request-context policy
                                             sleep-function deadline)
  "Complete REQUEST through GATEWAY. Returns (values response request-context)."
  (check-type gateway <model-gateway>)
  (check-type request <completion-request>)
  (%gateway-check-open gateway)
  (let* ((provider (%gateway-top-provider gateway provider-id))
         (retry (if retry-policy-supplied-p
                    retry-policy
                    (model-gateway-default-retry-policy gateway)))
         (effective-timeout (if timeout-supplied-p
                                timeout
                                (model-gateway-default-timeout gateway)))
         (context (%gateway-prepare-context gateway provider provider-id request
                                               request-context cancellation-token
                                               deadline nil policy))
         (span (%gateway-start-request-span gateway context "model.request" :complete))
         (operation :complete))
    (handler-case
        (let* ((terminal
                 (lambda (processed-request)
                   (%gateway-invoke-with-retry
                    gateway provider processed-request context operation
                    retry effective-timeout cancellation-token sleep-function)))
               (response
                 (with-telemetry-context
                     ((request-context-telemetry-context context))
                   (%gateway-run-middleware gateway request context terminal))))
          (unless (typep response '<completion-response>)
            (error 'provider-response-error
                   :provider-id (provider-id provider)
                   :message (format nil "Gateway received ~S, not a <COMPLETION-RESPONSE>."
                                    response)))
          (multiple-value-bind (usage usage-source cost)
              (%gateway-account-complete gateway context request response)
            (%gateway-finish-request-span
             gateway context span :ok
             :response response
             :usage usage
             :usage-source usage-source
             :cost cost
             :operation operation))
          (values response context))
      (error (condition)
        (%gateway-record-failure gateway context condition :operation operation)
        (%gateway-finish-request-span
         gateway context span
         (if (typep condition 'model-request-cancelled) :cancelled :error)
         :operation operation)
        (error condition)))))

(defun gateway-stream (gateway request &key provider-id
                                           (retry-policy nil retry-policy-supplied-p)
                                           (timeout nil timeout-supplied-p)
                                           cancellation-token request-context policy
                                           sleep-function deadline stream-v2)
  "Start a streamed REQUEST through GATEWAY. Returns (values stream request-context)."
  (check-type gateway <model-gateway>)
  (check-type request <completion-request>)
  (%gateway-check-open gateway)
  (let* ((provider (%gateway-top-provider gateway provider-id))
         (retry (if retry-policy-supplied-p
                    retry-policy
                    (model-gateway-default-retry-policy gateway)))
         (effective-timeout (if timeout-supplied-p
                                timeout
                                (model-gateway-default-timeout gateway)))
         (operation (if stream-v2 :stream-v2 :stream))
         (context (%gateway-prepare-context gateway provider provider-id request
                                               request-context cancellation-token
                                               deadline t policy))
         (span (%gateway-start-request-span gateway context "model.request" operation))
         (stream nil))
    (handler-case
        (let ((terminal
                (lambda (processed-request)
                  (%gateway-invoke-with-retry
                   gateway provider processed-request context operation
                   retry effective-timeout cancellation-token sleep-function))))
          (setf stream
                (with-telemetry-context
                    ((request-context-telemetry-context context))
                  (%gateway-run-middleware gateway request context terminal)))
          (unless (typep stream '<llm-stream>)
            (error 'provider-response-error
                   :provider-id (provider-id provider)
                   :message (format nil "Gateway received ~S, not an <LLM-STREAM>."
                                    stream)))
          (let ((wrapped (%make-gateway-llm-stream
                          gateway request context stream span operation)))
            (values wrapped context)))
      (error (condition)
        (%gateway-record-failure gateway context condition :operation operation)
        (%gateway-finish-request-span
         gateway context span
         (if (typep condition 'model-request-cancelled) :cancelled :error)
         :operation operation)
        (error condition)))))

(defun gateway-stream-v2 (gateway request &rest arguments)
  "Start a streaming protocol v2 request through GATEWAY."
  (apply #'gateway-stream gateway request :stream-v2 t arguments))

(defun gateway-resolve-model (gateway model-reference)
  "Resolve MODEL-REFERENCE to a plist describing provider, model, capability, and route status.

MODEL-REFERENCE may be a plist (:PROVIDER-ID ... :MODEL ...), a provider id
symbol, or a model id string shared by a registered provider."
  (check-type gateway <model-gateway>)
  (%gateway-check-open gateway)
  (let* ((registry (%gateway-effective-registry gateway))
         (provider-id nil)
         (model nil))
    (cond
      ((and (listp model-reference) (keywordp (first model-reference)))
       (setf provider-id (getf model-reference :provider-id)
             model (getf model-reference :model)))
      ((symbolp model-reference)
       (setf provider-id model-reference))
      ((stringp model-reference)
       (setf model model-reference))
      (t
       (%gateway-invalid
        (format nil "Invalid model reference ~S." model-reference)
        :invalid-request)))
    (let* ((provider (if provider-id
                         (provider-registry-find registry provider-id)
                         (find-if (lambda (candidate)
                                    (or (equal model
                                               (getf (provider-config-summary candidate)
                                                     :model))
                                        (and model
                                             (provider-model-capability
                                              candidate model))))
                                  (provider-registry-providers registry))))
           (resolved-id (or provider-id (and provider (provider-id provider))))
           (effective-model
             (or model
                 (and provider
                      (let ((summary-model
                              (getf (provider-config-summary provider) :model)))
                        (and (stringp summary-model) summary-model)))))
           (capability (and provider
                            (stringp effective-model)
                            (provider-model-capability provider effective-model))))
      (unless provider
        (error 'unknown-provider :provider-id (or provider-id :unknown)))
      (unless (and (stringp effective-model) (plusp (length effective-model)))
        (error 'provider-invalid-request-error
               :provider-id resolved-id
               :kind :invalid-request
               :code :unknown-model
               :message (format nil "Could not resolve a model for provider ~S."
                                resolved-id)))
      (list :provider-id resolved-id
            :provider provider
            :model effective-model
            :capability capability
            :route-p (typep provider '<routing-provider>)))))

(defun gateway-health (gateway)
  "Return a safe health/diagnostic plist for GATEWAY."
  (check-type gateway <model-gateway>)
  (let ((registry (handler-case (%gateway-effective-registry gateway)
                    (error () nil)))
        (collector (%gateway-collector gateway)))
    (list :ok (not (eq (gateway-state gateway) :closed))
          :name (model-gateway-name gateway)
          :state (gateway-state gateway)
          :closed-p (eq (gateway-state gateway) :closed)
          :provider-ids (and registry (provider-registry-ids registry))
          :route-provider-ids
          (and registry
               (loop for provider in (provider-registry-providers registry)
                     when (typep provider '<routing-provider>)
                       collect (provider-id provider)))
          :middleware (mapcar (lambda (middleware)
                                (if (typep middleware '<model-middleware>)
                                    (list :name (model-middleware-name middleware)
                                          :priority (model-middleware-priority middleware))
                                    (list :name :function :priority 100)))
                              (model-gateway-middleware gateway))
          :telemetry-collector-health (and collector
                                            (telemetry-collector-health collector))
          :stats (model-gateway-stats gateway))))

(defun gateway-close (gateway)
  "Close GATEWAY, rejecting subsequent calls."
  (check-type gateway <model-gateway>)
  (setf (gateway-state gateway) :closed)
  gateway)

(defun gateway-pricing (gateway provider-id model)
  "Return the resolved <MODEL-PRICING> for GATEWAY/PROVIDER-ID/MODEL, or NIL."
  (check-type gateway <model-gateway>)
  (%gateway-resolve-pricing gateway provider-id model))

;;; Context installation helpers

(defun install-model-gateway (context gateway)
  "Install GATEWAY in CONTEXT and return GATEWAY."
  (check-type context <context>)
  (check-type gateway <model-gateway>)
  (context-set context +model-gateway-context-key+ gateway))

(defun context-model-gateway (context &key (create t))
  "Return GATEWAY installed in CONTEXT; when CREATE is true create and install a default gateway."
  (check-type context <context>)
  (or (context-get context +model-gateway-context-key+ nil)
      (when create
        (install-model-gateway context
                               (make-model-gateway :context context)))))

(defun %gateway-for-context (context)
  (or (context-get context +model-gateway-context-key+ nil)
      (make-model-gateway :context context)))

;;; Routing provider adapter methods delegate to the gateway route engine

(defmethod provider-complete ((provider <routing-provider>) request)
  (check-type request <completion-request>)
  (let* ((registry (%routing-provider-registry provider))
         (gateway (make-model-gateway :provider-registry registry
                                      :middleware nil)))
    (gateway-complete gateway request
                      :provider-id (provider-id provider)
                      :retry-policy nil)))

(defmethod provider-stream ((provider <routing-provider>) request)
  (check-type request <completion-request>)
  (let* ((registry (%routing-provider-registry provider))
         (gateway (make-model-gateway :provider-registry registry
                                      :middleware nil)))
    (gateway-stream gateway request
                    :provider-id (provider-id provider)
                    :retry-policy nil)))

(defmethod provider-stream-v2 ((provider <routing-provider>) request)
  (check-type request <completion-request>)
  (let* ((registry (%routing-provider-registry provider))
         (gateway (make-model-gateway :provider-registry registry
                                      :middleware nil)))
    (gateway-stream gateway request
                    :provider-id (provider-id provider)
                    :retry-policy nil
                    :stream-v2 t)))
