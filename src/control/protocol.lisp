(in-package #:ailh-control)

;;; Versioned UI-neutral control protocol

(defconstant +control-protocol-version+ 1
  "Current version of the AILisp Harness control protocol.")

(defconstant +control-message-tag+ :ailisp-harness-control
  "Wire tag identifying a control protocol envelope.")

(defconstant +control-max-wire-depth+ 32)
(defconstant +control-max-wire-list+ 100000)
(defconstant +control-max-wire-string+ 1048576)
(defconstant +control-default-follow-limit+ 64)
(defconstant +control-max-follow-limit+ 256)

(defparameter +control-query-methods+
  '(:ping :capabilities :snapshot :follow :diagnostics
    :diagnostics/report :errors :inspect/error-codes
    :session/list :session/get :session/query :session/projection
    :session/search :session/export :session/replay
    :agent/list :agent/get :agent/context
    :approval/list :question/list
    :inspect/kernel :inspect/plugins :inspect/kernel-config
    :inspect/kernel-config-schema :inspect/kernel-services
    :inspect/kernel-plugin-states :inspect/kernel-service-graph
    :inspect/kernel-contributions
    :inspect/kernel-transactions :inspect/store-sessions
    :inspect/store-session :inspect/agents :inspect/agent-trace
    :inspect/plugin-tree :inspect/plugin-composition
    :inspect/composition :inspect/lock-manifest
    :inspect/service-providers :inspect/waiting-reasons
    :inspect/effective-config :inspect/health
    :orchestration/get :orchestration/subagents)
  "Read-only control protocol methods returning snapshots, projections, or diagnostics.")

(defparameter +control-command-methods+
  '(:session/create :session/resume :session/delete :session/update :session/fork
    :agent/create :agent/remove :agent/prompt :agent/steer :agent/followup
    :agent/cancel :agent/compact
    :approval/decide :question/ask :question/answer
    :orchestration/skills/reload :orchestration/workflow/run
    :orchestration/workflow/resume :orchestration/subagent/cancel)
  "Mutating control protocol methods plus lifecycle/approval commands.")

(defun control-query-methods ()
  "Return the read-only control protocol query methods."
  (copy-list +control-query-methods+))

(defun control-command-methods ()
  "Return the mutating control protocol command methods."
  (copy-list +control-command-methods+))

