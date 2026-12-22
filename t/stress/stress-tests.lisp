(in-package #:ailh-tests)

(in-suite :ailh-stress)

(defun stress-scale ()
  (let ((raw (uiop:getenv "AILH_STRESS_SCALE")))
    (if raw
        (handler-case (max 1 (parse-integer raw))
          (error () 1))
        1)))

(test stress-json-large-payload-roundtrip
  (let* ((count (* 1000 (stress-scale)))
         (items (loop for index below count collect index))
         (value (make-json-object
                 (list (cons "items" (make-json-array items))
                       (cons "nested" (make-json-object
                                       (list (cons "count" count)))))))
         (encoded (json-encode value))
         (decoded (json-decode encoded))
         (decoded-items (json-array-items (json-object-get decoded "items"))))
    (is (= count (length decoded-items)))
    (is (= 0 (first decoded-items)))
    (is (= (1- count) (car (last decoded-items))))
    (is (= count (json-object-get (json-object-get decoded "nested") "count")))
    (is (string= encoded (json-encode decoded)))))

(test stress-session-log-large-roundtrip
  (let* ((turn-count (* 60 (stress-scale)))
         (log (make-session-log)))
    (loop for turn from 1 to turn-count
          do (session-log-append log (make-turn-start-event :turn turn))
             (session-log-append
              log
              (make-message-event
               :message (make-user-message (format nil "stress prompt ~D" turn))
               :turn turn :step 1))
             (session-log-append
              log
              (make-message-event
               :message (make-assistant-message (format nil "stress reply ~D" turn))
               :turn turn :step 1))
             (session-log-append log (make-turn-end-event :turn turn :status :ok :stop-reason :stop)))
    (is (= (* 4 turn-count) (session-log-length log)))
    (let* ((encoded (encode-session-log log))
           (decoded (decode-session-log encoded)))
      (is (= (session-log-length log) (session-log-length decoded)))
      (is (equal (encode-session-log decoded) encoded))
      (let ((last-message
              (message-event-message
               (find :message (session-log-events decoded)
                     :key #'session-event-type :from-end t))))
        (is (string= (format nil "stress reply ~D" turn-count)
                     (message-content last-message)))))))

(test stress-platform-workers-locks-atomics-and-scheduler
  (let* ((scale (stress-scale))
         (platform (default-native-platform))
         (thread-count (* 4 scale))
         (per-thread (* 100 scale))
         (scheduler-count (* 32 scale)))
    (if (platform-threading-supported-p platform)
        (let ((counter (make-atomic :initial-value 0 :platform platform))
              (lock (make-lock :name "stress-lock" :platform platform))
              (threads '())
              (scheduler (make-scheduler :name "stress-scheduler"
                                         :platform platform)))
          (unwind-protect
               (progn
                 (dotimes (index thread-count)
                   (let ((worker-index index))
                     (push (spawn-thread
                            (lambda ()
                              (dotimes (iteration per-thread)
                                (with-platform-lock (lock)
                                  (setf (atomic-value counter)
                                        (1+ (atomic-value counter)))))
                              worker-index)
                            :name (format nil "stress-worker-~D" worker-index)
                            :platform platform)
                           threads)))
                 (dolist (thread threads)
                   (is (integerp (join-thread thread :platform platform))))
                 (is (= (* thread-count per-thread) (atomic-value counter)))
                 (let ((tasks (loop for index below scheduler-count
                                    for task = (scheduler-submit
                                                scheduler
                                                (let ((value index))
                                                  (lambda () value))
                                                :name (format nil "stress-task-~D" index))
                                    collect (cons index task))))
                   (scheduler-wait scheduler)
                   (is (= 0 (scheduler-pending-count scheduler)))
                   (dolist (entry tasks)
                     (is (scheduler-task-completed-p (cdr entry)))
                     (is (= (car entry) (scheduler-task-result (cdr entry))))))
                 (scheduler-stop scheduler)
                 (is (scheduler-stopped-p scheduler)))
            (unless (scheduler-stopped-p scheduler)
              (scheduler-stop scheduler))))
        (with-platform ((make-fake-platform))
          (let ((scheduler (make-scheduler :name "stress-manual"))
                (counter (make-atomic :initial-value 0)))
            (is (null (platform-threading-supported-p)))
            (dotimes (iteration (* 4 scheduler-count))
              (setf (atomic-value counter) (1+ (atomic-value counter))))
            (is (= (* 4 scheduler-count) (atomic-value counter)))
            (let ((tasks (loop for index below scheduler-count
                               collect (cons index
                                             (scheduler-submit
                                              scheduler
                                              (let ((value index))
                                                (lambda () value)))))))
              (is (= scheduler-count (scheduler-drain scheduler)))
              (is (= 0 (scheduler-pending-count scheduler)))
              (dolist (entry tasks)
                (is (scheduler-task-completed-p (cdr entry)))
                (is (= (car entry) (scheduler-task-result (cdr entry))))))
            (scheduler-stop scheduler)
            (is (scheduler-stopped-p scheduler)))))))
