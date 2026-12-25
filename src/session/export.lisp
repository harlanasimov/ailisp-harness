(in-package #:ailh-session)

;;; Session metadata updates and transcript export

(defun %remove-plist-key (plist key)
  (loop for (candidate value) on plist by #'cddr
        unless (eq candidate key)
          append (list candidate value)))

(defun %metadata-merge (existing updates)
  (let ((result '()))
    (loop for (key value) on existing by #'cddr
          unless (loop for (update-key nil) on updates by #'cddr
                       thereis (eq key update-key))
            do (setf result (append result (list key value))))
    (loop for (key value) on updates by #'cddr
          do (setf result (append result (list key value))))
    result))

(defun session-handle-update-metadata (handle &key
                                                (metadata nil metadata-supplied-p)
                                                (title nil title-supplied-p))
  "Update HANDLE's metadata/title and return the effective metadata plist.

When METADATA is supplied its keys replace matching keys in the existing metadata
(other keys are preserved). TITLE sets :TITLE; a NIL or empty title removes it.
Events are preserved while the session is rematerialized."
  (check-type handle session-handle)
  (%check-handle-open handle)
  (when metadata-supplied-p
    (%validate-session-metadata metadata))
  (let* ((existing (session-handle-metadata handle))
         (updated (if metadata-supplied-p
                      (%metadata-merge existing metadata)
                      (copy-list existing))))
    (when title-supplied-p
      (unless (or (null title) (stringp title))
        (error 'invalid-session-query
               :reason (format nil "Session title must be NIL or a string, got ~S." title)))
      (setf updated (%remove-plist-key updated :title))
      (when (and (stringp title) (plusp (length title)))
        (setf updated (append updated (list :title title)))))
    (%validate-session-metadata-composition updated)
    (session-handle-materialize handle :metadata updated)
    (session-handle-metadata handle)))

(defun %session-export-selected-events (handle cut-sequence)
  (%check-handle-open handle)
  (let* ((events (session-log-events (session-handle-log handle)))
         (total (length events))
         (cut (or cut-sequence total)))
    (unless (and (integerp cut) (>= cut 0) (<= cut total))
      (error 'invalid-session-query
             :reason (format nil "Export cut sequence ~S must be between 0 and ~D."
                             cut-sequence total)))
    (values (subseq events 0 cut) cut total)))

(defun %export-message-data (message)
  (list :role (message-role message)
        :content (message-content message)
        :tool-call-id (message-tool-call-id message)
        :tool-name (message-tool-name message)
        :tool-calls
        (mapcar (lambda (call)
                  (list :id (tool-call-id call)
                        :name (tool-call-name call)
                        :arguments (copy-tree (tool-call-arguments call))))
                (message-tool-calls message))
        :content-block-kinds (mapcar #'content-block-kind
                                    (message-content-blocks message))))

(defun %session-export-composition-state (metadata plugin-composition)
  "Return (values effective-composition report) for export metadata."
  (let* ((recorded (getf metadata +session-plugin-composition-metadata-key+))
         (report (session-plugin-composition-report
                  recorded :current plugin-composition))
         (legacy-migration-p (eq (getf report :migration) :legacy-unrecorded))
         (effective
           (if (and legacy-migration-p plugin-composition)
               (validate-session-plugin-composition plugin-composition)
               (getf report :recorded))))
    (values effective report)))

(defun session-handle-export-data (handle &key cut-sequence plugin-composition)
  "Return a safe transcript export plist for HANDLE preserving event-log provenance.

Recorded plugin composition is validated and migrated; when
PLUGIN-COMPOSITION is supplied the current composition is included in the
compatibility report and used to migrate older sessions with :LEGACY-UNRECORDED composition metadata."
  (check-type handle session-handle)
  (multiple-value-bind (selected cut total)
      (%session-export-selected-events handle cut-sequence)
    (let ((stored-metadata (session-handle-metadata handle)))
      (multiple-value-bind (effective-composition report)
          (%session-export-composition-state stored-metadata plugin-composition)
        (let* ((metadata (session-metadata-with-plugin-composition
                          stored-metadata effective-composition))
               (log (make-session-log :events (copy-list selected)))
               (projection (project-session-log log :metadata metadata))
               (messages (getf projection :messages)))
          (list :schema "ailisp-harness.session.transcript"
                :version 1
                :id (session-handle-id handle)
                :title (getf metadata :title)
                :metadata metadata
                :lineage (session-lineage metadata)
                :generation (session-handle-generation handle)
                :event-count (length selected)
                :source-event-count total
                :last-sequence (if selected
                                   (session-event-sequence (car (last selected)))
                                   0)
                :cut-sequence cut
                :plugin-composition (copy-tree effective-composition)
                :plugin-composition-report (copy-tree report)
                :token-usage (copy-tree (getf projection :token-usage))
                :tool-usage (copy-tree (getf projection :tool-usage))
                :compaction-state (copy-tree (getf projection :compaction-state))
                :messages (mapcar #'%export-message-data messages)
                :events (mapcar #'encode-session-event selected)))))))

(defun %markdown-fence (text)
  (format nil "```text~%~A~%```" (or text "")))

(defun %markdown-message-event (event)
  (let* ((message (message-event-message event))
         (role (string-upcase (symbol-name (message-role message))))
         (content (or (message-content message) "")))
    (format nil "## ~A (event #~D, turn ~A, step ~A)~%~%~A~%~%"
            role
            (session-event-sequence event)
            (session-event-turn event)
            (session-event-step event)
            content)))

(defun %markdown-tool-call-event (event)
  (let ((call (tool-call-event-tool-call event)))
    (format nil "### Tool call ~A (event #~D)~%~%~A~%~%"
            (tool-call-name call)
            (session-event-sequence event)
            (%markdown-fence (with-standard-io-syntax
                               (let ((*print-readably* nil)
                                     (*print-pretty* nil))
                                 (prin1-to-string (tool-call-arguments call))))))))

(defun %markdown-tool-result-event (event)
  (format nil "### Tool result ~A (event #~D, status=~A, outcome=~A)~%~%~A~%~%"
          (tool-result-event-tool-name event)
          (session-event-sequence event)
          (tool-result-event-status event)
          (tool-result-event-outcome event)
          (%markdown-fence (tool-result-event-observation event))))

(defun %markdown-compaction-event (event)
  (format nil "### Compaction (event #~D)~%~%strategy=~A reason=~A range=~A..~A pruned=~D~%~%~A~%~%"
          (session-event-sequence event)
          (compaction-event-strategy event)
          (compaction-event-reason event)
          (compaction-event-start-sequence event)
          (compaction-event-end-sequence event)
          (length (compaction-event-pruned-sequences event))
          (or (and (compaction-event-summary event)
                   (message-content (compaction-event-summary event)))
              "")))

(defun %markdown-extension-event (event)
  (format nil "### Extension ~A (event #~D)~%~%~A~%~%"
          (extension-event-kind event)
          (session-event-sequence event)
          (%markdown-fence
           (with-standard-io-syntax
             (let ((*print-readably* nil)
                   (*print-pretty* nil))
               (prin1-to-string (extension-event-data event)))))))

(defun %markdown-event-body (event)
  (cond
    ((typep event 'message-event) (%markdown-message-event event))
    ((typep event 'tool-call-event) (%markdown-tool-call-event event))
    ((typep event 'tool-result-event) (%markdown-tool-result-event event))
    ((typep event 'compaction-event) (%markdown-compaction-event event))
    ((typep event 'extension-event) (%markdown-extension-event event))
    ((typep event 'turn-start-event)
     (format nil "### Turn ~A started (event #~D)~%~%"
             (session-event-turn event) (session-event-sequence event)))
    ((typep event 'turn-end-event)
     (format nil "### Turn ~A ended (event #~D, status=~A, stop=~A)~%~%"
             (session-event-turn event) (session-event-sequence event)
             (turn-end-event-status event) (turn-end-event-stop-reason event)))
    (t nil)))

(defun session-handle-export-markdown (handle &key cut-sequence plugin-composition)
  "Return a Markdown transcript for HANDLE with sequence-level provenance.

Recorded plugin composition is validated and migrated; when
PLUGIN-COMPOSITION is supplied it participates in the compatibility report."
  (check-type handle session-handle)
  (multiple-value-bind (selected cut total)
      (%session-export-selected-events handle cut-sequence)
    (let ((stored-metadata (session-handle-metadata handle)))
      (multiple-value-bind (effective-composition report)
          (%session-export-composition-state stored-metadata plugin-composition)
        (let ((metadata (session-metadata-with-plugin-composition
                         stored-metadata effective-composition)))
          (with-output-to-string (stream)
            (format stream "# Session ~A~%~%" (session-handle-id handle))
            (when (getf metadata :title)
              (format stream "**Title:** ~A~%~%" (getf metadata :title)))
            (format stream "- Generation: ~D~%- Events: ~D/~D (cut ~D)~%- Last sequence: ~D~%"
                    (session-handle-generation handle)
                    (length selected) total cut
                    (if selected (session-event-sequence (car (last selected))) 0))
            (format stream "- Plugin composition: schema ~D, ~A, ~D plugin(s), ~D service provider(s), ~A~%"
                    (getf effective-composition :schema-version)
                    (getf report :status)
                    (length (getf effective-composition :plugins))
                    (length (getf effective-composition :service-providers))
                    (if (getf report :compatible-p)
                        "compatible"
                        "incompatible"))
            (when metadata
              (format stream "- Metadata: `~A`~%"
                      (with-standard-io-syntax
                        (let ((*print-readably* nil) (*print-pretty* nil))
                          (prin1-to-string metadata)))))
            (let ((lineage (session-lineage metadata)))
              (when lineage
                (format stream "- Forked from: ~A at sequence ~D~%"
                        (getf lineage :forked-from) (getf lineage :fork-sequence))))
            (terpri stream)
            (dolist (event selected)
              (let ((body (%markdown-event-body event)))
                (when body (write-string body stream))))
            (write-line "## Event log provenance" stream)
            (terpri stream)
            (dolist (event selected)
              (format stream "- #~D ~A (turn ~A, step ~A)~%"
                      (session-event-sequence event)
                      (session-event-type event)
                      (session-event-turn event)
                      (session-event-step event)))))))))
