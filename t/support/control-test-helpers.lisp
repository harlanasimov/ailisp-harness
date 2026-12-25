(in-package #:ailh-tests)

(defun make-standalone-control-host (&rest arguments)
  "Test-only convenience supplying explicit standalone host collaborators."
  (let ((arguments (copy-list arguments)))
    (unless (loop for tail on arguments by #'cddr
                  thereis (eq (car tail) :plane))
      (setf arguments (append arguments (list :plane (make-control-plane)))))
    (unless (loop for tail on arguments by #'cddr
                  thereis (eq (car tail) :session-backend))
      (setf arguments
            (append arguments
                    (list :session-backend (make-memory-session-backend)))))
    (unless (loop for tail on arguments by #'cddr
                  thereis (eq (car tail) :context))
      (setf arguments (append arguments (list :context (make-context)))))
    (apply #'make-control-host arguments)))

(defmacro m24-with-temp-dir ((directory) &body body)
  (let ((base (gensym "BASE"))
        (path (gensym "PATH")))
    `(let* ((,base (uiop:temporary-directory))
            (,path (merge-pathnames
                    (format nil "ailisp-harness-m24-~D-~D/"
                            (get-universal-time) (random 1000000))
                    (uiop:ensure-directory-pathname ,base))))
       (ensure-directories-exist ,path)
       (unwind-protect
            (let ((,directory (uiop:ensure-directory-pathname (truename ,path))))
              ,@body)
         (when (probe-file ,path)
           (uiop:delete-directory-tree
            (uiop:ensure-directory-pathname (truename ,path))
            :validate t :if-does-not-exist :ignore))))))

(defun m24-write-file (path text)
  (ensure-directories-exist path)
  (with-open-file (stream path :direction :output :if-exists :supersede
                               :if-does-not-exist :create :external-format :utf-8)
    (write-string text stream))
  path)

(defun m24-read-data (text)
  (let ((*package* (find-package '#:keyword))
        (*read-eval* nil))
    (read-from-string text)))

(defun m24-write-skill (directory id content)
  (m23-write-skill directory id content))

(defun m24-hello-plugin-directory ()
  (asdf:system-relative-pathname "ailh-tests" "examples/plugins/hello/"))

(defun make-test-control-agent-factory ()
  "Return an explicit standalone test agent factory for control hosts.

Tests that construct a control host without runtime/host services use this
factory instead of relying on control-layer capability fallbacks."
  (lambda (spec)
    (let* ((log (getf spec :event-log))
           (handle (getf spec :session-handle))
           (system-prompt (getf spec :system-prompt))
           (effective-system-prompt
             (when system-prompt
               (if (zerop (session-log-length log))
                   system-prompt
                   (progn
                     (session-log-append
                      log
                      (make-message-event
                       :message (make-system-message system-prompt)
                       :delivery :normal))
                     nil)))))
      (make-agent
       :context (getf spec :context)
       :provider-id (getf spec :provider-id)
       :model (getf spec :model)
       :system-prompt effective-system-prompt
       :event-log log
       :tool-registry (make-tool-registry)
       :tool-executor (make-standalone-tool-executor)
       :hooks (getf spec :hooks)
       :streaming-p (getf spec :streaming-p)
       :checkpoint-function (and handle
                                 (make-session-checkpoint-function handle))
       :max-turns (getf spec :max-turns)))))
