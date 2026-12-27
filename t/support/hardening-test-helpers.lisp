(in-package #:ailh-tests)

(defun m18-repo-root ()
  (asdf:system-source-directory "ailh"))

(defun m18-fixture-path ()
  (merge-pathnames "t/fixtures/m18-session.sexp" (m18-repo-root)))

(defun m18-file-bytes (pathname)
  (with-open-file (stream pathname :direction :input
                                   :element-type '(unsigned-byte 8))
    (let ((bytes (make-array (file-length stream)
                             :element-type '(unsigned-byte 8))))
      (subseq bytes 0 (read-sequence bytes stream)))))

(defun m18-fixture-request ()
  (make-completion-request
   :model "fixture-model"
   :messages (list (make-user-message "fixture prompt"))))

(defun m18-cli-run (arguments &key input profile)
  (let ((output (make-string-output-stream))
        (error-output (make-string-output-stream)))
    (let ((code (ailh-cli:run-cli arguments
                                         :input (or input (make-string-input-stream ""))
                                         :output output
                                         :error-output error-output
                                         :profile profile)))
      (values code
              (get-output-stream-string output)
              (get-output-stream-string error-output)))))

(defun m18-write-profile (pathname plist)
  (setf plist (canonical-test-profile-plist plist))
  (with-open-file (stream pathname :direction :output
                                   :if-exists :supersede
                                   :if-does-not-exist :create
                                   :external-format :utf-8)
    (with-standard-io-syntax
      (let ((*print-readably* t)
            (*print-pretty* nil)
            (*package* (find-package '#:keyword)))
        (prin1 plist stream)
        (terpri stream))))
  pathname)

(defun m18-seed-file-session (session-directory session-id fixture)
  (let* ((backend (make-file-session-backend :directory session-directory))
         (handle (open-session-handle
                  backend session-id
                  :mode :write
                  :metadata (session-fixture-metadata fixture))))
    (unwind-protect
         (progn
           (session-handle-append-events
            handle
            (mapcar (lambda (event)
                      (decode-session-event (encode-session-event event)))
                    (session-log-events (session-fixture-log fixture))))
           (session-handle-flush handle))
      (session-handle-close handle)))
  session-directory)

(defclass m18-mock-transport (http-transport)
  ((requests :initform nil :accessor m18-transport-requests)
   (status :initarg :status :initform 200 :accessor m18-transport-status)
   (body :initarg :body :initform "{}" :accessor m18-transport-body)
   (fail-p :initarg :fail-p :initform nil :accessor m18-transport-fail-p)))
