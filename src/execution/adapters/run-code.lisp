(in-package #:ailh-execution-adapters)

;;; Sandboxed external run_code adapter

(defparameter +run-code-default-max-output-bytes+ 65536)
(defparameter +run-code-max-output-bytes+ (* 4 1024 1024))

(defun %run-code-utf8-char-width (character)
  (let ((code (char-code character)))
    (cond ((< code 128) 1)
          ((< code 2048) 2)
          ((< code 65536) 3)
          (t 4))))

(defun %run-code-utf8-octet-length (text)
  (loop for character across text sum (%run-code-utf8-char-width character)))

(defun %run-code-min-nil-value (left right)
  (cond ((null left) right)
        ((null right) left)
        (t (min left right))))

(defun %run-code-error (control &rest arguments)
  (error 'code-execution-error
         :reason (apply #'format nil control arguments)))

(defclass run-code-adapter ()
  ((config :initarg :config :reader run-code-adapter-config))
  (:documentation "Validated run_code adapter wrapping configured external language runtimes."))

(defun make-run-code-adapter (&key (config (make-run-code-config)))
  "Create a RUN-CODE-ADAPTER for CONFIG."
  (check-type config run-code-config)
  (make-instance 'run-code-adapter :config config))

(defun %run-code-replace-script-placeholder (template script-path)
  (let ((position (search "{script}" template)))
    (if (null position)
        template
        (concatenate 'string
                     (subseq template 0 position)
                     script-path
                     (%run-code-replace-script-placeholder
                      (subseq template (+ position (length "{script}")))
                      script-path)))))

(defun %run-code-format-result (language result)
  (let ((exit-code (execution-process-result-exit-code result))
        (stdout (execution-process-result-stdout result))
        (stderr (execution-process-result-stderr result))
        (stdout-truncated (execution-process-result-stdout-truncated-p result))
        (stderr-truncated (execution-process-result-stderr-truncated-p result)))
    (with-output-to-string (output)
      (format output "language: ~(~A~)~%exit_code: ~D~%stdout:~%"
              language exit-code)
      (write-string stdout output)
      (unless (or (zerop (length stdout))
                  (char= (char stdout (1- (length stdout))) #\Newline))
        (write-char #\Newline output))
      (when stdout-truncated
        (format output "[stdout truncated]~%"))
      (format output "stderr:~%")
      (write-string stderr output)
      (unless (or (zerop (length stderr))
                  (char= (char stderr (1- (length stderr))) #\Newline))
        (write-char #\Newline output))
      (when stderr-truncated
        (format output "[stderr truncated]~%")))))

(defun %run-code-language (config requested)
  (let ((language (if requested
                      (run-code-config-language config requested)
                      (run-code-config-language
                       config (run-code-config-default-language config)))))
    (unless language
      (%run-code-error "Unsupported run_code language ~S; available: ~{~A~^, ~}."
                       requested
                       (mapcar (lambda (entry)
                                 (string-downcase (symbol-name (getf entry :name))))
                               (run-code-config-languages config))))
    language))

(defun run-code-adapter-execute (adapter execution-context
                                 workspace-directory working-directory arguments)
  "Execute source code described by ARGUMENTS through ADAPTER.

ARGUMENTS is a plist with :CODE, optional :LANGUAGE, :TIMEOUT, :MAX-OUTPUT-BYTES,
and :ARGUMENTS. WORKSPACE-DIRECTORY is where the transient script is written;
WORKING-DIRECTORY is the authorized process working directory. Returns the
formatted language/exit-code/stdout/stderr string."
  (check-type adapter run-code-adapter)
  (let* ((config (run-code-adapter-config adapter)))
    (unless (run-code-config-enabled-p config)
      (%run-code-error "run_code is disabled by configuration."))
    (let ((language (%run-code-language config (getf arguments :language))))
      (let* ((code (getf arguments :code))
             (source-bytes (if (stringp code)
                               (%run-code-utf8-octet-length code)
                               (%run-code-error "run_code :code must be a string."))))
        (when (> source-bytes (run-code-config-max-source-bytes config))
          (%run-code-error "run_code source (~D bytes) exceeds the ~D byte limit."
                           source-bytes (run-code-config-max-source-bytes config)))
        (let* ((workspace-directory
                 (uiop:ensure-directory-pathname workspace-directory))
               (directory (uiop:ensure-directory-pathname working-directory))
               (extra-arguments (getf arguments :arguments))
               (requested-timeout (getf arguments :timeout))
               (requested-max-output (or (getf arguments :max-output-bytes)
                                         +run-code-default-max-output-bytes+))
               (effective-timeout
                 (reduce #'%run-code-min-nil-value
                         (list (run-code-config-timeout config)
                               requested-timeout
                               (execution-context-timeout execution-context))
                         :initial-value nil))
               (max-output (min requested-max-output
                                (run-code-config-max-output-bytes config)
                                +run-code-max-output-bytes+)))
          (when (and requested-timeout (not (plusp requested-timeout)))
            (%run-code-error "run_code timeout must be positive, got ~S."
                             requested-timeout))
          (unless (and (integerp requested-max-output) (plusp requested-max-output))
            (%run-code-error "run_code :max-output-bytes must be a positive integer, got ~S."
                             requested-max-output))
          (unless (or (null extra-arguments)
                      (and (listp extra-arguments)
                           (every (lambda (item)
                                    (and (stringp item)
                                         (not (position #\Null item))))
                                  extra-arguments)))
            (%run-code-error "run_code :arguments must be a list of strings without NUL."))
          (execution-context-resolve-path execution-context directory :read)
          (let* ((extension (getf language :extension))
                 (script-path
                   (merge-pathnames
                    (format nil ".ailisp-harness-run-code-~D-~D.~A"
                            (platform-universal-time) (random 1000000000) extension)
                    workspace-directory)))
            (unwind-protect
                 (progn
                   (execution-context-write-file execution-context script-path code
                                    :if-exists :error)
                   (let* ((script-string (namestring script-path))
                          (language-arguments
                            (mapcar (lambda (template)
                                      (%run-code-replace-script-placeholder
                                       template script-string))
                                    (getf language :arguments)))
                          (arguments-list
                            (append language-arguments extra-arguments)))
                     (call-with-telemetry-span
                      "execution.run_code" :execution
                      (lambda ()
                        (prog1
                            (%run-code-format-result
                             (getf language :name)
                             (execution-context-run-process execution-context
                                               (namestring (getf language :executable))
                                               arguments-list
                                               :directory directory
                                               :environment nil
                                               :timeout effective-timeout
                                               :max-output-bytes max-output))
                          (record-telemetry-metric
                           (make-telemetry-metric
                            :name "execution.operations"
                            :kind :counter
                            :value 1
                            :attributes
                            (list :execution.kind "run_code"
                                  :execution.language
                                  (string-downcase
                                   (princ-to-string (getf language :name))))))))
                      :attributes
                      (list :execution.kind "run_code"
                            :execution.language
                            (string-downcase
                             (princ-to-string (getf language :name)))
                            :execution.working_directory
                            (namestring directory)))))
              (when (probe-file script-path)
                (ailh-kernel:with-cleanup-errors-ignored
                  (delete-file script-path))))))))))
