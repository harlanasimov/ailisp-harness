(in-package #:ailh-orchestration)

;;; RFC-0005 agent result model and validation

(defvar *agent-result-id-lock* (make-lock :name "agent-result-id"))

(defun %next-agent-result-id ()
  ;; GENSYM's counter is not safe across the parallel coordination workers.
  (with-lock (*agent-result-id-lock*)
    (format nil "result-~A" (gensym "AR-"))))

(defclass agent-result ()
  ((id :initarg :id :reader agent-result-id)
   (task-id :initarg :task-id :reader agent-result-task-id)
   (agent-id :initarg :agent-id :reader agent-result-agent-id)
   (run-id :initarg :run-id :initform nil :reader %agent-result-run-id)
   (status :initarg :status :initform :completed :reader agent-result-status)
   (output :initarg :output :initform nil :reader %agent-result-output)
   (output-schema :initarg :output-schema :initform nil
                  :reader %agent-result-output-schema)
   (artifacts :initarg :artifacts :initform nil :reader %agent-result-artifacts)
   (provenance :initarg :provenance :initform nil
               :reader %agent-result-provenance)
   (confidence :initarg :confidence :initform nil
               :reader agent-result-confidence)
   (created-at :initarg :created-at :initform nil
               :reader agent-result-created-at)
   (metadata :initarg :metadata :initform nil :reader %agent-result-metadata))
  (:documentation "RFC-0005 agent result with validation, provenance, and aggregation metadata."))

(defun %agent-result-invalid (reason)
  (error 'invalid-agent-result :reason reason))

(defun %agent-result-id-p (value)
  (or (and value (symbolp value))
      (%orchestration-non-empty-string-p value)))

(defun %validate-agent-result-id (value description)
  (unless (%agent-result-id-p value)
    (%agent-result-invalid
     (format nil "~A must be a non-NIL symbol or non-empty string, got ~S."
             description value)))
  (if (stringp value) (copy-seq value) value))

(defun make-agent-result (&key id task-id agent-id run-id (status :completed)
                               output output-schema artifacts provenance confidence
                               created-at metadata)
  "Create a validated immutable AGENT-RESULT."
  (let ((effective-id (or id (%next-agent-result-id))))
    (%validate-agent-result-id effective-id "Agent result id")
    (unless (and status (symbolp status))
      (%agent-result-invalid
       (format nil "Agent result status must be a non-NIL symbol, got ~S." status)))
    (%require-safe-data output "Agent result output"
                        (lambda (reason) (%agent-result-invalid reason)))
    (%validate-value-schema output output-schema
                            (lambda (reason) (%agent-result-invalid reason))
                            "Agent result output")
    (unless (and (%proper-list-p artifacts) (%safe-data-p artifacts))
      (%agent-result-invalid
       "Agent result artifacts must be a proper list of safe data."))
    (%validate-metadata provenance
                        (lambda (reason) (%agent-result-invalid reason)))
    (%require-safe-data provenance "Agent result provenance"
                        (lambda (reason) (%agent-result-invalid reason)))
    (unless (or (null confidence)
                (and (realp confidence) (<= 0 confidence 1)))
      (%agent-result-invalid
       (format nil "Agent result confidence must be NIL or a real in [0, 1], got ~S."
               confidence)))
    (unless (or (null created-at) (realp created-at))
      (%agent-result-invalid
       (format nil "Agent result created-at must be NIL or a real, got ~S." created-at)))
    (%validate-metadata metadata (lambda (reason) (%agent-result-invalid reason)))
    (%require-safe-data metadata "Agent result metadata"
                        (lambda (reason) (%agent-result-invalid reason)))
    (make-instance 'agent-result
                   :id (if (stringp effective-id) (copy-seq effective-id) effective-id)
                   :task-id (%validate-agent-result-id task-id "Agent result task-id")
                   :agent-id (%validate-agent-result-id agent-id "Agent result agent-id")
                   :run-id (and run-id
                                (%validate-agent-result-id run-id "Agent result run-id"))
                   :status status
                   :output (%copy-data output)
                   :output-schema output-schema
                   :artifacts (%copy-data artifacts)
                   :provenance (%copy-data provenance)
                   :confidence confidence
                   :created-at (or created-at (platform-monotonic-seconds))
                   :metadata (%copy-data metadata))))

(defun agent-result-run-id (result)
  "Return the run id captured in an agent result."
  (check-type result agent-result)
  (let ((value (%agent-result-run-id result)))
    (if (stringp value) (copy-seq value) value)))

(defun agent-result-output (result)
  "Return a fresh copy of RESULT's output."
  (check-type result agent-result)
  (%copy-data (%agent-result-output result)))

(defun agent-result-output-schema (result)
  "Return RESULT's output schema."
  (check-type result agent-result)
  (%agent-result-output-schema result))

(defun agent-result-artifacts (result)
  "Return a fresh copy of RESULT's artifact references."
  (check-type result agent-result)
  (%copy-data (%agent-result-artifacts result)))

(defun agent-result-provenance (result)
  "Return a fresh copy of RESULT's provenance plist."
  (check-type result agent-result)
  (%copy-data (%agent-result-provenance result)))

(defun agent-result-metadata (result)
  "Return a fresh copy of RESULT's metadata plist."
  (check-type result agent-result)
  (%copy-data (%agent-result-metadata result)))

(defun agent-result-completed-p (result)
  "Return true when RESULT describes a completed agent execution."
  (check-type result agent-result)
  (member (agent-result-status result) '(:completed :success) :test #'eq))

(defun agent-result-to-plist (result)
  "Serialize RESULT to a safe plist."
  (when result
    (check-type result agent-result)
    (list :id (agent-result-id result)
          :task-id (agent-result-task-id result)
          :agent-id (agent-result-agent-id result)
          :run-id (agent-result-run-id result)
          :status (agent-result-status result)
          :output (agent-result-output result)
          :output-schema (agent-result-output-schema result)
          :artifacts (agent-result-artifacts result)
          :provenance (agent-result-provenance result)
          :confidence (agent-result-confidence result)
          :created-at (agent-result-created-at result)
          :metadata (agent-result-metadata result))))

(defun agent-result-from-plist (plist)
  "Deserialize an agent result plist, returning NIL for NIL."
  (when plist
    (unless (%plist-p plist)
      (%agent-result-invalid
       (format nil "Agent result must be a property list, got ~S." plist)))
    (make-agent-result
     :id (getf plist :id nil)
     :task-id (getf plist :task-id nil)
     :agent-id (getf plist :agent-id nil)
     :run-id (getf plist :run-id nil)
     :status (getf plist :status :completed)
     :output (getf plist :output nil)
     :output-schema (getf plist :output-schema nil)
     :artifacts (getf plist :artifacts nil)
     :provenance (getf plist :provenance nil)
     :confidence (getf plist :confidence nil)
     :created-at (getf plist :created-at nil)
     :metadata (getf plist :metadata nil))))

(defun validate-agent-result (result &key expected-task-id expected-agent-id
                                         allowed-agent-ids available-artifacts
                                         stale-before)
  "Validate RESULT against task/source/artifact/schema/staleness expectations."
  (unless (typep result 'agent-result)
    (%agent-result-invalid
     (format nil "Expected an AGENT-RESULT, got ~S." result)))
  (%validate-value-schema (agent-result-output result)
                          (agent-result-output-schema result)
                          (lambda (reason) (%agent-result-invalid reason))
                          "Agent result output")
  (when (and expected-task-id
             (not (equal expected-task-id (agent-result-task-id result))))
    (%agent-result-invalid
     (format nil "Agent result task-id ~S does not match expected ~S."
             (agent-result-task-id result) expected-task-id)))
  (when (and expected-agent-id
             (not (equal expected-agent-id (agent-result-agent-id result))))
    (%agent-result-invalid
     (format nil "Agent result agent-id ~S does not match expected ~S."
             (agent-result-agent-id result) expected-agent-id)))
  (when (and allowed-agent-ids
             (not (member (agent-result-agent-id result)
                          allowed-agent-ids :test #'equal)))
    (%agent-result-invalid
     (format nil "Agent result source ~S is not in the allowed source list ~S."
             (agent-result-agent-id result) allowed-agent-ids)))
  (when available-artifacts
    (dolist (artifact (agent-result-artifacts result))
      (unless (member artifact available-artifacts :test #'equal)
        (%agent-result-invalid
         (format nil "Agent result references unknown artifact ~S." artifact)))))
  (when (and stale-before
             (realp stale-before)
             (realp (agent-result-created-at result))
             (< (agent-result-created-at result) stale-before))
    (%agent-result-invalid
     (format nil "Agent result ~S is stale (created ~A before ~A)."
             (agent-result-id result)
             (agent-result-created-at result) stale-before)))
  result)

(defun validate-agent-results (results &key expected-task-ids allowed-agent-ids
                                         available-artifacts stale-before
                                         (require-complete-p t))
  "Validate a result collection for schema, source, duplicates, staleness, and completeness."
  (unless (%proper-list-p results)
    (%agent-result-invalid
     (format nil "Agent results must be a proper list, got ~S." results)))
  (let ((ids (make-hash-table :test #'equal))
        (sources (make-hash-table :test #'equal))
        (tasks (make-hash-table :test #'equal)))
    (dolist (result results)
      (validate-agent-result result
                             :allowed-agent-ids allowed-agent-ids
                             :available-artifacts available-artifacts
                             :stale-before stale-before)
      (let ((id (agent-result-id result)))
        (when (nth-value 1 (gethash id ids))
          (%agent-result-invalid
           (format nil "Duplicate agent result id ~S." id)))
        (setf (gethash id ids) result))
      (let ((source (list (agent-result-task-id result)
                          (agent-result-agent-id result))))
        (when (nth-value 1 (gethash source sources))
          (%agent-result-invalid
           (format nil "Duplicate agent result for task ~S and agent ~S."
                   (first source) (second source))))
        (setf (gethash source sources) result))
      (setf (gethash (agent-result-task-id result) tasks) t))
    (when (and require-complete-p expected-task-ids)
      (dolist (task-id expected-task-ids)
        (unless (nth-value 1 (gethash task-id tasks))
          (%agent-result-invalid
           (format nil "Incomplete result set: missing result for task ~S."
                   task-id)))))
    results))
