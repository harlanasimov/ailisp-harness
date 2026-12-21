(in-package #:lisp-harness.session)

(defconstant +session-fixture-format-version+ 1
  "Version marker for serialized session replay fixtures.")

(defclass <session-fixture> ()
  ((id :initarg :id
       :reader session-fixture-id)
   (metadata :initarg :metadata
             :initform nil
             :reader %session-fixture-metadata)
   (log :initarg :log
        :reader session-fixture-log)
   (provider-fixture :initarg :provider-fixture
                     :initform nil
                     :reader %session-fixture-provider-fixture))
  (:documentation "Deterministic session snapshot fixture for replay/record tests."))

(defun %validate-provider-fixture (provider-fixture)
  (unless (or (null provider-fixture)
              (%proper-list-p provider-fixture))
    (error 'invalid-session-fixture
           :reason "Provider fixture must be NIL or a proper list datum."))
  provider-fixture)

(defun make-session-fixture (&key id metadata log session events provider-fixture)
  "Create a validated <SESSION-FIXTURE>.

Supply options from ID, METADATA, LOG, SESSION, or EVENTS plus optional
PROVIDER-FIXTURE. SESSION snapshots are converted to event logs when LOG/EVENTS
are absent."
  (let* ((resolved-id (or id (and session (session-id session))))
         (resolved-metadata (or metadata (and session (session-metadata session))))
         (resolved-log
           (cond
             (log log)
             (session (session-log-from-snapshot session))
             (events (make-session-log :events events))
             (t (make-session-log)))))
    (unless resolved-id
      (error 'invalid-session-fixture
             :reason "Session fixture requires an :ID or :SESSION."))
    (%validate-session-id resolved-id)
    (%validate-session-metadata resolved-metadata)
    (%validate-provider-fixture provider-fixture)
    (check-type resolved-log <session-log>)
    (make-instance '<session-fixture>
                   :id resolved-id
                   :metadata (copy-list resolved-metadata)
                   :log resolved-log
                   :provider-fixture (copy-list provider-fixture))))

(defun session-fixture-metadata (fixture)
  "Return a fresh copy of FIXTURE's metadata plist."
  (check-type fixture <session-fixture>)
  (copy-list (%session-fixture-metadata fixture)))

(defun session-fixture-provider-fixture (fixture)
  "Return FIXTURE's recorded provider fixture plist, or NIL."
  (check-type fixture <session-fixture>)
  (copy-list (%session-fixture-provider-fixture fixture)))

(defun capture-session-fixture (handle &key provider-fixture)
  "Capture an open session HANDLE as a deterministic <SESSION-FIXTURE>."
  (check-type handle <session-handle>)
  (%check-handle-open handle)
  (make-session-fixture :id (session-handle-id handle)
                        :metadata (session-handle-metadata handle)
                        :log (session-handle-log handle)
                        :provider-fixture provider-fixture))

(defun capture-agent-session-fixture (id agent &key metadata provider-fixture)
  "Capture AGENT's event log as a deterministic <SESSION-FIXTURE>."
  (check-type agent <agent>)
  (%validate-session-id id)
  (make-session-fixture :id id
                        :metadata metadata
                        :log (agent-event-log agent)
                        :provider-fixture provider-fixture))

(defun encode-session-fixture (fixture)
  "Encode FIXTURE as a deterministic, readable S-expression datum."
  (check-type fixture <session-fixture>)
  (list :lisp-harness-session-fixture
        :version +session-fixture-format-version+
        :id (session-fixture-id fixture)
        :metadata (session-fixture-metadata fixture)
        :events (mapcar #'encode-session-event
                        (session-log-events (session-fixture-log fixture)))
        :provider-fixture (session-fixture-provider-fixture fixture)))

(defun decode-session-fixture (form)
  "Decode and validate a <SESSION-FIXTURE> from FORM."
  (handler-case
      (let ((plist (%require-tag form :lisp-harness-session-fixture "session fixture")))
        (unless (eql (getf plist :version) +session-fixture-format-version+)
          (error 'invalid-session-fixture
                 :reason (format nil "Unsupported session fixture version ~S."
                                 (getf plist :version))))
        (let ((events-form (getf plist :events))
              (provider-fixture (getf plist :provider-fixture)))
          (unless (%proper-list-p events-form)
            (error 'invalid-session-fixture
                   :reason (format nil "Fixture :EVENTS must be a list, got ~S."
                                   events-form)))
          (%validate-provider-fixture provider-fixture)
          (let ((log (make-session-log
                      :events (mapcar #'decode-session-event events-form))))
            (make-session-fixture
             :id (getf plist :id)
             :metadata (getf plist :metadata)
             :log log
             :provider-fixture provider-fixture))))
    (invalid-session-fixture (condition)
      (error condition))
    (error (condition)
      (error 'invalid-session-fixture
             :reason (format nil "Could not decode session fixture: ~A" condition)))))

(defun write-session-fixture (pathname fixture)
  "Atomically write FIXTURE to PATHNAME with byte-deterministic encoding."
  (check-type fixture <session-fixture>)
  (unless (or (stringp pathname) (pathnamep pathname))
    (error 'invalid-session-fixture
           :reason (format nil "Fixture path must be a string or pathname, got ~S."
                           pathname)))
  (%atomic-write-form pathname (encode-session-fixture fixture))
  fixture)

(defun save-session-fixture (pathname fixture)
  "Alias for WRITE-SESSION-FIXTURE."
  (write-session-fixture pathname fixture))

(defun load-session-fixture (pathname)
  "Load and decode a <SESSION-FIXTURE> from PATHNAME."
  (unless (or (stringp pathname) (pathnamep pathname))
    (error 'invalid-session-fixture
           :reason (format nil "Fixture path must be a string or pathname, got ~S."
                           pathname)))
  (unless (probe-file pathname)
    (error 'invalid-session-fixture
           :reason (format nil "Session fixture file ~A does not exist." pathname)))
  (decode-session-fixture (%read-session-sexp pathname)))

(defun refresh-session-fixture (pathname)
  "Load PATHNAME and rewrite it in canonical deterministic form, returning it."
  (let ((fixture (load-session-fixture pathname)))
    (write-session-fixture pathname fixture)
    fixture))

(defun session-fixture-replay (fixture)
  "Replay FIXTURE's event log into a fresh <SESSION-LOG-REPLAY>."
  (check-type fixture <session-fixture>)
  (replay-session-log (session-fixture-log fixture)))

(defun make-fixture-replay-provider (fixture &key (id :replay))
  "Create a deterministic LLM replay provider from FIXTURE's provider data."
  (check-type fixture <session-fixture>)
  (let ((provider-fixture (session-fixture-provider-fixture fixture)))
    (unless provider-fixture
      (error 'invalid-session-fixture
             :reason "Session fixture does not contain a provider fixture."))
    (make-replay-provider :id id :fixture provider-fixture)))
