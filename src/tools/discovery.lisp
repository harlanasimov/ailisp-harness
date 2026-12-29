(in-package #:ailh-tools)

;;; RFC-0022 tool definition normalization and discovery

(defun %proper-plist-p (value)
  (and (listp value)
       (handler-case (evenp (length value)) (type-error () nil))))

(defun %make-parameter-from-plist (plist)
  (apply #'make-tool-parameter
         (append (list :name (getf plist :name)
                       :type (if (member :type plist) (getf plist :type) t)
                       :description (or (getf plist :description) "")
                       :required-p (if (member :required-p plist)
                                       (getf plist :required-p)
                                       (if (member :required plist)
                                           (getf plist :required)
                                           nil)))
                 (when (member :default plist)
                   (list :default (getf plist :default))))))

(defun normalize-tool-definition (definition)
  "Coerce a TOOL-DEFINITION or descriptor plist into a TOOL-DEFINITION."
  (cond
    ((typep definition 'tool-definition) definition)
    ((%proper-plist-p definition)
     (apply #'make-tool-definition
            (list :id (getf definition :id)
            :description (or (getf definition :description) "")
            :parameters (mapcar #'%make-parameter-from-plist
                                (let ((params (getf definition :parameters)))
                                  (cond ((null params) '())
                                        ((and (listp params)
                                              (every (lambda (item)
                                                       (or (typep item 'tool-parameter)
                                                           (%proper-plist-p item)))
                                                     params))
                                         params)
                                        (t (error 'invalid-tool-definition
                                                  :reason
                                                  "Descriptor :PARAMETERS must be a list of plists or tool parameters.")))))
            :output-type (if (member :output-type definition)
                             (getf definition :output-type)
                             t)
            :output-validator (getf definition :output-validator)
            :content-projector (getf definition :content-projector)
            :timeout (getf definition :timeout)
            :host-mode (or (getf definition :host-mode) :in-process)
            :concurrency-safety (or (getf definition :concurrency-safety) :exclusive)
            :side-effect-p (getf definition :side-effect-p)
            :version (or (getf definition :version) "1.0.0")
            :name (getf definition :name)
            :input-schema (getf definition :input-schema)
            :output-schema (getf definition :output-schema)
            :provider-id (getf definition :provider-id)
            :operation (getf definition :operation)
            :side-effect-class (getf definition :side-effect-class)
            :idempotency (getf definition :idempotency)
            :required-capabilities (getf definition :required-capabilities)
            :security-profile (getf definition :security-profile)
            :error-contract (getf definition :error-contract)
            :tags (getf definition :tags)
            :metadata (getf definition :metadata))))
    (t (error 'invalid-tool-definition
              :reason (format nil "Cannot normalize tool definition ~S." definition)))))

(defclass tool-discovery-request ()
  ((query :initarg :query :initform nil :reader tool-discovery-request-query)
   (capabilities :initarg :capabilities :initform nil
                 :reader tool-discovery-request-capabilities)
   (tool-ids :initarg :tool-ids :initform nil
             :reader tool-discovery-request-tool-ids)
   (tags :initarg :tags :initform nil :reader tool-discovery-request-tags)
   (provider-id :initarg :provider-id :initform nil
                :reader tool-discovery-request-provider-id)
   (provider-kind :initarg :provider-kind :initform nil
                  :reader tool-discovery-request-provider-kind)
   (max-results :initarg :max-results :initform nil
                :reader tool-discovery-request-max-results)
   (include-unavailable-p :initarg :include-unavailable-p :initform nil
                          :reader tool-discovery-request-include-unavailable-p)
   (policy :initarg :policy :initform nil
           :reader tool-discovery-request-policy)
   (metadata :initarg :metadata :initform nil
             :reader tool-discovery-request-metadata))
  (:documentation "Provider-neutral request for RFC-0022 tool discovery."))

(defun make-tool-discovery-request
    (&key query capabilities tool-ids tags provider-id provider-kind
          max-results include-unavailable-p policy metadata)
  "Create and validate a TOOL-DISCOVERY-REQUEST."
  (dolist (entry (list (cons :capabilities capabilities)
                       (cons :tool-ids tool-ids)
                       (cons :tags tags)))
    (unless (and (listp (cdr entry))
                 (every (lambda (item) (and item (symbolp item))) (cdr entry)))
      (error 'invalid-tool-discovery-request
             :reason (format nil "Discovery ~A must be a list of symbols."
                             (car entry)))))
  (unless (or (null query) (stringp query))
    (error 'invalid-tool-discovery-request
           :reason "Discovery query must be NIL or a string."))
  (unless (or (null provider-id) (symbolp provider-id))
    (error 'invalid-tool-discovery-request
           :reason "Discovery provider id must be NIL or a symbol."))
  (unless (or (null provider-kind) (symbolp provider-kind))
    (error 'invalid-tool-discovery-request
           :reason "Discovery provider kind must be NIL or a symbol."))
  (unless (or (null max-results)
              (and (integerp max-results) (plusp max-results)))
    (error 'invalid-tool-discovery-request
           :reason "Discovery max results must be NIL or a positive integer."))
  (make-instance 'tool-discovery-request
                 :query query
                 :capabilities (copy-list capabilities)
                 :tool-ids (copy-list tool-ids)
                 :tags (copy-list tags)
                 :provider-id provider-id
                 :provider-kind provider-kind
                 :max-results max-results
                 :include-unavailable-p (not (null include-unavailable-p))
                 :policy (if policy (copy-list policy) nil)
                 :metadata (if metadata (copy-list metadata) nil)))

(defun coerce-tool-discovery-request (request)
  (cond ((typep request 'tool-discovery-request) request)
        ((null request) (make-tool-discovery-request))
        ((%proper-plist-p request)
         (apply #'make-tool-discovery-request request))
        (t (error 'invalid-tool-discovery-request
                  :reason (format nil "Cannot coerce discovery request ~S." request)))))

(defclass tool-discovery-result ()
  ((tool-id :initarg :tool-id :reader tool-discovery-result-tool-id)
   (definition :initarg :definition :reader tool-discovery-result-definition)
   (provider-id :initarg :provider-id :initform nil
                :reader tool-discovery-result-provider-id)
   (provider :initarg :provider :initform nil
             :reader tool-discovery-result-provider)
   (binding :initarg :binding :initform nil
            :reader tool-discovery-result-binding)
   (score :initarg :score :initform 0 :reader tool-discovery-result-score)
   (reasons :initarg :reasons :initform nil
            :reader tool-discovery-result-reasons)
   (available-p :initarg :available-p :initform nil
                :reader tool-discovery-result-available-p)
   (required-capabilities :initarg :required-capabilities :initform nil
                          :reader tool-discovery-result-required-capabilities)
   (required-permissions :initarg :required-permissions :initform nil
                         :reader tool-discovery-result-required-permissions)
   (required-approval-p :initarg :required-approval-p :initform nil
                        :reader tool-discovery-result-required-approval-p)
   (metadata :initarg :metadata :initform nil
             :reader tool-discovery-result-metadata))
  (:documentation "A ranked tool discovery candidate.

Discovery returns candidates and declared permission needs only; it never
authorizes or executes a tool."))

(defun tool-discovery-result-plist (result)
  "Return a read-only plist representation of RESULT."
  (list :tool-id (tool-discovery-result-tool-id result)
        :definition (tool-discovery-result-definition result)
        :provider-id (tool-discovery-result-provider-id result)
        :score (tool-discovery-result-score result)
        :reasons (copy-list (tool-discovery-result-reasons result))
        :available-p (tool-discovery-result-available-p result)
        :required-capabilities
        (copy-list (tool-discovery-result-required-capabilities result))
        :required-permissions
        (copy-list (tool-discovery-result-required-permissions result))
        :required-approval-p (tool-discovery-result-required-approval-p result)
        :metadata (copy-list (tool-discovery-result-metadata result))))

(defun %request-query-score (definition request)
  (let ((query (tool-discovery-request-query request)))
    (if (null query)
        0
        (let* ((needle (string-upcase query))
               (name (string-upcase (tool-definition-name definition)))
               (id (string-upcase (symbol-name (tool-definition-id definition))))
               (description (string-upcase (tool-definition-description definition))))
          (cond ((string= needle id) 40)
                ((search needle id) 30)
                ((search needle name) 25)
                ((search needle description) 10)
                ((some (lambda (tag)
                         (or (search needle (string-upcase (symbol-name tag)))
                             (search needle (string-downcase (symbol-name tag)))))
                       (append (tool-definition-tags definition)
                               (tool-definition-required-capabilities definition)))
                 8)
                ((null needle) 0)
                (t nil))))))

(defun %definition-side-effect-permission-hints (definition)
  (let ((class (tool-definition-side-effect-class definition))
        (profile (tool-definition-security-profile definition)))
    (remove-duplicates
     (append (copy-list (getf profile :required-permissions))
             (case class
               (:read-only '(:filesystem-read))
               ((:local-write :external-write) '(:filesystem-write))
               (:process '(:process-execute))
               (:network '(:network-access))
               (:destructive '(:process-execute :filesystem-write))
               (otherwise nil)))
     :test #'eq)))

(defun %definition-approval-required-p (definition)
  (or (getf (tool-definition-security-profile definition) :requires-approval-p)
      (member (tool-definition-side-effect-class definition)
              '(:external-write :destructive :process :network) :test #'eq)))

(defgeneric discover-tools (registry request &optional context)
  (:documentation "Discover compatible tools in REGISTRY for REQUEST and CONTEXT.

Returns ranked TOOL-DISCOVERY-RESULT instances. Discovery is read-only and
never grants permissions or executes a tool."))

(defmethod discover-tools ((registry tool-registry) request &optional context)
  (let* ((request (coerce-tool-discovery-request request))
         (provider-registry (cond ((null context) nil)
                                  ((typep context 'tool-provider-registry) context)
                                  ((and (%proper-plist-p context)
                                        (getf context :provider-registry))
                                   (getf context :provider-registry))
                                  (t nil)))
         (results '()))
    (dolist (definition (tool-registry-all-definitions registry))
      (let* ((tool-id (tool-definition-id definition))
             (tool-ids (tool-discovery-request-tool-ids request))
             (provider-id (tool-discovery-request-provider-id request))
             (query-score (%request-query-score definition request)))
        (when (and query-score
                   (or (null tool-ids) (member tool-id tool-ids :test #'eq))
                   (subsetp (tool-discovery-request-tags request)
                            (tool-definition-tags definition) :test #'eq)
                   (or (null provider-id)
                       (eq provider-id (tool-definition-provider-id definition)))
                   (or (null provider-registry)
                       (null provider-id)
                       (find-tool-provider provider-registry provider-id)))
          (multiple-value-bind (provider binding)
              (if provider-registry
                  (select-tool-provider
                   provider-registry tool-id
                   :version (tool-definition-version definition)
                   :capabilities (tool-definition-required-capabilities definition)
                   :context context)
                  (values nil nil))
            (let* ((declared-provider-p (not (null (tool-definition-provider-id definition))))
                   (provider-kind-ok-p
                     (or (null (tool-discovery-request-provider-kind request))
                         (and provider
                              (eq (tool-discovery-request-provider-kind request)
                                  (tool-provider-kind provider)))))
                   (available-p
                     (if provider-registry
                         (and (if declared-provider-p provider t)
                              provider-kind-ok-p)
                         (not (eq (tool-definition-host-mode definition) :unavailable))))
                   (score (+ query-score
                             (* 20 (length (intersection
                                            (tool-discovery-request-capabilities request)
                                            (tool-definition-required-capabilities definition)
                                            :test #'eq)))
                             (if provider
                                 (case (check-tool-provider-health provider context)
                                   (:healthy 25) (:degraded 10) (otherwise 0))
                                 5)
                             (if binding
                                 (max 0 (- 20 (min 20 (tool-binding-priority binding))))
                                 0)))
                   (reasons (append (when (plusp query-score) '(:metadata-match))
                                    (when (and provider
                                               (eq :healthy
                                                   (check-tool-provider-health
                                                    provider context)))
                                      '(:provider-healthy))
                                    (when binding '(:provider-bound))
                                    (unless available-p
                                      '(:provider-unavailable)))))
              (when (or available-p
                        (tool-discovery-request-include-unavailable-p request))
                (push (make-instance 'tool-discovery-result
                                     :tool-id tool-id
                                     :definition definition
                                     :provider-id (or (and provider
                                                           (tool-provider-id provider))
                                                      (tool-definition-provider-id
                                                       definition))
                                     :provider provider
                                     :binding binding
                                     :score score
                                     :reasons reasons
                                     :available-p available-p
                                     :required-capabilities
                                     (copy-list
                                      (tool-definition-required-capabilities
                                       definition))
                                     :required-permissions
                                     (%definition-side-effect-permission-hints
                                      definition)
                                     :required-approval-p
                                     (%definition-approval-required-p definition)
                                     :metadata (copy-list
                                                (tool-definition-metadata definition)))
                      results)))))))
    (let ((ranked (rank-discovery-results (nreverse results))))
      (if (tool-discovery-request-max-results request)
          (subseq ranked 0 (min (length ranked)
                                (tool-discovery-request-max-results request)))
          ranked))))

(defun rank-discovery-results (results)
  "Return RESULTS sorted by score descending, then tool id/version ascending."
  (sort (copy-list results)
        (lambda (left right)
          (let ((ls (tool-discovery-result-score left))
                (rs (tool-discovery-result-score right)))
            (if (= ls rs)
                (let ((li (symbol-name (tool-discovery-result-tool-id left)))
                      (ri (symbol-name (tool-discovery-result-tool-id right))))
                  (if (string= li ri)
                      (string< (tool-definition-version
                                (tool-discovery-result-definition left))
                               (tool-definition-version
                                (tool-discovery-result-definition right)))
                      (string< li ri)))
                (> ls rs))))))

(defgeneric discover-providers (registry request &optional context)
  (:documentation "Discover providers in REGISTRY matching REQUEST and CONTEXT."))

(defmethod discover-providers ((registry tool-provider-registry) request
                               &optional context)
  (let* ((request (coerce-tool-discovery-request request))
         (query (tool-discovery-request-query request))
         (kind (tool-discovery-request-provider-kind request))
         (provider-id (tool-discovery-request-provider-id request)))
    (remove-if-not
     (lambda (provider)
       (and (or (null provider-id)
                (eq provider-id (tool-provider-id provider)))
            (or (null kind) (eq kind (tool-provider-kind provider)))
            (tool-provider-supports-all-capabilities-p
             provider (tool-discovery-request-capabilities request))
            (or (null query)
                (search (string-upcase query)
                        (string-upcase (tool-provider-name provider)))
                (search (string-upcase query)
                        (string-upcase (symbol-name
                                        (tool-provider-id provider))))
                (some (lambda (capability)
                        (search (string-upcase query)
                                (string-upcase (symbol-name capability))))
                      (tool-provider-capabilities provider)))
            (or (tool-discovery-request-include-unavailable-p request)
                (member (check-tool-provider-health provider context)
                        '(:healthy :degraded) :test #'eq))))
     (list-tool-providers registry))))

(defun check-tool-availability (registry tool-id &optional provider-registry context)
  "Inspect whether TOOL-ID is available in REGISTRY without executing it.

Returns a plist with :AVAILABLE-P, :DEFINITION, :PROVIDER-ID, :HEALTH,
:REQUIRED-CAPABILITIES, :REQUIRED-PERMISSIONS, and :REASON."
  (check-type registry tool-registry)
  (let* ((definition (tool-registry-find registry tool-id))
         (declared-provider (and definition
                                 (tool-definition-provider-id definition))))
    (if (null definition)
        (list :available-p nil :definition nil :provider-id nil :health nil
              :required-capabilities nil :required-permissions nil
              :reason :unknown-tool)
        (if provider-registry
            (multiple-value-bind (provider binding)
                (select-tool-provider
                 provider-registry tool-id
                 :version (tool-definition-version definition)
                 :capabilities (tool-definition-required-capabilities definition)
                 :context context)
              (list :available-p (not (null provider))
                    :definition definition
                    :provider-id (and provider (tool-provider-id provider))
                    :binding binding
                    :health (and provider
                                 (check-tool-provider-health provider context))
                    :required-capabilities
                    (copy-list (tool-definition-required-capabilities definition))
                    :required-permissions
                    (%definition-side-effect-permission-hints definition)
                    :required-approval-p
                    (%definition-approval-required-p definition)
                    :reason (if provider
                                (if binding :bound :unbound)
                                (if declared-provider
                                    :provider-unavailable
                                    :no-compatible-provider))))
            (list :available-p (not (eq (tool-definition-host-mode definition)
                                        :unavailable))
                  :definition definition
                  :provider-id declared-provider
                  :health (if declared-provider :unknown :not-applicable)
                  :required-capabilities
                  (copy-list (tool-definition-required-capabilities definition))
                  :required-permissions
                  (%definition-side-effect-permission-hints definition)
                  :required-approval-p (%definition-approval-required-p definition)
                  :reason (if (eq (tool-definition-host-mode definition)
                                  :unavailable)
                              :provider-unavailable
                              :ok))))))
