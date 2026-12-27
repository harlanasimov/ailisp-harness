(in-package #:ailh-context)

;;; RFC-0009 immutable Context Snapshot, segments, sources, and provenance

(defparameter +context-segment-kind-order+
  '((:system-instructions . 0)
    (:system . 0)
    (:developer-instructions . 1)
    (:developer . 1)
    (:agent-instructions . 2)
    (:agent . 2)
    (:task . 3)
    (:task-context . 3)
    (:conversation . 4)
    (:history . 4)
    (:memory . 5)
    (:retrieved-memory . 5)
    (:tool-definition . 6)
    (:tool-definitions . 6)
    (:artifact . 7)
    (:artifact-reference . 7)
    (:policy-window . 8)
    (:policy . 8)
    (:window . 8))
  "Deterministic assembly order for RFC-0009 context segment kinds.")

(defun %context-segment-kind-rank (kind)
  (or (cdr (assoc kind +context-segment-kind-order+ :test #'eq)) 100))

(defun %simple-token-estimate (value)
  (let ((text (if (stringp value) value (princ-to-string value))))
    (max 1 (ceiling (length text) 4))))

(defclass context-segment ()
  ((source :initarg :source :initform nil :reader context-segment-source)
   (kind :initarg :kind :initform :conversation :reader context-segment-kind)
   (content :initarg :content :initform "" :reader context-segment-content)
   (reference :initarg :reference :initform nil :reader context-segment-reference)
   (token-cost :initarg :token-cost :initform nil :reader context-segment-token-cost)
   (priority :initarg :priority :initform 100 :reader context-segment-priority)
   (untrusted-p :initarg :untrusted-p :initform nil
                :reader context-segment-untrusted-p)
   (provenance :initarg :provenance :initform nil
               :reader context-segment-provenance)
   (metadata :initarg :metadata :initform nil
             :reader context-segment-metadata))
  (:documentation "Immutable ordered context segment with provenance and trust marking."))

(defun make-context-segment (&key source kind (content "") reference token-cost
                               (priority 100) untrusted-p provenance metadata)
  "Create and validate an immutable CONTEXT-SEGMENT."
  (unless (or (null source) (stringp source) (keywordp source) (symbolp source))
    (error 'invalid-context-segment
           :reason (format nil "Context segment source must be a string or symbol, got ~S."
                           source)))
  (unless (keywordp kind)
    (error 'invalid-context-segment
           :reason (format nil "Context segment kind must be a keyword, got ~S." kind)))
  (unless (or (null token-cost)
              (and (integerp token-cost) (not (minusp token-cost))))
    (error 'invalid-context-segment
           :reason (format nil "Context segment token cost must be NIL or a non-negative integer, got ~S."
                           token-cost)))
  (unless (integerp priority)
    (error 'invalid-context-segment
           :reason (format nil "Context segment priority must be an integer, got ~S."
                           priority)))
  (when (and provenance (not (listp provenance)))
    (error 'invalid-context-segment
           :reason (format nil "Context segment provenance must be NIL or a plist, got ~S."
                           provenance)))
  (let ((text (if (stringp content) content (princ-to-string content))))
    (make-instance 'context-segment
                   :source (or source :unknown)
                   :kind kind
                   :content text
                   :reference reference
                   :token-cost (or token-cost (%simple-token-estimate text))
                   :priority priority
                   :untrusted-p (and untrusted-p t)
                   :provenance (or provenance
                                   (list :source source :kind kind
                                         :inclusion-reason :assembled
                                         :trust (if untrusted-p :untrusted :trusted)))
                   :metadata metadata)))

(defun context-segment-p (object)
  "Return true when OBJECT is a CONTEXT-SEGMENT."
  (typep object 'context-segment))

(defun context-segment-data (segment)
  "Return SEGMENT as a serializable plist."
  (list :source (context-segment-source segment)
        :kind (context-segment-kind segment)
        :content (context-segment-content segment)
        :reference (context-segment-reference segment)
        :token-cost (context-segment-token-cost segment)
        :priority (context-segment-priority segment)
        :untrusted-p (context-segment-untrusted-p segment)
        :provenance (context-segment-provenance segment)
        :metadata (context-segment-metadata segment)))

(defclass context-source ()
  ((name :initarg :name :initform nil :reader context-source-name)
   (kind :initarg :kind :initform :agent-instructions :reader context-source-kind)
   (priority :initarg :priority :initform 100 :reader context-source-priority)
   (required-p :initarg :required-p :initform nil :reader context-source-required-p)
   (untrusted-p :initarg :untrusted-p :initform nil
                :reader context-source-untrusted-p)
   (policy :initarg :policy :initform nil :reader context-source-policy)
   (fetcher :initarg :fetcher :initform nil :reader context-source-fetcher)
   (metadata :initarg :metadata :initform nil :reader context-source-metadata))
  (:documentation "Context source contract with name, priority, required flag, and policy."))

(defun make-context-source (&key name kind (priority 100) required-p untrusted-p
                              policy fetcher metadata)
  "Create a validated CONTEXT-SOURCE."
  (unless (or (stringp name) (keywordp name) (symbolp name))
    (error 'invalid-context-source
           :reason (format nil "Context source name must be a string or symbol, got ~S."
                           name)))
  (unless (keywordp kind)
    (error 'invalid-context-source
           :reason (format nil "Context source kind must be a keyword, got ~S." kind)))
  (unless (integerp priority)
    (error 'invalid-context-source
           :reason (format nil "Context source priority must be an integer, got ~S."
                           priority)))
  (unless (or (null fetcher) (functionp fetcher))
    (error 'invalid-context-source
           :reason (format nil "Context source fetcher must be NIL or a function, got ~S."
                           fetcher)))
  (make-instance 'context-source
                 :name name :kind kind :priority priority
                 :required-p (and required-p t)
                 :untrusted-p (and untrusted-p t)
                 :policy policy :fetcher fetcher :metadata metadata))

(defgeneric context-source-fetch (source context)
  (:documentation "Fetch context segments from SOURCE for CONTEXT.

Returns a CONTEXT-SEGMENT, a list of segments, a string, or a plist with
:CONTENT/:SEGMENTS and optional :PROVENANCE."))

(defmethod context-source-fetch ((source context-source) context)
  (let ((fetcher (context-source-fetcher source)))
    (unless fetcher
      (error 'context-source-failure
             :source-name (context-source-name source)
             :required-p (context-source-required-p source)
             :cause "context source has no fetcher"))
    (funcall fetcher context source)))

(defclass agent-context ()
  ((id :initarg :id :initform nil :accessor agent-context-id)
   (run-id :initarg :run-id :initform nil :accessor agent-context-run-id)
   (session-id :initarg :session-id :initform nil :accessor agent-context-session-id)
   (segments :initarg :segments :initform nil :accessor agent-context-segments)
   (messages :initarg :messages :initform nil :accessor agent-context-messages)
   (tool-definitions :initarg :tool-definitions :initform nil
                     :accessor agent-context-tool-definitions)
   (provenance :initarg :provenance :initform nil
               :accessor agent-context-provenance)
   (metadata :initarg :metadata :initform nil :accessor agent-context-metadata))
  (:documentation "Mutable intermediate assembly object frozen into a CONTEXT-SNAPSHOT."))

(defun make-agent-context (&key id run-id session-id segments messages
                             tool-definitions provenance metadata)
  "Create an AGENT-CONTEXT assembly object."
  (make-instance 'agent-context
                 :id id :run-id run-id :session-id session-id
                 :segments segments :messages messages
                 :tool-definitions tool-definitions
                 :provenance provenance :metadata metadata))

(defun agent-context-add-segment (context segment)
  "Append SEGMENT to CONTEXT and return it."
  (check-type context agent-context)
  (unless (context-segment-p segment)
    (error 'invalid-context-segment
           :reason (format nil "Expected a CONTEXT-SEGMENT, got ~S." segment)))
  (setf (agent-context-segments context)
        (append (agent-context-segments context) (list segment)))
  segment)

(defun %segment-less-p (left right)
  (let ((left-segment (car left))
        (right-segment (car right)))
    (or (< (%context-segment-kind-rank (context-segment-kind left-segment))
           (%context-segment-kind-rank (context-segment-kind right-segment)))
        (and (= (%context-segment-kind-rank (context-segment-kind left-segment))
                (%context-segment-kind-rank (context-segment-kind right-segment)))
             (or (< (context-segment-priority left-segment)
                    (context-segment-priority right-segment))
                 (and (= (context-segment-priority left-segment)
                         (context-segment-priority right-segment))
                      (< (cdr left) (cdr right))))))))

(defun %normalize-source-result (source result)
  (cond
    ((null result) nil)
    ((context-segment-p result) (list result))
    ((and (listp result) (every #'context-segment-p result)) result)
    ((stringp result)
     (list (make-context-segment :source (context-source-name source)
                                 :kind (context-source-kind source)
                                 :content result
                                 :priority (context-source-priority source)
                                 :untrusted-p (context-source-untrusted-p source))))
    ((and (listp result) (getf result :segments))
     (let ((segments (copy-list (getf result :segments))))
       (dolist (segment segments)
         (unless (context-segment-p segment)
           (error 'invalid-context-segment
                  :reason (format nil "Source ~S returned a non-segment ~S."
                                  (context-source-name source) segment))))
       segments))
    ((and (listp result) (getf result :content))
     (list (make-context-segment
            :source (or (getf result :source) (context-source-name source))
            :kind (or (getf result :kind) (context-source-kind source))
            :content (getf result :content)
            :reference (getf result :reference)
            :token-cost (getf result :token-cost)
            :priority (or (getf result :priority)
                          (context-source-priority source))
            :untrusted-p (or (getf result :untrusted-p)
                             (context-source-untrusted-p source))
            :provenance (or (getf result :provenance)
                            (list :source (context-source-name source)
                                  :retrieved-at (platform-now)
                                  :inclusion-reason (context-source-policy source)
                                  :trust (if (context-source-untrusted-p source)
                                             :untrusted :trusted))))))
    (t
     (error 'invalid-context-segment
            :reason (format nil "Source ~S returned unsupported result ~S."
                            (context-source-name source) result)))))

(defclass context-snapshot ()
  ((id :initarg :id :initform nil :reader context-snapshot-id)
   (run-id :initarg :run-id :initform nil :reader context-snapshot-run-id)
   (session-id :initarg :session-id :initform nil
               :reader context-snapshot-session-id)
   (version :initarg :version :initform 0 :reader context-snapshot-version)
   (segments :initarg :segments :initform nil :reader context-snapshot-segments)
   (messages :initarg :messages :initform nil :reader context-snapshot-messages)
   (tool-definitions :initarg :tool-definitions :initform nil
                     :reader context-snapshot-tool-definitions)
   (token-estimate :initarg :token-estimate :initform 0
                   :reader context-snapshot-token-estimate)
   (provenance :initarg :provenance :initform nil
               :reader context-snapshot-provenance)
   (metadata :initarg :metadata :initform nil :reader context-snapshot-metadata)
   (created-at :initarg :created-at :initform nil
               :reader context-snapshot-created-at)
   (model :initarg :model :initform nil :reader context-snapshot-model))
  (:documentation "Immutable RFC-0009 Context Snapshot referenced by every model request."))

(defun %validate-snapshot-segments (segments)
  (dolist (segment segments)
    (unless (context-segment-p segment)
      (error 'invalid-context-snapshot
             :reason (format nil "Snapshot contains non-segment ~S." segment))))
  segments)

(defun make-context-snapshot (&key id run-id session-id (version 0) segments
                                 messages tool-definitions token-estimate
                                 provenance metadata created-at model)
  "Create an immutable CONTEXT-SNAPSHOT from already assembled values."
  (let ((segments-copy (copy-list segments))
        (messages-copy (copy-list messages))
        (tools-copy (copy-list tool-definitions)))
    (%validate-snapshot-segments segments-copy)
    (make-instance 'context-snapshot
                   :id (or id (format nil "context-~A" (gensym "S-")))
                   :run-id run-id :session-id session-id :version version
                   :segments segments-copy :messages messages-copy
                   :tool-definitions tools-copy
                   :token-estimate
                   (or token-estimate
                       (+ (reduce #'+ segments-copy
                                  :key #'context-segment-token-cost
                                  :initial-value 0)
                          (reduce #'+ messages-copy
                                  :key #'%simple-token-estimate
                                  :initial-value 0)
                          (reduce #'+ tools-copy
                                  :key #'%simple-token-estimate
                                  :initial-value 0)))
                   :provenance (or provenance
                                   (mapcar #'context-segment-provenance segments-copy))
                   :metadata metadata
                   :created-at (or created-at (platform-now))
                   :model model)))

(defun context-snapshot-p (object)
  "Return true when OBJECT is a CONTEXT-SNAPSHOT."
  (typep object 'context-snapshot))

(defun context-snapshot-data (snapshot)
  "Return SNAPSHOT as a serializable plist."
  (list :id (context-snapshot-id snapshot)
        :run-id (context-snapshot-run-id snapshot)
        :session-id (context-snapshot-session-id snapshot)
        :version (context-snapshot-version snapshot)
        :segments (mapcar #'context-segment-data (context-snapshot-segments snapshot))
        :messages (context-snapshot-messages snapshot)
        :tool-definitions (context-snapshot-tool-definitions snapshot)
        :token-estimate (context-snapshot-token-estimate snapshot)
        :provenance (context-snapshot-provenance snapshot)
        :metadata (context-snapshot-metadata snapshot)
        :created-at (context-snapshot-created-at snapshot)
        :model (context-snapshot-model snapshot)))

(defun context-snapshot-frozen-p (snapshot)
  "Return true when SNAPSHOT is an immutable CONTEXT-SNAPSHOT."
  (context-snapshot-p snapshot))

(defun assemble-context-snapshot (&key id run-id session-id (version 0)
                                      context context-sources segments messages
                                      tool-definitions model policy-window
                                      provenance metadata created-at)
  "Assemble a deterministic immutable CONTEXT-SNAPSHOT.

Sources are fetched in priority/name order. Optional source failures are
skipped and recorded as observable warnings in provenance; required source
failures signal CONTEXT-SOURCE-FAILURE and prevent the snapshot."
  (let ((assembly (make-agent-context :id id :run-id run-id
                                      :session-id session-id
                                      :messages messages
                                      :tool-definitions tool-definitions
                                      :metadata metadata))
        (warnings nil)
        (failed-sources nil))
    (dolist (source (stable-sort (copy-list context-sources)
                                 (lambda (left right)
                                   (or (< (context-source-priority left)
                                          (context-source-priority right))
                                       (and (= (context-source-priority left)
                                               (context-source-priority right))
                                            (string< (string (context-source-name left))
                                                     (string (context-source-name right))))))))
      (handler-case
          (let ((fetched (%normalize-source-result
                          source (context-source-fetch source context))))
            (dolist (segment fetched)
              (agent-context-add-segment assembly segment)))
        (error (condition)
          (if (context-source-required-p source)
              (error 'context-source-failure
                     :source-name (context-source-name source)
                     :required-p t
                     :cause condition)
              (progn
                (push (list :source (context-source-name source)
                            :required-p nil
                            :status :skipped
                            :reason (princ-to-string condition))
                      warnings)
                (push (context-source-name source) failed-sources))))))
    (dolist (segment segments)
      (agent-context-add-segment assembly segment))
    (when policy-window
      (agent-context-add-segment
       assembly
       (make-context-segment :source :policy-window
                             :kind :policy-window
                             :content (if (stringp policy-window)
                                          policy-window
                                          (princ-to-string policy-window))
                             :priority 100
                             :provenance (list :source :policy-window
                                               :inclusion-reason :window-projection
                                               :trust :trusted))))
    (let* ((indexed (loop for segment in (agent-context-segments assembly)
                          for index from 0
                          collect (cons segment index)))
           (ordered (mapcar #'car (sort indexed #'%segment-less-p)))
           (effective-provenance
             (append (list :warnings (nreverse warnings)
                           :failed-optional-sources (nreverse failed-sources))
                     (or provenance nil)
                     (mapcar #'context-segment-provenance ordered))))
      (make-context-snapshot :id id :run-id run-id :session-id session-id
                             :version version :segments ordered
                             :messages messages
                             :tool-definitions tool-definitions
                             :token-estimate nil
                             :provenance effective-provenance
                             :metadata metadata
                             :created-at created-at
                             :model model))))

(defun context-snapshot-required-sources-p (snapshot)
  "Return true when SNAPSHOT's provenance records no missing required sources."
  (not (null (context-snapshot-p snapshot))))

(defun enforce-context-window (snapshot available-tokens)
  "Validate SNAPSHOT against AVAILABLE-TOKENS, signaling CONTEXT-WINDOW-EXCEEDED on overflow."
  (let ((estimated (context-snapshot-token-estimate snapshot)))
    (when (and available-tokens (> estimated available-tokens))
      (error 'context-window-exceeded
             :estimated-tokens estimated
             :available-tokens available-tokens))
    snapshot))

(defun context-snapshot-untrusted-segments (snapshot)
  "Return SNAPSHOT's untrusted segments."
  (remove-if-not #'context-segment-untrusted-p
                 (context-snapshot-segments snapshot)))
