(in-package #:lisp-harness.session)

(defconstant +session-store-context-key+ :lisp-harness.session/store
  "Context key under which a <SESSION-STORE> is stored.")

(defclass <session-store> ()
  ()
  (:documentation "Base class for pluggable session stores.

Subclasses implement SESSION-STORE-SAVE, SESSION-STORE-LOAD,
SESSION-STORE-DELETE, and SESSION-STORE-IDS."))

(defgeneric session-store-save (store session)
  (:documentation "Persist SESSION in STORE and return SESSION.

Saving an existing session id replaces the stored snapshot."))

(defgeneric session-store-load (store session-id)
  (:documentation "Load and return the <SESSION> stored under SESSION-ID.

Signal UNKNOWN-SESSION when SESSION-ID is not present."))

(defgeneric session-store-delete (store session-id)
  (:documentation "Delete SESSION-ID from STORE.

Return true when a stored session was removed, NIL otherwise."))

(defgeneric session-store-ids (store)
  (:documentation "Return a deterministic fresh list of stored session ids."))

(defgeneric session-store-contains-p (store session-id)
  (:documentation "Return true when SESSION-ID exists in STORE."))

(defmethod session-store-contains-p ((store <session-store>) session-id)
  (handler-case
      (progn
        (session-store-load store session-id)
        t)
    (unknown-session () nil)))

(defun context-session-store (context)
  "Return the session store installed in CONTEXT.

Signal SESSION-STORE-MISSING when none is installed."
  (check-type context <context>)
  (or (context-get context +session-store-context-key+ nil)
      (error 'session-store-missing)))

(defun install-session-store (context store)
  "Install STORE in CONTEXT and return STORE."
  (check-type context <context>)
  (check-type store <session-store>)
  (context-set context +session-store-context-key+ store)
  store)

;;; In-memory store

(defclass <memory-session-store> (<session-store>)
  ((sessions :initform (make-hash-table :test #'equal)
             :reader %memory-session-table)
   (order :initform '()
          :accessor %memory-session-order))
  (:documentation "In-memory session store preserving insertion order."))

(defun make-memory-session-store (&key sessions)
  "Create a memory store and optionally save SESSIONS in order."
  (check-type sessions list)
  (let ((store (make-instance '<memory-session-store>)))
    (dolist (session sessions store)
      (session-store-save store session))))

(defmethod session-store-save ((store <memory-session-store>) session)
  (check-type store <memory-session-store>)
  (check-type session <session>)
  (let ((id (%validate-session-id (session-id session))))
    (unless (nth-value 1 (gethash id (%memory-session-table store)))
      (setf (%memory-session-order store)
            (append (%memory-session-order store) (list id))))
    (setf (gethash id (%memory-session-table store)) session)
    session))

(defmethod session-store-load ((store <memory-session-store>) session-id)
  (check-type store <memory-session-store>)
  (%validate-session-id session-id)
  (multiple-value-bind (session present-p)
      (gethash session-id (%memory-session-table store))
    (if present-p
        session
        (error 'unknown-session :session-id session-id))))

(defmethod session-store-delete ((store <memory-session-store>) session-id)
  (check-type store <memory-session-store>)
  (%validate-session-id session-id)
  (when (nth-value 1 (gethash session-id (%memory-session-table store)))
    (remhash session-id (%memory-session-table store))
    (setf (%memory-session-order store)
          (remove session-id (%memory-session-order store) :test #'string=))
    t))

(defmethod session-store-ids ((store <memory-session-store>))
  (check-type store <memory-session-store>)
  (copy-list (%memory-session-order store)))

;;; File store

(defun %canonical-store-directory (directory)
  (unless (or (stringp directory) (pathnamep directory))
    (error 'invalid-session-store
           :reason (format nil "Session store directory must be a string or pathname, got ~S."
                           directory)))
  (handler-case
      (let ((path (uiop:ensure-directory-pathname directory)))
        (unless (eq :absolute (first (pathname-directory path)))
          (error 'invalid-session-store
                 :reason (format nil "Session store directory ~S must be absolute." directory)))
        (let ((existing (probe-file path)))
          (cond
            ((and existing (pathname-name existing))
             (error 'invalid-session-store
                    :reason (format nil "Session store path ~S exists and is not a directory."
                                    directory)))
            (existing
             (uiop:ensure-directory-pathname (truename existing)))
            (t
             path))))
    (invalid-session-store (condition)
      (error condition))
    (error (condition)
      (error 'invalid-session-store
             :reason (format nil "Invalid session store directory ~S: ~A" directory condition)))))

(defclass <file-session-store> (<session-store>)
  ((directory :initarg :directory
              :reader file-session-store-directory))
  (:documentation "File-backed session store using one readably printed S-expression per session."))

(defmethod initialize-instance :after ((store <file-session-store>) &key)
  (setf (slot-value store 'directory)
        (%canonical-store-directory (file-session-store-directory store))))

(defun make-file-session-store (&key directory)
  "Create a file session store rooted at the absolute DIRECTORY pathname."
  (make-instance '<file-session-store> :directory directory))

(defun %session-file-pathname (store session-id)
  (merge-pathnames (format nil "~A.sexp" session-id)
                   (file-session-store-directory store)))

(defun %call-store-io (description thunk)
  (handler-case
      (funcall thunk)
    (session-error (condition)
      (error condition))
    (error (condition)
      (error 'session-persistence-error
             :reason (format nil "~A: ~A" description condition)))))

(defun %read-session-sexp (pathname)
  (%call-store-io
   (format nil "Could not read session file ~A" pathname)
   (lambda ()
     (with-open-file (stream pathname :direction :input :external-format :utf-8)
       (handler-case
           (let ((*read-eval* nil)
                 (*package* (find-package '#:lisp-harness.session))
                 (*readtable* (copy-readtable nil))
                 (eof (gensym "EOF")))
             (let ((form (read stream nil eof)))
               (when (eq form eof)
                 (%invalid-data "Session file is empty."))
               (let ((trailing (read stream nil eof)))
                 (unless (eq trailing eof)
                   (%invalid-data "Session file contains trailing data.")))
               form))
         (invalid-session-data (condition)
           (error condition))
         (error (condition)
           (%invalid-data
            (format nil "Could not parse session file ~A: ~A" pathname condition))))))))

(defmethod session-store-save ((store <file-session-store>) session)
  (check-type store <file-session-store>)
  (check-type session <session>)
  (let* ((id (%validate-session-id (session-id session)))
         (directory (file-session-store-directory store))
         (final (%session-file-pathname store id))
         (temporary (merge-pathnames (format nil ".~A.sexp.tmp" id) directory)))
    (%call-store-io
     (format nil "Could not save session ~S" id)
     (lambda ()
       (ensure-directories-exist directory)
       (unwind-protect
            (progn
              (with-open-file (stream temporary
                                      :direction :output
                                      :if-exists :supersede
                                      :if-does-not-exist :create
                                      :external-format :utf-8)
                (let ((*print-readably* t)
                      (*print-pretty* nil))
                  (prin1 (%encode-session-data session) stream)
                  (terpri stream)))
              (uiop:rename-file-overwriting-target temporary final)
              session)
         (when (probe-file temporary)
           (ignore-errors (delete-file temporary))))))))

(defmethod session-store-load ((store <file-session-store>) session-id)
  (check-type store <file-session-store>)
  (let* ((id (%validate-session-id session-id))
         (file (%session-file-pathname store id)))
    (unless (%call-store-io
             (format nil "Could not inspect session ~S" id)
             (lambda () (probe-file file)))
      (error 'unknown-session :session-id id))
    (let ((session (%decode-session-data (%read-session-sexp file))))
      (unless (string= (session-id session) id)
        (%invalid-data
         (format nil "Session file for ~S contains session id ~S."
                 id (session-id session))))
      session)))

(defmethod session-store-delete ((store <file-session-store>) session-id)
  (check-type store <file-session-store>)
  (let* ((id (%validate-session-id session-id))
         (file (%session-file-pathname store id)))
    (%call-store-io
     (format nil "Could not delete session ~S" id)
     (lambda ()
       (if (probe-file file)
           (progn
             (delete-file file)
             t)
           nil)))))

(defmethod session-store-ids ((store <file-session-store>))
  (check-type store <file-session-store>)
  (%call-store-io
   "Could not list sessions"
   (lambda ()
     (let* ((directory (file-session-store-directory store))
            (probe (probe-file directory)))
       (if (and probe (null (pathname-name probe)))
           (let ((ids
                   (loop for path in (directory (merge-pathnames "*.sexp" directory))
                         for name = (pathname-name path)
                         when (and (stringp name) (%valid-session-id-p name))
                           collect name)))
             (sort ids #'string<))
           nil)))))

;;; Context and agent integration

(defun save-session-with-context (context session)
  "Save SESSION using the session store installed in CONTEXT."
  (session-store-save (context-session-store context) session))

(defun load-session-with-context (context session-id)
  "Load SESSION-ID using the session store installed in CONTEXT."
  (session-store-load (context-session-store context) session-id))

(defun persist-agent-session (store session-id agent &key metadata)
  "Capture AGENT as a session named SESSION-ID and save it in STORE."
  (check-type store <session-store>)
  (session-store-save store
                      (session-from-agent session-id agent :metadata metadata)))

(defun persist-agent-session-with-context (context session-id agent &key metadata)
  "Capture AGENT and save it using the session store installed in CONTEXT."
  (let ((store (context-session-store context)))
    (persist-agent-session store session-id agent :metadata metadata)))
