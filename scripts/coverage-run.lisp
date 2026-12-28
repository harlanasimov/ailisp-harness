;;; Run the FiveAM suite with SBCL code coverage instrumentation and emit LCOV.
(require :asdf)
(require :sb-cover)
(sb-cover:enable-coverage-logging)
(declaim (optimize (sb-cover:store-coverage-data 3)))
(let* ((root (uiop:pathname-parent-directory-pathname
              (uiop:pathname-directory-pathname *load-truename*)))
       (asd (merge-pathnames "ailh.asd" root))
       (tests-asd (merge-pathnames "ailh-tests.asd" root)))
  (asdf:load-asd asd)
  (asdf:load-asd tests-asd)
  (let ((*standard-output* *error-output*)
        (*compile-verbose* nil)
        (*load-verbose* nil))
    (dolist (system '("ailh-platform"
                      "ailh-kernel"
                      "ailh-foundation"
                      "ailh-example"
                      "ailh-security"
                      "ailh-identity"
                      "ailh-tools"
                      "ailh-execution-core"
                      "ailh-execution-adapters"
                      "ailh-builtins"
                      "ailh-llm"
                      "ailh-llm-providers"
                      "ailh-content"
                      "ailh-agent-protocol"
                      "ailh-agent-runtime"
                      "ailh-agent-codec"
                      "ailh-context"
                      "ailh-context-bridge"
                      "ailh-persistence"
                      "ailh-persistence-sql"
                      "ailh-persistence-sqlite"
                      "ailh-persistence-postgres"
                      "ailh-recovery"
                      "ailh-session"
                      "ailh-workspace"
                      "ailh-task"
                      "ailh-orchestration"
                      "ailh-orchestration-runtime-protocol"
                      "ailh-orchestration-runtime"
                      "ailh-integrations"
                      "ailh-observability"
                      "ailh-services"
                      "ailh-management"
                      "ailh-control"
                      "ailh-application"
                      "ailh-services"
                      "ailh-protocols"
                      "ailh-cli"
                      "ailh-product"
                      "ailh-plugin-hello"))
      (asdf:load-system system :force t))
    (asdf:load-system "ailh-tests"))
  (let ((result (uiop:symbol-call :fiveam :run :ailh)))
    (unless (uiop:symbol-call :fiveam :explain! result)
      (uiop:quit 1)))
  (ensure-directories-exist (merge-pathnames "coverage/" root))
  (sb-cover::refresh-coverage-bits)
  (let ((lcov (merge-pathnames "coverage/lcov.info" root))
        (total-lf 0)
        (total-lh 0)
        (skipped 0))
    (with-open-file (stream lcov :direction :output
                                 :if-exists :supersede
                                 :if-does-not-exist :create)
      (maphash
       (lambda (filename file)
         (declare (ignore file))
         (let ((name (if (pathnamep filename) (namestring filename) filename)))
           (when (and (stringp name) (search "/src/" name))
             (handler-case
                 (multiple-value-bind (counts states linelengths branch-lines)
                     (sb-cover::compute-file-states filename)
                   (declare (ignore counts branch-lines))
                   (if (or (null linelengths) (zerop (length linelengths)))
                       (incf skipped)
                       (let ((state-index 0)
                             (line 1)
                             (records '())
                             (lf 0)
                             (lh 0))
                         (loop
                           (let* ((nchars (aref linelengths (1- line)))
                                  (summary (sb-cover::summarize-states-between
                                            states state-index
                                            (+ state-index nchars))))
                             (when summary
                               (incf lf)
                               (when (= summary 1) (incf lh))
                               (push (format nil "DA:~D,~D~%" line summary) records))
                             (if (>= (incf state-index (1+ nchars)) (length states))
                                 (return))
                             (incf line)))
                         (when (plusp lf)
                           (format stream "SF:~A~%" name)
                           (dolist (record (nreverse records))
                             (write-string record stream))
                           (format stream "LF:~D~%LH:~D~%end_of_record~%" lf lh)
                           (incf total-lf lf)
                           (incf total-lh lh)))))
               (error ()
                 (incf skipped))))))
       (sb-cover::code-coverage-hashtable)))
    (format t "Coverage LCOV written: ~D/~D lines covered (~D files skipped)~%"
            total-lh total-lf skipped)))
