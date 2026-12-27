(in-package #:ailh-tests)

(in-suite :ailh-events)

(defclass failing-observer ()
  ((calls :initform 0
          :accessor failing-observer-calls)))

(defmethod observe-lifecycle-event ((observer failing-observer) event)
  (declare (ignore event))
  (incf (failing-observer-calls observer))
  (error "Synthetic observer failure."))

(test recorder-captures-lifecycle-events
  (let* ((observer (make-recording-observer))
         (kernel (make-kernel :observers (list observer)))
         (plugin (make-recording-plugin :alpha)))
    (kernel-register-plugin kernel plugin)
    (kernel-start kernel)
    (kernel-stop kernel)
    (let ((events (recording-observer-events observer)))
      (is (equal '(:registered :resolved :initialized :activated :deactivating :stopped)
                 (mapcar #'lifecycle-event-type events)))
      (is (every (lambda (event)
                   (and (eq kernel (lifecycle-event-kernel event))
                        (eq plugin (lifecycle-event-plugin event))
                        (eq :alpha (lifecycle-event-plugin-id event))
                        (null (lifecycle-event-condition event))))
                 events)))))

(test failed-transitions-emit-failed-event-with-condition
  (let* ((observer (make-recording-observer))
         (kernel (make-kernel :observers (list observer)))
         (plugin (make-recording-plugin :alpha :fail-on :initialize)))
    (kernel-register-plugin kernel plugin)
    (signals error (kernel-start kernel))
    (let ((events (recording-observer-events observer)))
      (is (equal '(:registered :resolved :failed)
                 (mapcar #'lifecycle-event-type events)))
      (is (typep (lifecycle-event-condition (third events)) 'error)))))

(test rollback-emits-stop-events-in-reverse-order
  (let* ((observer (make-recording-observer))
         (kernel (make-kernel :observers (list observer)))
         (alpha (make-recording-plugin :alpha))
         (beta (make-recording-plugin :beta :fail-on :start)))
    (kernel-register-plugin kernel alpha)
    (kernel-register-plugin kernel beta)
    (signals error (kernel-start kernel))
    (let ((events (recording-observer-events observer)))
      (is (equal '(:registered :registered :resolved :initialized :activated
                   :resolved :initialized :failed :deactivating :stopped)
                 (mapcar #'lifecycle-event-type events)))
      (is (equal '(:alpha :beta :alpha :alpha :alpha :beta :beta :beta :alpha :alpha)
                 (mapcar #'lifecycle-event-plugin-id events))))))

(test observers-can-be-added-and-removed
  (let* ((kernel (make-kernel))
         (observer (make-recording-observer))
         (plugin (make-recording-plugin :alpha)))
    (is (eq observer (kernel-add-observer kernel observer)))
    (is (equal (list observer) (kernel-observers kernel)))
    (kernel-register-plugin kernel plugin)
    (is (= 1 (length (recording-observer-events observer))))
    (is (kernel-remove-observer kernel observer))
    (is (not (kernel-remove-observer kernel observer)))
    (kernel-start kernel)
    (is (= 1 (length (recording-observer-events observer))))
    (is (null (kernel-observers kernel)))))

(test observer-errors-are-isolated-and-recorded
  (let* ((bad (make-instance 'failing-observer))
         (good (make-recording-observer))
         (kernel (make-kernel :observers (list bad good)))
         (plugin (make-recording-plugin :alpha)))
    (kernel-register-plugin kernel plugin)
    (kernel-start kernel)
    (kernel-stop kernel)
    (is (= 6 (failing-observer-calls bad)))
    (is (equal '(:registered :resolved :initialized :activated :deactivating :stopped)
               (mapcar #'lifecycle-event-type
                       (recording-observer-events good))))
    (is (= 6 (length (kernel-observer-errors kernel))))
    (is (every (lambda (pair)
                 (and (eq bad (car pair))
                      (typep (cdr pair) 'error)))
               (kernel-observer-errors kernel)))))

(test lifecycle-events-publish-through-event-dispatcher
  (let* ((observer (make-recording-observer))
         (kernel (make-kernel :observers (list observer)))
         (plugin (make-recording-plugin :alpha))
         (dispatched '()))
    (dolist (type '(:plugin/registered :plugin/resolved :plugin/initialized
                    :plugin/activated :plugin/deactivating :plugin/stopped))
      (event-bus-register
       (kernel-event-bus kernel) type
       (lambda (context)
         (push (event-context-event context) dispatched))))
    (kernel-register-plugin kernel plugin)
    (kernel-start kernel)
    (kernel-stop kernel)
    (setf dispatched (nreverse dispatched))
    (is (equal '(:plugin/registered :plugin/resolved :plugin/initialized
                 :plugin/activated :plugin/deactivating :plugin/stopped)
               (mapcar #'runtime-event-type dispatched)))
    (is (= 6 (length (recording-observer-events observer))))
    (let ((registered (first dispatched)))
      (is (not (null (runtime-event-id registered))))
      (is (realp (runtime-event-timestamp registered)))
      (is (= 1 (runtime-event-version registered)))
      (is (eq :kernel (runtime-event-source registered)))
      (is (eq kernel (runtime-event-kernel registered)))
      (let ((data (runtime-event-data registered)))
        (is (eq :alpha (getf data :plugin-id)))
        (is (stringp (getf data :plugin-version)))
        (is (eq :registered (getf data :state)))
        (is (eq :discovered (getf data :from-state)))
        (is (eq :registered (getf data :to-state)))
        (is (not (null (getf data :operation))))
        (is (null (getf data :condition)))))))

(test lifecycle-event-contracts-validate-runtime-payloads
  (let ((kernel (make-kernel)))
    (dolist (type '(:plugin/registered :plugin/activated :plugin/failed))
      (is (not (null (find-event-contract
                      (kernel-event-contract-registry kernel) type)))))
    (signals invalid-event-payload
      (kernel-emit-event kernel :plugin/activated
                         :data '(:plugin-id "not-a-keyword"
                                 :plugin-version "1.0.0"
                                 :state :activated)))
    (signals invalid-event-payload
      (kernel-emit-event kernel :plugin/activated
                         :data '(:plugin-id :demo
                                 :plugin-version "1.0.0")))
    (signals event-contract-violation
      (dispatch-event
       (kernel-event-bus kernel)
       (make-runtime-event :plugin/activated
                           :data '(:plugin-id :demo
                                   :plugin-version "1.0.0"
                                   :state :activated))
       :mode :serial))))

(test lifecycle-event-publication-failures-are-isolated
  (let* ((kernel (make-kernel
                  :authorize (lambda (request)
                               (values (not (eq :publish
                                                (getf request :operation)))
                                       "publish denied"))))
         (sink (make-recording-diagnostics))
         (plugin (make-recording-plugin :alpha)))
    (setf (context-diagnostics-sink (kernel-context kernel)) sink)
    (is (eq plugin (kernel-register-plugin kernel plugin)))
    (is (eq :registered (plugin-state plugin)))
    (is (some (lambda (entry)
                (and (eq :warn (getf entry :level))
                     (search "publication"
                             (getf entry :message))))
              (recording-diagnostics-entries sink)))))
