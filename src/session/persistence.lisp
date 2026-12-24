(in-package #:ailh-session)

;;; Persistence capability seam

(defclass session-backend ()
  ((writers :initform (make-hash-table :test #'equal)
            :reader %backend-writers)
   (append-count :initform 0
                 :accessor %backend-append-count)
   (sync-count :initform 0
               :accessor %backend-sync-count)
   (materialization-count :initform 0
                          :accessor %backend-materialization-count))
  (:documentation "Base class for durable event-session backends.

Backends implement per-session raw load/append/sync/materialize primitives,
id enumeration, existence, and deletion. The base class enforces in-process
single-writer ownership per session id."))

(defgeneric %backend-load (backend session-id &key truncate-torn-tail)
  (:documentation "Load raw session metadata/events/generation for SESSION-ID.

Returns a plist with :METADATA, :EVENTS, :GENERATION, :TORN-TAIL-P, and
:LEGACY-P. Signals UNKNOWN-SESSION when absent."))

(defgeneric %backend-append-events (backend session-id generation events)
  (:documentation "Append EVENTS to the journal of SESSION-ID under write ownership."))

(defgeneric %backend-sync (backend session-id generation)
  (:documentation "Synchronize durable storage for SESSION-ID after append."))

(defgeneric %backend-materialize-generation (backend session-id metadata
                                             base-generation events)
  (:documentation "Atomically write a new immutable generation containing EVENTS.

BASE-GENERATION is the previous generation number; returns the new generation
number."))

(defgeneric session-backend-ids (backend)
  (:documentation "Return deterministic stored session ids."))

(defgeneric session-backend-exists-p (backend session-id)
  (:documentation "Return true when SESSION-ID exists in BACKEND."))

(defgeneric session-backend-delete (backend session-id)
  (:documentation "Delete all durable data for SESSION-ID; return true when removed."))

(defgeneric %session-backend-updated-at (backend session-id)
  (:documentation "Return the most recent activity universal time for SESSION-ID, or NIL."))

(defmethod %session-backend-updated-at ((backend session-backend) session-id)
  (declare (ignore backend session-id))
  nil)

(defmethod session-backend-exists-p ((backend session-backend) session-id)
  (%validate-session-id session-id)
  (not (null (member session-id (session-backend-ids backend) :test #'string=))))

(defun session-backend-sync-count (backend)
  "Return the number of backend sync operations performed."
  (check-type backend session-backend)
  (%backend-sync-count backend))

(defun session-backend-append-count (backend)
  "Return the number of append batches written by BACKEND."
  (check-type backend session-backend)
  (%backend-append-count backend))

(defun session-backend-materialization-count (backend)
  "Return the number of immutable generations materialized by BACKEND."
  (check-type backend session-backend)
  (%backend-materialization-count backend))

(defun %claim-backend-writer (backend session-id)
  (when (nth-value 1 (gethash session-id (%backend-writers backend)))
    (error 'session-write-locked :session-id session-id))
  (setf (gethash session-id (%backend-writers backend)) t))

(defun %release-backend-writer (backend session-id)
  (remhash session-id (%backend-writers backend))
  nil)

(defun %backend-write-locked-p (backend session-id)
  (nth-value 1 (gethash session-id (%backend-writers backend))))

;;; Session handles

(defgeneric open-session-handle (backend session-id &key mode metadata
                                 max-pending-events auto-flush recover)
  (:documentation "Open SESSION-ID through BACKEND and return a SESSION-HANDLE."))

(defclass session-handle ()
  ((backend :initarg :backend
            :reader session-handle-backend)
   (id :initarg :id
       :reader session-handle-id)
   (mode :initarg :mode
         :reader session-handle-mode)
   (metadata :initarg :metadata
             :accessor %session-handle-metadata)
   (log :initarg :log
         :reader session-handle-log)
   (generation :initarg :generation
               :accessor %session-handle-generation)
   (flushed-sequence :initarg :flushed-sequence
                     :accessor %session-handle-flushed-sequence)
   (max-pending-events :initarg :max-pending-events
                       :reader session-handle-max-pending-events)
   (auto-flush-p :initarg :auto-flush-p
                 :reader session-handle-auto-flush-p)
   (closed-p :initform nil
             :accessor %session-handle-closed-p)
   (torn-tail-p :initarg :torn-tail-p
                :initform nil
                :reader session-handle-torn-tail-p)
   (recovered-p :initarg :recovered-p
                :initform nil
                :reader session-handle-recovered-p)
   (legacy-imported-p :initarg :legacy-imported-p
                      :initform nil
                      :reader session-handle-legacy-imported-p)
   (flush-count :initform 0
                :accessor %session-handle-flush-count)
   (checkpoint-count :initform 0
                     :accessor %session-handle-checkpoint-count)
   (last-checkpoint-reason :initform nil
                           :accessor %session-handle-last-checkpoint-reason)
   (materialization-count :initform 0
                          :accessor %session-handle-materialization-count)
   (owned-writer-p :initform nil
                   :accessor %session-handle-owned-writer-p))
  (:documentation "Per-session durable read/write handle over a SESSION-LOG.

Write handles own the backend's single-writer lock. Events are appended to the
shared log immediately and flushed in bounded write-behind batches; checkpoint
calls flush before model requests and tool side effects."))

(defun session-handle-metadata (handle)
  "Return a fresh copy of HANDLE's metadata plist."
  (check-type handle session-handle)
  (copy-list (%session-handle-metadata handle)))

(defun session-handle-generation (handle)
  "Return HANDLE's current immutable generation number."
  (check-type handle session-handle)
  (%session-handle-generation handle))

(defun session-handle-flushed-sequence (handle)
  "Return the highest event sequence already durably flushed by HANDLE."
  (check-type handle session-handle)
  (%session-handle-flushed-sequence handle))

(defun session-handle-pending-count (handle)
  "Return the number of in-memory events not yet flushed by HANDLE."
  (check-type handle session-handle)
  (- (session-log-length (session-handle-log handle))
     (session-handle-flushed-sequence handle)))

(defun session-handle-closed-p (handle)
  "Return true when HANDLE has been closed."
  (check-type handle session-handle)
  (%session-handle-closed-p handle))

(defun session-handle-writable-p (handle)
  "Return true when HANDLE is an open write handle."
  (check-type handle session-handle)
  (and (not (session-handle-closed-p handle))
       (eq (session-handle-mode handle) :write)))

(defun session-handle-flush-count (handle)
  "Return the number of non-empty flush operations performed by HANDLE."
  (check-type handle session-handle)
  (%session-handle-flush-count handle))

(defun session-handle-checkpoint-count (handle)
  "Return the number of checkpoints recorded by HANDLE."
  (check-type handle session-handle)
  (%session-handle-checkpoint-count handle))

(defun session-handle-last-checkpoint-reason (handle)
  "Return the reason of HANDLE's most recent checkpoint, or NIL."
  (check-type handle session-handle)
  (%session-handle-last-checkpoint-reason handle))

(defun session-handle-materialization-count (handle)
  "Return the number of explicit materializations performed through HANDLE."
  (check-type handle session-handle)
  (%session-handle-materialization-count handle))

(defun %check-handle-open (handle)
  (check-type handle session-handle)
  (when (%session-handle-closed-p handle)
    (error 'session-handle-closed :session-id (session-handle-id handle)))
  handle)

(defun %check-handle-writable (handle)
  (%check-handle-open handle)
  (unless (eq (session-handle-mode handle) :write)
    (error 'session-not-writable :session-id (session-handle-id handle)))
  handle)

(defun %validate-handle-options (mode max-pending-events auto-flush recover)
  (unless (member mode '(:read :write) :test #'eq)
    (error 'invalid-session-mode
           :reason (format nil "Mode must be :READ or :WRITE, got ~S." mode)))
  (unless (and (integerp max-pending-events) (plusp max-pending-events))
    (error 'invalid-session-store
           :reason (format nil "Max pending events must be a positive integer, got ~S."
                           max-pending-events)))
  (unless (member auto-flush '(t nil))
    (error 'invalid-session-store
           :reason (format nil "Auto-flush flag must be T or NIL, got ~S." auto-flush)))
  (unless (member recover '(t nil))
    (error 'invalid-session-store
           :reason (format nil "Recover flag must be T or NIL, got ~S." recover))))

(defmethod open-session-handle ((backend session-backend) session-id &key
                                (mode :read)
                                metadata
                                (max-pending-events 32)
                                (auto-flush t)
                                (recover t))
  "Open SESSION-ID through BACKEND and return a SESSION-HANDLE.

READ handles load the current generation plus journal and allow bounded reads.
WRITE handles acquire single-writer ownership, create missing sessions (with
optional METADATA), truncate torn journal tails, and when RECOVER is true append
synthetic closers for interrupted turns before returning. Append batching
auto-flushes when pending events reach MAX-PENDING-EVENTS when AUTO-FLUSH is
true."
  (%validate-session-id session-id)
  (%validate-handle-options mode max-pending-events auto-flush recover)
  (when metadata
    (%validate-session-metadata-composition metadata))
  (let ((writable (eq mode :write))
        (claimed nil))
    (when writable
      (%claim-backend-writer backend session-id)
      (setf claimed t))
    (unwind-protect
         (handler-case
             (let ((loaded
                     (handler-case
                         (%backend-load backend session-id
                                        :truncate-torn-tail writable)
                       (unknown-session (condition)
                         (if writable
                             (progn
                               (let ((new-generation
                                       (%backend-materialize-generation
                                        backend session-id metadata 0 nil)))
                                 (list :metadata metadata
                                       :events nil
                                       :generation new-generation
                                       :torn-tail-p nil
                                       :legacy-p nil
                                       :created-p t)))
                             (error condition))))))
               (let* ((raw-stored-metadata (getf loaded :metadata))
                      (stored-metadata
                        (if (and writable (getf loaded :legacy-p))
                            (multiple-value-bind (migrated metadata-report)
                                (%session-metadata-with-migrated-composition
                                 raw-stored-metadata)
                              (declare (ignore metadata-report))
                              migrated)
                            (progn
                              (%validate-session-metadata-composition
                               raw-stored-metadata)
                              raw-stored-metadata)))
                      (events (getf loaded :events))
                      (generation (getf loaded :generation))
                      (torn-tail-p (getf loaded :torn-tail-p))
                      (legacy-p (getf loaded :legacy-p))
                      (log (make-session-log :events events))
                      (flushed (session-log-length log)))
                 (when (and writable legacy-p)
                   (setf generation
                         (%backend-materialize-generation
                          backend session-id stored-metadata 0
                          (session-log-events log))
                         flushed (session-log-length log)))
                 (let* ((handle
                          (make-instance 'session-handle
                                         :backend backend
                                         :id session-id
                                         :mode mode
                                         :metadata (copy-list stored-metadata)
                                         :log log
                                         :generation generation
                                         :flushed-sequence flushed
                                         :max-pending-events max-pending-events
                                         :auto-flush-p auto-flush
                                         :torn-tail-p torn-tail-p
                                         :recovered-p nil
                                         :legacy-imported-p legacy-p))
                        (before-length (session-log-length log))
                        (recovered-now nil))
                   (setf (%session-handle-owned-writer-p handle) writable)
                   (when (and writable recover)
                     (session-log-recover
                      log :reason "Recovered interrupted session on write open.")
                     (setf recovered-now (> (session-log-length log) before-length)))
                   (setf (slot-value handle 'recovered-p) recovered-now)
                   (when (and writable recovered-now)
                     (%flush-session-handle handle))
                   (setf claimed nil)
                   handle)))
           (error (condition)
             (when claimed
               (%release-backend-writer backend session-id))
             (error condition)))
      (when (and claimed writable)
        (%release-backend-writer backend session-id)))))

(defun session-handle-append-event (handle event)
  "Append EVENT to HANDLE's log and return EVENT.

Auto-flushes when the pending write-behind batch reaches the configured bound."
  (%check-handle-writable handle)
  (session-log-append (session-handle-log handle) event)
  (when (and (session-handle-auto-flush-p handle)
             (>= (session-handle-pending-count handle)
                 (session-handle-max-pending-events handle)))
    (session-handle-flush handle))
  event)

(defun session-handle-append-events (handle events)
  "Append EVENTS to HANDLE in order and return HANDLE."
  (%check-handle-writable handle)
  (check-type events list)
  (dolist (event events handle)
    (session-handle-append-event handle event)))

(defun %flush-session-handle (handle)
  (let* ((log (session-handle-log handle))
         (flushed (session-handle-flushed-sequence handle))
         (total (session-log-length log))
         (pending (when (< flushed total)
                    (subseq (session-log-events log) flushed total))))
    (when pending
      (%backend-append-events (session-handle-backend handle)
                              (session-handle-id handle)
                              (session-handle-generation handle)
                              pending)
      (%backend-sync (session-handle-backend handle)
                     (session-handle-id handle)
                     (session-handle-generation handle))
      (setf (%session-handle-flushed-sequence handle) total)
      (incf (%session-handle-flush-count handle))))
  handle)

(defun session-handle-flush (handle)
  "Write and sync all pending events in HANDLE and return HANDLE.

Flushing a read handle is a no-op."
  (%check-handle-open handle)
  (if (eq (session-handle-mode handle) :write)
      (%flush-session-handle handle)
      handle))

(defun session-handle-checkpoint (handle reason &key info)
  "Flush HANDLE as a durable checkpoint and return HANDLE.

REASON is a keyword or string describing the boundary (for example
:MODEL-REQUEST or :TOOL-SIDE-EFFECT). INFO is optional metadata retained for
caller diagnostics."
  (declare (ignore info))
  (%check-handle-writable handle)
  (let ((reason (cond ((stringp reason) reason)
                      ((symbolp reason) (symbol-name reason))
                      (t
                       (error 'invalid-session-query
                              :reason (format nil "Checkpoint reason must be a string or symbol, got ~S."
                                              reason))))))
    (%flush-session-handle handle)
    (incf (%session-handle-checkpoint-count handle))
    (setf (%session-handle-last-checkpoint-reason handle) reason)
    handle))

(defun make-session-checkpoint-function (handle)
  "Return an agent checkpoint callback flushing HANDLE for each checkpoint info."
  (check-type handle session-handle)
  (lambda (info)
    (session-handle-checkpoint handle (getf info :reason) :info info)))

(defun session-handle-materialize (handle &key (metadata nil metadata-supplied-p))
  "Flush HANDLE and atomically materialize a new immutable generation.

When METADATA is supplied it replaces the stored session metadata. Returns
HANDLE with an incremented generation number."
  (%check-handle-writable handle)
  (%flush-session-handle handle)
  (let ((effective-metadata
          (if metadata-supplied-p
              (progn (%validate-session-metadata-composition metadata) metadata)
              (session-handle-metadata handle))))
    (let ((new-generation
            (%backend-materialize-generation
             (session-handle-backend handle)
             (session-handle-id handle)
             effective-metadata
             (session-handle-generation handle)
             (session-log-events (session-handle-log handle)))))
      (setf (%session-handle-generation handle) new-generation
            (%session-handle-metadata handle) (copy-list effective-metadata))
      (incf (%session-handle-materialization-count handle))
      handle)))

(defun session-handle-close (handle)
  "Flush (when writable), release writer ownership, and close HANDLE.

Closing a closed handle is a no-op. Returns HANDLE."
  (check-type handle session-handle)
  (unless (%session-handle-closed-p handle)
    (unwind-protect
         (when (%session-handle-owned-writer-p handle)
           (%flush-session-handle handle))
      (when (%session-handle-owned-writer-p handle)
        (setf (%session-handle-owned-writer-p handle) nil)
        (%release-backend-writer (session-handle-backend handle)
                                 (session-handle-id handle)))
      (setf (%session-handle-closed-p handle) t)))
  handle)

(defun session-handle-read-events (handle &key from to after limit)
  "Return a bounded slice of HANDLE's events in chronological order.

FROM and TO are inclusive 1-based sequence bounds; AFTER is exclusive. LIMIT
caps the result count. Invalid bounds signal INVALID-SESSION-QUERY."
  (%check-handle-open handle)
  (flet ((bound (value name)
           (when (and value (not (and (integerp value) (>= value 0))))
             (error 'invalid-session-query
                    :reason (format nil "~A must be NIL or a non-negative integer, got ~S."
                                    name value)))))
    (bound from "FROM")
    (bound to "TO")
    (bound after "AFTER")
    (bound limit "LIMIT"))
  (when (and from after (> from after))
    (error 'invalid-session-query
           :reason ":FROM must not exceed :AFTER."))
  (let* ((events (session-log-events (session-handle-log handle)))
         (total (length events))
         (start (max (or from 1) (if after (1+ after) 1)))
         (end (min (or to total) total)))
    (if (> start end)
        nil
        (let ((slice (subseq events (1- start) end)))
          (if limit
              (subseq slice 0 (min limit (length slice)))
              slice)))))

(defun session-handle-read-event-at (handle sequence)
  "Return the exact event at SEQUENCE in HANDLE, or NIL when absent."
  (%check-handle-open handle)
  (unless (and (integerp sequence) (plusp sequence))
    (error 'invalid-session-query
           :reason (format nil "Event sequence must be a positive integer, got ~S."
                           sequence)))
  (let ((events (session-log-events (session-handle-log handle))))
    (when (<= sequence (length events))
      (nth (1- sequence) events))))

;;; Snapshot import

(defgeneric session-backend-import-session (backend session &key overwrite plugin-composition)
  (:documentation "Import a SESSION snapshot into BACKEND as an event session.

Returns the imported session id. Signals SESSION-ALREADY-EXISTS when the id is
present and OVERWRITE is NIL. Recorded plugin composition is validated and
migrated; when PLUGIN-COMPOSITION is supplied it is compared and the current
composition is recorded."))

(defmethod session-backend-import-session ((backend session-backend) session
                                          &key (overwrite nil) plugin-composition)
  "Import a SESSION snapshot as a durable event session.

Returns the imported session id. Signals SESSION-ALREADY-EXISTS when the id is
present and OVERWRITE is NIL. Signals SESSION-PLUGIN-COMPOSITION-INCOMPATIBLE
when recorded composition conflicts with PLUGIN-COMPOSITION."
  (check-type session session)
  (multiple-value-bind (metadata report)
      (%session-metadata-with-migrated-composition
       (session-metadata session)
       :plugin-composition plugin-composition)
    (declare (ignore report))
    (let ((id (session-id session)))
      (when (session-backend-exists-p backend id)
        (if overwrite
            (session-backend-delete backend id)
            (error 'session-already-exists :session-id id)))
      (%claim-backend-writer backend id)
      (unwind-protect
           (let* ((log (session-log-from-snapshot session))
                  (generation
                    (%backend-materialize-generation
                     backend id metadata 0
                     (session-log-events log))))
             (declare (ignore generation))
             id)
        (%release-backend-writer backend id)))))

;;; Forking

(defun %fork-metadata (metadata source-id cut-sequence)
  (when metadata
    (%validate-session-metadata metadata))
  (let ((cleaned
          (loop for (key value) on metadata by #'cddr
                unless (member key '(:forked-from :fork-sequence) :test #'eq)
                  append (list key value))))
    (append cleaned
            (list :forked-from source-id
                  :fork-sequence cut-sequence))))

(defun session-fork (backend source-id new-id &key cut-sequence metadata plugin-composition)
  "Fork SOURCE-ID into NEW-ID under BACKEND at CUT-SEQUENCE.

Events up to and including CUT-SEQUENCE (default: all events) are copied. The
forked log is balanced with synthetic unknown closers before being persisted,
and metadata receives :FORKED-FROM and :FORK-SEQUENCE lineage keys. Recorded
plugin composition is validated/migrated; when PLUGIN-COMPOSITION is supplied
it is compared and recorded on the fork. Signals
SESSION-PLUGIN-COMPOSITION-INCOMPATIBLE when the source is incompatible. The
source session is not modified. Returns the new open write SESSION-HANDLE."
  (%validate-session-id source-id)
  (%validate-session-id new-id)
  (when (string= source-id new-id)
    (error 'invalid-session-query
           :reason "Fork target id must differ from the source id."))
  (when (session-backend-exists-p backend new-id)
    (error 'session-already-exists :session-id new-id))
  (let ((source (open-session-handle backend source-id :mode :read)))
    (unwind-protect
         (let* ((source-metadata (session-handle-metadata source))
                (composition-report
                  (assert-session-plugin-composition-compatible
                   (getf source-metadata +session-plugin-composition-metadata-key+)
                   :current plugin-composition))
                (target-composition
                  (if plugin-composition
                      (validate-session-plugin-composition plugin-composition)
                      (getf composition-report :recorded)))
                (events (session-log-events (session-handle-log source)))
                (total (length events))
                (cut (or cut-sequence total)))
           (unless (and (integerp cut) (>= cut 0) (<= cut total))
             (error 'invalid-session-query
                    :reason (format nil "Fork cut sequence ~S must be between 0 and ~D."
                                    cut-sequence total)))
           (let* ((selected (subseq events 0 cut))
                  (fork-log (make-session-log :events (copy-list selected)))
                  (merged-metadata
                    (session-metadata-with-plugin-composition
                     (%fork-metadata metadata source-id cut)
                     target-composition)))
             (session-log-recover
              fork-log
              :reason (format nil "Forked from ~A at sequence ~D." source-id cut))
             (let ((new-handle
                     (open-session-handle backend new-id :mode :write
                                          :metadata merged-metadata
                                          :recover nil)))
               (handler-case
                   (progn
                     (session-handle-append-events
                      new-handle (session-log-events fork-log))
                     (session-handle-flush new-handle)
                     new-handle)
                 (error (condition)
                   (ailh-kernel:with-cleanup-errors-ignored
       (session-handle-close new-handle))
                   (error condition))))))
      (session-handle-close source))))

(defun session-handle-fork (handle new-id &key cut-sequence metadata plugin-composition)
  "Fork HANDLE's session into NEW-ID on its backend and return the new handle."
  (check-type handle session-handle)
  (session-fork (session-handle-backend handle)
                (session-handle-id handle)
                new-id
                :cut-sequence cut-sequence
                :metadata metadata
                :plugin-composition plugin-composition))

(defun session-lineage (handle-or-metadata)
  "Return (:FORKED-FROM id :FORK-SEQUENCE n) lineage when present, else NIL."
  (let ((metadata (cond
                    ((typep handle-or-metadata 'session-handle)
                     (session-handle-metadata handle-or-metadata))
                    ((typep handle-or-metadata 'session)
                     (session-metadata handle-or-metadata))
                    (t
                     (%validate-session-metadata handle-or-metadata)
                     (copy-list handle-or-metadata)))))
    (let ((source (getf metadata :forked-from))
          (sequence (getf metadata :fork-sequence)))
      (when (or source sequence)
        (list :forked-from source :fork-sequence sequence)))))
