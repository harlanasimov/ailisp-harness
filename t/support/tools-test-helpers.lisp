(in-package #:ailh-tests)

(defmacro security-with-temp-root ((root) &body body)
  (let ((base (gensym "BASE"))
        (path (gensym "PATH")))
    `(let* ((,base (uiop:temporary-directory))
            (,path (merge-pathnames
                    (format nil "ailisp-harness-security-~D-~D/"
                            (get-universal-time) (random 1000000))
                    (uiop:ensure-directory-pathname ,base))))
       (ensure-directories-exist ,path)
       (unwind-protect
            (let ((,root (uiop:ensure-directory-pathname (truename ,path))))
              ,@body)
         (when (probe-file ,path)
           (uiop:delete-directory-tree (uiop:ensure-directory-pathname (truename ,path))
                                       :validate t :if-does-not-exist :ignore))))))

(defun security-make-dir (root name)
  (let ((directory (uiop:ensure-directory-pathname (merge-pathnames name root))))
    (ensure-directories-exist directory)
    directory))

(defun security-file (directory name)
  (merge-pathnames name directory))

(defun security-write-file (path content)
  (ensure-directories-exist path)
  (with-open-file (stream path
                          :direction :output
                          :if-exists :supersede
                          :if-does-not-exist :create
                          :external-format :utf-8)
    (write-string content stream))
  path)

(defun security-read-file (path)
  (with-open-file (stream path :direction :input :external-format :utf-8)
    (with-output-to-string (output)
      (loop for character = (read-char stream nil nil)
            while character
            do (write-char character output)))))

(defun security-make-symlink (target link)
  (multiple-value-bind (stdout stderr exit-code)
      (uiop:run-program (list "/bin/ln" "-s" (namestring target) (namestring link))
                        :force-shell nil
                        :output :string
                        :error-output :string
                        :ignore-error-status t)
    (declare (ignore stdout))
    (unless (zerop exit-code)
      (error "Could not create test symlink ~S -> ~S: ~A" link target stderr))))

(defun security-trim-newlines (text)
  (string-trim '(#\Newline #\Return) text))

(defun security-provider-context (provider)
  (let ((context (make-effect-context)))
    (install-provider-registry
     context
     (make-provider-registry :providers (list provider)))
    (install-default-model-gateway context)
    context))

(defun make-standalone-tool-executor (&rest arguments)
  "Test-only convenience supplying an explicit standalone security manager."
  (let ((arguments (copy-list arguments)))
    (unless (loop for tail on arguments by #'cddr
                  thereis (eq (car tail) :security-manager))
      (setf arguments
            (append arguments
                    (list :security-manager (default-security-manager)))))
    (apply #'make-tool-executor arguments)))

(defun make-standalone-execution-service (&rest arguments)
  "Test-only convenience supplying an explicit standalone security manager."
  (let ((arguments (copy-list arguments)))
    (unless (loop for tail on arguments by #'cddr
                  thereis (eq (car tail) :security-manager))
      (setf arguments
            (append arguments
                    (list :security-manager (default-security-manager)))))
    (apply #'make-execution-service arguments)))
