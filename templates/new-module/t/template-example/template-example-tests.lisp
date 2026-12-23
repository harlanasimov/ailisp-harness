(defpackage #:ailh-template-example-tests
  (:use #:cl)
  (:import-from #:fiveam
                #:def-suite
                #:in-suite
                #:test
                #:is
                #:signals)
  (:import-from #:ailh-template-example
                #:invalid-template-item
                #:template-error
                #:template-item-id
                #:template-item-name
                #:template-item-status
                #:make-template-item
                #:make-function-template-adapter
                #:make-template-runtime
                #:template-runtime-register
                #:template-runtime-execute))

(in-package #:ailh-template-example-tests)

(def-suite :ailh-template-example
  :description "Template example module tests.")

(in-suite :ailh-template-example)

(test template-item-validation-and-adapter-execution
  (let* ((item (make-template-item :id "item-1" :name "Example" :status :ready))
         (runtime (make-template-runtime))
         (adapter (make-function-template-adapter
                   :id :uppercase
                   :function (lambda (value)
                               (list :executed (template-item-id value)
                                     (string-upcase (template-item-name value)))))))
    (is (string= "item-1" (template-item-id item)))
    (is (string= "Example" (template-item-name item)))
    (is (eq :ready (template-item-status item)))
    (template-runtime-register runtime adapter)
    (is (equal '(:executed "item-1" "EXAMPLE")
               (template-runtime-execute runtime :uppercase item)))
    (signals invalid-template-item
      (make-template-item :id "" :name "Invalid"))
    (signals template-error
      (template-runtime-execute runtime :missing item))))
