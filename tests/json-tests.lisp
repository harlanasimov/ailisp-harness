(in-package #:lisp-harness.tests)

(in-suite :lisp-harness.json)

(test shared-json-key-and-value-conversion
  (is (eq :SOME-KEY (json-key->keyword "some_key")))
  (is (string= "some_key" (json-key->string :some-key)))
  (is (string= "some-key" (json-key->string :some-key :underscore-p nil)))
  (let* ((object (make-json-object
                  (list (cons "some_key" :true)
                        (cons "values" (make-json-array (list 1 :false :null)))))))
    (is (equal '(:SOME-KEY t :VALUES (1 nil nil))
               (json-value->lisp object)))
    (is (equal '(:SOME_KEY t :VALUES (1 nil nil))
               (json-value->lisp object
                                 :key-function (lambda (key)
                                                 (intern (string-upcase key) :keyword))
                                 :true-value t
                                 :false-value nil
                                 :null-value nil)))))

(test shared-json-lisp-to-json-conversion
  (let ((json (lisp-value->json '(:some-key t :values (1 nil :true))
                                :key-function #'json-key->string)))
    (is (json-object-p json))
    (is (eq t (json-object-get json "some_key")))
    (let ((values (json-object-get json "values")))
      (is (json-array-p values))
      (is (equal (list 1 :null :true) (json-array-items values))))))

(test shared-json-schema-validation-and-conversion
  (let* ((schema (json-decode
                  "{\"type\":\"object\",\"required\":[\"name\"],\"additionalProperties\":false,\"properties\":{\"name\":{\"type\":\"string\",\"minLength\":1},\"count\":{\"type\":\"integer\",\"minimum\":0}}}"))
         (valid (json-decode "{\"name\":\"ok\",\"count\":2}")))
    (is (eq valid (validate-json-schema-value schema valid)))
    (signals json-schema-error
      (validate-json-schema-value schema (json-decode "{\"name\":\"\"}")))
    (signals json-schema-error
      (validate-json-schema-value schema
                                  (json-decode "{\"name\":\"ok\",\"extra\":1}")))
    (let ((converted (tool-args->json '(:name "ok" :count 2) schema)))
      (is (json-object-p converted))
      (is (equal "ok" (json-object-get converted "name")))
      (is (= 2 (json-object-get converted "count")))
      (is (equal '(:name "ok" :count 2)
                 (json->cl-default converted))))))

(test shared-json-compatibility-and-dependencies
  (dolist (name '("JSON-DECODE" "JSON-ENCODE" "<JSON-OBJECT>"
                  "JSON-ERROR" "INVALID-JSON"))
    (let ((json-symbol (find-symbol name :lisp-harness.json))
          (provider-symbol (find-symbol name :lisp-harness.llm.providers)))
      (is (symbolp json-symbol))
      (is (eq json-symbol provider-symbol))))
  (let ((deps (mapcar (lambda (dependency)
                        (if (stringp dependency)
                            dependency
                            (princ-to-string dependency)))
                      (asdf:system-depends-on (asdf:find-system "lisp-harness-json")))))
    (is (member "lisp-harness" deps :test #'string=))
    (is (not (member "lisp-harness-providers" deps :test #'string=)))
    (is (not (member "lisp-harness-llm" deps :test #'string=)))
    (is (not (member "lisp-harness-tools" deps :test #'string=)))))