(defun control-query-method-p (method)
  "Return true when METHOD is classified as a read-only query method."
  (and method (member method +control-query-methods+ :test #'eq) t))

(defun control-command-method-p (method)
  "Return true when METHOD is classified as a control command method."
  (and method (member method +control-command-methods+ :test #'eq) t))

(defun %finite-real-p (value)
  (ailh-platform:finite-real-number-p value))

(defun %proper-list-p (object)
  (let ((slow object) (fast object))
    (loop
      (cond ((null fast) (return t))
            ((not (consp fast)) (return nil)))
      (setf fast (cdr fast))
      (cond ((null fast) (return t))
            ((not (consp fast)) (return nil)))
      (setf fast (cdr fast) slow (cdr slow))
      (when (eq slow fast) (return nil)))))

(defun control-message-safe-p (value &optional (depth 0))
  "Return true when VALUE is a safe, bounded wire datum.

Allowed wire values are NIL, T, keywords, strings, finite reals, and proper
lists of safe values. Symbols from arbitrary packages, reader forms, vectors,
structures, and oversized values are rejected."
  (when (> depth +control-max-wire-depth+)
    (return-from control-message-safe-p nil))
  (cond
    ((or (null value) (eq value t)) t)
    ((keywordp value) t)
    ((stringp value) (<= (length value) +control-max-wire-string+))
    ((numberp value) (%finite-real-p value))
    ((consp value)
     (and (%proper-list-p value)
          (<= (length value) +control-max-wire-list+)
          (loop for item in value
                always (control-message-safe-p item (1+ depth)))))
    (t nil)))

(defun %control-data (value &optional (depth 0))
  "Coerce VALUE into a fresh safe wire datum for protocol results/events."
  (when (> depth +control-max-wire-depth+)
    (return-from %control-data "[truncated]"))
  (cond
    ((or (null value) (eq value t)) value)
    ((keywordp value) value)
    ((symbolp value)
     (intern (string-upcase (symbol-name value)) :keyword))
    ((stringp value) (copy-seq value))
    ((numberp value)
     (if (%finite-real-p value)
         value
         (princ-to-string value)))
    ((pathnamep value) (namestring value))
    ((characterp value) (string value))
    ((consp value)
     (if (%proper-list-p value)
         (let ((length (length value)))
           (if (> length +control-max-wire-list+)
               "[list truncated]"
               (mapcar (lambda (item) (%control-data item (1+ depth))) value)))
         (princ-to-string value)))
    (t (princ-to-string value))))

(defun make-control-request (method &key params token (id "1")
                                      (version +control-protocol-version+))
  "Create a versioned control request plist."
  (unless (keywordp method)
    (error 'invalid-control-request
           :reason (format nil "Control method must be a keyword, got ~S." method)))
  (unless (and (stringp id) (plusp (length id)))
    (error 'invalid-control-request
           :reason "Control request id must be a non-empty string."))
  (unless (control-message-safe-p params)
    (error 'invalid-control-request
           :reason "Control request params must be safe wire data."))
  (when (and token (not (stringp token)))
    (error 'invalid-control-request
           :reason "Control request token must be NIL or a string."))
  (list +control-message-tag+ t
        :version version
        :id id
        :token token
        :method method
        :params params))

(defun control-success-response (id result)
  "Create a successful control response envelope for request ID."
  (list +control-message-tag+ t
        :version +control-protocol-version+
        :id id
        :ok t
        :result (%control-data result)))

(defun control-error-response (id code message &key details)
  "Create an error control response envelope for request ID."
  (list +control-message-tag+ t
        :version +control-protocol-version+
        :id id
        :ok nil
        :error (list :code code
                     :message (or message "Control request failed.")
                     :details (%control-data details))))

(defun %control-envelope-p (form)
  (and (%proper-list-p form)
       (evenp (length form))
       (eq (getf form +control-message-tag+) t)))

(defun validate-control-request (request)
  "Validate REQUEST structurally and return it, signaling INVALID-CONTROL-REQUEST."
  (unless (%control-envelope-p request)
    (error 'invalid-control-request
           :reason "Control request must be a :AILISP-HARNESS-CONTROL property list."))
  (let ((version (getf request :version))
        (id (getf request :id))
        (method (getf request :method))
        (params (getf request :params))
        (token (getf request :token)))
    (unless (integerp version)
      (error 'invalid-control-request
             :reason "Control request :VERSION must be an integer."))
    (unless (and (stringp id) (plusp (length id)))
      (error 'invalid-control-request
             :reason "Control request :ID must be a non-empty string."))
    (unless (keywordp method)
      (error 'invalid-control-request
             :reason "Control request :METHOD must be a keyword."))
    (unless (or (null token) (stringp token))
      (error 'invalid-control-request
             :reason "Control request :TOKEN must be NIL or a string."))
    (unless (control-message-safe-p params)
      (error 'invalid-control-request
             :reason "Control request :PARAMS must be safe wire data."))
    request))

(defun validate-control-response (response)
  "Validate RESPONSE structurally and return it."
  (unless (%control-envelope-p response)
    (error 'invalid-control-message
           :reason "Control response must be a :AILISP-HARNESS-CONTROL property list."))
  (let ((version (getf response :version))
        (id (getf response :id))
        (ok (getf response :ok)))
    (unless (and (integerp version) (= version +control-protocol-version+))
      (error 'unsupported-control-version :version version))
    (unless (or (null id) (and (stringp id) (plusp (length id))))
      (error 'invalid-control-message
             :reason "Control response :ID must be NIL or a non-empty string."))
    (unless (member ok '(t nil))
      (error 'invalid-control-message
             :reason "Control response :OK must be T or NIL."))
    (if ok
        (unless (control-message-safe-p (getf response :result))
          (error 'invalid-control-message
                 :reason "Control response result must be safe wire data."))
        (let ((error (getf response :error)))
          (unless (and (%proper-list-p error) (evenp (length error)))
            (error 'invalid-control-message
                   :reason "Control error response requires an :ERROR plist."))
          (unless (keywordp (getf error :code))
            (error 'invalid-control-message
                   :reason "Control error :CODE must be a keyword."))
          (unless (stringp (getf error :message))
            (error 'invalid-control-message
                   :reason "Control error :MESSAGE must be a string."))))
    response))

(defun condition-to-control-error (condition)
  "Convert CONDITION into a safe protocol error plist."
  (cond
    ((typep condition 'control-protocol-error)
     (list :code (control-protocol-error-code condition)
           :message (princ-to-string condition)
           :details (%control-data
                     (list :condition-type (prin1-to-string (type-of condition))
                           :details (control-protocol-error-details condition)))))
    ((typep condition 'unknown-control-entry)
     (list :code :not-found
           :message (princ-to-string condition)
           :details (list :kind (unknown-control-entry-kind condition)
                          :id (%control-data (unknown-control-entry-id condition)))))
    ((typep condition 'unknown-session)
     (list :code :not-found
           :message (princ-to-string condition)
           :details (list :session-id (princ-to-string condition))))
    ((typep condition 'agent-already-running)
     (list :code :agent-busy
           :message (princ-to-string condition)
           :details nil))
    ((typep condition 'session-plugin-composition-incompatible)
     (list :code :composition-incompatible
           :message (princ-to-string condition)
           :details (%control-data
                     (list :condition-type (prin1-to-string (type-of condition))
                           :reason
                           (session-plugin-composition-incompatible-reason condition)
                           :recorded
                           (session-plugin-composition-incompatible-recorded condition)
                           :current
                           (session-plugin-composition-incompatible-current condition)
                           :mismatches
                           (session-plugin-composition-incompatible-mismatches
                            condition)))))
    ((typep condition 'harness-error)
     (list :code :failed
           :message (princ-to-string condition)
           :details (list :condition-type (prin1-to-string (type-of condition)))))
    (t
     (list :code :internal-error
           :message "Internal control error."
           :details (list :condition-type (prin1-to-string (type-of condition)))))))

(defun encode-control-message (message)
  "Encode MESSAGE as a single readable S-expression string."
  (unless (control-message-safe-p message)
    (error 'invalid-control-message
           :reason "Control message contains unsafe or oversized wire data."))
  (with-standard-io-syntax
    (let ((*print-readably* t)
          (*print-pretty* nil)
          (*print-circle* nil)
          (*package* (find-package '#:keyword)))
      (prin1-to-string message))))

(defun decode-control-message (text)
  "Decode one control message from TEXT using the safe reader.

Trailing forms, reader evaluation, and non-wire symbols are rejected."
  (unless (stringp text)
    (error 'invalid-control-message
           :reason "Control message text must be a string."))
  (when (> (length text) (+ (* 4 +control-max-wire-string+) 65536))
    (error 'invalid-control-message
           :reason "Control message text is too large."))
  (let ((form
          (handler-case
              (with-standard-io-syntax
                (let ((*read-eval* nil)
                      (*package* (find-package '#:keyword))
                      (*readtable* (copy-readtable nil)))
                  (with-input-from-string (stream text)
                    (let ((first (read stream nil ':eof)))
                      (when (eq first ':eof)
                        (error 'invalid-control-message
                               :reason "Control message is empty."))
                      (unless (eq (read stream nil ':eof) ':eof)
                        (error 'invalid-control-message
                               :reason "Control message contains trailing data."))
                      first))))
            (invalid-control-message (condition) (error condition))
            (error (condition)
              (error 'invalid-control-message
                     :reason (format nil "Could not read control message: ~A" condition))))))
    (unless (control-message-safe-p form)
      (error 'invalid-control-message
             :reason "Control message contains unsafe wire data."))
    form))

(defun control-read-message (stream)
  "Read and decode one line-delimited control message from STREAM.

Return NIL at end of stream. Blank lines are skipped."
  (loop
    (let ((line (read-line stream nil :eof)))
      (when (eq line :eof)
        (return nil))
      (unless (string= (string-trim '(#\Space #\Tab #\Return) line) "")
        (return (decode-control-message line))))))

(defun control-write-message (stream message)
  "Encode and write MESSAGE as one line to STREAM and flush output."
  (let ((encoded (encode-control-message message)))
    (write-line encoded stream)
    (finish-output stream)
    encoded))

(defun %read-urandom-hex ()
  (handler-case
      (with-open-file (stream "/dev/urandom" :direction :input
                                            :element-type '(unsigned-byte 8))
        (let ((bytes (make-array 32 :element-type '(unsigned-byte 8)))
              (hex (make-string 64)))
          (read-sequence bytes stream)
          (loop for byte across bytes
                for index from 0 by 2
                do (setf (aref hex index) (digit-char (floor byte 16) 16)
                         (aref hex (1+ index)) (digit-char (mod byte 16) 16)))
          hex))
    (error () nil)))

(defun make-control-auth-token ()
  "Generate a random local control auth token string."
  (or (%read-urandom-hex)
      (with-standard-io-syntax
        (format nil "~36R~36R" (random (expt 36 16)) (random (expt 36 16))))))

(defun %validate-control-auth-token (token)
  (unless (and (stringp token)
               (plusp (length token))
               (not (position #\Newline token))
               (not (position #\Return token)))
    (error 'invalid-control-request
           :reason "Control auth token must be a non-empty string without newlines."))
  token)

(defun control-token-equal-p (left right)
  "Compare two auth token strings without early exit on content."
  (and (stringp left) (stringp right)
       (= (length left) (length right))
       (let ((result 0))
         (loop for a across left
               for b across right
               do (setf result (logior result
                                       (logxor (char-code a) (char-code b)))))
         (zerop result))))
