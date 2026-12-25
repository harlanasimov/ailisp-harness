(in-package #:ailh-session)

(defun %sync-stream (stream)
  (platform-sync-stream (current-platform) stream))

(defun %sync-file-path (pathname)
  (platform-sync-file (current-platform) pathname))

(defun %sync-directory (directory)
  (handler-case
      (platform-sync-directory (current-platform) directory)
    (error () nil)))

(defclass file-session-backend (session-backend)
  ((directory :initarg :directory
              :reader file-session-backend-directory)
   (checksum-p :initarg :checksum-p
               :initform t
               :reader file-session-backend-checksum-p))
  (:documentation "Append-only S-expression event-log backend with immutable generations.

Each session stores immutable `genN.sexp` generation files inside an `<id>/`
directory plus an append-oriented `journal.sexp` containing checksummed records
for events written after that generation. Materialization atomically writes a
new generation and resets the journal header."))

(defun make-file-session-backend (&key directory (checksum-p t))
  "Create a file event-session backend rooted at absolute DIRECTORY."
  (unless (member checksum-p '(t nil))
    (error 'invalid-session-store
           :reason (format nil "Checksum flag must be T or NIL, got ~S." checksum-p)))
  (make-instance 'file-session-backend
                 :directory (%canonical-store-directory directory)
                 :checksum-p checksum-p))

(defun make-session-backend-for-directory (directory)
  "Create a file session backend for DIRECTORY, or a memory backend when NIL."
  (if directory
      (make-file-session-backend :directory directory)
      (make-memory-session-backend)))

(defun %file-directory (backend)
  (file-session-backend-directory backend))

(defun %file-session-directory (backend session-id)
  (merge-pathnames (format nil "~A/" session-id)
                   (%file-directory backend)))

(defun %file-generation-path (backend session-id generation)
  (merge-pathnames (format nil "gen~D.sexp" generation)
                   (%file-session-directory backend session-id)))

(defun %file-journal-path (backend session-id)
  (merge-pathnames "journal.sexp"
                   (%file-session-directory backend session-id)))

;;; Version-1 session file compatibility (persisted session data import)

(defun %file-legacy-path (backend session-id)
  (merge-pathnames (format nil "~A.sexp" session-id)
                   (%file-directory backend)))

(defun %file-temp-path (pathname)
  (make-pathname :name (format nil ".~A.tmp" (pathname-name pathname))
                 :type nil
                 :defaults pathname))

(defun %atomic-write-form (pathname form)
  (%call-store-io
   (format nil "Could not write session file ~A" pathname)
   (lambda ()
     (ensure-directories-exist pathname)
     (let ((temporary (%file-temp-path pathname)))
       (unwind-protect
            (progn
              (with-open-file (stream temporary
                                      :direction :output
                                      :if-exists :supersede
                                      :if-does-not-exist :create
                                      :external-format :utf-8)
                (let ((*print-readably* t)
                      (*print-pretty* nil)
                      (*print-circle* nil))
                  (prin1 form stream)
                  (terpri stream))
                (%sync-stream stream))
              (uiop:rename-file-overwriting-target temporary pathname)
              (%sync-directory (uiop:ensure-directory-pathname
                                (directory-namestring pathname)))
              pathname)
         (when (probe-file temporary)
           (ailh-kernel:with-cleanup-errors-ignored
       (delete-file temporary))))))))

(defun %atomic-write-records (pathname forms)
  (%call-store-io
   (format nil "Could not write session journal ~A" pathname)
   (lambda ()
     (ensure-directories-exist pathname)
     (let ((temporary (%file-temp-path pathname)))
       (unwind-protect
            (progn
              (with-open-file (stream temporary
                                      :direction :output
                                      :if-exists :supersede
                                      :if-does-not-exist :create
                                      :external-format :utf-8)
                (let ((*print-readably* t)
                      (*print-pretty* nil)
                      (*print-circle* nil))
                  (dolist (form forms)
                    (prin1 form stream)
                    (terpri stream)))
                (%sync-stream stream))
              (uiop:rename-file-overwriting-target temporary pathname)
              (%sync-directory (uiop:ensure-directory-pathname
                                (directory-namestring pathname)))
              pathname)
         (when (probe-file temporary)
           (ailh-kernel:with-cleanup-errors-ignored
       (delete-file temporary))))))))

;;; Journal records

(defun %make-journal-record (kind payload checksum-p)
  (let ((record (list :journal-record :kind kind :payload payload)))
    (if checksum-p
        (append record (list :checksum (%session-checksum payload)))
        record)))

(defun %journal-header-record (generation checksum-p)
  (%make-journal-record
   :header
   (list :version +session-storage-format-version+
         :base-generation generation)
   checksum-p))

(defun %journal-event-record (event checksum-p)
  (%make-journal-record
   :event
   (list :sequence (session-event-sequence event)
         :event (encode-session-event event))
   checksum-p))

(defun %write-journal (pathname generation events checksum-p)
  (let ((forms (cons (%journal-header-record generation checksum-p)
                     (mapcar (lambda (event)
                               (%journal-event-record event checksum-p))
                             events))))
    (%atomic-write-records pathname forms)))

(defun %read-journal-forms (pathname)
  (%call-store-io
   (format nil "Could not read session journal ~A" pathname)
   (lambda ()
     (with-open-file (stream pathname
                             :direction :input
                             :external-format :utf-8)
       (let ((*read-eval* nil)
             (*package* (find-package '#:ailh-session))
             (*readtable* (copy-readtable nil))
             (eof (gensym "EOF"))
             (forms '())
             (torn-tail-p nil))
         (handler-case
             (loop
               (let ((form (read stream nil eof)))
                 (when (eq form eof)
                   (return))
                 (push form forms)))
           (error ()
             (setf torn-tail-p t)))
         (values (nreverse forms) torn-tail-p))))))

(defun %decode-journal-record (form checksum-p)
  (let ((plist (%require-tag form :journal-record "journal record")))
    (let ((payload (getf plist :payload))
          (kind (getf plist :kind)))
      (unless (member kind '(:header :event) :test #'eq)
        (%invalid-data (format nil "Unknown journal record kind ~S." kind)))
      (let ((checksum-supplied-p (%plist-has-key-p plist :checksum)))
        (when checksum-supplied-p
          (unless (%checksum-matches-p payload (getf plist :checksum))
            (%invalid-data "Journal record checksum mismatch.")))
        (when (and checksum-p (not checksum-supplied-p))
          (%invalid-data "Journal record is missing its checksum.")))
      (values kind payload))))

(defun %decode-journal-header (payload)
  (unless (and (%proper-list-p payload) (evenp (length payload)))
    (%invalid-data (format nil "Journal header payload must be a plist, got ~S."
                           payload)))
  (unless (eql (getf payload :version) +session-storage-format-version+)
    (%invalid-data
     (format nil "Unsupported journal version ~S." (getf payload :version))))
  (let ((generation (getf payload :base-generation)))
    (unless (and (integerp generation) (>= generation 0))
      (%invalid-data (format nil "Invalid journal base generation ~S." generation)))
    generation))

(defun %decode-journal-event (payload expected-generation)
  (declare (ignore expected-generation))
  (unless (and (%proper-list-p payload) (evenp (length payload)))
    (%invalid-data (format nil "Journal event payload must be a plist, got ~S."
                           payload)))
  (let* ((sequence (getf payload :sequence))
         (event-form (getf payload :event)))
    (unless (and (integerp sequence) (plusp sequence))
      (%invalid-data (format nil "Invalid journal event sequence ~S." sequence)))
    (let ((event (decode-session-event event-form)))
      (unless (= sequence (session-event-sequence event))
        (%invalid-data
         (format nil "Journal sequence ~S does not match event sequence ~S."
                 sequence (session-event-sequence event))))
      event)))

(defun %read-journal (backend session-id generation &key truncate-torn-tail)
  "Return (values events torn-tail-p) for the session journal."
  (let ((pathname (%file-journal-path backend session-id))
        (checksum-p (file-session-backend-checksum-p backend)))
    (if (not (probe-file pathname))
        (progn
          (when truncate-torn-tail
            (%write-journal pathname generation nil checksum-p))
          (values nil nil))
        (multiple-value-bind (forms parse-torn-p)
            (%read-journal-forms pathname)
          (let ((header-present-p nil)
                (events '())
                (torn-tail-p parse-torn-p)
                (base-mismatch-p nil)
                (stop-p nil))
            (dolist (form forms)
              (unless (or stop-p torn-tail-p base-mismatch-p)
                (handler-case
                    (multiple-value-bind (kind payload)
                        (%decode-journal-record form checksum-p)
                      (cond
                        ((eq kind :header)
                         (if header-present-p
                             (%invalid-data "Journal contains multiple headers.")
                             (let ((base (%decode-journal-header payload)))
                               (setf header-present-p t)
                               (unless (= base generation)
                                 (setf base-mismatch-p t)))))
                        (t
                         (unless header-present-p
                           (%invalid-data "Journal event appears before header."))
                         (push (%decode-journal-event payload generation) events))))
                  (error ()
                    (setf torn-tail-p t
                          stop-p t)))))
            (when base-mismatch-p
              (setf events nil
                    torn-tail-p nil))
            (let ((effective-events (nreverse events)))
              (when (and truncate-torn-tail
                         (or torn-tail-p base-mismatch-p
                             (not header-present-p)))
                (cond
                  (base-mismatch-p
                   (%write-journal pathname generation nil checksum-p))
                  (torn-tail-p
                   (%write-journal pathname generation effective-events checksum-p))
                  ((not header-present-p)
                   (%write-journal pathname generation nil checksum-p))))
              (values effective-events torn-tail-p)))))))

;;; Generation files

(defun %parse-generation-number (name)
  (when (and (stringp name)
             (> (length name) 3)
             (string= "gen" name :end1 3 :end2 3)
             (every #'digit-char-p (subseq name 3)))
    (parse-integer (subseq name 3))))

(defun %generation-files (backend session-id)
  (let ((session-directory (%file-session-directory backend session-id)))
    (if (probe-file session-directory)
        (%call-store-io
         "Could not list session generation files"
         (lambda ()
           (let ((files '()))
             (dolist (path (directory (merge-pathnames "gen*.sexp" session-directory)))
               (let ((generation (%parse-generation-number (pathname-name path))))
                 (when generation
                   (push (cons generation path) files))))
             (sort files #'> :key #'car))))
        nil)))
(defun %legacy-session-file (backend session-id)
  (let ((path (%file-legacy-path backend session-id)))
    (when (probe-file path) path)))

(defun %load-legacy-snapshot (backend session-id pathname)
  (declare (ignore backend))
  (let* ((form (%read-session-sexp pathname))
         (session (%decode-session-data form)))
    (unless (string= (session-id session) session-id)
      (%invalid-data
       (format nil "Session file for ~S contains session id ~S."
               session-id (session-id session))))
    (let ((log (session-log-from-snapshot session)))
      (list :metadata (session-metadata session)
            :events (session-log-events log)
            :generation 0
            :torn-tail-p nil
            :legacy-p t))))

(defmethod %backend-load ((backend file-session-backend) session-id &key
                          truncate-torn-tail)
  (%validate-session-id session-id)
  (let ((generation-files (%generation-files backend session-id)))
    (if (null generation-files)
        (let ((legacy (%legacy-session-file backend session-id)))
          (if legacy
              (%load-legacy-snapshot backend session-id legacy)
              (error 'unknown-session :session-id session-id)))
        (destructuring-bind (generation . pathname) (first generation-files)
          (let* ((form (%read-session-sexp pathname))
                 (decoded (decode-session-generation form))
                 (decoded-id (session-generation-id decoded)))
            (unless (string= decoded-id session-id)
              (%invalid-data
               (format nil "Generation file ~A contains session id ~S."
                       pathname decoded-id)))
            (unless (= (session-generation-number decoded) generation)
              (%invalid-data
               (format nil "Generation file ~A declares generation ~D."
                       pathname (session-generation-number decoded))))
            (multiple-value-bind (journal-events torn-tail-p)
                (%read-journal backend session-id generation
                               :truncate-torn-tail truncate-torn-tail)
              (let ((events (append (session-log-events
                                     (session-generation-log decoded))
                                    journal-events)))
                (list :metadata (session-generation-metadata decoded)
                      :events events
                      :generation generation
                      :torn-tail-p torn-tail-p
                      :legacy-p nil))))))))

(defmethod %backend-append-events ((backend file-session-backend) session-id
                                   generation events)
  (%validate-session-id session-id)
  (check-type events list)
  (let* ((journal (%file-journal-path backend session-id))
         (checksum-p (file-session-backend-checksum-p backend)))
    (%call-store-io
     (format nil "Could not append events to session ~S" session-id)
     (lambda ()
       (let ((needs-header-p
               (or (not (probe-file journal))
                   (zerop (or (with-open-file (stream journal :direction :input
                                                      :if-does-not-exist nil
                                                      :external-format :utf-8)
                                (file-length stream))
                              0)))))
         (when needs-header-p
           (%write-journal journal generation nil checksum-p)))
       (with-open-file (stream journal
                               :direction :output
                               :if-exists :append
                               :if-does-not-exist :create
                               :external-format :utf-8)
         (let ((*print-readably* t)
               (*print-pretty* nil)
               (*print-circle* nil))
           (dolist (event events)
             (prin1 (%journal-event-record event checksum-p) stream)
             (terpri stream))
           (%sync-stream stream)))
       (incf (%backend-append-count backend))
       events))))

(defmethod %backend-sync ((backend file-session-backend) session-id generation)
  (declare (ignore generation))
  (let ((journal (%file-journal-path backend session-id)))
    (%call-store-io
     (format nil "Could not sync session ~S" session-id)
     (lambda ()
       (when (probe-file journal)
         (%sync-file-path journal))
       (incf (%backend-sync-count backend))
       t))))

(defmethod %backend-materialize-generation ((backend file-session-backend)
                                             session-id metadata base-generation events)
  (%validate-session-id session-id)
  (%validate-session-metadata metadata)
  (check-type events list)
  (let* ((new-generation (1+ base-generation))
         (log (make-session-log :events (copy-list events)))
         (generation (make-session-generation
                      :id session-id
                      :metadata metadata
                      :number new-generation
                      :log log))
         (form (encode-session-generation
                generation
                :checksum-p (file-session-backend-checksum-p backend)))
         (pathname (%file-generation-path backend session-id new-generation))
         (journal (%file-journal-path backend session-id)))
    (%atomic-write-form pathname form)
    (%write-journal journal new-generation nil
                    (file-session-backend-checksum-p backend))
    (incf (%backend-materialization-count backend))
    new-generation))

(defmethod session-backend-ids ((backend file-session-backend))
  (let* ((directory (%file-directory backend))
         (probe (probe-file directory))
         (ids (make-hash-table :test #'equal)))
    (when (and probe (null (pathname-name probe)))
      (%call-store-io
       "Could not list session directories"
       (lambda ()
         (dolist (subdirectory (uiop:subdirectories directory))
           (let* ((normalized (uiop:ensure-directory-pathname subdirectory))
                  (name (first (last (pathname-directory normalized)))))
             (when (and (stringp name) (%valid-session-id-p name))
               (setf (gethash name ids) t))))
         (dolist (path (directory (merge-pathnames "*.sexp" directory)))
           (when (null (pathname-name (probe-file path)))
             nil)
           (let ((name (pathname-name path)))
             (when (and (stringp name) (%valid-session-id-p name)
                        (not (null (pathname-type path))))
               (setf (gethash name ids) t)))))))
    (let ((result '()))
      (maphash (lambda (id value)
                 (declare (ignore value))
                 (push id result))
               ids)
      (sort result #'string<))))

(defun %session-files-exist-p (backend session-id)
  (or (probe-file (%file-legacy-path backend session-id))
      (probe-file (%file-session-directory backend session-id))))

(defmethod %session-backend-updated-at ((backend file-session-backend) session-id)
  (%validate-session-id session-id)
  (let ((paths (append (mapcar #'cdr (%generation-files backend session-id))
                       (list (%file-journal-path backend session-id)
                             (%file-legacy-path backend session-id))))
        (latest nil))
    (dolist (path paths latest)
      (when (probe-file path)
        (let ((written (file-write-date path)))
          (when (and written (or (null latest) (> written latest)))
            (setf latest written)))))))

(defmethod session-backend-delete ((backend file-session-backend) session-id)
  (%validate-session-id session-id)
  (when (%backend-write-locked-p backend session-id)
    (error 'session-write-locked :session-id session-id))
  (if (not (%session-files-exist-p backend session-id))
      nil
      (%call-store-io
       (format nil "Could not delete session ~S" session-id)
       (lambda ()
         (let ((legacy (%file-legacy-path backend session-id))
               (session-directory (%file-session-directory backend session-id)))
           (when (probe-file legacy)
             (delete-file legacy))
           (when (probe-file session-directory)
             (uiop:delete-directory-tree
              (uiop:ensure-directory-pathname (truename session-directory))
              :validate t :if-does-not-exist :ignore))
           t)))))
