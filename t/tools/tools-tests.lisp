(in-package #:ailh-tests)

(in-suite :ailh-tools)

(defun make-echo-definition ()
  (make-tool-definition
   :id :echo
   :description "Echo text."
   :parameters (list (make-tool-parameter :name :text :type 'string :required-p t)
                     (make-tool-parameter :name :repeat :type 'integer :default 1)
                     (make-tool-parameter :name :loud :type '(member t nil)))))

(test tool-call-validates-and-copies
  (let* ((arguments (list :text "hi"))
         (call (make-tool-call :id "call-1" :name :echo :arguments arguments)))
    (is (string= "call-1" (tool-call-id call)))
    (is (eq :echo (tool-call-name call)))
    (is (equal '(:text "hi") (tool-call-arguments call)))
    (setf (car arguments) :changed)
    (is (equal '(:text "hi") (tool-call-arguments call))))
  (signals invalid-tool-call (make-tool-call :id "" :name :echo))
  (signals invalid-tool-call (make-tool-call :id nil :name :echo))
  (signals invalid-tool-call (make-tool-call :id "c" :name nil))
  (signals invalid-tool-call (make-tool-call :id "c" :name "echo"))
  (signals invalid-tool-call (make-tool-call :id "c" :name :echo :arguments (list :text)))
  (signals invalid-tool-call (make-tool-call :id "c" :name :echo :arguments (list 42 "x"))))

(test tool-parameter-validation
  (let ((parameter (make-tool-parameter :name :limit :type 'integer :default 5)))
    (is (eq :limit (tool-parameter-name parameter)))
    (is (eq 'integer (tool-parameter-type parameter)))
    (is (= 5 (tool-parameter-default parameter)))
    (is (tool-parameter-default-supplied-p parameter))
    (is (not (tool-parameter-required-p parameter))))
  (let ((parameter (make-tool-parameter :name :flag :type '(member t nil) :default nil)))
    (is (null (tool-parameter-default parameter)))
    (is (tool-parameter-default-supplied-p parameter)))
  (let ((parameter (make-tool-parameter :name :x)))
    (is (eq t (tool-parameter-type parameter)))
    (is (string= "" (tool-parameter-description parameter)))
    (is (not (tool-parameter-default-supplied-p parameter))))
  (signals invalid-tool-parameter (make-tool-parameter :name nil))
  (signals invalid-tool-parameter (make-tool-parameter :name :x :description 42))
  (signals invalid-tool-parameter (make-tool-parameter :name :x :required-p :yes))
  (signals invalid-tool-parameter (make-tool-parameter :name :x
                                                      :type 'integer
                                                      :default "not-an-integer")))

(test tool-definition-validation
  (let ((definition (make-echo-definition)))
    (is (eq :echo (tool-definition-id definition)))
    (is (string= "Echo text." (tool-definition-description definition)))
    (is (= 3 (length (tool-definition-parameters definition))))
    (is (tool-definition-find-parameter definition :text))
    (is (null (tool-definition-find-parameter definition :missing))))
  (signals invalid-tool-definition (make-tool-definition :id nil))
  (signals invalid-tool-definition (make-tool-definition :id :x :description 42))
  (signals invalid-tool-definition
    (make-tool-definition :id :x :parameters (list "not-a-parameter")))
  (signals invalid-tool-definition
    (make-tool-definition :id :x
                          :parameters (list (make-tool-parameter :name :a)
                                            (make-tool-parameter :name :a)))))

(test validate-tool-arguments
  (let ((definition (make-echo-definition)))
    (is (equal '(:text "hi" :repeat 3 :loud t)
               (validate-tool-arguments definition
                                        (list :loud t :text "hi" :repeat 3))))
    (is (equal '(:text "hi" :repeat 1)
               (validate-tool-arguments definition (list :text "hi"))))
    (handler-case
        (progn
          (validate-tool-arguments definition nil)
          (fail "Expected INVALID-TOOL-ARGUMENTS to be signaled."))
      (invalid-tool-arguments (condition)
        (is (eq :echo (invalid-tool-arguments-tool-id condition)))
        (is (null (invalid-tool-arguments-arguments condition)))
        (is (search "required"
                    (string-downcase (invalid-tool-arguments-reason condition))))))
    (handler-case
        (progn
          (validate-tool-arguments definition (list :text 42))
          (fail "Expected INVALID-TOOL-ARGUMENTS to be signaled."))
      (invalid-tool-arguments (condition)
        (is (equal '(:text 42) (invalid-tool-arguments-arguments condition)))
        (is (search "type"
                    (string-downcase (invalid-tool-arguments-reason condition))))))
    (signals invalid-tool-arguments
      (validate-tool-arguments definition (list :text "hi" :unknown 1)))
    (signals invalid-tool-arguments
      (validate-tool-arguments definition (list :text "hi" :text "again")))
    (signals invalid-tool-arguments
      (validate-tool-arguments definition (list :text)))
    (signals invalid-tool-arguments
      (validate-tool-arguments definition (list 42 "x")))))

(test tool-registry-registration-and-lookup
  (let* ((echo (make-echo-definition))
         (add (make-tool-definition :id :add :description "Add numbers."))
         (registry (make-tool-registry)))
    (is (eq echo (tool-registry-register registry echo)))
    (is (eq add (tool-registry-register registry add)))
    (is (eq echo (tool-registry-find registry :echo)))
    (is (null (tool-registry-find registry :missing)))
    (is (equal '(:echo :add) (tool-registry-ids registry)))
    (is (equal (list echo add) (tool-registry-definitions registry)))
    (handler-case
        (progn
          (tool-registry-register registry (make-tool-definition :id :echo))
          (fail "Expected DUPLICATE-TOOL to be signaled."))
      (duplicate-tool (condition)
        (is (eq :echo (duplicate-tool-id condition)))))
    (is (tool-registry-remove registry :echo))
    (is (not (tool-registry-remove registry :echo)))
    (is (equal '(:add) (tool-registry-ids registry)))))

(test tool-executor-registration
  (let* ((executor
           (make-standalone-tool-executor
            :handlers (list :echo
                            (lambda (arguments execution-context)
                              (declare (ignore execution-context))
                              (getf arguments :text))))))
    (is (functionp (tool-executor-find executor :echo)))
    (is (equal '(:echo) (tool-executor-ids executor)))
    (signals duplicate-tool-handler
      (tool-executor-register executor :echo
                              (lambda (arguments execution-context)
                                (declare (ignore arguments execution-context))
                                "duplicate")))
    (is (tool-executor-unregister executor :echo))
    (is (not (tool-executor-unregister executor :echo)))
    (is (null (tool-executor-find executor :echo))))
  (signals invalid-tool-handler
    (make-standalone-tool-executor :handlers (list :echo 42)))
  (signals invalid-tool-handler
    (make-standalone-tool-executor :handlers (list :echo)))
  (signals invalid-tool-handler
    (tool-executor-register (make-standalone-tool-executor) nil
                            (lambda (arguments execution-context)
                              (declare (ignore arguments execution-context))
                              nil))))

(test execute-tool-call-validates-and-invokes-handler
  (let* ((definition (make-echo-definition))
         (received nil)
         (executor
           (make-standalone-tool-executor
            :handlers
            (list :echo
                  (lambda (arguments execution-context)
                    (setf received (list arguments execution-context))
                    (format nil "~A~A"
                            (getf arguments :text)
                            (if (getf arguments :loud) "!" ""))))))
         (context (make-context))
         (execution-context (make-tool-execution-context
                             :context context
                             :definition definition))
         (call (make-tool-call :id "c1" :name :echo
                               :arguments (list :text "hi" :loud t))))
    (is (string= "hi!" (execute-tool-call executor call execution-context)))
    (is (equal '(:text "hi" :repeat 1 :loud t) (first received)))
    (is (eq execution-context (second received)))
    (is (eq context (tool-execution-context-context execution-context)))
    (is (eq definition (tool-execution-context-definition execution-context)))))

(test execute-tool-call-errors
  (let* ((definition (make-echo-definition))
         (called-p nil)
         (executor
           (make-standalone-tool-executor
            :handlers (list :echo
                            (lambda (arguments execution-context)
                              (declare (ignore arguments execution-context))
                              (setf called-p t)
                              "should not run"))))
         (execution-context (make-tool-execution-context :definition definition))
         (bad-call (make-tool-call :id "c1" :name :echo
                                   :arguments (list :text 42))))
    (signals invalid-tool-arguments
      (execute-tool-call executor bad-call execution-context))
    (is (not called-p)))
  (let ((executor (make-standalone-tool-executor)))
    (handler-case
        (progn
          (execute-tool-call executor
                             (make-tool-call :id "c1" :name :missing)
                             (make-tool-execution-context))
          (fail "Expected UNKNOWN-TOOL-HANDLER to be signaled."))
      (unknown-tool-handler (condition)
        (is (eq :missing (unknown-tool-handler-id condition))))))
  (let* ((executor
           (make-standalone-tool-executor
            :handlers (list :boom
                            (lambda (arguments execution-context)
                              (declare (ignore arguments execution-context))
                              (error "explode"))))))
    (signals error
      (execute-tool-call executor
                         (make-tool-call :id "c1" :name :boom)
                         (make-tool-execution-context)))))

(test execute-tool-call-without-definition-passes-raw-arguments
  (let* ((captured nil)
         (executor
           (make-standalone-tool-executor
            :handlers (list :echo
                            (lambda (arguments execution-context)
                              (declare (ignore execution-context))
                              (setf captured arguments)
                              "ok")))))
    (is (string= "ok"
                 (execute-tool-call executor
                                    (make-tool-call :id "c1" :name :echo
                                                    :arguments (list :anything 1))
                                    (make-tool-execution-context))))
    (is (equal '(:anything 1) captured))))

(test definition-registry-is-separate-from-execution
  (let* ((definition (make-echo-definition))
         (registry (make-tool-registry :definitions (list definition)))
         (executor (make-standalone-tool-executor)))
    (is (eq definition (tool-registry-find registry :echo)))
    (is (null (tool-executor-find executor :echo)))
    (is (null (tool-registry-find (make-tool-registry) :echo)))))
