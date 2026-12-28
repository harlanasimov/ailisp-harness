(in-package #:ailh-tests)

(defmacro session-with-temp-dir ((directory) &body body)
  (let ((base (gensym "BASE"))
        (path (gensym "PATH")))
    `(let* ((,base (uiop:temporary-directory))
            (,path (merge-pathnames
                    (format nil "ailisp-harness-session-~D-~D/"
                            (get-universal-time) (random 1000000))
                    (uiop:ensure-directory-pathname ,base))))
       (ensure-directories-exist ,path)
       (unwind-protect
            (let ((,directory (uiop:ensure-directory-pathname (truename ,path))))
              ,@body)
         (when (probe-file ,path)
           (uiop:delete-directory-tree (uiop:ensure-directory-pathname (truename ,path))
                                       :validate t :if-does-not-exist :ignore))))))

(defun session-test-write-text (path text)
  (ensure-directories-exist path)
  (with-open-file (stream path
                          :direction :output
                          :if-exists :supersede
                          :if-does-not-exist :create
                          :external-format :utf-8)
    (write-string text stream))
  path)

(defun session-test-sample-definition ()
  (make-tool-definition
   :id :echo
   :description "Echo text."
   :parameters (list (make-tool-parameter
                      :name :text
                      :type 'string
                      :description "Text to echo."
                      :required-p t)
                     (make-tool-parameter
                      :name :repeat
                      :type 'integer
                      :description "Repeat count."
                      :default 1))))

(defun session-test-ran-agent (&key (provider-id :fake) (model "test-model")
                                    responses)
  "Create and run a deterministic tool-calling agent; return the agent."
  (let* ((effective-responses
           (or responses
               (list (list :tool-calls
                           (list (list :id "c1"
                                       :name :echo
                                       :arguments (list :text "hi")))
                           :usage (list :prompt-tokens 5 :completion-tokens 2))
                     (list :content "done"
                           :finish-reason :stop
                           :model model
                           :usage (list :prompt-tokens 7 :completion-tokens 3)))))
         (provider (make-fake-provider :id provider-id :responses effective-responses))
         (context (make-effect-context))
         (definition (session-test-sample-definition))
         (executor
           (make-tool-executor
            :security-manager (default-security-manager)
            :handlers
            (list :echo
                  (lambda (arguments execution-context)
                    (declare (ignore execution-context))
                    (format nil "echo:~A" (getf arguments :text))))))
         (registry (make-tool-registry :definitions (list definition)))
         (conversation (make-conversation
                        :system-prompt "sys"
                        :messages (list (make-user-message "go"))))
         (agent (make-agent :context context
                            :provider-id provider-id
                            :model model
                            :conversation conversation
                            :tool-registry registry
                            :tool-executor executor)))
    (install-provider-registry
     context
     (make-provider-registry :providers (list provider)))
    (install-default-model-gateway context)
    (run-agent agent)
    agent))

(defun session-test-metadata-without-plugin-composition (metadata)
  (loop for (key value) on metadata by #'cddr
        unless (eq key +session-plugin-composition-metadata-key+)
          append (list key value)))

(defun session-test-plugin-composition
    (&key (status :recorded)
          (plugins '((:plugin-id :core/example
                      :version "0.3.1"
                      :status :activated
                      :provided-services
                      ((:service-id :example-service :contract-version "1.0")))))
          (service-providers '((:service-id :example-service
                               :plugin-id :core/example
                               :contract-version "1.0"
                               :protected-p nil))))
  (validate-session-plugin-composition
   (list :schema-version +session-plugin-composition-schema-version+
         :status status
         :plugins (copy-tree plugins)
         :service-providers (copy-tree service-providers))))
