(in-package #:ailh-tests)

(in-suite :ailh-property)

(defstruct property-rng (state #x5eed1234))

(defun property-next (rng)
  (setf (property-rng-state rng)
        (mod (+ (* 1103515245 (property-rng-state rng)) 12345) 2147483648))
  (property-rng-state rng))

(defun property-between (rng low high)
  (+ low (mod (property-next rng) (1+ (- high low)))))

(defun property-random-string (rng)
  (let* ((alphabet (coerce "abcXYZ019 \"\\/é中🚀\t\n" 'vector))
         (length (property-between rng 0 18))
         (string (make-string length)))
    (dotimes (index length string)
      (setf (char string index)
            (aref alphabet (property-between rng 0 (1- (length alphabet))))))))

(defun property-random-scalar (rng)
  (case (property-between rng 0 4)
    (0 (property-between rng -10000 10000))
    (1 (property-random-string rng))
    (2 :true)
    (3 :false)
    (t :null)))

(defun property-random-json (rng depth)
  (if (<= depth 0)
      (property-random-scalar rng)
      (case (property-between rng 0 4)
        (0 (property-random-scalar rng))
        (1 (make-json-array
            (loop repeat (property-between rng 0 4)
                  collect (property-random-json rng (1- depth)))))
        (t (let ((count (property-between rng 0 4)))
             (make-json-object
              (loop for index below count
                    collect (cons (format nil "key_~D" index)
                                  (property-random-json rng (1- depth))))))))))

(test property-json-encode-decode-roundtrip
  (let ((rng (make-property-rng)))
    (dotimes (iteration 60)
      (let* ((value (property-random-json rng 3))
             (encoded (json-encode value))
             (decoded (json-decode encoded)))
        (is (stringp encoded))
        (is (string= encoded (json-encode decoded)))))))

(defun property-random-session-log (rng)
  (let* ((event-count (property-between rng 1 18))
         (log (make-session-log)))
    (loop for index from 1 to event-count
          for turn = (1+ (floor (1- index) 3))
          do (case (mod (1- index) 3)
               (0 (session-log-append log (make-turn-start-event :turn turn)))
               (1 (session-log-append
                   log
                   (make-message-event
                    :message (if (zerop (mod index 2))
                                 (make-user-message (property-random-string rng))
                                 (make-assistant-message (property-random-string rng)))
                    :turn turn
                    :step 1)))
               (2 (session-log-append log (make-turn-end-event :turn turn :status :ok :stop-reason :stop)))))
    (when (zerop (mod (property-between rng 0 1) 2))
      (session-log-freeze log))
    log))

(test property-session-log-roundtrip
  (let ((rng (make-property-rng)))
    (dotimes (iteration 40)
      (let* ((log (property-random-session-log rng))
             (encoded (encode-session-log log))
             (decoded (decode-session-log encoded)))
        (is (= (session-log-length log) (session-log-length decoded)))
        (is (eq (session-log-frozen-p log) (session-log-frozen-p decoded)))
        (is (equal (mapcar #'session-event-type (session-log-events log))
                   (mapcar #'session-event-type (session-log-events decoded))))
        (is (equal (encode-session-log log)
                   (encode-session-log decoded)))))))

(defun property-version-string (parts)
  (format nil "~{~D~^.~}" parts))

(defun property-compare-parts (left right)
  (let ((length (max (length left) (length right))))
    (loop for index below length
          for l = (or (nth index left) 0)
          for r = (or (nth index right) 0)
          do (cond ((< l r) (return-from property-compare-parts -1))
                   ((> l r) (return-from property-compare-parts 1))))
    0))

(test property-version-comparison-is-a-total-order
  (let ((rng (make-property-rng)))
    (dotimes (iteration 40)
      (let* ((left-parts (loop repeat (property-between rng 1 5)
                               collect (property-between rng 0 20)))
             (right-parts (loop repeat (property-between rng 1 5)
                                collect (property-between rng 0 20)))
             (third-parts (loop repeat (property-between rng 1 5)
                                collect (property-between rng 0 20)))
             (left (property-version-string left-parts))
             (right (property-version-string right-parts))
             (third (property-version-string third-parts))
             (left-right (compare-versions left right))
             (right-left (compare-versions right left))
             (left-third (compare-versions left third)))
        (is (= 0 (compare-versions left left)))
        (is (= left-right (- right-left)))
        (is (= left-right (property-compare-parts left-parts right-parts)))
        (when (and (< left-right 0) (< (compare-versions right third) 0))
          (is (< left-third 0)))))))
