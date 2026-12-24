(in-package #:ailh-control)

(defun %safe-inspect-call (function)
  (handler-case (funcall function)
    (error () nil)))

(defun %host-plugin-composition (host)
  (let* ((provider (%control-host-environment-provider host))
         (environment (and provider (funcall provider))))
    (copy-tree (getf environment :plugin-composition))))

(defun %host-metadata-with-composition (host metadata)
  (let ((composition (%host-plugin-composition host)))
    (if composition
        (session-metadata-with-plugin-composition metadata composition)
        metadata)))

(defun %host-session-summaries-locked (host &key id metadata limit)
  (session-backend-query (control-host-session-backend host)
                         :id id
                         :metadata metadata
                         :limit limit))

(defun %host-session-summary (host session-id)
  (let ((handle (open-session-handle (control-host-session-backend host)
                                     session-id :mode :read)))
    (unwind-protect
         (let ((metadata (session-handle-metadata handle)))
           (list :id session-id
                 :title (getf metadata :title)
                 :metadata metadata
                 :lineage (session-lineage metadata)
                 :generation (session-handle-generation handle)
                 :event-count (session-log-length (session-handle-log handle))))
      (session-handle-close handle))))

(defun %host-session-detail-locked (host session-id)
  (let ((handle (open-session-handle (control-host-session-backend host)
                                     session-id :mode :read)))
    (unwind-protect
         (let* ((projection (project-session-handle handle
                                                    :include-messages t
                                                    :include-trace t))
                (messages (getf projection :messages))
                (trace (getf projection :trace))
                (metadata (session-handle-metadata handle)))
           (list :id session-id
                 :title (getf metadata :title)
                 :metadata metadata
                 :lineage (session-lineage metadata)
                 :generation (session-handle-generation handle)
                 :event-count (session-log-length (session-handle-log handle))
                 :messages (mapcar #'%message-data messages)
                 :steps (mapcar #'%step-data trace)
                 :tool-usage (getf projection :tool-usage)
                 :token-usage (getf projection :token-usage)
                 :compaction-state (getf projection :compaction-state)
                 :orchestration (project-orchestration-state handle)))
      (session-handle-close handle))))

(defun control-host-session-summaries (host &key id metadata limit)
  "Return deterministic durable session summaries from HOST's backend."
  (check-type host control-host)
  (%with-host-lock (host)
    (%host-session-summaries-locked host :id id :metadata metadata :limit limit)))

(defun control-host-session-detail (host session-id)
  "Return detailed messages/trace/projections for durable SESSION-ID."
  (check-type host control-host)
  (unless (stringp session-id)
    (error 'invalid-control-request
           :reason "Session id must be a string."))
  (%with-host-lock (host)
    (%host-session-detail-locked host session-id)))

(defun %host-session-projection-locked (host session-id include-messages include-trace)
  (let ((handle (open-session-handle (control-host-session-backend host)
                                     session-id :mode :read)))
    (unwind-protect
         (let ((projection (project-session-handle
                            handle
                            :include-messages include-messages
                            :include-trace include-trace)))
           (append
            (list :id session-id
                  :metadata (session-handle-metadata handle)
                  :generation (session-handle-generation handle)
                  :event-count (session-log-length (session-handle-log handle))
                  :message-count (getf projection :message-count)
                  :trace-length (getf projection :trace-length)
                  :tool-usage (copy-tree (getf projection :tool-usage))
                  :token-usage (copy-tree (getf projection :token-usage))
                  :compaction-state (copy-tree (getf projection :compaction-state))
                  :orchestration (project-orchestration-state handle))
            (when include-messages
              (list :messages (mapcar #'%message-data
                                      (getf projection :messages))))
            (when include-trace
              (list :trace (mapcar #'%step-data (getf projection :trace))))))
      (session-handle-close handle))))

(defun control-host-session-projection (host session-id
                                             &key include-messages include-trace)
  "Return deterministic session projections for durable SESSION-ID.

When INCLUDE-MESSAGES or INCLUDE-TRACE is true, the corresponding normalized
message/trace data is included; otherwise only counts and usage/compaction
projections are returned."
  (check-type host control-host)
  (unless (stringp session-id)
    (error 'invalid-control-request
           :reason "Session id must be a string."))
  (%with-host-lock (host)
    (%host-session-projection-locked host session-id
                                     (not (null include-messages))
                                     (not (null include-trace)))))

(defun control-host-session-search (host session-id text
                                         &key (case-sensitive nil) limit)
  "Search durable SESSION-ID events for TEXT and return safe match plists."
  (check-type host control-host)
  (unless (stringp session-id)
    (error 'invalid-control-request
           :reason "Session id must be a string."))
  (%with-host-lock (host)
    (let ((handle (open-session-handle (control-host-session-backend host)
                                       session-id :mode :read)))
      (unwind-protect
           (mapcar
            (lambda (match)
              (list :sequence (getf match :sequence)
                    :type (getf match :type)
                    :event (encode-session-event (getf match :event))))
            (session-handle-search handle text
                                   :case-sensitive case-sensitive
                                   :limit limit))
        (session-handle-close handle)))))

(defun %host-generate-session-id (host)
  (loop
    (let ((candidate (format nil "session-~D" (incf (%host-session-counter host)))))
      (unless (session-backend-exists-p (control-host-session-backend host) candidate)
        (return candidate)))))

(defun control-host-session-create (host &key id metadata title)
  "Create a durable session record and emit :SESSION.CREATED."
  (check-type host control-host)
  (%with-host-lock (host)
    (let* ((backend (control-host-session-backend host))
           (session-id (or id (%host-generate-session-id host))))
      (unless (and (stringp session-id) (plusp (length session-id)))
        (error 'invalid-control-request
               :reason "Session :ID must be a non-empty string."))
      (when (session-backend-exists-p backend session-id)
        (error 'invalid-control-request
               :reason (format nil "Session ~S already exists." session-id)))
      (when (and title (not (stringp title)))
        (error 'invalid-control-request
               :reason "Session :TITLE must be NIL or a string."))
      (let* ((titled-metadata (if (and (stringp title) (plusp (length title)))
                                  (append (copy-list metadata) (list :title title))
                                  (copy-list metadata)))
             (effective-metadata
               (%host-metadata-with-composition host titled-metadata))
             (handle (open-session-handle backend session-id
                                          :mode :write
                                          :metadata effective-metadata)))
        (session-handle-close handle))
      (let ((summary (%host-session-summary host session-id)))
        (%host-emit-locked host :session.created summary)
        summary))))

(defun control-host-session-update (host session-id &key
                                                 (metadata nil metadata-supplied-p)
                                                 (title nil title-supplied-p))
  "Update durable SESSION-ID metadata/title and emit :SESSION.UPDATED."
  (check-type host control-host)
  (%with-host-lock (host)
    (let ((handle (open-session-handle (control-host-session-backend host)
                                       session-id :mode :write)))
      (unwind-protect
           (progn
             (apply #'session-handle-update-metadata handle
                    (append (when metadata-supplied-p (list :metadata metadata))
                            (when title-supplied-p (list :title title))))
             (let ((summary (%host-session-summary host session-id)))
               (%host-emit-locked host :session.updated summary)
               summary))
        (ailh-kernel:with-cleanup-errors-ignored
       (session-handle-close handle))))))

(defun control-host-session-fork (host source-id new-id &key cut-sequence metadata title)
  "Fork durable SOURCE-ID into NEW-ID and emit :SESSION.FORKED."
  (check-type host control-host)
  (unless (and (stringp new-id) (plusp (length new-id)))
    (error 'invalid-control-request
           :reason "Fork :NEW-ID must be a non-empty string."))
  (when (and title (not (stringp title)))
    (error 'invalid-control-request
           :reason "Fork :TITLE must be NIL or a string."))
  (%with-host-lock (host)
    (let* ((effective-metadata
             (if (and (stringp title) (plusp (length title)))
                 (append (copy-list metadata) (list :title title))
                 metadata))
           (handle (session-fork (control-host-session-backend host)
                                 source-id new-id
                                 :cut-sequence cut-sequence
                                 :metadata effective-metadata
                                 :plugin-composition
                                 (%host-plugin-composition host))))
      (unwind-protect
           (let ((summary (%host-session-summary host new-id)))
             (let ((result (append summary
                                   (list :source-id source-id
                                         :cut-sequence cut-sequence))))
               (%host-emit-locked host :session.forked result)
               result))
        (ailh-kernel:with-cleanup-errors-ignored
       (session-handle-close handle))))))

(defun control-host-session-export (host session-id &key (format :json) cut-sequence)
  "Export durable SESSION-ID transcript as safe data or Markdown."
  (check-type host control-host)
  (%with-host-lock (host)
    (let ((handle (open-session-handle (control-host-session-backend host)
                                       session-id :mode :read)))
      (unwind-protect
           (let ((normalized (cond
                               ((member format '(:json :data) :test #'eq) :json)
                               ((member format '(:markdown :md) :test #'eq) :markdown)
                               (t (error 'invalid-control-request
                                         :reason (format nil "Export format must be :JSON or :MARKDOWN, got ~S."
                                                         format))))))
             (let ((current-composition (%host-plugin-composition host)))
               (if (eq normalized :json)
                   (list :id session-id
                         :format :json
                         :data (session-handle-export-data
                                handle
                                :cut-sequence cut-sequence
                                :plugin-composition current-composition))
                   (list :id session-id
                         :format :markdown
                         :markdown (session-handle-export-markdown
                                    handle
                                    :cut-sequence cut-sequence
                                    :plugin-composition current-composition)))))
        (session-handle-close handle)))))

(defun control-host-session-replay (host session-id)
  "Reconstruct durable SESSION-ID event log for replay/inspection and emit :SESSION.REPLAYED."
  (check-type host control-host)
  (%with-host-lock (host)
    (let ((handle (open-session-handle (control-host-session-backend host)
                                       session-id :mode :read)))
      (unwind-protect
           (let* ((metadata (session-handle-metadata handle))
                  (composition-report
                    (assert-session-plugin-composition-compatible
                     (getf metadata +session-plugin-composition-metadata-key+)
                     :current (%host-plugin-composition host)))
                  (effective-composition
                    (if (and (eq (getf composition-report :migration)
                                 :legacy-unrecorded)
                             (getf composition-report :current))
                        (getf composition-report :current)
                        (getf composition-report :recorded)))
                  (log (session-handle-log handle))
                  (replay (replay-session-log log))
                  (conversation (session-log-replay-conversation replay))
                  (trace (session-log-project-trace log))
                  (projection (project-session-handle handle
                                                      :include-messages nil
                                                      :include-trace nil)))
             (list :id session-id
                   :replayed-p t
                   :metadata metadata
                   :plugin-composition (copy-tree effective-composition)
                   :plugin-composition-report (copy-tree composition-report)
                   :lineage (session-lineage metadata)
                   :generation (session-handle-generation handle)
                   :event-count (session-log-length log)
                   :message-count (length (conversation-messages conversation))
                   :trace-length (length (agent-trace-steps trace))
                   :token-usage (getf projection :token-usage)
                   :compaction-state (getf projection :compaction-state)))
        (session-handle-close handle)))))

(defun control-host-session-resume (host session-id)
  "Resume/read durable SESSION-ID and emit :SESSION.RESUMED."
  (check-type host control-host)
  (%with-host-lock (host)
    (let ((detail (%host-session-detail-locked host session-id)))
      (%host-emit-locked host :session.resumed
                         (list :id session-id
                               :event-count (getf detail :event-count)
                               :generation (getf detail :generation)))
      (append (list :resumed-p t) detail))))

(defun control-host-session-delete (host session-id)
  "Delete durable SESSION-ID and emit :SESSION.DELETED."
  (check-type host control-host)
  (%with-host-lock (host)
    (let ((backend (control-host-session-backend host)))
      (unless (session-backend-exists-p backend session-id)
        (error 'unknown-session :session-id session-id))
      (unless (session-backend-delete backend session-id)
        (error 'unknown-session :session-id session-id))
      (%host-emit-locked host :session.deleted (list :id session-id))
      (list :deleted-p t :id session-id))))

(defun control-host-session-query (host &key id metadata limit)
  "Query durable sessions in HOST's backend by id/metadata filters."
  (check-type host control-host)
  (%with-host-lock (host)
    (%host-session-summaries-locked host :id id :metadata metadata :limit limit)))

;;; Agent lifecycle, prompt, steering, followup, and cancellation
