(in-package #:lisp-harness.tests)

(in-suite :lisp-harness.config)

(defclass <configurable-plugin> (<plugin>)
  ())

(defmethod plugin-config-spec ((plugin <configurable-plugin>))
  (declare (ignore plugin))
  (list (make-config-spec :greeting :type 'string :default "hello")
        (make-config-spec :retries :type '(integer 0) :default 2)
        (make-config-spec :token :type 'string :required-p t)
        (make-config-spec :mode :type '(member :fast :safe))))

(defun make-configurable-plugin (config)
  (make-instance '<configurable-plugin> :id :configurable :config config))

(defclass <bad-spec-plugin> (<plugin>)
  ())

(defmethod plugin-config-spec ((plugin <bad-spec-plugin>))
  (declare (ignore plugin))
  (list (list :key :ok :bogus t)))

(defclass <bad-default-plugin> (<plugin>)
  ())

(defmethod plugin-config-spec ((plugin <bad-default-plugin>))
  (declare (ignore plugin))
  (list (make-config-spec :count :type 'integer :default "not-an-integer")))

(test config-applies-defaults-and-normalizes
  (let ((plugin (make-configurable-plugin (list :token "secret" :greeting "hi"))))
    (is (equal '(:greeting "hi" :retries 2 :token "secret")
               (plugin-config plugin)))
    (is (string= "hi" (plugin-config-value plugin :greeting)))
    (is (= 2 (plugin-config-value plugin :retries)))
    (is (string= "secret" (plugin-config-value plugin :token)))
    (signals missing-plugin-config-key (plugin-config-value plugin :mode))
    (is (eq :fallback (plugin-config-value plugin :mode :fallback)))))

(test config-returns-fresh-copy
  (let* ((plugin (make-configurable-plugin (list :token "secret")))
         (config (plugin-config plugin)))
    (setf (getf config :greeting) "mutated")
    (is (string= "hello" (plugin-config-value plugin :greeting)))))

(test config-rejects-missing-required-key
  (handler-case
      (progn
        (make-configurable-plugin nil)
        (fail "Expected MISSING-PLUGIN-CONFIG-KEY to be signaled."))
    (missing-plugin-config-key (condition)
      (is (eq :token (missing-plugin-config-key-key condition))))))

(test config-rejects-unknown-key
  (handler-case
      (progn
        (make-configurable-plugin (list :token "secret" :bogus 1))
        (fail "Expected UNKNOWN-PLUGIN-CONFIG-KEY to be signaled."))
    (unknown-plugin-config-key (condition)
      (is (eq :bogus (unknown-plugin-config-key-key condition))))))

(test config-rejects-wrong-value-types
  (handler-case
      (progn
        (make-configurable-plugin (list :token 42))
        (fail "Expected INVALID-PLUGIN-CONFIG-VALUE to be signaled."))
    (invalid-plugin-config-value (condition)
      (is (eq :token (invalid-plugin-config-value-key condition)))
      (is (= 42 (invalid-plugin-config-value-value condition)))
      (is (eq 'string (invalid-plugin-config-value-expected-type condition)))))
  (signals invalid-plugin-config-value
    (make-configurable-plugin (list :token "secret" :retries -1))))

(test config-rejects-malformed-configurations
  (signals invalid-plugin-configuration
    (make-configurable-plugin :not-a-list))
  (signals invalid-plugin-configuration
    (make-configurable-plugin (list :token "secret" :greeting)))
  (signals invalid-plugin-configuration
    (make-configurable-plugin (list 42 "value" :token "secret")))
  (signals invalid-plugin-configuration
    (make-configurable-plugin (list :token "a" :token "b"))))

(test config-spec-rejects-malformed-entries
  (signals invalid-plugin-config-spec
    (make-instance '<bad-spec-plugin> :id :bad-spec))
  (signals invalid-plugin-config-spec
    (make-instance '<bad-default-plugin> :id :bad-default)))
