(in-package #:ailh-session)

(defun %query-invalid (reason)
  (error 'invalid-session-query :reason reason))

(defun %query-data-equal-p (left right)
  (cond
    ((and (stringp left) (stringp right)) (string= left right))
    ((and (numberp left) (numberp right)) (= left right))
    ((and (consp left) (consp right))
     (and (%query-data-equal-p (car left) (car right))
          (%query-data-equal-p (cdr left) (cdr right))))
    (t (equal left right))))

(defun %validate-query-limit (limit)
  (unless (or (null limit) (and (integerp limit) (>= limit 0)))
    (%query-invalid (format nil "Query limit must be NIL or a non-negative integer, got ~S."
                            limit)))
  limit)

(defun %validate-query-metadata (metadata)
  (when metadata
    (%validate-session-metadata metadata)))

(defun %metadata-matches-p (stored filter)
  (loop for (key value) on filter by #'cddr
        always (and (loop for (stored-key nil) on stored by #'cddr
                          thereis (eq key stored-key))
                    (%query-data-equal-p
                     (getf stored key)
                     value))))

(defun session-log-search (log text &key (case-sensitive nil) limit)
  "Search LOG events for TEXT and return matching event plists.

Each match is (:SEQUENCE n :TYPE event-type :EVENT event). Results are
chronological and limited by LIMIT when supplied."
  (check-type log session-log)
  (unless (stringp text)
    (%query-invalid (format nil "Search text must be a string, got ~S." text)))
  (unless (member case-sensitive '(t nil))
    (%query-invalid (format nil "Case-sensitive flag must be T or NIL, got ~S."
                            case-sensitive)))
  (%validate-query-limit limit)
  (let ((needle (if case-sensitive text (string-downcase text)))
        (matches '()))
    (dolist (event (session-log-events log) (nreverse matches))
      (let* ((rendered (%canonical-sexp-string (encode-session-event event)))
             (haystack (if case-sensitive rendered (string-downcase rendered))))
        (when (search needle haystack)
          (push (list :sequence (session-event-sequence event)
                      :type (session-event-type event)
                      :event event)
                matches)
          (when (and limit (>= (length matches) limit))
            (return (nreverse matches))))))))

(defun session-handle-search (handle text &key (case-sensitive nil) limit)
  "Search HANDLE's events for TEXT using SESSION-LOG-SEARCH."
  (%check-handle-open handle)
  (session-log-search (session-handle-log handle)
                      text
                      :case-sensitive case-sensitive
                      :limit limit))

(defgeneric session-backend-query (backend &key id metadata limit)
  (:documentation "Query stored sessions by id/metadata filters and return summary plists."))

(defmethod session-backend-query ((backend session-backend) &key id metadata limit)
  "Return deterministic summary plists for sessions matching ID/METADATA.

ID matches exactly when supplied. Every key/value in METADATA must match stored
session metadata. LIMIT bounds the number of summaries."
  (check-type backend session-backend)
  (when id
    (unless (stringp id)
      (%query-invalid (format nil "Session query :ID must be NIL or a string, got ~S." id)))
    (%validate-session-id id))
  (%validate-query-metadata metadata)
  (%validate-query-limit limit)
  (when (eql limit 0)
    (return-from session-backend-query '()))
  (let ((summaries '())
        (count 0))
    (dolist (session-id (session-backend-ids backend) (nreverse summaries))
      (when (or (null id) (string= id session-id))
        (let ((handle (open-session-handle backend session-id :mode :read)))
          (unwind-protect
               (let ((stored (session-handle-metadata handle)))
                 (when (or (null metadata) (%metadata-matches-p stored metadata))
                   (push (list :id session-id
                               :title (getf stored :title)
                               :metadata stored
                               :lineage (session-lineage stored)
                               :generation (session-handle-generation handle)
                               :updated-at (%session-backend-updated-at
                                            backend session-id)
                               :event-count (session-log-length
                                             (session-handle-log handle)))
                         summaries)
                   (incf count)))
            (session-handle-close handle)))
        (when (and limit (>= count limit))
          (return (nreverse summaries)))))))
