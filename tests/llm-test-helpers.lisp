(in-package #:lisp-harness.tests)

(defun make-test-request (&key (model "test-model") (content "hello")
                                    temperature max-tokens)
  (make-completion-request
   :model model
   :messages (list (make-user-message content))
   :temperature temperature
   :max-tokens max-tokens))

(defun make-sleep-log ()
  (make-array 0 :adjustable t :fill-pointer 0))

(defun log-sleep (sleep-log seconds)
  (vector-push-extend seconds sleep-log))

(defun approx= (first second &optional (epsilon 1d-9))
  (< (abs (- first second)) epsilon))

(defclass <bad-complete-provider> (<llm-provider>)
  ())

(defmethod provider-complete ((provider <bad-complete-provider>) request)
  (declare (ignore provider request))
  42)

(defclass <bad-stream-provider> (<llm-provider>)
  ())

(defmethod provider-stream ((provider <bad-stream-provider>) request)
  (declare (ignore provider request))
  42)
