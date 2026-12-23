(in-package #:ailh-tests)

(in-suite :ailh-introspection)

(test plugin-info-snapshots-metadata
  (let* ((plugin (make-example-plugin :greeting "Hi"))
         (info (make-plugin-info plugin)))
    (is (eq :example (plugin-info-id info)))
    (is (string= "Example Plugin" (plugin-info-name info)))
    (is (string= ailh-kernel:+ailisp-harness-version+
                 (plugin-info-version info)))
    (is (eq :new (plugin-info-status info)))
    (is (equal '(:greeting "Hi") (plugin-info-config info)))
    (is (eq 'example-plugin (plugin-info-class-name info)))
    (is (null (plugin-info-dependencies info)))
    (is (null (plugin-info-optional-dependencies info)))
    (is (null (plugin-info-version-requirements info)))))

(test plugin-info-is-detached
  (let* ((plugin (make-recording-plugin :alpha))
         (info (make-plugin-info plugin)))
    (is (eq :new (plugin-info-status info)))
    (kernel-register-plugin (make-kernel) plugin)
    (is (eq :registered (plugin-status plugin)))
    (is (eq :new (plugin-info-status info)))))

(test plugin-info-includes-dependency-metadata
  (let* ((plugin
           (make-recording-plugin
            :consumer
            :depends-on '(:provider)
            :optional-dependencies '(:optional)
            :version-requirements '((:id :provider :min-version "1.0.0"))))
         (info (make-plugin-info plugin)))
    (is (equal '(:provider) (plugin-info-dependencies info)))
    (is (equal '(:optional) (plugin-info-optional-dependencies info)))
    (is (equal '((:id :provider :min-version "1.0.0"))
               (plugin-info-version-requirements info)))))

(test kernel-snapshot-captures-state-plugins-and-context-keys
  (let* ((context (make-context))
         (kernel (make-kernel :context context))
         (provider (make-recording-plugin :provider))
         (consumer (make-recording-plugin :consumer :depends-on '(:provider))))
    (context-set context :zeta 1)
    (context-set context :alpha 2)
    (kernel-register-plugin kernel consumer)
    (kernel-register-plugin kernel provider)
    (let ((created (make-kernel-snapshot kernel)))
      (is (eq :created (kernel-snapshot-state created)))
      (is (equal '(:alpha :zeta) (kernel-snapshot-context-keys created)))
      (is (equal '(:consumer :provider)
                 (mapcar #'plugin-info-id
                         (kernel-snapshot-plugins created))))
      (is (null (kernel-snapshot-start-order created)))
      (kernel-start kernel)
      (is (eq :created (kernel-snapshot-state created)))
      (let ((running (make-kernel-snapshot kernel)))
        (is (eq :running (kernel-snapshot-state running)))
        (is (equal '(:provider :consumer)
                   (kernel-snapshot-start-order running)))
        (is (equal '(:started :started)
                   (mapcar #'plugin-info-status
                           (kernel-snapshot-plugins running))))))))

(test describe-functions-produce-readable-output
  (let* ((kernel (make-kernel))
         (plugin (make-example-plugin :greeting "Hi"))
         (sink (make-broadcast-stream)))
    (kernel-register-plugin kernel plugin)
    (let ((plugin-text (with-output-to-string (stream)
                         (describe-plugin plugin stream))))
      (is (search ":EXAMPLE" (string-upcase plugin-text)))
      (is (search "REGISTERED" (string-upcase plugin-text))))
    (let ((kernel-text (with-output-to-string (stream)
                         (describe-kernel kernel stream))))
      (is (search ":CREATED" (string-upcase kernel-text)))
      (is (search ":EXAMPLE" (string-upcase kernel-text))))
    (is (eq plugin (describe-plugin plugin sink)))
    (is (eq kernel (describe-kernel kernel sink)))))
